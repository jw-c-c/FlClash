
-keep class com.follow.clash.models.** { *; }

-keep class com.follow.clash.service.models.** { *; }

# Gson serializes the observation and its run identity by field name.
-keep class com.follow.clash.ServiceStateMachine$Observation { *; }
-keep class com.follow.clash.common.RunId { *; }

-keep class com.easytier.jni.EasyTierJNI { *; }
-keep interface com.easytier.jni.SocketProtector { *; }
-keepclassmembers class * implements com.easytier.jni.SocketProtector {
    boolean protect(int);
}
-keep class com.easytier.jni.MeshBridge { *; }
