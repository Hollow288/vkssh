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
// Only use a Bash-specific startup command if the remote account supports it.
// Some SSH servers accept a shell but reject all exec requests.
async fn supports_directory_link(conn: &Handle) -> bool {
    let check = async {
        let mut probe = conn.channel_open_session().await.ok()?;
        probe
            .exec(
                true,
                "command -v bash && command -v base64 && command -v tr",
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

const BASH: &str = r#"bash --rcfile <(printf '%s\n' 'if [ -r "$HOME/.bashrc" ]; then . "$HOME/.bashrc"; fi' '__desk_pwd(){ printf "\033]777;desk;%s\007" "$(printf %s "$PWD" | base64 | tr -d "\n")"; }' 'PROMPT_COMMAND="__desk_pwd; $PROMPT_COMMAND"' 'PS1="$PS1"'\''\[\e]133;B\a\]'\'' ' 'PS0="\[\e]133;C\a\]"') -i"#;
pub async fn run(sid: u64, m: Value, mut rx: Rx) -> Result<()> {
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
        let c = conn.channel_open_session().await?;
        c.request_pty(false, "xterm-256color", 100, 28, 0, 0, &[])
            .await?;
        if linked {
            let cmd = format!("bash -c '{}'", BASH.replace('\'', "'\\''"));
            c.exec(true, cmd).await?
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
        let s = sudo_sftp::open(sid, &conn, &path, diag_rx, &mut rx).await?;
        // sudo retains the login directory. Provide an explicit, navigable
        // root home after the server accepts the dedicated subsystem.
        files = Some(Arc::new(s));
        emit(json!({"sid":sid,"event":"files","home":"/root","sudo":true}));
    } else {
        drop(m);
        drop(diag_rx);
        let cf = conn.clone();
        tasks.spawn(async move {
            let res = timeout(Duration::from_secs(18), async {
                let s = service(&cf).await?;
                let home = s.canonicalize(".").await?;
                files_tx
                    .send(Arc::new(s))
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
             if let Some(s)=files.clone(){tasks.spawn(async move{reply(&m,files::file_op(&s,&m).await)});}
             else{reply(&m,Err(anyhow!("文件服务未就绪")))}
            }
           }
         }
        }
    }
    Ok(())
}
