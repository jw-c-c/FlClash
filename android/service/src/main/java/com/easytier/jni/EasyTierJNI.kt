package com.easytier.jni

fun interface SocketProtector {
    fun protect(fd: Int): Boolean
}

object EasyTierJNI {
    init {
        System.loadLibrary("easytier_android_jni")
    }

    @JvmStatic external fun initialize(protector: SocketProtector): Boolean

    @JvmStatic external fun runNetworkInstance(config: String): Int

    @JvmStatic external fun deleteNetworkInstance(instanceName: String): Int

    @JvmStatic external fun collectNetworkInfos(maxLength: Int): String?

    @JvmStatic external fun setTunFd(instanceName: String, fd: Int): Int
}

object MeshBridge {
    init {
        System.loadLibrary("mesh_bridge")
    }

    @JvmStatic external fun start(tun: Int): IntArray?
    @JvmStatic external fun routes(fd: Int, addresses: IntArray, tun: Int): Boolean
}
