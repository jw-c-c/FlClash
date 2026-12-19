package com.follow.clash.service

import android.app.Service
import android.content.Context
import android.net.VpnService
import android.os.ParcelFileDescriptor
import com.easytier.jni.EasyTierJNI
import com.easytier.jni.MeshBridge
import com.follow.clash.common.GlobalState
import com.google.gson.Gson
import org.json.JSONObject
import java.net.URI
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

object EasyTier {
    private const val INSTANCE = "flclash-re"
    private val json = Gson()
    private val executor = Executors.newSingleThreadScheduledExecutor()
    private val preferences
        get() = GlobalState.application.getSharedPreferences("easytier", Context.MODE_PRIVATE)
    val enabled get() = preferences.getBoolean("enabled", false)

    private class Link(
        val service: VpnService,
        val mesh: ParcelFileDescriptor,
        val control: ParcelFileDescriptor,
        val publish: (Int, IntArray, Set<String>) -> Unit,
    ) {
        private var table = intArrayOf(0)
        fun update(local: Int, routes: Set<Route>) {
            val next = IntArray(1 + routes.size * 2)
            next[0] = local
            routes.forEachIndexed { index, route ->
                next[index * 2 + 1] = route.network
                next[index * 2 + 2] = route.mask
            }
            if (!table.contentEquals(next)) {
                publish(control.fd, next, routes.map { it.cidr }.toSet())
                table = next
            }
        }
    }

    private data class Route(val network: Int, val bits: Int) {
        val mask get() = -1 shl (32 - bits)
        val cidr get() = "${dotted(network)}/$bits"
    }

    private fun subnet(value: String): Route? {
        val parts = value.split('/')
        if (parts.size != 2) return null
        val bits = parts[1].toIntOrNull()?.takeIf { it in 8..32 } ?: return null
        val octets = parts[0].split('.')
        if (octets.size != 4) return null
        var ip = 0
        for (part in octets) {
            val byte = part.toIntOrNull()?.takeIf { it in 0..255 } ?: return null
            ip = (ip shl 8) or byte
        }
        if (ip ushr 24 != 10 && !(bits >= 12 && ip ushr 20 == 0xac1) &&
            !(bits >= 16 && ip ushr 16 == 0xc0a8)) return null
        return Route(ip and (-1 shl (32 - bits)), bits)
    }

    private val acceptRoutes get() = preferences.getBoolean("acceptRoutes", false)

    fun acceptSubnets(value: Boolean) {
        check(preferences.edit().putBoolean("acceptRoutes", value).commit())
    }

    private data class State(val status: String, val address: String = "", val peers: List<Map<String, String>> = emptyList())

    @Volatile private var link: Link? = null
    @Volatile private var state = State("stopped")
    private var owner: Service? = null
    private var active: Settings? = null
    private var attached = false
    private var initialized = false

    private data class Settings(val network: String, val secret: String, val peer: String) {
        fun toml() = """
            instance_name = "$INSTANCE"
            hostname = ${json.toJson(android.os.Build.MODEL)}
            dhcp = true
            listeners = []

            [network_identity]
            network_name = ${json.toJson(network)}
            network_secret = ${json.toJson(secret)}

            [[peer]]
            uri = ${json.toJson(peer)}

            [flags]
            no_tun = false
            bind_device = false
            mtu = 1300
        """.trimIndent()
    }

    private fun settings() = Settings(
        network = preferences.getString("network", "").orEmpty(),
        secret = preferences.getString("secret", "").orEmpty(),
        peer = preferences.getString("peer", "").orEmpty(),
    )

    fun snapshot(): Map<String, Any> {
        val config = settings()
        val current = state
        return mapOf(
            "enabled" to enabled,
            "acceptRoutes" to acceptRoutes,
            "network" to config.network,
            "secret" to config.secret,
            "peer" to config.peer,
            "status" to current.status,
            "address" to current.address,
            "peers" to current.peers,
        )
    }

    fun save(enabled: Boolean, network: String, secret: String, peer: String) {
        if (enabled) {
            require(network.isNotBlank() && secret.isNotEmpty())
            val uri = runCatching { URI(peer) }.getOrNull()
            require(uri?.scheme in setOf("tcp", "udp", "quic", "ws", "wss") && uri?.host != null)
        }
        check(preferences.edit().putBoolean("enabled", enabled)
            .putString("network", network).putString("secret", secret).putString("peer", peer).commit())
        executor.execute(::reconcile)
    }

    init {
        executor.scheduleWithFixedDelay({
            if (active != null) {
                try {
                    refresh()
                } catch (_: Exception) {
                    runCatching { link?.update(0, emptySet()) }
                    state = State("failed")
                }
            }
        }, 1, 2, TimeUnit.SECONDS)
    }

    internal fun attach(service: Service) = executor.execute {
        owner = service
        reconcile()
    }

    internal fun bridge(
        service: VpnService,
        tun: Int,
        publish: (Int, IntArray, Set<String>) -> Unit,
    ): Int {
        val fds = checkNotNull(MeshBridge.start(tun))
        val next = Link(service, ParcelFileDescriptor.adoptFd(fds[1]), ParcelFileDescriptor.adoptFd(fds[2]), publish)
        executor.execute {
            if (owner === service) {
                release()
                link = next
                reconcile()
            } else {
                next.mesh.close()
                next.control.close()
            }
        }
        return fds[0]
    }

    internal fun detach(service: Service) = executor.execute {
        if (owner === service) {
            owner = null
            release()
        }
    }

    private fun release() {
        val old = link
        link = null
        try {
            reconcile()
        } finally {
            old?.mesh?.close()
            old?.control?.close()
        }
    }

    private fun protect(fd: Int) = link?.service?.protect(fd) == true

    private fun reconcile() {
        val config = settings().takeIf { enabled && link != null }
        if (active != null && active == config && state.status != "failed") return
        try {
            if (active != null) {
                runCatching { link?.update(0, emptySet()) }
                check(EasyTierJNI.deleteNetworkInstance(INSTANCE) == 0)
                active = null
                attached = false
            }
            if (config == null) {
                state = State(if (enabled && owner != null) "vpn" else "stopped")
                return
            }
            state = State("starting")
            if (!initialized) {
                check(EasyTierJNI.initialize(::protect))
                initialized = true
            }
            check(EasyTierJNI.runNetworkInstance(config.toml()) == 0)
            active = config
        } catch (_: Exception) {
            state = State("failed")
        } catch (_: LinkageError) {
            state = State("failed")
        }
    }

    private fun JSONObject.ip(key: String) =
        optJSONObject(key)?.optJSONObject("address")?.optLong("addr")?.toInt() ?: 0

    private fun dotted(ip: Int) = listOf(24, 16, 8, 0).joinToString(".") { ((ip ushr it) and 255).toString() }

    private fun refresh() {
        val current = link ?: return
        val info = JSONObject(checkNotNull(EasyTierJNI.collectNetworkInfos(1)))
            .getJSONObject("map").getJSONObject(INSTANCE)
        check(info.optBoolean("running"))
        val local = info.optJSONObject("my_node_info")?.ip("virtual_ipv4") ?: 0
        if (local == 0) {
            current.update(0, emptySet())
            state = State("starting")
            return
        }
        if (!attached) {
            check(EasyTierJNI.setTunFd(INSTANCE, current.mesh.fd) == 0)
            attached = true
        }
        val routes = info.optJSONArray("routes")
        val peers = linkedMapOf<Int, Map<String, String>>()
        val table = linkedSetOf<Route>()
        val accept = acceptRoutes
        if (routes != null) for (i in 0 until routes.length()) {
            val route = routes.getJSONObject(i)
            val ip = route.ip("ipv4_addr")
            val first = ip ushr 24
            if (ip == local || first == 0 || first == 127 || first >= 224 || ip ushr 17 == 0x6309) continue
            table.add(Route(ip, 32))
            val offered = route.optJSONArray("proxy_cidrs")
            val subnets = buildSet {
                if (offered != null) for (index in 0 until offered.length()) {
                    subnet(offered.optString(index))?.let { add(it) }
                }
            }
            if (accept) table.addAll(subnets)
            peers[ip] = mapOf(
                "name" to route.optString("hostname"),
                "address" to dotted(ip),
                "routes" to subnets.joinToString(", ") { it.cidr },
            )
        }
        check(table.size <= 4096)
        current.update(local, table)
        state = State(if (peers.isEmpty()) "waiting" else "connected", dotted(local), peers.values.toList())
    }
}
