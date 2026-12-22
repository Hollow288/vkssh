use super::*;
#[path = "files.rs"]
mod files;
#[path = "sudo_sftp.rs"]
mod sudo_sftp;
use anyhow::{ensure, Context};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use russh::{
    client,
    keys::{decode_secret_key, HashAlg, PrivateKeyWithHashAlg, PublicKeyOrCertificate},
    ChannelMsg,
};
use russh_sftp::{client::SftpSession, protocol::OpenFlags};
use std::sync::Arc;
use tokio::sync::watch;
use tokio::{
    io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt},
    net::TcpStream,
    sync::oneshot,
    task::JoinSet,
    time::{timeout, Duration},
};
use tokio_socks::tcp::{Socks4Stream, Socks5Stream};

type Handle = client::Handle<Verifier>;
struct Verifier {
    sid: u64,
    endpoint: String,
    known: String,
    answer: Option<oneshot::Receiver<bool>>,
    diagnostics: Option<watch::Sender<Vec<u8>>>,
}
impl client::Handler for Verifier {
    type Error = anyhow::Error;
    async fn extended_data(
        &mut self,
        _: russh::ChannelId,
        ext: u32,
        data: &[u8],
        _: &mut client::Session,
    ) -> Result<()> {
        // Only a dedicated SFTP connection has this receiver, and only during
        // startup. Never collect shell, proxy or monitor output here.
        if let Some(tx) = &self.diagnostics {
            if ext == 1 && !tx.is_closed() {
                tx.send_modify(|buf| {
                    buf.extend_from_slice(&data[..data.len().min(8192 - buf.len())])
                });
            }
        }
        Ok(())
    }
    async fn check_server_key(&mut self, key: &PublicKeyOrCertificate) -> Result<bool> {
        let fp = key.public_key().fingerprint(HashAlg::Sha256).to_string();
        if !self.known.is_empty() {
            ensure!(
                self.known == fp,
                "主机指纹已改变，已阻止连接。请核实后更新已知主机。"
            );
            return Ok(true);
        }
        emit(json!({"event":"fingerprint","sid":self.sid,"endpoint":self.endpoint,"fp":fp}));
        ensure!(
            self.answer
                .take()
                .context("重复握手")?
                .await
                .unwrap_or(false),
            "未信任此主机"
        );
        Ok(true)
    }
}
trait Stream: AsyncRead + AsyncWrite + Unpin + Send + Sync {}
impl<T: AsyncRead + AsyncWrite + Unpin + Send + Sync> Stream for T {}
fn addr(v: &Value) -> Result<(&str, u16)> {
    let host = strval(v, "ip");
    let port = v["port"].as_u64().unwrap_or(22);
    ensure!(
        (1..=65535).contains(&port)
            && !host.is_empty()
            && host
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || ".-_:".contains(c)),
        "主机地址或端口无效"
    );
    Ok((host, port as u16))
}
async fn login(
    sid: u64,
    stream: Box<dyn Stream>,
    h: &Value,
    known: &Value,
    rx: &mut Rx,
    diagnostics: Option<watch::Sender<Vec<u8>>>,
) -> Result<Handle> {
    let (host, port) = addr(h)?;
    let endpoint = format!("{host}:{port}");
    let config = client::Config {
        keepalive_interval: Some(Duration::from_secs(20)),
        keepalive_max: 3,
        ..Default::default()
    };
    let (tx, answer) = oneshot::channel();
    let mut answer_tx = Some(tx);
    let handler = Verifier {
        sid,
        known: strval(known, &endpoint).into(),
        endpoint,
        answer: Some(answer),
        diagnostics,
    };
    let task = client::connect_stream(Arc::new(config), stream, handler);
    tokio::pin!(task);
    let mut conn = loop {
        tokio::select! {
          r=&mut task=>break r?,
          m=rx.recv()=>{let m=m.context("已取消")?;
           if m["op"]=="trust"{if let Some(tx)=answer_tx.take(){let _=tx.send(m["ok"]==true);}}
          }
        }
    };
    let user = strval(h, "user").to_owned();
    let key = strval(h, "privateKey");
    let a = if h["auth"] == "SSH 密钥" {
        let pass = h["passphrase"].as_str().filter(|s| !s.is_empty());
        let key = decode_secret_key(key, pass).context("无法读取私钥，请检查密钥与口令")?;
        let alg = conn.best_supported_rsa_hash().await?.flatten();
        conn.authenticate_publickey(user, PrivateKeyWithHashAlg::new(Arc::new(key), alg))
            .await?
    } else {
        conn.authenticate_password(
            user,
            h["secret"].as_str().or(h["psecret"].as_str()).unwrap_or(""),
        )
        .await?
    };
    ensure!(a.success(), "认证失败，请检查用户名和凭据");
    Ok(conn)
}
async fn connect(
    sid: u64,
    m: &Value,
    rx: &mut Rx,
    diagnostics: Option<watch::Sender<Vec<u8>>>,
) -> Result<(Handle, Option<Handle>)> {
    let h = &m["host"];
    let dest = addr(h)?;
    let p = &m["proxy"];
    let mut jump = None;
    let stream: Box<dyn Stream> = if p.is_object() {
        let proxy = addr(p)?;
        let u = strval(p, "user");
        let pwd = strval(p, "psecret");
        match strval(p, "type") {
            "SOCKS5" => {
                let s = if u.is_empty() {
                    Socks5Stream::connect(proxy, dest).await?
                } else {
                    Socks5Stream::connect_with_password(proxy, dest, u, pwd).await?
                };
                Box::new(s.into_inner())
            }
            "SOCKS4" => Box::new(
                Socks4Stream::connect_with_userid(proxy, dest, u)
                    .await?
                    .into_inner(),
            ),
            "HTTP CONNECT" => {
                let mut s = TcpStream::connect(proxy).await?;
                let d = if dest.0.contains(':') {
                    format!("[{}]:{}", dest.0, dest.1)
                } else {
                    format!("{}:{}", dest.0, dest.1)
                };
                let auth = if u.is_empty() {
                    String::new()
                } else {
                    format!(
                        "Proxy-Authorization: Basic {}\r\n",
                        B64.encode(format!("{u}:{pwd}"))
                    )
                };
                s.write_all(format!("CONNECT {d} HTTP/1.1\r\nHost: {d}\r\n{auth}\r\n").as_bytes())
                    .await?;
                let mut buf = Vec::new();
                while !buf.ends_with(b"\r\n\r\n") {
                    ensure!(buf.len() < 8192, "无效的代理响应");
                    buf.push(s.read_u8().await?);
                }
                ensure!(
                    String::from_utf8_lossy(&buf).split_whitespace().nth(1) == Some("200"),
                    "代理拒绝连接"
                );
                Box::new(s)
            }
            "SSH 跳板机" => {
                let j = login(
                    sid,
                    Box::new(TcpStream::connect(proxy).await?),
                    p,
                    &m["known"],
                    rx,
                    None,
                )
                .await?;
                let ch = j
                    .channel_open_direct_tcpip(dest.0, dest.1.into(), "127.0.0.1", 0)
                    .await?;
                jump = Some(j);
                Box::new(ch.into_stream())
            }
            _ => bail!("不支持的代理协议"),
        }
    } else {
        Box::new(TcpStream::connect(dest).await?)
    };
    Ok((
        login(sid, stream, h, &m["known"], rx, diagnostics).await?,
        jump,
    ))
}
async fn service(conn: &Handle) -> Result<SftpSession> {
    let ch = conn.channel_open_session().await?;
    ch.request_subsystem(true, "sftp").await?;
    Ok(SftpSession::new(ch.into_stream()).await?)
}
const MON: &str = r#"export LC_ALL=C; head -1 /proc/stat
awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{print t,a}' /proc/meminfo
df -Pk / | awk 'END{print $2,$3}'
awk 'NR>2 && $1!="lo:"{r+=$2;t+=$10} END{printf "%.0f %.0f\n",t,r}' /proc/net/dev
uname -srm; getconf _NPROCESSORS_ONLN; cut -d' ' -f1 /proc/uptime
cut -d' ' -f1-3 /proc/loadavg
ps -eo pcpu=,rss=,comm= --sort=-pcpu 2>/dev/null | head -5"#;
async fn monitor(conn: &Handle, memory: bool) -> Result<Value> {
    let mut c = conn.channel_open_session().await?;
    let command = if memory {
        MON.replace("--sort=-pcpu", "--sort=-rss")
    } else {
        MON.to_owned()
    };
    c.exec(true, command).await?;
    let mut out = Vec::new();
    while let Some(msg) = c.wait().await {
        match msg {
            ChannelMsg::Data { data } => {
                out.extend(&data[..]);
                ensure!(out.len() < 16384, "监控数据过长")
            }
            ChannelMsg::Eof | ChannelMsg::Close => break,
            _ => {}
        }
    }
    Ok(json!(String::from_utf8_lossy(&out)))
}
const OS_PROBE: &str = r#"/bin/sh -c "uname -s; if test -r /etc/os-release; then cat /etc/os-release; elif test -r /usr/lib/os-release; then cat /usr/lib/os-release; elif test -r /etc/redhat-release; then cat /etc/redhat-release; fi; if test -f /etc/synoinfo.conf; then echo VKSSH_HINT=synology; fi; if test -d /etc/pve; then echo VKSSH_HINT=proxmox; fi; if test -f /etc/rpi-issue; then echo VKSSH_HINT=raspbian; fi; if test -f /etc/alpine-release; then echo VKSSH_FALLBACK=alpine; fi; if test -f /etc/openwrt_release; then echo VKSSH_FALLBACK=openwrt; fi; if test -x /usr/bin/sw_vers; then printf VKSSH_MAC=; /usr/bin/sw_vers -productVersion; fi; true" || ver"#;

fn unquote(s: &str) -> &str {
    let s = s.trim();
    if s.len() >= 2
        && ((s.starts_with('"') && s.ends_with('"'))
            || (s.starts_with('\'') && s.ends_with('\'')))
    {
        &s[1..s.len() - 1]
    } else {
        s
    }
}

fn canonical_os(token: &str) -> Option<&'static str> {
    match token.trim().to_ascii_lowercase().as_str() {
        "ubuntu" => Some("ubuntu"),
        "debian" => Some("debian"),
        "centos" => Some("centos"),
        "rhel" | "redhat" | "redhatenterpriselinux" => Some("rhel"),
        "rocky" | "rockylinux" => Some("rocky"),
        "almalinux" | "alma" => Some("almalinux"),
        "fedora" => Some("fedora"),
        "alpine" | "alpinelinux" => Some("alpine"),
        "arch" | "archlinux" | "archarm" => Some("arch"),
        "manjaro" | "manjaro-arm" => Some("manjaro"),
        "opensuse" | "opensuse-leap" | "opensuse-tumbleweed" | "opensuse-microos" | "sles"
        | "sled" | "suse" => Some("opensuse"),
        "kali" | "kalilinux" => Some("kali"),
        "nixos" => Some("nixos"),
        "gentoo" => Some("gentoo"),
        "deepin" | "uos" => Some("deepin"),
        "raspbian" | "raspberrypi" => Some("raspbian"),
        "openwrt" | "immortalwrt" | "lede" => Some("openwrt"),
        "proxmox" | "pve" => Some("proxmox"),
        "synology" | "dsm" => Some("synology"),
        "freebsd" => Some("freebsd"),
        "openbsd" => Some("openbsd"),
        "macos" | "darwin" | "osx" => Some("macos"),
        "windows" => Some("windows"),
        "linux" => Some("linux"),
        _ => None,
    }
}

fn parse_os(raw: &str) -> Option<(&'static str, String)> {
    let mut uname = String::new();
    let mut id = String::new();
    let mut id_like = String::new();
    let mut pretty = String::new();
    let mut name = String::new();
    let mut hint = String::new();
    let mut fallback = String::new();
    let mut mac_ver = String::new();
    let mut redhat_release = String::new();
    let mut windows_line = String::new();

    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let lower = trimmed.to_ascii_lowercase();
        if lower.contains("microsoft windows") {
            windows_line = trimmed.to_owned();
            continue;
        }
        if uname.is_empty() && !trimmed.contains('=') {
            uname = trimmed.to_owned();
            continue;
        }
        if let Some((k, v)) = trimmed.split_once('=') {
            let val = unquote(v);
            match k.trim() {
                "ID" if id.is_empty() => id = val.to_owned(),
                "ID_LIKE" if id_like.is_empty() => id_like = val.to_owned(),
                "PRETTY_NAME" if pretty.is_empty() => pretty = val.to_owned(),
                "NAME" if name.is_empty() => name = val.to_owned(),
                "VKSSH_HINT" if hint.is_empty() => hint = val.to_owned(),
                "VKSSH_FALLBACK" if fallback.is_empty() => fallback = val.to_owned(),
                "VKSSH_MAC" if mac_ver.is_empty() => mac_ver = val.to_owned(),
                _ => {}
            }
        } else if redhat_release.is_empty() && lower.contains("release") {
            redhat_release = trimmed.to_owned();
        }
    }

    let uname_lower = uname.to_ascii_lowercase();
    if !windows_line.is_empty()
        || uname_lower.starts_with("mingw")
        || uname_lower.starts_with("msys")
        || uname_lower.starts_with("cygwin")
        || uname_lower.starts_with("windows")
    {
        return Some(("windows", "Windows".to_owned()));
    }
    if uname_lower == "darwin" {
        let label = if mac_ver.is_empty() {
            "macOS".to_owned()
        } else {
            format!("macOS {mac_ver}")
        };
        return Some(("macos", label));
    }
    if uname_lower == "freebsd" {
        return Some(("freebsd", "FreeBSD".to_owned()));
    }
    if uname_lower == "openbsd" {
        return Some(("openbsd", "OpenBSD".to_owned()));
    }

    let label = |default: &str| {
        if !pretty.is_empty() {
            pretty.clone()
        } else if !name.is_empty() {
            name.clone()
        } else if !redhat_release.is_empty() {
            redhat_release.clone()
        } else {
            default.to_owned()
        }
    };

    if let Some(os) = canonical_os(&hint) {
        let display = match os {
            "synology" => "Synology DSM".to_owned(),
            "proxmox" => "Proxmox VE".to_owned(),
            "raspbian" => label("Raspberry Pi OS"),
            _ => label(os),
        };
        return Some((os, display));
    }
    if let Some(os) = canonical_os(&id) {
        return Some((os, label(os)));
    }
    for token in id_like.split_whitespace() {
        if let Some(os) = canonical_os(token) {
            return Some((os, label(os)));
        }
    }
    if let Some(os) = canonical_os(&fallback) {
        let default = match os {
            "alpine" => "Alpine Linux",
            "openwrt" => "OpenWrt",
            _ => os,
        };
        return Some((os, label(default)));
    }
    if !redhat_release.is_empty() {
        let rl = redhat_release.to_ascii_lowercase();
        let os = if rl.contains("centos") {
            Some("centos")
        } else if rl.contains("rocky") {
            Some("rocky")
        } else if rl.contains("alma") {
            Some("almalinux")
        } else if rl.contains("fedora") {
            Some("fedora")
        } else if rl.contains("red hat") {
            Some("rhel")
        } else {
            None
        };
        if let Some(os) = os {
            return Some((os, redhat_release.clone()));
        }
    }
    if uname_lower == "linux" {
        return Some(("linux", label("Linux")));
    }
    None
}

async fn exec_stdout(conn: &Handle, command: &str) -> Option<String> {
    let mut c = conn.channel_open_session().await.ok()?;
    c.exec(true, command).await.ok()?;
    let mut out = Vec::new();
    while let Some(msg) = c.wait().await {
        match msg {
            ChannelMsg::Data { data } => {
                let room = 8192usize.saturating_sub(out.len());
                if room > 0 {
                    out.extend_from_slice(&data[..data.len().min(room)]);
                }
            }
            ChannelMsg::Failure => return None,
            ChannelMsg::Eof | ChannelMsg::Close => break,
            _ => {}
        }
    }
    Some(String::from_utf8_lossy(&out).into_owned())
}

async fn detect_os(conn: &Handle) -> Option<(&'static str, String)> {
    let probe = async {
        let raw = exec_stdout(conn, OS_PROBE).await?;
        if let Some(found) = parse_os(&raw) {
            return Some(found);
        }
        if raw.trim().is_empty() {
            let win = exec_stdout(conn, "cmd /c ver").await?;
            return parse_os(&win);
        }
        None
    };
    timeout(Duration::from_secs(4), probe).await.ok().flatten()
}

// Only use a Bash-specific startup command if the remote account supports it
// and is not configured to use another interactive shell (zsh, fish, etc.).
// Some SSH servers accept a shell but reject all exec requests.
async fn supports_directory_link(conn: &Handle) -> bool {
    let check = async {
        let mut probe = conn.channel_open_session().await.ok()?;
        probe
            .exec(
                true,
                "command -v bash && command -v base64 && command -v tr && case \"${SHELL:-}\" in *zsh|*fish|*csh|*nu|*pwsh) exit 1;; esac",
            )
            .await
            .ok()?;
        while let Some(message) = probe.wait().await {
            match message {
                ChannelMsg::ExitStatus { exit_status } => return Some(exit_status == 0),
                ChannelMsg::Failure | ChannelMsg::Close => break,
                _ => {}
            }
        }
        None
    };
    matches!(timeout(Duration::from_secs(3), check).await, Ok(Some(true)))
}

const BASH_RC: &str = r#"if [ ! -f "$HOME/.hushlogin" ]; then (
  PATH="$PATH:/usr/sbin:/sbin:/usr/bin:/bin"
  if [ -s /run/motd.dynamic ]; then
    cat /run/motd.dynamic 2>/dev/null
  elif [ -x /etc/update-motd.d/10-uname ]; then
    /etc/update-motd.d/10-uname 2>/dev/null
  elif [ -x /etc/update-motd.d/00-header ]; then
    /etc/update-motd.d/00-header 2>/dev/null
  fi
  [ -s /etc/motd ] && cat /etc/motd 2>/dev/null
  if [ -d /etc/motd.d ]; then
    for f in /etc/motd.d/*; do [ -s "$f" ] && cat "$f" 2>/dev/null; done
  fi
  ll=""
  if command -v lastlog >/dev/null 2>&1; then
    ll=lastlog
  elif command -v lastlog2 >/dev/null 2>&1; then
    ll=lastlog2
  fi
  if [ -n "$ll" ] && command -v awk >/dev/null 2>&1; then
    LC_ALL=C "$ll" -u "$(id -un)" 2>/dev/null | awk 'NR==2 && NF>=7 && $2 !~ /^\*/ {
      if ($3 ~ /^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)$/) { from=""; i=3 } else { from=$3; i=4 }
      t=""
      for (; i<=NF; i++) if ($i !~ /^([+-][0-9][0-9][0-9][0-9]|[A-Z][A-Z]+)$/) t=(t?t" ":"")$i
      if (t != "") {
        if (from != "") printf "Last login: %s from %s\n", t, from
        else printf "Last login: %s on %s\n", t, $2
      }
    }'
  fi
); fi
[ -r /etc/profile ] && . /etc/profile
if [ -r "$HOME/.bash_profile" ]; then
  . "$HOME/.bash_profile"
elif [ -r "$HOME/.bash_login" ]; then
  . "$HOME/.bash_login"
elif [ -r "$HOME/.profile" ]; then
  . "$HOME/.profile"
elif [ -r "$HOME/.bashrc" ]; then
  . "$HOME/.bashrc"
fi
__desk_pwd(){ printf "\033]777;desk;%s\007" "$(printf %s "$PWD" | base64 | tr -d "\n")"; }
PROMPT_COMMAND="__desk_pwd${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
PS1="$PS1"'\[\e]133;B\a\]'
PS0='\[\e]133;C\a\]'"#;

fn sh_quote(s: &str) -> String {
    format!("'{}'", s.replace('\'', "'\\''"))
}

fn colorfgbg_value(dark: bool) -> &'static str {
    if dark {
        "15;0"
    } else {
        "0;15"
    }
}

fn bash_command(dark: bool) -> String {
    let env_init = format!(
        "export COLORTERM=\"${{COLORTERM:-truecolor}}\"\nexport COLORFGBG=\"${{COLORFGBG:-{}}}\"\n",
        colorfgbg_value(dark),
    );
    let rc = format!("{env_init}{BASH_RC}");
    let inner = format!("bash --rcfile <(printf '%s\\n' {}) -i", sh_quote(&rc));
    format!("bash -c {}", sh_quote(&inner))
}
struct SftpGuard(u64);
impl Drop for SftpGuard {
    fn drop(&mut self) {
        unregister_sftp(self.0);
    }
}

pub(crate) async fn fetch_remote_file(
    s: &SftpSession,
    remote_path: &str,
    local_path: &std::path::Path,
) -> Result<u64> {
    files::fetch_remote_file(s, remote_path, local_path).await
}

pub async fn run(sid: u64, m: Value, mut rx: Rx) -> Result<()> {
    let _sftp_guard = SftpGuard(sid);
    let elevated = m["kind"] == "ftp"
        && m["host"]["user"] != "root"
        && !strval(&m["host"], "elevate").is_empty();
    let (diag_tx, diag_rx) = watch::channel(Vec::new());
    let (conn, _jump) = timeout(
        Duration::from_secs(100),
        connect(sid, &m, &mut rx, elevated.then_some(diag_tx)),
    )
    .await
    .context("连接超时")??;
    let conn = Arc::new(conn);
    let terminal = m["kind"] != "ftp";
    let mut tasks = JoinSet::new();
    let mut shell = None;
    if terminal {
        let linked = m["host"]["integrate"] == "bash" && supports_directory_link(&conn).await;
        let dark = m["dark"].as_bool().unwrap_or(true);
        let c = conn.channel_open_session().await?;
        let _ = c.set_env(false, "COLORTERM", "truecolor").await;
        let _ = c.set_env(false, "COLORFGBG", colorfgbg_value(dark)).await;
        c.request_pty(false, "xterm-256color", 100, 28, 0, 0, &[])
            .await?;
        if linked {
            c.exec(true, bash_command(dark)).await?
        } else {
            c.request_shell(true).await?
        }
        shell = Some(c);
        emit(json!({"sid":sid,"event":"ready","linked":linked}));
    }
    let (files_tx, mut files_rx) = mpsc::channel::<Arc<SftpSession>>(1);
    let mut files = None;
    if elevated {
        let path = strval(&m["host"], "elevate").to_owned();
        drop(m);
        let s = Arc::new(sudo_sftp::open(sid, &conn, &path, diag_rx, &mut rx).await?);
        // sudo retains the login directory. Provide an explicit, navigable
        // root home after the server accepts the dedicated subsystem.
        register_sftp(sid, s.clone());
        files = Some(s);
        emit(json!({"sid":sid,"event":"files","home":"/root","sudo":true}));
    } else {
        drop(m);
        drop(diag_rx);
        let cf = conn.clone();
        tasks.spawn(async move {
            let res = timeout(Duration::from_secs(18), async {
                let s = Arc::new(service(&cf).await?);
                let home = s.canonicalize(".").await?;
                register_sftp(sid, s.clone());
                files_tx
                    .send(s)
                    .await
                    .map_err(|_| anyhow!("连接结束"))?;
                Ok::<_, anyhow::Error>(home)
            })
            .await;
            match res {
                Ok(Ok(home)) => emit(json!({"sid":sid,"event":"files","home":home})),
                _ => emit(json!({"sid":sid,"event":"fileError","reason":"SFTP 服务不可用"})),
            }
        });
    }
    let co = conn.clone();
    tasks.spawn(async move {
        if let Some((os, label)) = detect_os(&co).await {
            emit(json!({"sid":sid,"event":"os","os":os,"label":label}));
        }
    });
    loop {
        tokio::select! {
         Some(s)=files_rx.recv(),if files.is_none()=>{files=Some(s)},
         Some(_)=tasks.join_next(),if !tasks.is_empty()=>{},
         data=async{shell.as_mut().unwrap().wait().await},if terminal=>match data{
           Some(ChannelMsg::Data{data})|Some(ChannelMsg::ExtendedData{data,..})=>{
             while OUT.lock().unwrap().len()>256{tokio::time::sleep(Duration::from_millis(12)).await;}
             emit(json!({"sid":sid,"event":"data","bytes":B64.encode(data)}));
           },
           Some(ChannelMsg::Eof|ChannelMsg::Close)|None=>break,
           Some(ChannelMsg::Failure)=>bail!("服务器拒绝启动终端"),
           _=>{}
         },
         m=rx.recv()=>{
           let Some(m)=m else{break};
           match strval(&m,"op"){
            "write"=>if let Some(c)=&shell{c.data(strval(&m,"text").as_bytes()).await?},
            "resize"=>if let Some(c)=&shell{c.window_change(m["cols"].as_u64().unwrap_or(80) as u32,m["rows"].as_u64().unwrap_or(24) as u32,0,0).await?},
            "monitor"=>{let c=conn.clone();tasks.spawn(async move{reply(&m,timeout(Duration::from_secs(9),monitor(&c, m["memory"]==true)).await.unwrap_or_else(|_|Err(anyhow!("监控超时"))))});},
            _=>{
             if files.is_none(){files=files_rx.try_recv().ok();}
             if let Some(s)=files.clone(){tasks.spawn(async move{reply(&m,files::file_op(sid,&s,&m).await)});}
             else{reply(&m,Err(anyhow!("文件服务未就绪")))}
            }
           }
         }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_common_operating_systems() {
        assert_eq!(
            parse_os("Linux\nNAME=\"Ubuntu\"\nID=ubuntu\nID_LIKE=debian\nPRETTY_NAME=\"Ubuntu 24.04.1 LTS\"\n"),
            Some(("ubuntu", "Ubuntu 24.04.1 LTS".into()))
        );
        assert_eq!(
            parse_os("Linux\nID=debian\nPRETTY_NAME=\"Debian GNU/Linux 12 (bookworm)\"\nVKSSH_HINT=proxmox\n"),
            Some(("proxmox", "Proxmox VE".into()))
        );
        assert_eq!(
            parse_os("Linux\nID=debian\nPRETTY_NAME=\"Debian GNU/Linux 12 (bookworm)\"\nVKSSH_HINT=raspbian\n"),
            Some(("raspbian", "Debian GNU/Linux 12 (bookworm)".into()))
        );
        assert_eq!(
            parse_os("Linux\nVKSSH_HINT=synology\n"),
            Some(("synology", "Synology DSM".into()))
        );
        assert_eq!(
            parse_os("Linux\nID=linuxmint\nID_LIKE=\"ubuntu debian\"\nPRETTY_NAME=\"Linux Mint 22\"\n"),
            Some(("ubuntu", "Linux Mint 22".into()))
        );
        assert_eq!(
            parse_os("Linux\nID=\"opensuse-tumbleweed\"\nPRETTY_NAME=\"openSUSE Tumbleweed\"\n"),
            Some(("opensuse", "openSUSE Tumbleweed".into()))
        );
        assert_eq!(
            parse_os("Linux\nCentOS release 6.10 (Final)\n"),
            Some(("centos", "CentOS release 6.10 (Final)".into()))
        );
        assert_eq!(
            parse_os("Linux\nVKSSH_FALLBACK=alpine\n"),
            Some(("alpine", "Alpine Linux".into()))
        );
        assert_eq!(
            parse_os("Darwin\nVKSSH_MAC=15.2\n"),
            Some(("macos", "macOS 15.2".into()))
        );
        assert_eq!(parse_os("FreeBSD\n"), Some(("freebsd", "FreeBSD".into())));
        assert_eq!(
            parse_os("\r\nMicrosoft Windows [Version 10.0.26100.10251]\r\n"),
            Some(("windows", "Windows".into()))
        );
        assert_eq!(
            parse_os("MINGW64_NT-10.0-26100\n"),
            Some(("windows", "Windows".into()))
        );
        assert_eq!(parse_os("Linux\n"), Some(("linux", "Linux".into())));
        assert_eq!(parse_os("Unknown command\n"), None);
    }

    #[test]
    fn builds_bash_login_command() {
        assert!(!BASH_RC.contains('\r'));
        let dark_cmd = bash_command(true);
        assert!(dark_cmd.starts_with("bash -c '"));
        assert!(dark_cmd.contains("COLORTERM=\"${COLORTERM:-truecolor}\""));
        assert!(dark_cmd.contains("COLORFGBG=\"${COLORFGBG:-15;0}\""));
        assert!(dark_cmd.contains("__desk_pwd"));
        assert!(dark_cmd.contains("/etc/motd"));
        assert!(dark_cmd.contains("/run/motd.dynamic"));
        assert!(dark_cmd.contains("lastlog"));
        assert!(dark_cmd.contains("/etc/profile"));
        let light_cmd = bash_command(false);
        assert!(light_cmd.contains("COLORFGBG=\"${COLORFGBG:-0;15}\""));
    }
}
