"""Create the 0.5.7 preview distribution from an existing Windows and APK build."""
import hashlib
import os
from pathlib import Path
import shutil
import sys
import zipfile
from distribution import ROOT, distribution_core

os.chdir(ROOT)
out=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else ROOT/'build/dist'
out.mkdir(parents=True,exist_ok=True)
windows='vkssh-Windows-x64-0.5.7-test'
source='vkssh-Source-0.5.7'
apk='vkssh-Android-arm64-0.5.7-test.apk'
base=Path('build/desktop')
docs=['LICENSE','THIRD_PARTY.txt','theme-example.json','assets/Inter-LICENSE.txt','assets/FiraCode-LICENSE.txt','assets/JetBrainsMono-LICENSE.txt']

def add(z, path, target):
    assert not path.is_symlink() and path.is_file()
    assert not path.name.endswith(('.dpapi','.sqlite','.p12','.key','.jks','.signing','.keystore','.pem','.env','.log','.pyc','.iml'))
    assert not path.name in ('.env','local.properties','key.properties')
    if path.stat().st_size < 12*1024*1024:
        content=path.read_bytes()
        private_roots=(ROOT, Path.home(),Path(os.environ.get('CARGO_HOME', Path.home()/'.cargo')))
        for root in private_roots:
            for prefix in {str(root),root.as_posix()}:
                if len(prefix)>4:
                    assert prefix.encode() not in content, path
    z.write(path,target)

with zipfile.ZipFile(out/(source+'.zip'),'w',zipfile.ZIP_DEFLATED,compresslevel=5) as z:
    files=set(map(Path,docs+['README.md','.gitattributes','.gitignore','.metadata','analysis_options.yaml','pubspec.yaml','pubspec.lock','core/Cargo.toml','core/Cargo.lock','tests/loopback.cjs','tests/sftp_fixture.cjs','tests/verify.py','tests/sync_server.cjs','tests/package.json','sync/sync.cjs','sync/Dockerfile.sync','sync/compose.yaml','sync/.dockerignore']))
    for folder in ('windows','android','macos','ios','linux','lib','assets','core/src','test'):
        for p in Path(folder).rglob('*'):
            if not p.is_file() or p.is_symlink():continue
            if set(p.parts)&{'ephemeral','.gradle','.cxx','build','.idea','.dart_tool','jniLibs','Pods','.symlinks','xcuserdata'}: continue
            if p.name in ('README.md','gradle-wrapper.jar','gradlew','gradlew.bat','local.properties','Generated.xcconfig','flutter_export_environment.sh','GeneratedPluginRegistrant.java','GeneratedPluginRegistrant.m','GeneratedPluginRegistrant.h','key.properties'):continue
            if p.suffix in ('.iml','.lock','.pbxuser','.class','.log','.xcuserstate'):continue
            files.add(p)
    for s in ('distribution.py','package.py','apk.py','android_deps.py','icon.py','windows.ps1','installer.py'):
        files.add(Path('scripts',s))
    for p in sorted(files):
        add(z,p,'vkssh/'+p.as_posix())

core=Path('build/deskcore.dll')
distribution_core(base/'deskcore.dll',core)
with zipfile.ZipFile(out/(windows+'.zip'),'w',zipfile.ZIP_DEFLATED,compresslevel=5) as z:
    for s in docs:
        add(z,Path(s),windows+'/'+s)
    add(z,core,windows+'/deskcore.dll')
    files=[base/f for f in ('vkssh.exe','flutter_windows.dll','data/icudtl.dat','data/app.so')]
    files+=sorted(p for p in (base/'data/flutter_assets').rglob('*') if p.is_file())
    for p in files:
        add(z,p,windows+'/'+p.relative_to(base).as_posix())
shutil.copyfile(Path('build')/apk,out/apk)
for label,w in [('local-path',1377),('profiles',1377),('profiles',1280),('profiles',390),('path',1280),('path',1377),('path',390),('tabs',1100),('more',1377),('more',1280),('more',390),('menu',390),('menu',1377),('menu',1280),('choices',1377),('choices',390),('connected',1377),('advanced',390),('advanced',1280),('sudo',390),('sudo',1280),('hover',1377),('hover',1280),('selected',390),('preview',1280),('preview',390),('reference',1534),('reference',1264),('terminal',1534),('terminal',1264),('edit',1280),('settings',1264),('terminal',1280),('terminal',390),('hosts',1280),('settings',1280),('sftp',390),('sftp',1534),('sftp',1264),('connected',1534),('connected',390),('commands',1534),('commands',1264),('commands',390),('commands',1280),('hosts',1377),('edit',1377),('terminal',1377),('terminal',960),('snippets',1377),('snip',960),('snippets',390),('advanced',1377)]:
    p=Path('build',f'{label}-{w}.png')
    if p.exists():
        shutil.copyfile(p,out/f'vkssh-{label}-{w}-0.5.7.png')

checks=[]
for name in (source+'.zip',windows+'.zip',apk):
    path=out/name
    with zipfile.ZipFile(path) as z:
        assert not z.testzip()
        assert len(z.namelist())==len(set(z.namelist()))
        print(path.name,path.stat().st_size,len(z.namelist()))
    h=hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''):
            h.update(block)
    checks.append(h.hexdigest()+'  '+name)
(out/'vkssh-0.5.7-SHA256.txt').write_text('\n'.join(checks)+'\n',encoding='utf-8')
