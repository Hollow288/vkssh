"""Build a per-user x64 MSI from the packaged Windows ZIP with WiX 3.14.1.

Run python scripts/installer.py path/to/vkssh-Windows-x64-VERSION-test.zip
Set WIX_BIN to the folder containing candle.exe and light.exe.
"""
import hashlib
import os
import re
import subprocess
import sys
import tempfile
import uuid
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
UPGRADE = uuid.UUID('c405dcc4-456e-43c0-998c-56f0135a6eb2')
add = ET.SubElement


def marker(component, name, root='HKLM'):
    add(component, 'RegistryValue', Root=root, Key=r'Software\vkssh\Installer',
        Name=name, Type='integer', Value='1', KeyPath='yes')


def author(bundle, work, version):
    wix = ET.Element('Wix', xmlns='http://schemas.microsoft.com/wix/2006/wi')
    product = add(wix, 'Product', Id='*', Name='vkssh', Manufacturer='vkssh contributors',
                  Language='2052', Version=version, UpgradeCode=str(UPGRADE))
    # A custom directory can be on a drive whose root denies limited users
    # access to Config.Msi. A per-machine package requests UAC elevation so
    # Windows Installer can secure its rollback files reliably.
    add(product, 'Package', InstallerVersion='500', Compressed='yes',
        InstallScope='perMachine', InstallPrivileges='elevated')
    add(product, 'MajorUpgrade', DowngradeErrorMessage='A newer version of vkssh is already installed.')
    add(product, 'MediaTemplate', EmbedCab='yes', CompressionLevel='high')
    add(product, 'Icon', Id='vkssh.ico', SourceFile=str(ROOT / 'windows/runner/resources/app_icon.ico'))
    add(product, 'Property', Id='ARPPRODUCTICON', Value='vkssh.ico')
    add(product, 'Property', Id='ARPURLINFOABOUT', Value='https://github.com/Hollow288/vkssh')
    add(product, 'Property', Id='WIXUI_INSTALLDIR', Value='INSTALLDIR')
    add(product, 'Property', Id='INSTALLDIR', Secure='yes')
    saved_dir = add(product, 'Property', Id='SAVED_INSTALLDIR', Secure='yes')
    add(saved_dir, 'RegistrySearch', Id='SavedInstallDirSearch', Root='HKLM',
        Key=r'Software\vkssh\Installer', Name='InstallDir', Type='raw', Win64='yes')
    restore_dir = add(product, 'SetProperty', Id='INSTALLDIR', Value='[SAVED_INSTALLDIR]',
                      After='AppSearch', Sequence='both')
    restore_dir.text = 'NOT INSTALLDIR AND SAVED_INSTALLDIR'
    add(product, 'Property', Id='DESKTOP_SHORTCUT', Value='1', Secure='yes')
    add(product, 'UIRef', Id='WixUI_InstallDir')
    add(product, 'WixVariable', Id='WixUILicenseRtf', Value='license.rtf')
    # WiX 3 requires custom UI elements to live inside a Fragment.
    fragment = add(wix, 'Fragment')
    ui = add(fragment, 'UI')
    options = add(
        ui,
        'Dialog',
        Id='OptionsDlg',
        Width='370',
        Height='270',
        Title='vkssh 安装选项',
    )
    add(options, 'Control', Id='BannerLine', Type='Line', X='0', Y='44', Width='370', Height='0')
    add(options, 'Control', Id='BottomLine', Type='Line', X='0', Y='234', Width='370', Height='0')
    add(options, 'Control', Id='Title', Type='Text', X='15', Y='6', Width='300', Height='15',
        Transparent='yes', NoPrefix='yes', Text='安装选项')
    add(options, 'Control', Id='Description', Type='Text', X='20', Y='65', Width='330', Height='30',
        NoPrefix='yes', Text='请选择要创建的快捷方式。')
    add(options, 'Control', Id='DesktopShortcut', Type='CheckBox', X='20', Y='105', Width='330', Height='18',
        Property='DESKTOP_SHORTCUT', CheckBoxValue='1', Text='创建桌面快捷方式')
    add(options, 'Control', Id='Back', Type='PushButton', X='180', Y='243', Width='56', Height='17',
        Text='返回')
    add(options, 'Control', Id='Next', Type='PushButton', X='236', Y='243', Width='56', Height='17',
        Default='yes', Text='安装')
    add(options, 'Control', Id='Cancel', Type='PushButton', X='304', Y='243', Width='56', Height='17',
        Cancel='yes', Text='取消')
    publish = add(ui, 'Publish', Dialog='InstallDirDlg', Control='Next', Event='NewDialog', Value='OptionsDlg', Order='5')
    publish.text = 'WIXUI_DONTVALIDATEPATH OR WIXUI_INSTALLDIR_VALID="1"'
    add(ui, 'Publish', Dialog='OptionsDlg', Control='Back', Event='NewDialog', Value='InstallDirDlg').text = '1'
    add(ui, 'Publish', Dialog='OptionsDlg', Control='Next', Event='NewDialog', Value='VerifyReadyDlg').text = '1'
    add(ui, 'Publish', Dialog='OptionsDlg', Control='Cancel', Event='SpawnDialog', Value='CancelDlg').text = '1'
    license_text = (ROOT / 'LICENSE').read_text(encoding='ascii')
    (work / 'license.rtf').write_text(
        r'{\rtf1\ansi\deff0{\fonttbl{\f0 Segoe UI;}}\f0\fs18 ' +
        license_text.replace('\n', '\\par\n') + '}', encoding='ascii')
    target = add(product, 'Directory', Id='TARGETDIR', Name='SourceDir')
    add(target, 'Directory', Id='ProgramMenuFolder')
    add(target, 'Directory', Id='DesktopFolder', Name='Desktop')
    program_files = add(target, 'Directory', Id='ProgramFiles64Folder')
    profile = add(program_files, 'Directory', Id='VksshRoot', Name='vkssh')
    install = add(profile, 'Directory', Id='INSTALLDIR', Name='app')
    dirs = {PurePosixPath('.'): install}
    feature = add(product, 'Feature', Id='Client', Title='vkssh', Level='1')

    def component(directory, key, marker_root='HKLM'):
        guid = uuid.uuid5(UPGRADE, key.lower())
        cid = 'C' + guid.hex
        comp = add(directory, 'Component', Id=cid, Guid=str(guid), Win64='yes')
        marker(comp, cid, marker_root)
        add(feature, 'ComponentRef', Id=cid)
        return comp

    # Non-advertised shortcuts use a per-user registry key path as required by
    # ICE43, while ordinary application files stay machine-scoped.
    desktop_component = component(install, 'desktop-shortcut', 'HKCU')
    # Component children follow a strict schema order. Keep the condition before
    # the registry marker and shortcut elements.
    condition = ET.Element('Condition')
    condition.text = 'DESKTOP_SHORTCUT = "1"'
    desktop_component.insert(0, condition)

    # Only the curated ZIP is included. Never harvest the build directory.
    with zipfile.ZipFile(bundle) as z:
        if f'{bundle.stem}/vkssh.exe' not in z.namelist():
            raise ValueError('Missing vkssh.exe')
        for entry in sorted(z.namelist()):
            rel = PurePosixPath(entry).relative_to(bundle.stem)
            if '..' in rel.parts or '\\' in entry or ':' in entry or not rel.name:
                raise ValueError('Invalid archive path')
            for parent in reversed(rel.parents):
                if parent not in dirs:
                    dirs[parent] = add(dirs[parent.parent], 'Directory',
                                       Id=f'D{len(dirs)}', Name=parent.name)
            marker_root = 'HKCU' if str(rel) == 'vkssh.exe' else 'HKLM'
            comp = component(dirs[rel.parent], 'file/' + str(rel), marker_root)
            fid = 'F' + hashlib.sha256(str(rel).encode()).hexdigest()[:24]
            (work / fid).write_bytes(z.read(entry))
            # Bundle typefaces as language-neutral resources, never system fonts.
            attrs = {'DefaultLanguage': '0'} if rel.suffix == '.ttf' else {}
            add(comp, 'File', Id=fid, Source=fid, Name=rel.name, **attrs)
            if str(rel) == 'vkssh.exe':
                add(comp, 'Shortcut', Id='StartMenu', Directory='ProgramMenuFolder',
                    Name='vkssh', WorkingDirectory='INSTALLDIR', Target='[INSTALLDIR]vkssh.exe',
                    Icon='vkssh.ico')
                add(desktop_component, 'Shortcut', Id='Desktop', Directory='DesktopFolder',
                    Name='vkssh', WorkingDirectory='INSTALLDIR', Target='[INSTALLDIR]vkssh.exe',
                    Icon='vkssh.ico')
    # RemoveFolder only removes empty directories. The database and keys in
    # VksshRoot are not MSI components and must survive uninstall.
    cleanup = component(install, 'cleanup')
    add(cleanup, 'RegistryValue', Root='HKLM', Key=r'Software\vkssh\Installer',
        Name='InstallDir', Type='string', Value='[INSTALLDIR]')
    for directory in [*dirs.values(), profile]:
        did = directory.get('Id')
        add(cleanup, 'RemoveFolder', Id='Remove' + did, Directory=did, On='uninstall')
    ET.ElementTree(wix).write(work / 'vkssh.wxs', encoding='utf-8', xml_declaration=True)


def build(bundle):
    match = re.fullmatch(r'vkssh-Windows-x64-(\d+\.\d+\.\d+)(?:-[A-Za-z0-9._-]+)?', bundle.stem)
    if not match:
        raise ValueError(f'Unexpected bundle name: {bundle.name}')
    version = match.group(1)
    tools = Path(os.environ['WIX_BIN']).resolve()
    dest = bundle.with_suffix('.msi')
    (ROOT / 'build').mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'build', prefix='installer-') as tmp:
        work = Path(tmp)
        author(bundle, work, version)
        subprocess.run([tools / 'candle.exe', '-nologo', '-arch', 'x64', 'vkssh.wxs'],
                       cwd=work, check=True)
        subprocess.run([tools / 'light.exe', '-nologo', '-spdb', '-ext', 'WixUIExtension',
                        '-cultures:zh-CN', 'vkssh.wixobj', '-out', dest], cwd=work, check=True)
    sums = dest.with_name(f'vkssh-{version}-SHA256.txt')
    lines = sums.read_text(encoding='ascii').splitlines() if sums.exists() else []
    lines = [line for line in lines if not line.endswith('  ' + dest.name)]
    lines.append(hashlib.sha256(dest.read_bytes()).hexdigest() + '  ' + dest.name)
    sums.write_text('\n'.join(lines) + '\n', encoding='ascii')
    print(dest.name, dest.stat().st_size)


if __name__ == '__main__':
    build(Path(sys.argv[1]).resolve())
