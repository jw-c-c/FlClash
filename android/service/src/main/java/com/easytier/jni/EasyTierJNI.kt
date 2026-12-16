package com.easytier.jni

fun interface SocketProtector {
    fun protect(fd: Int): Boolean
}

object EasyTierJNI {
    init {
        System.loadLibrary("easytier_android_jni")
    }

    @JvmStatic external fun initialize(protector: SocketProtector, password: String): Boolean

    @JvmStatic external fun runNetworkInstance(config: String): Int

    @JvmStatic external fun deleteNetworkInstance(instanceName: String): Int
}
