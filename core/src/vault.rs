use aes_gcm::{
    aead::{rand_core::RngCore, Aead, AeadCore, OsRng},
    Aes256Gcm, KeyInit, Nonce,
};
use anyhow::{anyhow, bail, ensure, Result};
use argon2::Argon2;
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use rusqlite::{params, Connection, OptionalExtension};
use serde_json::{json, Value};
use std::path::PathBuf;
use zeroize::Zeroizing;

fn encode(data: &[u8], key: &[u8]) -> Result<Vec<u8>> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| anyhow!("密钥长度错误"))?;
    let iv = Aes256Gcm::generate_nonce(&mut OsRng);
    let mut sealed = iv.to_vec();
    sealed.extend(cipher.encrypt(&iv, data).map_err(|_| anyhow!("加密失败"))?);
    Ok(sealed)
}
fn decode(data: &[u8], key: &[u8]) -> Result<Zeroizing<Vec<u8>>> {
    ensure!(data.len() >= 28, "无效密文");
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| anyhow!("密钥长度错误"))?;
    Ok(Zeroizing::new(
        cipher
            .decrypt(Nonce::from_slice(&data[..12]), &data[12..])
            .map_err(|_| anyhow!("口令错误或数据损坏"))?,
    ))
}
fn derive(password: &str, salt: &[u8], v: u64) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(salt.len() == 16, "无效的盐值");
    let mut key = Zeroizing::new([0; 32]);
    match v {
        1 => pbkdf2::pbkdf2_hmac::<sha2::Sha256>(password.as_bytes(), salt, 600_000, &mut *key),
        2 => Argon2::default()
            .hash_password_into(password.as_bytes(), salt, &mut *key)
            .map_err(|_| anyhow!("密钥派生失败"))?,
        _ => bail!("不支持的备份版本"),
    }
    Ok(key)
}
pub fn backup(m: &Value) -> Result<Value> {
    let password = m["phrase"]
        .as_str()
        .ok_or_else(|| anyhow!("缺少备份口令"))?;
    if m["op"] == "seal" {
        ensure!(password.chars().count() >= 12, "口令至少 12 个字符");
        let mut salt = [0; 16];
        OsRng.fill_bytes(&mut salt);
        let v = if m["legacy"] == true { 1 } else { 2 };
        let key = derive(password, &salt, v)?;
        let raw = Zeroizing::new(serde_json::to_vec(&m["data"])?);
        let sealed = encode(&raw, &*key)?;
        Ok(
            json!({"version":v,"salt":B64.encode(salt),"iv":B64.encode(&sealed[..12]),"cipher":B64.encode(&sealed[12..])}),
        )
    } else {
        let b = &m["box"];
        let bytes = |k: &str| B64.decode(b[k].as_str().unwrap_or(""));
        let key = derive(
            password,
            &bytes("salt")?,
            b["version"].as_u64().unwrap_or(0),
        )?;
        let mut raw = bytes("iv")?;
        ensure!(raw.len() == 12, "无效随机数");
        raw.extend(bytes("cipher")?);
        Ok(serde_json::from_slice(&decode(&raw, &*key)?)?)
    }
}

#[cfg(windows)]
mod dpapi {
    use super::*;
    use std::io::Write;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;

    #[repr(C)]
    struct Blob {
        size: u32,
        ptr: *mut u8,
    }
    #[link(name = "crypt32")]
    extern "system" {
        fn CryptProtectData(
            a: *const Blob,
            b: usize,
            c: usize,
            d: usize,
            e: usize,
            f: u32,
            g: *mut Blob,
        ) -> i32;
        fn CryptUnprotectData(
            a: *const Blob,
            b: usize,
            c: usize,
            d: usize,
            e: usize,
            f: u32,
            g: *mut Blob,
        ) -> i32;
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn LocalFree(data: *mut u8) -> usize;
        fn MoveFileExW(existing: *const u16, new: *const u16, flags: u32) -> i32;
    }

    fn crypt(data: &mut [u8], save: bool) -> Result<Zeroizing<Vec<u8>>> {
        let input = Blob {
            size: data.len() as u32,
            ptr: data.as_mut_ptr(),
        };
        let mut output = Blob {
            size: 0,
            ptr: std::ptr::null_mut(),
        };
        let op = if save {
            CryptProtectData
        } else {
            CryptUnprotectData
        };
        unsafe {
            ensure!(
                op(&input, 0, 0, 0, 0, 1, &mut output) != 0,
                "无法使用当前 Windows 账户解锁"
            );
            let bytes = std::slice::from_raw_parts_mut(output.ptr, output.size as usize);
            let value = Zeroizing::new(bytes.to_vec());
            bytes.fill(0);
            LocalFree(output.ptr);
            Ok(value)
        }
    }

    pub fn protect(raw: &mut [u8]) -> Result<Vec<u8>> {
        Ok(crypt(raw, true)?.to_vec())
    }

    pub fn unprotect(wrapped: &mut [u8]) -> Result<Zeroizing<Vec<u8>>> {
        crypt(wrapped, false)
    }

    pub fn write_synced(path: &Path, bytes: &[u8], create_new: bool) -> Result<()> {
        let mut opts = std::fs::OpenOptions::new();
        opts.write(true);
        if create_new {
            opts.create_new(true);
        } else {
            opts.create(true).truncate(true);
        }
        let mut out = opts.open(path)?;
        out.write_all(bytes)?;
        out.sync_all()?;
        Ok(())
    }

    pub fn replace_file(src: &Path, dst: &Path) -> Result<()> {
        const MOVEFILE_REPLACE_EXISTING: u32 = 0x1;
        const MOVEFILE_WRITE_THROUGH: u32 = 0x8;
        let to_wide = |p: &Path| -> Vec<u16> {
            p.as_os_str()
                .encode_wide()
                .chain(std::iter::once(0))
                .collect()
        };
        let s = to_wide(src);
        let d = to_wide(dst);
        let ok = unsafe {
            MoveFileExW(
                s.as_ptr(),
                d.as_ptr(),
                MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH,
            )
        };
        ensure!(ok != 0, "更新本地密钥失败: {}", std::io::Error::last_os_error());
        Ok(())
    }

    pub fn load_or_recover(
        dir: &Path,
        db: &Connection,
        had_db: bool,
    ) -> Result<Zeroizing<Vec<u8>>> {
        let file = dir.join("vault.dpapi");
        let pending = dir.join("vault.dpapi.new");
        let payload: Option<Vec<u8>> = db
            .query_row("SELECT payload FROM vault WHERE id=1", [], |row| row.get(0))
            .optional()?;

        if pending.exists() {
            if let Ok(mut wrapped) = std::fs::read(&pending) {
                if let Ok(candidate) = unprotect(&mut wrapped) {
                    let matches_db = match payload.as_deref() {
                        Some(bytes) => decode(bytes, &candidate).is_ok(),
                        None => !file.exists(),
                    };
                    if matches_db {
                        replace_file(&pending, &file)?;
                        return Ok(candidate);
                    }
                }
            }
            let _ = std::fs::remove_file(&pending);
        }

        if !file.exists() {
            ensure!(!had_db, "缺少本地密钥");
            let mut bytes = Zeroizing::new([0u8; 32]);
            OsRng.fill_bytes(&mut *bytes);
            let wrapped = protect(&mut *bytes)?;
            write_synced(&file, &wrapped, true)?;
        }
        unprotect(&mut std::fs::read(&file)?)
    }
}

pub struct Vault {
    #[cfg(windows)]
    dir: PathBuf,
    db: Connection,
    key: Zeroizing<Vec<u8>>,
}
impl Vault {
    pub fn open(m: &Value) -> Result<Self> {
        let dir = PathBuf::from(m["dir"].as_str().unwrap_or(""));
        #[cfg(windows)]
        let dir = if dir.as_os_str().is_empty() {
            PathBuf::from(std::env::var("LOCALAPPDATA")?).join("vkssh")
        } else {
            dir
        };
        ensure!(dir.is_absolute(), "配置目录不可用");
        std::fs::create_dir_all(&dir)?;
        let db_path = dir.join("desk.sqlite");
        #[cfg(windows)]
        let had_db = db_path.exists();
        let db = Connection::open(&db_path)?;
        db.execute_batch(
            "PRAGMA busy_timeout=3000; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS vault(id INTEGER PRIMARY KEY, payload BLOB NOT NULL);",
        )?;
        #[cfg(windows)]
        let key = dpapi::load_or_recover(&dir, &db, had_db)?;
        #[cfg(not(windows))]
        let key = Zeroizing::new(B64.decode(m["key"].as_str().unwrap_or(""))?);
        ensure!(key.len() == 32, "安全存储不可用");
        Ok(Self {
            #[cfg(windows)]
            dir,
            db,
            key,
        })
    }
    pub fn load(&self) -> Result<Value> {
        let data: Option<Vec<u8>> = self
            .db
            .query_row("SELECT payload FROM vault WHERE id=1", [], |row| row.get(0))
            .optional()?;
        match data {
            None => Ok(Value::Null),
            Some(bytes) => Ok(serde_json::from_slice(&decode(&bytes, &self.key)?)?),
        }
    }
    pub fn save(&self, v: &Value) -> Result<Value> {
        let raw = Zeroizing::new(serde_json::to_vec(v)?);
        let bytes = encode(&raw, &self.key)?;
        self.db.execute(
            "INSERT OR REPLACE INTO vault(id,payload) VALUES(1,?1)",
            params![bytes],
        )?;
        Ok(Value::Bool(true))
    }
    pub fn purge(&mut self, v: &Value) -> Result<Value> {
        let raw = Zeroizing::new(serde_json::to_vec(v)?);
        #[cfg(windows)]
        {
            let mut next_key = Zeroizing::new([0u8; 32]);
            OsRng.fill_bytes(&mut *next_key);
            let mut wrap_in = Zeroizing::new(*next_key);
            let wrapped = dpapi::protect(&mut *wrap_in)?;
            let pending = self.dir.join("vault.dpapi.new");
            let current = self.dir.join("vault.dpapi");
            dpapi::write_synced(&pending, &wrapped, false)?;
            let bytes = match encode(&raw, &*next_key) {
                Ok(b) => b,
                Err(e) => {
                    let _ = std::fs::remove_file(&pending);
                    return Err(e);
                }
            };
            if let Err(e) = self.db.execute(
                "INSERT OR REPLACE INTO vault(id,payload) VALUES(1,?1)",
                params![bytes],
            ) {
                let _ = std::fs::remove_file(&pending);
                return Err(e.into());
            }
            self.db.execute_batch("PRAGMA secure_delete=ON; VACUUM;")?;
            let _ = self.db.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
            dpapi::replace_file(&pending, &current)?;
            self.key = Zeroizing::new(next_key.to_vec());
            return Ok(Value::Bool(true));
        }
        #[cfg(not(windows))]
        {
            let bytes = encode(&raw, &self.key)?;
            self.db.execute(
                "INSERT OR REPLACE INTO vault(id,payload) VALUES(1,?1)",
                params![bytes],
            )?;
            self.db.execute_batch("PRAGMA secure_delete=ON; VACUUM;")?;
            let _ = self.db.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
            Ok(Value::Bool(true))
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tamper() {
        let mut data = encode(b"abc", &[9; 32]).unwrap();
        assert_eq!(&*decode(&data, &[9; 32]).unwrap(), b"abc");
        data[14] ^= 1;
        assert!(decode(&data, &[9; 32]).is_err());
    }

    #[cfg(windows)]
    #[test]
    fn purge_scrubs_sqlite_and_rotates_key_with_crash_recovery() {
        let mut dir = std::env::temp_dir();
        let mut nonce = [0u8; 8];
        OsRng.fill_bytes(&mut nonce);
        dir.push(format!("vkssh-vault-test-{}", B64.encode(nonce).replace(['/', '+', '='], "")));
        std::fs::create_dir_all(&dir).unwrap();
        let arg = json!({"dir": dir.to_string_lossy()});

        let mut vault = Vault::open(&arg).unwrap();
        let old_key = vault.key.clone();
        let old_dpapi = std::fs::read(dir.join("vault.dpapi")).unwrap();
        let large = json!({
            "people": [
                {"name": "本地", "hosts": []},
                {"name": "云端", "hosts": [{"secret": "S".repeat(32768)}]}
            ]
        });
        vault.save(&large).unwrap();
        let before_size = std::fs::metadata(dir.join("desk.sqlite")).unwrap().len();
        assert!(before_size > 24_000);

        let local_only = json!({"people": [{"name": "本地", "hosts": []}]});
        vault.purge(&local_only).unwrap();
        let after_size = std::fs::metadata(dir.join("desk.sqlite")).unwrap().len();
        assert!(after_size < before_size / 2, "VACUUM should shrink desk.sqlite ({before_size} -> {after_size})");
        assert!(!dir.join("vault.dpapi.new").exists());
        assert_ne!(&*vault.key, &*old_key);

        let new_dpapi = std::fs::read(dir.join("vault.dpapi")).unwrap();
        assert_ne!(new_dpapi, old_dpapi);

        // Old key can no longer decrypt the purged payload.
        let payload: Vec<u8> = vault
            .db
            .query_row("SELECT payload FROM vault WHERE id=1", [], |row| row.get(0))
            .unwrap();
        assert!(decode(&payload, &old_key).is_err());
        drop(vault);

        // Fresh open reads the rotated vault cleanly.
        let reopened = Vault::open(&arg).unwrap();
        assert_eq!(reopened.load().unwrap(), local_only);
        drop(reopened);

        // Simulate crash right after DB write + VACUUM before vault.dpapi replacement.
        std::fs::write(dir.join("vault.dpapi.new"), &new_dpapi).unwrap();
        std::fs::write(dir.join("vault.dpapi"), &old_dpapi).unwrap();
        let recovered = Vault::open(&arg).unwrap();
        assert_eq!(recovered.load().unwrap(), local_only);
        assert!(!dir.join("vault.dpapi.new").exists());
        assert_eq!(std::fs::read(dir.join("vault.dpapi")).unwrap(), new_dpapi);
        drop(recovered);

        // Simulate crash before DB write (stale vault.dpapi.new should be discarded).
        std::fs::write(dir.join("vault.dpapi.new"), &old_dpapi).unwrap();
        let cleaned = Vault::open(&arg).unwrap();
        assert_eq!(cleaned.load().unwrap(), local_only);
        assert!(!dir.join("vault.dpapi.new").exists());
        drop(cleaned);

        let _ = std::fs::remove_dir_all(&dir);
    }
}
