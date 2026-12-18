"""Packaging helpers for the unsigned native core and bundled license notices."""
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def distribution_core(src, dst):
    # Some local build caches predate --remap-path-prefix. Normalize only the
    # Cargo registry prefix in diagnostics on an unsigned packaging copy, with
    # equal-length bytes, before signing. Keep the Cargo output unchanged.
    data = src.read_bytes()
    base = os.environ.get('CARGO_HOME', '')
    if base and len(base.encode()) >= 12:
        source = str(Path(base)/'registry'/'src').encode()
        target = b'/build/cargo'.ljust(len(base.encode()),b'_') + b'/registry/src'
        if len(target) == len(source):
            data = data.replace(source, target)
    dst.write_bytes(data)

def notices():
    cached = Path(os.environ.get('CARGO_HOME',Path.home()/'.cargo'))/'registry/src'
    groups = {}
    packages = []
    lock = (ROOT/'core/Cargo.lock').read_text(encoding='utf-8')
    for name,version in re.findall(r'\[\[package\]\]\s+name = "(.*)"\s+version = "(.*)"',lock):
        if name == 'deskcore':
            continue
        label = name+'-'+version
        folder = next(cached.glob('*/'+label),None)
        if not folder:
            packages.append(label+' https://crates.io/crates/'+name+'/'+version)
            continue
        manifest = (folder/'Cargo.toml').read_text(encoding='utf-8')
        field = re.search(r'(?m)^license = "(.*)"',manifest)
        packages.append(label+'  '+(field[1] if field else '')+'  https://crates.io/crates/'+name+'/'+version)
        for f in folder.iterdir():
            if f.is_file() and f.name.lower().startswith(('license','licence','copying','notice')):
                body = f.read_text(encoding='utf-8',errors='replace').strip()
                if body:
                    groups.setdefault(body,[]).append(label)
    lines = ['vkssh • Rust dependencies (Cargo.lock, including target-specific and build dependencies)', *packages]
    for content, labels in groups.items():
        lines.extend(['','-'*72, ', '.join(labels), content])
    (ROOT/'THIRD_PARTY.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8')

if __name__ == '__main__':
    notices()