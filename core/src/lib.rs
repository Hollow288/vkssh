mod ssh;
mod vault;
use anyhow::{anyhow, bail, Result};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, VecDeque},
    ffi::{c_char, CStr, CString},
    path::Path,
    ptr,
    sync::{Arc, LazyLock, Mutex},
};
use russh_sftp::client::SftpSession;
use tokio::{runtime::Runtime, sync::mpsc};

type Tx = mpsc::UnboundedSender<Value>;
type Rx = mpsc::UnboundedReceiver<Value>;
static OUT: Mutex<VecDeque<String>> = Mutex::new(VecDeque::new());
static SFTPS: LazyLock<Mutex<HashMap<u64, Arc<SftpSession>>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

pub(crate) fn register_sftp(sid: u64, session: Arc<SftpSession>) {
    SFTPS.lock().unwrap().insert(sid, session);
}

pub(crate) fn unregister_sftp(sid: u64) {
    SFTPS.lock().unwrap().remove(&sid);
}

pub(crate) fn lookup_sftp(sid: u64) -> Option<Arc<SftpSession>> {
    SFTPS.lock().unwrap().get(&sid).cloned()
}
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
            "open" | "save" | "purge" => {
                let result = (|| -> Result<Value> {
                    if op == "open" {
                        let vault = vault::Vault::open(&m)?;
                        let v = vault.load()?;
                        db = Some(vault);
                        return Ok(v);
                    }
                    if op == "purge" {
                        return db
                            .as_mut()
                            .ok_or_else(|| anyhow!("配置库未解锁"))?
                            .purge(&m["data"]);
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

/// # Safety
/// `remote_path`, `display_name`, and `local_path` must be valid NUL-terminated UTF-8 strings.
/// If `err_buf` is non-null, it must point to a writable buffer of at least `err_cap` bytes.
#[no_mangle]
pub unsafe extern "C" fn desk_sftp_fetch(
    sid: u64,
    drag_id: u64,
    remote_path: *const c_char,
    display_name: *const c_char,
    local_path: *const c_char,
    err_buf: *mut c_char,
    err_cap: usize,
) -> i32 {
    let write_err = |msg: &str| {
        if !err_buf.is_null() && err_cap > 0 {
            let bytes = msg.as_bytes();
            let len = bytes.len().min(err_cap - 1);
            ptr::copy_nonoverlapping(bytes.as_ptr(), err_buf.cast::<u8>(), len);
            *err_buf.add(len) = 0;
        }
    };
    if remote_path.is_null() || local_path.is_null() {
        write_err("参数无效");
        return -1;
    }
    let Ok(remote) = CStr::from_ptr(remote_path).to_str() else {
        write_err("远程路径编码无效");
        return -1;
    };
    let Ok(local) = CStr::from_ptr(local_path).to_str() else {
        write_err("本地路径编码无效");
        return -1;
    };
    let name = if display_name.is_null() {
        remote.rsplit('/').next().unwrap_or(remote)
    } else {
        CStr::from_ptr(display_name)
            .to_str()
            .unwrap_or(remote)
    };
    emit(json!({
        "event": "dragOut",
        "sid": sid,
        "dragId": drag_id,
        "name": name,
        "state": "start",
    }));
    let res = RT.block_on(async {
        let sftp = lookup_sftp(sid).ok_or_else(|| anyhow!("SFTP 连接已关闭"))?;
        ssh::fetch_remote_file(&sftp, remote, Path::new(local)).await
    });
    match res {
        Ok(bytes) => {
            emit(json!({
                "event": "dragOut",
                "sid": sid,
                "dragId": drag_id,
                "name": name,
                "state": "done",
                "bytes": bytes,
            }));
            0
        }
        Err(err) => {
            let msg = format!("{err:#}");
            write_err(&msg);
            emit(json!({
                "event": "dragOut",
                "sid": sid,
                "dragId": drag_id,
                "name": name,
                "state": "error",
                "error": msg,
            }));
            -1
        }
    }
}
