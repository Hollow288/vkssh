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

async fn remove_remote_tree(s: &SftpSession, path: &str, folder: bool) -> Result<()> {
    ensure!(
        !matches!(path.rsplit('/').next(), None | Some("" | "." | "..")),
        "不能删除根目录或相对目录"
    );
    if !folder {
        ensure!(
            s.symlink_metadata(path).await?.is_regular(),
            "远程文件已改变"
        );
        s.remove_file(path).await?;
        return Ok(());
    }
    let mut pending = vec![(path.to_owned(), 0usize)];
    let mut dirs = Vec::new();
    let mut files = Vec::new();
    let mut entries = 0usize;
    while let Some((dir, depth)) = pending.pop() {
        ensure!(depth <= 64, "目录超过 64 层，已停止删除");
        ensure!(s.symlink_metadata(&dir).await?.is_dir(), "远程目录已改变");
        for item in s.read_dir(&dir).await? {
            let name = item.file_name();
            if name == "." || name == ".." {
                continue;
            }
            ensure!(valid_name(&name), "目录中存在不支持的名称，已停止删除");
            entries += 1;
            ensure!(entries <= 50000, "目录超过 50000 项，已停止删除");
            let child = format!("{dir}/{name}");
            let attrs = item.metadata();
            if attrs.is_dir() && !attrs.is_symlink() {
                pending.push((child, depth + 1));
            } else {
                files.push(child);
            }
        }
        // Record parents before their children, then remove in reverse order.
        dirs.push(dir);
    }
    for file in files {
        s.remove_file(&file).await?;
    }
    while let Some(dir) = dirs.pop() {
        s.remove_dir(&dir).await?;
    }
    Ok(())
}

fn join_remote(dir: &str, name: &str) -> String {
    if dir == "/" {
        format!("/{name}")
    } else {
        format!("{}/{name}", dir.trim_end_matches('/'))
    }
}

pub(super) async fn fetch_remote_file(
    s: &SftpSession,
    remote_path: &str,
    local_path: &Path,
) -> Result<u64> {
    ensure!(
        remote_path.starts_with('/') && !remote_path.contains('\0'),
        "无效文件路径"
    );
    ensure!(
        s.symlink_metadata(remote_path).await?.is_regular(),
        "只下载普通文件"
    );
    let mut remote = s.open(remote_path).await?;
    let mut local = fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .open(local_path)
        .await
        .context("无法写入拖出临时文件")?;
    let n = tokio::io::copy(&mut remote, &mut local).await?;
    local.flush().await?;
    Ok(n)
}

async fn copy_remote_one(
    src: &SftpSession,
    dst: &SftpSession,
    src_path: &str,
    dst_path: &str,
) -> Result<u64> {
    ensure!(
        src.symlink_metadata(src_path).await?.is_regular(),
        "只传输普通文件"
    );
    let mut reader = src.open(src_path).await?;
    let mut writer = dst
        .open_with_flags(
            dst_path,
            OpenFlags::WRITE | OpenFlags::CREATE | OpenFlags::EXCLUDE,
        )
        .await
        .context("无法创建目标文件，请检查权限及重名")?;
    let n = tokio::io::copy(&mut reader, &mut writer).await?;
    writer.shutdown().await?;
    Ok(n)
}

async fn copy_remote_tree(
    src: &SftpSession,
    dst: &SftpSession,
    src_path: &str,
    dst_path: &str,
) -> Result<Value> {
    let mut stack = vec![(src_path.to_owned(), dst_path.to_owned(), 0usize, true)];
    let (mut bytes, mut skipped, mut entries) = (0u64, 0usize, 0usize);
    while let Some((from, to, depth, folder)) = stack.pop() {
        ensure!(depth <= 64, "目录超过 64 层，已停止传输");
        if !folder {
            bytes += copy_remote_one(src, dst, &from, &to).await?;
            continue;
        }
        ensure!(
            src.symlink_metadata(from.as_str()).await?.is_dir(),
            "源目录已改变"
        );
        let list = src.read_dir(from.as_str()).await?;
        dst.create_dir(to.as_str())
            .await
            .context("无法创建目标目录，请检查权限及重名")?;
        ensure!(
            dst.symlink_metadata(to.as_str()).await?.is_dir(),
            "目标位置不是目录"
        );
        for item in list {
            let name = item.file_name();
            if name == "." || name == ".." {
                continue;
            }
            entries += 1;
            ensure!(entries <= 50000, "目录超过 50000 项，已停止传输");
            let attrs = item.metadata();
            let directory = attrs.is_dir() && !attrs.is_symlink();
            let regular = attrs.is_regular() && !attrs.is_symlink();
            if !valid_name(&name) || !(directory || regular) {
                skipped += 1;
                continue;
            }
            stack.push((
                join_remote(&from, &name),
                join_remote(&to, &name),
                depth + 1,
                directory,
            ));
        }
    }
    Ok(json!({"bytes": bytes, "skipped": skipped}))
}

async fn walk_remote(s: &SftpSession, m: &Value) -> Result<Value> {
    let items = m["items"]
        .as_array()
        .ok_or_else(|| anyhow!("缺少待枚举文件"))?;
    let max_entries = (m["maxEntries"].as_u64().unwrap_or(2000) as usize).clamp(1, 10000);
    let max_depth = (m["maxDepth"].as_u64().unwrap_or(32) as usize).clamp(1, 64);
    let mut stack = Vec::new();
    for item in items.iter().rev() {
        let remote = strval(item, "path");
        let name = strval(item, "name");
        ensure!(
            remote.starts_with('/') && !remote.contains('\0') && valid_name(name),
            "不支持此文件名"
        );
        stack.push((
            remote.to_owned(),
            name.to_owned(),
            item["folder"] == true,
            0usize,
        ));
    }
    let mut entries = Vec::new();
    let mut skipped = 0usize;
    while let Some((remote, rel, folder, depth)) = stack.pop() {
        ensure!(
            depth <= max_depth,
            "目录超过 {max_depth} 层，请改用「下载」按钮"
        );
        ensure!(
            rel.len() < 240,
            "目录路径过长，请改用「下载」按钮"
        );
        let meta = s.symlink_metadata(remote.as_str()).await?;
        if meta.is_symlink() {
            skipped += 1;
            continue;
        }
        if !folder {
            if !meta.is_regular() {
                skipped += 1;
                continue;
            }
            entries.push(json!({
                "relPath": rel,
                "remotePath": remote,
                "folder": false,
                "size": meta.size.unwrap_or(0),
                "time": meta.mtime.unwrap_or(0),
            }));
            ensure!(
                entries.len() <= max_entries,
                "目录项过多（超过 {max_entries} 项），请改用「下载」按钮"
            );
            continue;
        }
        if !meta.is_dir() {
            skipped += 1;
            continue;
        }
        entries.push(json!({
            "relPath": rel,
            "remotePath": remote,
            "folder": true,
            "size": 0,
            "time": meta.mtime.unwrap_or(0),
        }));
        ensure!(
            entries.len() <= max_entries,
            "目录项过多（超过 {max_entries} 项），请改用「下载」按钮"
        );
        let mut children = Vec::new();
        for child in s.read_dir(remote.as_str()).await? {
            let cname = child.file_name();
            if cname == "." || cname == ".." {
                continue;
            }
            let attrs = child.metadata();
            let is_dir = attrs.is_dir() && !attrs.is_symlink();
            let is_reg = attrs.is_regular() && !attrs.is_symlink();
            if !valid_name(&cname) || !(is_dir || is_reg) {
                skipped += 1;
                continue;
            }
            children.push((
                join_remote(&remote, &cname),
                format!("{rel}/{cname}"),
                is_dir,
                depth + 1,
            ));
        }
        children.sort_by(|a, b| a.1.cmp(&b.1));
        for child in children.into_iter().rev() {
            stack.push(child);
        }
    }
    Ok(json!({"entries": entries, "skipped": skipped}))
}

pub(super) async fn file_op(sid: u64, s: &SftpSession, m: &Value) -> Result<Value> {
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
        "rename" => {
            let new_path = strval(m, "newPath");
            ensure!(
                new_path.starts_with('/') && !new_path.contains('\0'),
                "无效目标路径"
            );
            let old_name = p.rsplit('/').next().unwrap_or("");
            let new_name = new_path.rsplit('/').next().unwrap_or("");
            ensure!(
                valid_name(old_name) && valid_name(new_name),
                "不支持此文件名"
            );
            ensure!(p != new_path, "文件名未改变");
            s.rename(p, new_path).await?;
            Ok(json!(true))
        }
        "remove" => {
            remove_remote_tree(s, p, m["folder"] == true).await?;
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
        "writeFile" => {
            ensure!(
                s.symlink_metadata(p).await?.is_regular(),
                "仅支持编辑普通文件"
            );
            let data = B64.decode(strval(m, "data")).context("编辑内容编码无效")?;
            ensure!(data.len() <= 65536, "文件超过 64 KB");
            let mut remote = s
                .open_with_flags(p, OpenFlags::WRITE | OpenFlags::TRUNCATE)
                .await?;
            remote.write_all(&data).await?;
            remote.shutdown().await?;
            Ok(json!(data.len()))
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
        "relay" => {
            let target_sid = m["targetSid"]
                .as_u64()
                .ok_or_else(|| anyhow!("缺少目标会话"))?;
            let target_path = strval(m, "targetPath");
            ensure!(
                target_path.starts_with('/') && !target_path.contains('\0'),
                "无效目标路径"
            );
            let src_name = p.rsplit('/').next().unwrap_or("");
            let dst_name = target_path.rsplit('/').next().unwrap_or("");
            ensure!(valid_name(src_name) && valid_name(dst_name), "不支持此文件名");
            if m["folder"] == true && sid == target_sid {
                let src_norm = p.trim_end_matches('/');
                let dst_norm = target_path.trim_end_matches('/');
                ensure!(
                    dst_norm != src_norm && !dst_norm.starts_with(&format!("{src_norm}/")),
                    "不能将目录传输到自身或子目录"
                );
            }
            let dst = lookup_sftp(target_sid).ok_or_else(|| anyhow!("目标连接已关闭"))?;
            if m["folder"] == true {
                copy_remote_tree(s, &dst, p, target_path).await
            } else {
                Ok(json!(copy_remote_one(s, &dst, p, target_path).await?))
            }
        }
        "walk" => walk_remote(s, m).await,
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
        assert_eq!(join_remote("/", "a.txt"), "/a.txt");
        assert_eq!(join_remote("/root", "a.txt"), "/root/a.txt");
        assert_eq!(join_remote("/root/", "a.txt"), "/root/a.txt");
    }
}
