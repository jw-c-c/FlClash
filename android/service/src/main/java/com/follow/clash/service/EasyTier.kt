package com.follow.clash.service

import android.app.Service
import android.content.Context
import android.net.VpnService
import com.easytier.jni.EasyTierJNI
import com.follow.clash.common.GlobalState
import com.google.gson.Gson
import java.net.URI
import java.security.SecureRandom
import java.util.concurrent.Executors

object EasyTier {
    private const val INSTANCE = "flclash-re"
    private const val SOCKS_PORT = 17890
    private val json = Gson()
    private val executor = Executors.newSingleThreadExecutor()
    private val preferences
        get() = GlobalState.application.getSharedPreferences("easytier", Context.MODE_PRIVATE)

    @Volatile private var owner: Service? = null
    private var attached: Service? = null
    private var active: Settings? = null
    private var initialized = false
    @Volatile private var status = "stopped"

    private data class Settings(
        val enabled: Boolean,
        val network: String,
        val secret: String,
        val peer: String,
    ) {
        fun toml() = """
            instance_name = "$INSTANCE"
            dhcp = true
            listeners = []
            socks5_proxy = "socks5://127.0.0.1:$SOCKS_PORT"

            [network_identity]
            network_name = ${json.toJson(network)}
            network_secret = ${json.toJson(secret)}

            [[peer]]
            uri = ${json.toJson(peer)}

            [flags]
            no_tun = true
            use_smoltcp = true
        """.trimIndent()
    }

    private fun settings() = Settings(
        enabled = preferences.getBoolean("enabled", false),
        network = preferences.getString("network", "").orEmpty(),
        secret = preferences.getString("secret", "").orEmpty(),
        peer = preferences.getString("peer", "").orEmpty(),
    )

    @Synchronized
    private fun password(): String {
        preferences.getString("socksPassword", null)?.let { return it }
        val bytes = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val password = bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }
        check(preferences.edit().putString("socksPassword", password).commit())
        return password
    }

    fun snapshot(): Map<String, Any> {
        val config = settings()
        return mapOf(
            "enabled" to config.enabled,
            "network" to config.network,
            "secret" to config.secret,
            "peer" to config.peer,
            "status" to status,
            "proxy" to mapOf(
                "name" to "EasyTier",
                "type" to "socks5",
                "server" to "127.0.0.1",
                "port" to SOCKS_PORT,
                "username" to "easytier",
                "password" to password(),
            ),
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

    @Synchronized
    internal fun attach(service: Service) {
        owner = service
        executor.execute(::reconcile)
    }

    @Synchronized
    internal fun detach(service: Service) {
        if (owner === service) {
            owner = null
            executor.execute(::reconcile)
        }
    }

    private fun protect(fd: Int): Boolean = when (val service = owner) {
        is VpnService -> service.protect(fd)
        null -> false
        else -> true
    }

    private fun reconcile() {
        val service = owner
        val config = settings()
        if (service != null && attached === service && active == config) return
        try {
            if (active != null) {
                check(EasyTierJNI.deleteNetworkInstance(INSTANCE) == 0)
                active = null
                attached = null
            }
            if (service == null || !config.enabled) {
                status = "stopped"
                return
            }
            status = "starting"
            if (!initialized) {
                check(EasyTierJNI.initialize(::protect, password()))
                initialized = true
            }
            check(EasyTierJNI.runNetworkInstance(config.toml()) == 0)
            active = config
            attached = service
            status = "running"
        } catch (_: Exception) {
            status = "failed"
            GlobalState.log("EasyTier could not apply its network settings")
        } catch (_: LinkageError) {
            status = "failed"
            GlobalState.log("EasyTier native library is unavailable")
        }
    }
}
