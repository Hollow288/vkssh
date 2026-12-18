//! Dedicated, explicitly opted-in SFTP sessions. The server applies its
//! existing sudo policy to one of two fixed OpenSSH server executables.
use super::*;
use zeroize::Zeroizing;

const PROMPT: &str = "[vkssh-sudo]";
const START: Duration = Duration::from_secs(18);
type Diagnostics = watch::Receiver<Vec<u8>>;

#[derive(Debug, PartialEq)]
enum Failure {
    Password,
    Refused(&'static str),
}
fn diagnose(bytes: &[u8]) -> Option<Failure> {
    let msg = String::from_utf8_lossy(bytes).to_lowercase();
    let has = |words: &[&str]| words.iter().any(|w| msg.contains(w));
    let reason = if has(&[
        "must have a tty",
        "requiretty",
        "terminal is required",
        "must be run from a terminal",
    ]) {
        "服务器要求交互终端，无法在独立 SFTP 中使用 sudo"
    } else if has(&[
        "not allowed",
        "not in the sudoers",
        "may not run",
        "permission denied",
        "not permitted",
        "is not permitted",
    ]) {
        "服务器拒绝了 sudo 请求，请确认登录用户有权运行所选 SFTP 程序"
    } else if has(&[
        "password is required",
        "authentication is required",
        "需要密码",
        "需要口令",
    ]) {
        return Some(Failure::Password);
    } else if has(&[
        "incorrect password",
        "try again",
        "authentication failure",
        "no password was provided",
    ]) {
        "sudo 验证未通过，请重新连接"
    } else if has(&["not found", "no such file", "unable to execute"]) {
        if msg.contains("sftp-server") {
            "找不到所选 sftp-server，请检查主机高级设置中的发行版"
        } else {
            "服务器上找不到 sudo"
        }
    } else {
        return None;
    };
    Some(Failure::Refused(reason))
}

async fn start(
    ch: russh::Channel<client::Msg>,
    log: &mut Diagnostics,
    interactive: bool,
) -> Result<Option<SftpSession>> {
    let init = SftpSession::new(ch.into_stream());
    tokio::pin!(init);
    let expired = tokio::time::sleep(START);
    tokio::pin!(expired);
    loop {
        {
            let all = log.borrow_and_update();
            // The first attempt's "password required" must not mask further
            // errors (a policy denial or missing server program after auth).
            let buf = if interactive {
                let mut prompts = all
                    .windows(PROMPT.len())
                    .enumerate()
                    .filter(|(_, p)| *p == PROMPT.as_bytes());
                let Some((pos, _)) = prompts.next() else {
                    bail!("sudo 验证响应异常")
                };
                ensure!(prompts.next().is_none(), "sudo 验证未通过，请重新连接");
                &all[pos + PROMPT.len()..]
            } else {
                &all[..]
            };
            match diagnose(buf) {
                Some(Failure::Password) if !interactive => return Ok(None),
                Some(Failure::Refused(reason)) => bail!(reason),
                _ => {}
            }
        }
        tokio::select! {
            biased;
            _=&mut expired=>bail!("sudo SFTP 启动超时，请检查服务器的认证要求"),
            Ok(())=log.changed()=>continue,
            res=&mut init=>return res.map(Some).map_err(|_|anyhow!("sudo 未能启动 SFTP，请检查服务器授权及程序路径")),
        }
    }
}

pub(super) async fn open(
    sid: u64,
    conn: &Handle,
    path: &str,
    mut log: Diagnostics,
    rx: &mut Rx,
) -> Result<SftpSession> {
    ensure!(
        matches!(
            path,
            "/usr/lib/openssh/sftp-server" | "/usr/libexec/openssh/sftp-server"
        ),
        "无效 SFTP 程序"
    );
    let channel = |options: &'static str| async move {
        let ch = conn.channel_open_session().await?;
        ch.exec(true, format!("LC_ALL=C sudo {options} -u root -- {path}"))
            .await?;
        Ok::<_, anyhow::Error>(ch)
    };
    let ch = timeout(START, channel("-n"))
        .await
        .context("打开 SFTP 通道超时")??;
    if let Some(s) = start(ch, &mut log, false).await? {
        return Ok(s);
    }

    // A password is never sent on the noninteractive channel. On the fresh
    // channel require our specific stderr prompt before asking the user.
    // Prompt text received from the host is never displayed or persisted.
    let mut ch = timeout(START, channel("-S -p '[vkssh-sudo]'"))
        .await
        .context("打开 sudo 验证通道超时")??;
    timeout(START, async {
        let mut err = Vec::new();
        loop {
            match ch.wait().await {
                Some(ChannelMsg::ExtendedData { ext: 1, data }) => {
                    ensure!(err.len() + data.len() <= 8192, "sudo 验证响应异常");
                    err.extend_from_slice(&data);
                    if err.ends_with(PROMPT.as_bytes()) {
                        return Ok::<_, anyhow::Error>(());
                    }
                    if let Some(Failure::Refused(reason)) = diagnose(&err) {
                        bail!(reason)
                    }
                }
                Some(ChannelMsg::Success | ChannelMsg::WindowAdjusted { .. }) => {}
                _ => bail!("服务器未返回预期的 sudo 验证请求"),
            }
        }
    })
    .await
    .context("未收到 sudo 密码提示，请检查服务器认证方式")??;
    // The channel reader and the SSH handler are separate tasks. Wait for
    // both to observe the same complete marker, even for an instant answer.
    timeout(
        START,
        log.wait_for(|b| b.windows(PROMPT.len()).any(|p| p == PROMPT.as_bytes())),
    )
    .await
    .context("sudo 验证响应超时")?
    .context("sudo 验证已结束")?;
    emit(json!({"event":"sudoPrompt","sid":sid}));
    let password = timeout(Duration::from_secs(120), async {
        loop {
            let mut item = tokio::select! {
                value=rx.recv()=>value.context("已取消 sudo 验证")?,
                event=ch.wait()=>match event {
                    Some(ChannelMsg::WindowAdjusted{..})=>continue,
                    _=>bail!("服务器已结束 sudo 验证，请重新连接"),
                }
            };
            if item["op"] != "sudoAnswer" {
                continue;
            }
            if let Value::String(pw) = item["value"].take() {
                let pw = Zeroizing::new(pw);
                ensure!(
                    !pw.is_empty() && !pw.contains(['\0', '\n', '\r']),
                    "sudo 密码为空或格式不正确"
                );
                return Ok::<_, anyhow::Error>(pw);
            }
            break;
        }
        bail!("已取消 sudo 验证")
    })
    .await
    .context("sudo 验证超时，请重新连接")??;
    let mut password = password;
    password.push('\n');
    ch.data(password.as_bytes()).await?;
    drop(password);
    start(ch, &mut log, true).await?.context("sudo 验证未通过")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn auth_failure_types() {
        assert_eq!(
            diagnose(b"sudo: a password is required"),
            Some(Failure::Password)
        );
        for msg in [
            "sudo: sorry, you must have a tty to run sudo",
            "tester is not in the sudoers file",
            "sudo: /usr/lib/openssh/sftp-server: command not found",
            "sudo: command not found",
            "Sorry, try again.",
        ] {
            assert!(matches!(
                diagnose(msg.as_bytes()),
                Some(Failure::Refused(_))
            ));
        }
        assert_eq!(diagnose(b"warning: local configuration"), None);
    }
}
