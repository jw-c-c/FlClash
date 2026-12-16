use std::{io, sync::Arc};

use easytier::socket_protector::{NativeSocketProtector, set_native_socket_protector};
use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JClass, JObject, JString, JValue},
    sys::{JNI_FALSE, JNI_TRUE, jboolean},
};

struct Protector {
    vm: JavaVM,
    callback: GlobalRef,
}

#[async_trait::async_trait]
impl NativeSocketProtector for Protector {
    async fn protect(&self, socket: u64) -> io::Result<()> {
        let fd = i32::try_from(socket).map_err(io::Error::other)?;
        let mut env = self.vm.attach_current_thread().map_err(io::Error::other)?;
        let result = env
            .call_method(self.callback.as_obj(), "protect", "(I)Z", &[JValue::Int(fd)])
            .and_then(|value| value.z());
        if let Ok(true) = result {
            return Ok(());
        }
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
        }
        Err(io::Error::new(io::ErrorKind::PermissionDenied, "VPN socket protection failed"))
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_easytier_jni_EasyTierJNI_initialize(
    mut env: JNIEnv,
    _class: JClass,
    callback: JObject,
    password: JString,
) -> jboolean {
    let (Ok(vm), Ok(callback), Ok(password)) = (
        env.get_java_vm(),
        env.new_global_ref(callback),
        env.get_string(&password),
    ) else {
        return JNI_FALSE;
    };
    if !easytier_core::gateway::set_embedded_socks_password(password.into()) {
        return JNI_FALSE;
    }
    set_native_socket_protector(Some(Arc::new(Protector { vm, callback })));
    JNI_TRUE
}
