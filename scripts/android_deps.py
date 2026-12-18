"""Resolve the Java dependencies of Flutter's embedding for a local APK smoke build."""
import sys, subprocess, re, zipfile, shutil
import xml.etree.ElementTree as ET
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
out=Path(sys.argv[1])
out.mkdir(exist_ok=True,parents=True)
def get(group,name,version,ext):
    rel=f'{group.replace(".","/")}/{name}/{version}/{name}-{version}.{ext}'
    local=out/rel.split("/")[-1]
    if not local.exists():
        url=("https://dl.google.com/dl/android/maven2/" if group.startswith("androidx") or group.startswith("com.android") else "https://repo.maven.apache.org/maven2/")+rel
        subprocess.run(["curl","-fLsS","--retry","3","--max-time","90",url,"-o",str(local)],check=True)
    return local
def parse(pom):
    root=ET.parse(pom).getroot()
    for x in root.iter():x.tag=x.tag.split('}')[-1]
    deps=[]
    for dep in root.findall('dependencies/dependency'):
        g,n,v=[dep.findtext(k) for k in ('groupId','artifactId','version')]
        if dep.findtext('scope') in ('provided','test') or dep.findtext('optional')=='true' or not v:continue
        if n.startswith('kotlin-stdlib'):continue
        if n=='annotation' and g=='androidx.annotation' and v<'1.8':continue
        if n in ['annotation','kotlinx-coroutines-core','collection','lifecycle-common'] and ((n=='annotation' and v>='1.7') or n.startswith('kotlinx')):n+='-jvm'
        deps.append((g,n,v.strip('[]()').split(',')[0]))
    return (root.findtext('packaging','jar'),deps)
def inspect(item):
    g,n,v=item
    return parse(get(g,n,v,'pom'))
def download(item):
    (g,n,v),ext=item
    if ext=='pom':return
    file=get(g,n,v,ext)
    if ext=='aar':
        with zipfile.ZipFile(file) as z:
            if "classes.jar" not in z.namelist():return
            (out/(g+'.'+n+'.classes.jar')).write_bytes(z.read("classes.jar"))
        return g+'.'+n+'.classes.jar'
    return file.name
def ver(v):return tuple(int(x) for x in re.findall(r'\d+',v))
todo=parse(sys.argv[2])[1]+[('org.jetbrains.kotlin','kotlin-stdlib','1.9.24')]
seen={}
with ThreadPoolExecutor(max_workers=8) as pool:
    while todo:
        batch={}
        for g,n,v in todo:
            if ver(v)>ver(batch.get((g,n),seen.get((g,n),('0',None))[0])):batch[g,n]=v
        todo=[]
        items=[(g,n,v) for (g,n),v in batch.items()]
        for (g,n,v),(ext,dep) in zip(items,pool.map(inspect,items)):
            seen[g,n]=(v,ext)
            todo.extend(dep)
    result=pool.map(download,[((g,n,v),e) for (g,n),(v,e) in seen.items()])
    (out/'jars.txt').write_text('\n'.join(filter(None,result)),encoding='utf8')
    print(len(seen),'dependencies resolved')
