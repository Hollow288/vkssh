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
fn user_key(dir: &std::path::Path) -> Result<Vec<u8>> {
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
    }
    fn crypt(data: &mut [u8], save: bool) -> Result<Vec<u8>> {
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
            let value = bytes.to_vec();
            bytes.fill(0);
            LocalFree(output.ptr);
            Ok(value)
        }
    }
    let file = dir.join("vault.dpapi");
    if !file.exists() {
        ensure!(!dir.join("desk.sqlite").exists(), "缺少本地密钥");
        let mut bytes = Zeroizing::new([0; 32]);
        OsRng.fill_bytes(&mut *bytes);
        let wrapped = crypt(&mut *bytes, true)?;
        let mut out = std::fs::OpenOptions::new()
            .create_new(true)
            .write(true)
            .open(&file)?;
        std::io::Write::write_all(&mut out, &wrapped)?;
        out.sync_all()?;
    }
    crypt(&mut std::fs::read(file)?, false)
}

pub struct Vault {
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
        #[cfg(windows)]
        let key = Zeroizing::new(user_key(&dir)?);
        #[cfg(not(windows))]
        let key = Zeroizing::new(B64.decode(m["key"].as_str().unwrap_or(""))?);
        ensure!(key.len() == 32, "安全存储不可用");
        let db = Connection::open(dir.join("desk.sqlite"))?;
        db.execute_batch("PRAGMA busy_timeout=3000; CREATE TABLE IF NOT EXISTS vault(id INTEGER PRIMARY KEY, payload BLOB NOT NULL);")?;
        Ok(Self { db, key })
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
}
