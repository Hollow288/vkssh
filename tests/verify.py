import ctypes as c,json,os,sys,time,tempfile,base64
from pathlib import Path
lib=c.CDLL(str(Path(sys.argv[1]).resolve()))
lib.desk_send.argtypes=[c.c_char_p]
lib.desk_poll.restype=c.c_void_p
lib.desk_free.argtypes=[c.c_void_p]
def send(op,**kw):
 lib.desk_send(json.dumps(dict(op=op,**kw)).encode())
pending=[]
def wait(event=None,id=None,failed=False):
 deadline=time.monotonic()+15
 while time.monotonic()<deadline:
  p=lib.desk_poll()
  if p:
   msg=json.loads(c.string_at(p));lib.desk_free(p)
   if msg.get('event'):print(msg['event'],msg.get('reason',''))
   if ('error' in msg) != (failed and msg.get('id')==id) or msg.get('event')=='fileError': raise RuntimeError(msg)
   if msg.get('event')=='closed' and event!='closed':raise RuntimeError(msg)
   pending.append(msg)
  for j,m in enumerate(pending):
   if (event and m.get('event')==event) or (id and m.get('id')==id):return pending.pop(j)
  time.sleep(0.005)
 raise TimeoutError((event,id))
host=dict(ip='127.0.0.1',port=int(os.environ['TEST_PORT']),user='tester',secret=os.environ['TEST_PASSWORD'],auth='密码')
with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
 work=Path(d)
 send('open',id=1,dir=d,key=base64.b64encode(os.urandom(32)).decode());wait(id=1)
 vault=dict(host,sudoPassword=os.urandom(16).hex())
 send('save',id=2,data=vault);wait(id=2)
 assert host['secret'].encode() not in (work/'desk.sqlite').read_bytes()
 assert vault['sudoPassword'].encode() not in (work/'desk.sqlite').read_bytes()
 for legacy in [True,False]:
  send('seal',id=3,data=vault,legacy=legacy,phrase='long test passphrase');box=wait(id=3)['data']
  send('unseal',id=4,box=box,phrase='long test passphrase');assert wait(id=4)['data']==vault
 print('Encrypted storage and both backup formats OK')
 send('connect',sid=1,host=dict(host,integrate='bash',elevate='/usr/lib/openssh/sftp-server'),known={},kind='ssh')
 key=wait('fingerprint');send('trust',sid=1,ok=True);assert wait('ready')['linked'];wait('data');assert wait('files')['home']=='/home/tester'
 detected=wait('os');assert detected['sid']==1 and detected['os']=='ubuntu' and 'Ubuntu' in detected['label']
 hist=wait('history');assert hist['sid']==1 and hist['items']==['df -h','git status']
 send('history',sid=1,id=22);assert wait(id=22)['data']==['df -h','git status']
 send('write',sid=1,text='hello\r');assert b'hello' in base64.b64decode(wait('data')['bytes'])
 send('monitor',sid=1,id=5);assert 'Linux' in wait(id=5)['data']
 send('monitor',sid=1,id=10,memory=True)
 assert wait(id=10)['data'].splitlines()[7]=='0.25 0.30 0.10'
 send('list',sid=1,id=6,path='/home/tester')
 entry=wait(id=6)['data'][0]
 assert entry['name']=='demo' and entry['owner']==0 and entry['mode'] & 0o777==0o600
 print('Interactive SSH, host verification, monitor and file list OK')
 send('connect',sid=2,host=host,known={key['endpoint']:key['fp']},kind='ftp');wait('files')
 (work/'abc').write_bytes(os.urandom(180000))
 send('upload',sid=2,id=7,local=str(work/'abc'),path='/data');wait(id=7)
 send('download',sid=2,id=8,local=str(work/'download'),path='/data');wait(id=8)
 assert (work/'abc').read_bytes()==(work/'download').read_bytes()
 send('close',sid=1);send('close',sid=2)
 send('connect',sid=31,host=dict(host,user='plain',integrate='bash'),known={key['endpoint']:key['fp']},kind='ssh')
 assert not wait('ready')['linked']
 assert b'test shell' in base64.b64decode(wait('data')['bytes'])
 wait('files')
 send('close',sid=31)
 print('Bash integration and shell fallback OK')
 send('connect',sid=3,host=host,known={key['endpoint']:'changed'},kind='ssh')
 assert '指纹' in wait('closed')['reason']
 print('Simultaneous sessions, byte-for-byte SFTP and changed host key refusal OK')
 # Release the SQLite connection before Windows removes the test directory.
 send('lock',id=9);wait(id=9)

 send('connect',sid=30,host=dict(host,elevate='/unsupported/program'),known={key['endpoint']:key['fp']},kind='ftp')
 assert '无效 SFTP 程序' in wait('closed')['reason']
 for sid,user in enumerate(['denied','missing','tty','allowed','prompt','cancel','incorrect'],4):
  opts=dict(host,user=user,elevate='/usr/lib/openssh/sftp-server')
  send('connect',sid=sid,host=opts,known={key['endpoint']:key['fp']},kind='ftp')
  if user in ('prompt','cancel','incorrect'):
   assert wait('sudoPrompt')['sid']==sid
   send('sudoAnswer',sid=sid,value=None if user=='cancel' else 'fixture-answer')
  if user not in ('allowed','prompt'):
   reason=wait('closed')['reason']
   assert {'denied':'拒绝','missing':'找不到','tty':'终端','cancel':'取消','incorrect':'验证未通过'}[user] in reason,reason
   assert 'fixture-answer' not in reason
   continue
  ready=wait('files')
  assert ready['home']=='/root' and ready['sudo'] and ready['sid']==sid
  send('list',id=11,sid=sid,path='/root')
  assert {r['name'] for r in wait(id=11)['data']}=={'notes','readme.txt'}
  send('preview',id=12,sid=sid,path='/root/readme.txt')
  assert base64.b64decode(wait(id=12)['data'])==b'read only preview'
  target=work/user
  send('download',id=13,sid=sid,path='/root/notes',local=str(target),folder=True)
  result=wait(id=13)['data']
  assert (target/'.example').read_bytes()==b'local fixture\n' and (target/'empty').is_dir()
  assert result['skipped']==3 and not (work/'escape').exists()
  send('download',id=14,sid=sid,path='/root/notes',local=str(target),folder=True)
  assert '重名' in wait(id=14,failed=True)['error']
  (target/'large').write_bytes(os.urandom(80000))
  send('upload',id=15,sid=sid,path='/root/subtree',local=str(target),folder=True)
  assert wait(id=15)['data']['bytes']==80000+len(b'local fixture\n')
  send('preview',id=16,sid=sid,path='/root/subtree/large')
  assert base64.b64decode(wait(id=16)['data'])==(target/'large').read_bytes()[:65537]
  send('list',id=17,sid=sid,path='/unavailable')
  assert '无权读取' in wait(id=17,failed=True)['error']
  send('rename',id=18,sid=sid,path='/root/subtree/large',newPath='/root/subtree/renamed')
  wait(id=18)
  send('remove',id=19,sid=sid,path='/root/subtree/renamed',folder=False)
  wait(id=19)
  send('remove',id=20,sid=sid,path='/root/subtree',folder=True)
  wait(id=20)
  send('list',id=21,sid=sid,path='/root')
  assert {r['name'] for r in wait(id=21)['data']}=={'notes','readme.txt'}
  send('close',sid=sid)
 print('Server policy, prompt, cancellation, preview and recursive SFTP OK')
