mod ssh;
mod vault;
use anyhow::{anyhow, bail, Result};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, VecDeque},
    ffi::{c_char, CStr, CString},
    ptr,
    sync::{LazyLock, Mutex},
};
use tokio::{runtime::Runtime, sync::mpsc};

type Tx = mpsc::UnboundedSender<Value>;
type Rx = mpsc::UnboundedReceiver<Value>;
static OUT: Mutex<VecDeque<String>> = Mutex::new(VecDeque::new());
static RT: LazyLock<Runtime> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(3)
        .enable_all()
        .build()
        .unwrap()
});
static INPUT: LazyLock<Tx> = LazyLock::new(|| {
    let (tx, rx) = mpsc::unbounded_channel();
    RT.spawn(router(rx));
    tx
});
fn emit(msg: Value) {
    OUT.lock().unwrap().push_back(msg.to_string())
}
fn reply(m: &Value, r: Result<Value>) {
    if let Some(id) = m.get("id") {
        match r {
            Ok(data) => emit(json!({"id":id,"data":data})),
            Err(e) => emit(json!({"id":id,"error":e.to_string()})),
        }
    }
}
fn strval<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or("")
}
async fn router(mut rx: Rx) {
    let mut db = None;
    let mut sessions: HashMap<u64, (Tx, tokio::task::JoinHandle<()>)> = HashMap::new();
    while let Some(m) = rx.recv().await {
        let sid = m["sid"].as_u64().unwrap_or(0);
        let op = strval(&m, "op");
        match op {
            "lock" => {
                db = None;
                reply(&m, Ok(Value::Bool(true)));
            }
            "open" | "save" => {
                let result = (|| -> Result<Value> {
                    if op == "open" {
                        let vault = vault::Vault::open(&m)?;
                        let v = vault.load()?;
                        db = Some(vault);
                        return Ok(v);
                    }
                    db.as_ref()
                        .ok_or_else(|| anyhow!("配置库未解锁"))?
                        .save(&m["data"])
                })();
                reply(&m, result);
            }
            "seal" | "unseal" => {
                tokio::task::spawn_blocking(move || reply(&m, vault::backup(&m)));
            }
            "connect" => {
                sessions.retain(|_, (_, task)| !task.is_finished());
                if let Some((_, task)) = sessions.remove(&sid) {
                    task.abort()
                }
                let (tx, ch) = mpsc::unbounded_channel();
                let task = tokio::spawn(async move {
                    let r = ssh::run(sid, m, ch).await;
                    emit(
                        json!({"sid":sid,"event":"closed","reason":r.err().map(|e|format!("{e:#}")).unwrap_or_else(||"连接已关闭".into())}),
                    );
                });
                sessions.insert(sid, (tx, task));
            }
            "close" => {
                if let Some((_, task)) = sessions.remove(&sid) {
                    task.abort()
                }
            }
            _ => {
                if let Some((tx, _)) = sessions.get(&sid) {
                    if let Err(e) = tx.send(m) {
                        reply(&e.0, Err(anyhow!("连接已断开")))
                    }
                } else {
                    reply(&m, Err(anyhow!("找不到会话")))
                }
            }
        }
    }
}
/// # Safety
/// Caller owns a NUL-terminated UTF-8 JSON buffer for this call.
#[no_mangle]
pub unsafe extern "C" fn desk_send(ptr: *const c_char) {
    if ptr.is_null() {
        return;
    }
    if let Ok(v) = serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) {
        let _ = INPUT.send(v);
    }
}
#[no_mangle]
pub extern "C" fn desk_poll() -> *mut c_char {
    OUT.lock()
        .unwrap()
        .pop_front()
        .and_then(|s| CString::new(s).ok())
        .map(CString::into_raw)
        .unwrap_or(ptr::null_mut())
}
/// # Safety
/// Pass each non-null value returned by desk_poll exactly once.
#[no_mangle]
pub unsafe extern "C" fn desk_free(p: *mut c_char) {
    if !p.is_null() {
        drop(CString::from_raw(p))
    }
}
