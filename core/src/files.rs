use super::*;
use std::path::Path;
use tokio::fs;

fn valid_name(name: &str) -> bool {
    if name.is_empty()
        || matches!(name, "." | "..")
        || name
            .chars()
            .any(|c| c.is_control() || matches!(c, '/' | '\\'))
    {
        return false;
    }
    if cfg!(windows) {
        if name.ends_with(['.', ' ']) || name.contains([':', '?', '*', '|', '"', '<', '>']) {
            return false;
        }
        let stem = name
            .split('.')
            .next()
            .unwrap_or("")
            .trim_end()
            .to_ascii_uppercase();
        if matches!(
            stem.as_str(),
            "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
        ) || ["LPT", "COM"].iter().any(|p| {
            stem.strip_prefix(p)
                .is_some_and(|s| s.chars().count() == 1 && "0123456789¹²³".contains(s))
        }) {
            return false;
        }
    }
    true
}

async fn local_meta(path: &Path) -> Result<std::fs::Metadata> {
    let attr = fs::symlink_metadata(path).await?;
    ensure!(!attr.is_symlink(), "不跟随本地链接");
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        ensure!(attr.file_attributes() & 0x400 == 0, "不跟随本地重解析点");
    }
    Ok(attr)
}

async fn copy_one(s: &SftpSession, upload: bool, path: &str, disk: &Path) -> Result<u64> {
    if upload {
        ensure!(local_meta(disk).await?.is_file(), "只上传普通文件");
        let mut local = fs::File::open(disk).await?;
        let mut remote = s
            .open_with_flags(
                path,
                OpenFlags::WRITE | OpenFlags::CREATE | OpenFlags::EXCLUDE,
            )
            .await
            .context("无法创建远程文件，请检查权限及重名")?;
        let n = tokio::io::copy(&mut local, &mut remote).await?;
        remote.shutdown().await?;
        Ok(n)
    } else {
        ensure!(
            s.symlink_metadata(path).await?.is_regular(),
            "只下载普通文件"
        );
        let mut remote = s.open(path).await?;
        let mut local = fs::OpenOptions::new()
            .create_new(true)
            .write(true)
            .open(disk)
            .await
            .context("无法创建本地文件，请检查权限及重名")?;
        let n = tokio::io::copy(&mut remote, &mut local).await?;
        local.sync_all().await?;
        Ok(n)
    }
}

// Create each destination directory exclusively, including empty folders.
// Never merge with a pre-existing tree or follow links found during traversal.
async fn copy_tree(s: &SftpSession, upload: bool, path: &str, disk: &Path) -> Result<Value> {
    let mut stack = vec![(path.to_owned(), disk.to_owned(), 0usize, true)];
    let (mut bytes, mut skipped, mut entries) = (0u64, 0usize, 0usize);
    while let Some((remote, local, depth, folder)) = stack.pop() {
        ensure!(depth <= 64, "目录超过 64 层，已停止传输");
        if !folder {
            bytes += copy_one(s, upload, &remote, &local).await?;
            continue;
        }
        let mut enqueue = |name: &str, directory: bool, regular: bool| -> Result<()> {
            entries += 1;
            ensure!(entries <= 50000, "目录超过 50000 项，已停止传输");
            if !valid_name(name) || !(directory || regular) {
                skipped += 1;
                return Ok(());
            }
            stack.push((
                format!("{remote}/{name}"),
                local.join(name),
                depth + 1,
                directory,
            ));
            Ok(())
        };
        if upload {
            ensure!(local_meta(&local).await?.is_dir(), "本地目录已改变");
            let mut list = fs::read_dir(&local).await?;
            s.create_dir(remote.as_str())
                .await
                .context("无法创建远程目录，请检查权限及重名")?;
            ensure!(
                s.symlink_metadata(remote.as_str()).await?.is_dir(),
                "远程目标不是目录"
            );
            while let Some(entry) = list.next_entry().await? {
                let ty = entry.file_type().await?;
                enqueue(
                    entry.file_name().to_str().unwrap_or(""),
                    ty.is_dir(),
                    ty.is_file(),
                )?;
            }
        } else {
            ensure!(
                s.symlink_metadata(remote.as_str()).await?.is_dir(),
                "远程目录已改变"
            );
            let list = s.read_dir(remote.as_str()).await?;
            fs::create_dir(&local)
                .await
                .context("无法创建本地目录，请检查权限及重名")?;
            ensure!(local_meta(&local).await?.is_dir(), "本地目标不是目录");
            for item in list {
                let name = item.file_name();
                if name == "." || name == ".." {
                    continue;
                }
                let attrs = item.metadata();
                enqueue(&name, attrs.is_dir(), attrs.is_regular())?;
            }
        }
    }
    Ok(json!({"bytes":bytes,"skipped":skipped}))
}
pub(super) async fn file_op(s: &SftpSession, m: &Value) -> Result<Value> {
    let p = strval(m, "path");
    ensure!(p.starts_with('/') && !p.contains('\0'), "无效文件路径");
    match strval(m, "op") {
        "list" => {
            let list = s.read_dir(p).await.map_err(|err| match err {
                russh_sftp::client::error::Error::Status(ref st)
                    if st.status_code == russh_sftp::protocol::StatusCode::PermissionDenied =>
                {
                    anyhow!("当前 SFTP 身份无权读取此目录")
                }
                _ => anyhow!(err),
            })?;
            let rows = list
                .filter_map(|f| {
                    let name = f.file_name();
                    if name == "." || name == ".." || name.contains('/') || name.contains('\0') {
                        return None;
                    }
                    let a = f.metadata();
                    Some(json!({
                        "name":name, "folder":a.is_dir(), "link":a.is_symlink(),
                        "size":a.size,"time":a.mtime,"mode":a.permissions,"owner":a.uid
                    }))
                })
                .collect::<Vec<_>>();
            Ok(json!(rows))
        }
        "mkdir" => {
            s.create_dir(p).await?;
            Ok(json!(true))
        }
        "preview" => {
            ensure!(
                s.symlink_metadata(p).await?.is_regular(),
                "仅支持预览普通文件"
            );
            let mut data = Vec::new();
            let limit = if m["picture"] == true {
                4 * 1024 * 1024
            } else {
                65536
            };
            s.open(p)
                .await?
                .take(limit + 1)
                .read_to_end(&mut data)
                .await?;
            Ok(json!(B64.encode(data)))
        }
        op @ ("upload" | "download") => {
            let local = Path::new(strval(m, "local"));
            let name = p.rsplit('/').next().unwrap_or("");
            ensure!(
                local.is_absolute()
                    && valid_name(name)
                    && local
                        .file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(valid_name),
                "不支持此文件名"
            );
            if m["folder"] == true {
                copy_tree(s, op == "upload", p, local).await
            } else {
                Ok(json!(copy_one(s, op == "upload", p, local).await?))
            }
        }
        _ => bail!("未知文件操作"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn child_paths() {
        for n in ["..", ".", "../escape", r"..\escape", "a/b", "a\0b", ""] {
            assert!(!valid_name(n))
        }
        if cfg!(windows) {
            for n in [
                "C:",
                "file:stream",
                "CON.txt",
                "lpt2",
                "NUL.",
                "name ",
                "Com¹",
            ] {
                assert!(!valid_name(n))
            }
        }
        for n in [".config", "目录", "notes.txt"] {
            assert!(valid_name(n))
        }
    }
}
