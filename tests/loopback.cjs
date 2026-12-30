const {Server}=require("ssh2");
const {generateKeyPairSync,randomBytes}=require("node:crypto");
const {spawn}=require("node:child_process");
const assert=require("node:assert");
const privateKey=generateKeyPairSync('rsa',{modulusLength:2048,privateKeyEncoding:{format:'pem',type:'pkcs1'},publicKeyEncoding:{format:'pem',type:'pkcs1'}}).privateKey;
const password=randomBytes(16).toString('hex');
let auths=0, monitors=0;
const server=new Server({hostKeys:[privateKey]},c=>{
 c.on('error',e=>{if(!['ECONNABORTED','ECONNRESET'].includes(e.code))console.error(e.message)});
 let scenario;
 c.on('authentication',ctx=>{
  if(ctx.method==='password'&&['tester','plain','denied','missing','tty','allowed','prompt','cancel','incorrect'].includes(ctx.username)&&ctx.password===password){scenario=ctx.username;auths++;ctx.accept()}else ctx.reject()
 });
 c.on('ready',()=>c.on('session',a=>{
  const session=a();
  session.on('pty',a=>a?.()).on('window-change',a=>a?.());
  const shell=accept=>{
   const sh=accept();sh.on('error',()=>{});sh.write("test shell\r\n");
   if(process.argv[2]==='--keyboard'){
     let line="";
     sh.on('data',b=>{
       line+=b.toString();
       if(line.includes('\r')){sh.write('received='+line.replace('\r','')+'!\r\n');line='';}
     });
     return;
   }
   sh.on("data",b=>sh.write("echo "+b.toString().trim()+"\r\n"));
  };
  session.on("shell",shell);
  session.on("exec",(a,_,meta)=>{
   if(meta.command.startsWith('command -v bash ')){
     const probe=a();probe.on('error',()=>{});probe.exit(scenario==='plain'?1:0);probe.end();return;
   }
   if(meta.command.startsWith('/bin/sh -c "uname -s;')){
     const probe=a();probe.on('error',()=>{});
     if(scenario==='plain'){probe.exit(1);probe.end();return;}
     probe.write('Linux\nID=ubuntu\nPRETTY_NAME="Ubuntu 24.04 LTS"\n');probe.exit(0);probe.end();return;
   }
   if(meta.command.includes('VKSSH_HIST=')){
     const probe=a();probe.on('error',()=>{});
     if(scenario==='plain'){probe.write('VKSSH_HIST=none:full\n');probe.exit(0);probe.end();return;}
     probe.write('VKSSH_HIST=bash:full\n#1700000001\ndf -h\n#1700000002\ngit status\n#1700000003\ndf -h\n');
     probe.exit(0);probe.end();return;
   }
   if(meta.command==='cmd /c ver' || meta.command.includes('ConsoleHost_history.txt')){
     const probe=a();probe.on('error',()=>{});probe.exit(1);probe.end();return;
   }
   if(meta.command.startsWith("bash -c '") && meta.command.includes("__desk_pwd"))return shell(a);
   if(scenario!=='tester')return require('./sftp_fixture.cjs')(c,a(),meta.command,scenario);
   assert(meta.command.includes('/proc/loadavg'));
   assert(meta.command.includes('SwapTotal'));
   if(process.argv[2]!=='--keyboard')assert(meta.command.includes(monitors++ ? '--sort=-rss' : '--sort=-pcpu'));
   const sh=a();sh.on("error",()=>{});sh.write("cpu  10 5 1 11 2\n512 256 1024 768\n1024 500\n50 80\nLinux 6.1 x86_64\n2\n250.2\n0.25 0.30 0.10\n 1.7 7020 sshd\n");sh.exit(0);sh.end();
  });
  session.on("sftp",ac=>{
   const s=ac();s.on("error",()=>{});let end=false,data=Buffer.alloc(0);
   const attrs={mode:0o100600,size:20,uid:0,gid:0,atime:1,mtime:1};
   s.on("REALPATH",k=>s.name(k,[{filename:"/home/tester",longname:"",attrs:{}}]));
   s.on("OPENDIR",k=>{end=false;s.handle(k,Buffer.from([1]))});
   s.on("READDIR",k=>{if(end)return s.status(k,1);end=true;s.name(k,[{filename:"demo",longname:"demo",attrs}])});
   s.on("OPEN",k=>s.handle(k,Buffer.from([2])));s.on("CLOSE",k=>s.status(k,0));
   for(const op of ['FSTAT','LSTAT','STAT'])s.on(op,k=>s.attrs(k,{...attrs,size:data.length}));
   s.on("WRITE",(k,h,o,b)=>{data=Buffer.concat([data,b]);s.status(k,0)});
   s.on("READ",(k,h,o,n)=>o>=data.length?s.status(k,1):s.data(k,data.subarray(o,o+n)));
  });
 }));
});
server.listen(0,"127.0.0.1",()=>{
 if(process.argv[2]==='--keyboard'){
   console.log(JSON.stringify({port:server.address().port,password}));
   process.stdin.on("end",()=>process.exit(0)).resume();
   return;
 }
 const child=spawn("python",["tests/verify.py",process.argv[2]],{env:{...process.env,TEST_PORT:String(server.address().port),TEST_PASSWORD:password},stdio:'inherit'});
 child.on('exit',code=>{server.close();if(!code)assert.equal(auths,11);process.exit(code??1)});
});
