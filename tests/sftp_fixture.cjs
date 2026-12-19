// In-memory test peer. It never runs the strings sent as exec requests.
const {SFTP} = require('ssh2/lib/protocol/SFTP');
const assert = require('node:assert/strict');

function serve(s) {
  const tree = new Map([
    ['/root', null], ['/root/notes', null], ['/root/notes/empty', null],
    ['/root/notes/.example', Buffer.from('local fixture\n')],
    ['/root/readme.txt', Buffer.from('read only preview')],
  ]);
  const attrs = path => ({
    mode:tree.get(path) === null ? 0o40700 : 0o100600,
    size:tree.get(path)?.length ?? 0, uid:0, gid:0, atime:1, mtime:1
  });
  const dir = new Set();
  s.on('error', () => {});
  s.on('REALPATH', k => s.name(k,[{filename:'/home/fixture',longname:'',attrs:{}}]));
  s.on('MKDIR',(k,path)=>{
    if(tree.has(path))return s.status(k,4);
    tree.set(path,null);s.status(k,0);
  });
  s.on('RENAME',(k,path,dest)=>{
    if(!Buffer.isBuffer(tree.get(path)) || tree.has(dest))return s.status(k,4);
    tree.set(dest,tree.get(path));tree.delete(path);s.status(k,0);
  });
  s.on('REMOVE',(k,path)=>{
    if(!Buffer.isBuffer(tree.get(path)))return s.status(k,4);
    tree.delete(path);s.status(k,0);
  });
  s.on('RMDIR',(k,path)=>{
    if(tree.get(path)!==null || [...tree.keys()].some(p=>p.startsWith(path+'/')))return s.status(k,4);
    tree.delete(path);s.status(k,0);
  });
  s.on('OPENDIR',(k,path)=>{
    if(tree.get(path)!==null)return s.status(k,3);
    dir.add(path);s.handle(k,Buffer.from(path));
  });
  s.on('READDIR',(k,h)=>{
    const parent=h.toString();
    if(!dir.delete(parent))return s.status(k,1);
    const rows=[];
    for(const path of tree.keys()){
      if(path.slice(0,path.lastIndexOf('/'))!==parent)continue;
      const filename=path.slice(parent.length+1);
      rows.push({filename,longname:filename,attrs:attrs(path)});
    }
    if(parent==='/root/notes') {
      for(const filename of ['link','../escape','bad\\file']){
        rows.push({filename,longname:filename,attrs:{...attrs(''),mode:filename==='link'?0o120777:0o100600}});
      }
    }
    if(rows.length)s.name(k,rows);else s.status(k,1);
  });
  for(const key of ['STAT','LSTAT','FSTAT'])s.on(key,(k,h)=>{
    const path=h.toString();
    if(tree.has(path))s.attrs(k,attrs(path));else s.status(k,2);
  });
  s.on('OPEN',(k,path,flags)=>{
    if(flags&8){
      if(tree.has(path))return s.status(k,4);
      tree.set(path,Buffer.alloc(0));
    }
    if(!tree.get(path))return s.status(k,2);
    s.handle(k,Buffer.from(path));
  });
  s.on('CLOSE',k=>s.status(k,0));
  s.on('READ',(k,h,o,n)=>{
    const data=tree.get(h.toString());
    if(o>=data.length)s.status(k,1);else s.data(k,data.subarray(o,o+n));
  });
  s.on('WRITE',(k,h,o,b)=>{
    const path=h.toString();
    assert.equal(o,tree.get(path).length);
    tree.set(path,Buffer.concat([tree.get(path),b]));s.status(k,0);
  });
}

module.exports=function mockExec(client,sh,command,scenario){
  sh.on('error',()=>{});
  const reply=(msg)=>{sh.stderr.write(msg+'\n');sh.exit(1);sh.end()};
  const prefix="LC_ALL=C sudo ",suffix=" -u root -- /usr/lib/openssh/sftp-server";
  const noninteractive=command===prefix+'-n'+suffix;
  if(!noninteractive)assert.equal(command,prefix+"-S -p '[vkssh-sudo]'"+suffix);
  const connect=()=>{
    const s=new SFTP(client,sh,{server:true});
    serve(s);return s;
  };
  if(noninteractive){
    if(scenario==='denied')return reply('sudo: not allowed to run this command');
    if(scenario==='missing')return reply('sudo: /usr/lib/openssh/sftp-server: command not found');
    if(scenario==='tty')return reply('sudo: sorry, you must have a tty to run sudo');
    if(scenario!=='allowed')return reply('sudo: a password is required');
    const s=connect();sh.on('data',data=>s.push(data));return;
  }
  assert(['prompt','cancel','incorrect'].includes(scenario));
  sh.stderr.write('[vkssh-');
  let session,buf=Buffer.alloc(0),prompted=false;
  setTimeout(()=>{prompted=true;sh.stderr.write('sudo]')},65);
  sh.on('data',data=>{
    if(session)return session.push(data);
    assert(prompted && scenario!=='cancel');
    buf=Buffer.concat([buf,data]);
    const n=buf.indexOf(10);
    if(n===-1)return;
    assert.equal(buf.subarray(0,n).toString(),'fixture-answer');
    if(scenario==='incorrect'){
      sh.stderr.write('Sorry, try again.\n[vkssh-sudo]');return;
    }
    session=connect();session.push(buf.subarray(n+1));
  });
}
