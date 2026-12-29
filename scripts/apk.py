"""Build a test APK from the SDK assembly and official Android build tools."""
import os,subprocess,sys,zipfile,shutil,re,xml.etree.ElementTree as ET
from pathlib import Path
from secrets import token_hex
from distribution import distribution_core
root=Path(__file__).resolve().parents[1]
os.chdir(root)
tools=Path(os.environ['SDTOOLS'])
sdk=Path(os.environ['ANDROID_HOME'])
build=sdk/'android-15'
android=sdk/'android-35'/'android.jar'
eng=Path(os.environ['FLUTTER_ROOT'])/'bin/cache/artifacts/engine/android-arm64-release/flutter.jar'
jars=tools/'jar'
temp=root/'build/apk'
temp.mkdir(exist_ok=True,parents=True)
debugkey=tools/'desk-test.p12'
app=root/'android/app/src/main'
def run(*a):
 cmd=list(map(str,a))
 if cmd[0] in ('java','javac','keytool'):cmd[0]=str(Path(os.environ['JAVA_HOME'])/'bin'/(cmd[0]+'.exe'))
 subprocess.run(cmd,check=True)
def compile_java():
 test_package = 'dev.sshdesk.ssh_desk.debug'
 manifest = (app/'AndroidManifest.xml').read_text(encoding="utf-8-sig")
 manifest = (manifest.replace('<manifest ', f'<manifest package="{test_package}" android:versionCode="15" android:versionName="0.5.10" ')
     .replace('android:name="${applicationName}"', 'android:extractNativeLibs="false"')
     .replace('${applicationId}', test_package)
     .replace('android:name=".MainActivity"', 'android:name="dev.sshdesk.ssh_desk.MainActivity"'))
 (temp/'AndroidManifest.xml').write_text(manifest,encoding='utf-8')
 compiled=[];pkgs=[]
 for aar in jars.glob('*.aar'):
  with zipfile.ZipFile(aar) as z:
   name=ET.fromstring(z.read('AndroidManifest.xml')).attrib['package']
   if not any(n.startswith('res/') and not n.endswith('/') for n in z.namelist()):continue
   pkgs.append(name)
   for n in z.namelist():
    if n.startswith('res/'):z.extract(n,temp/name)
   compiled.append(temp/(name+'.zip'))
   run(build/'aapt2.exe','compile','--dir',temp/name/'res','-o',compiled[-1])
 compiled.append(temp/'res.zip')
 run(build/'aapt2.exe','compile','--dir',app/'res','-o',compiled[-1])
 run(build/'aapt2.exe','link','--min-sdk-version','26','--target-sdk-version','35','-I',android,'--manifest',temp/'AndroidManifest.xml','--auto-add-overlay','--extra-packages',':'.join(pkgs),'--java',temp/'gen','-o',temp/'res.apk',*[x for a in compiled for x in ('-R',a)])
 jarslist=[eng]+[jars/n for n in (jars/'jars.txt').read_text().splitlines()]
 java=[*app.glob('java/**/*.java'),*list((temp/'gen').rglob('R.java'))]
 (temp/'classes').mkdir(exist_ok=True)
 run('javac','-encoding','UTF-8','--release','11','-classpath',os.pathsep.join(map(str,[android]+jarslist)),'-d',temp/'classes',*java)
 run('jar','cf',temp/'app.jar','-C',temp/'classes','.')
 (temp/'dex').mkdir(exist_ok=True)
 run('java','-XX:ActiveProcessorCount=2','-Xmx768m','-cp',build/'lib/d8.jar','com.android.tools.r8.D8','--release','--min-api','26','--lib',android,'--output',temp/'dex',temp/'app.jar',*jarslist)
if '--skip-java' not in sys.argv:compile_java()
if '--java-only' in sys.argv:sys.exit(0)
shutil.copyfile(temp/'res.apk',temp/'unsigned.apk')
with zipfile.ZipFile(temp/'unsigned.apk','a',zipfile.ZIP_DEFLATED) as z:
 for dex in (temp/'dex').glob('*.dex'):z.write(dex,dex.name)
 for file in (root/'build/mobile/flutter_assets').rglob('*'):
  if file.is_file():z.write(file,'assets/'+file.relative_to(root/'build/mobile').as_posix(),compress_type=zipfile.ZIP_STORED)
 abi='lib/arm64-v8a/'
 with zipfile.ZipFile(eng) as e, e.open(abi+'libflutter.so') as source, (temp/'libflutter.so').open('wb') as dest:
  shutil.copyfileobj(source,dest)
 run(Path(os.environ['NDK'])/'bin/llvm-strip.exe','--strip-unneeded',temp/'libflutter.so')
 z.write(temp/'libflutter.so',abi+'libflutter.so',compress_type=zipfile.ZIP_STORED)
 z.write(root/'build/mobile/arm64-v8a/app.so',abi+'libapp.so',compress_type=zipfile.ZIP_STORED)
 distribution_core(tools/'target/aarch64-linux-android/release/libdeskcore.so',temp/'libdeskcore.so')
 z.write(temp/'libdeskcore.so',abi+'libdeskcore.so',compress_type=zipfile.ZIP_STORED)
 for notice in [root/'LICENSE',root/'THIRD_PARTY.txt',*root.glob('assets/*-LICENSE.txt')]:
  z.write(notice,'assets/licenses/'+notice.name)
 assert 'assets/flutter_assets/AssetManifest.bin' in z.namelist()
run(build/'zipalign.exe','-f','-P','16','4',temp/'unsigned.apk',temp/'aligned.apk')
pw=tools/'test.signing'
if not debugkey.exists():
 pw.write_text(token_hex(24))
 run('keytool','-genkeypair','-keystore',debugkey,'-storepass:file',pw,'-alias','test','-keyalg','RSA','-keysize','3072','-validity','730','-dname','CN=vkssh Development')
apk=root/'build/vkssh-Android-arm64-0.5.10-test.apk'
run('java','-jar',build/'lib/apksigner.jar','sign','--ks',debugkey,'--ks-pass','file:'+str(pw),'--out',apk,temp/'aligned.apk')
run('java','-jar',build/'lib/apksigner.jar','verify','--verbose',apk)
run(build/'zipalign.exe','-c','-P','16','4',apk)
print(apk,apk.stat().st_size)
