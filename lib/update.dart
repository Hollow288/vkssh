part of 'main.dart';

const appVersion = '0.7.0';
const releaseRepository = 'Hollow288/vkssh';
const projectUrl = 'https://github.com/$releaseRepository';
const _androidUpdate = MethodChannel('dev.vkssh/android_update');

class UpdateState {
  HttpClient? client;
  Timer? timer;
  int generation = 0;
  bool checking = false, dismissed = false;
  bool downloading = false, installing = false;
  double? progress;
  String? version, url, packageUrl, packageName;
  String? portablePackageSha256;
  String? cachedAndroidPackageUrl;
  String? checkStatus;

  bool get available => version != null && url != null;

  void dispose() {
    generation++;
    client?.close(force: true);
    client = null;
    timer?.cancel();
    timer = null;
    progress = null;
  }
}

List<int>? releaseVersionParts(String raw) {
  final match = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:[-+][0-9A-Za-z.-]+)?$',
    caseSensitive: false,
  ).firstMatch(raw.trim());
  if (match == null) return null;
  return [
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  ];
}

int compareReleaseVersions(String left, String right) {
  final a = releaseVersionParts(left), b = releaseVersionParts(right);
  if (a == null || b == null) return 0;
  for (var i = 0; i < 3; i++) {
    final result = a[i].compareTo(b[i]);
    if (result != 0) return result;
  }
  return 0;
}

String windowsReleasePackageName(
  String tag, {
  required String executable,
  required String? installedDirectory,
}) {
  final version = tag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
  final installed =
      installedDirectory != null &&
      paths.windows.equals(
        paths.windows.dirname(executable),
        installedDirectory,
      );
  return 'vkssh-Windows-x64-$version.${installed ? 'msi' : 'zip'}';
}

extension _Update on _Desk {
  void beginUpdateChecks() {
    final updateError = Platform.environment['VKSSH_PORTABLE_UPDATE_ERROR'];
    if (Platform.isWindows && updateError != null) {
      toast('便携版更新失败 · $updateError');
    }
    unawaited(checkForUpdates());
    updates.timer = Timer.periodic(
      const Duration(hours: 6),
      (_) => checkForUpdates(),
    );
  }

  Future<void> checkForUpdates({bool manual = false}) async {
    if (updates.checking || updates.downloading || updates.installing) return;
    final epoch = ++updates.generation;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    updates.client = client;
    updates.checking = true;
    updates.checkStatus = null;
    refresh();
    try {
      final request = await client.getUrl(
        Uri.https(
          'api.github.com',
          '/repos/$releaseRepository/releases/latest',
        ),
      );
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'vkssh/$appVersion');
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode != 200) {
        throw 'GitHub 返回 ${response.statusCode}';
      }
      final bytes = BytesBuilder();
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        bytes.add(chunk);
        if (bytes.length > 256000) throw '版本信息过大';
      }
      final raw = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (raw is! Map || raw['draft'] == true || raw['prerelease'] == true) {
        throw '版本信息无效';
      }
      final tag = raw['tag_name'];
      final link = raw['html_url'];
      final latest = tag is String ? releaseVersionParts(tag) : null;
      final parsedLink = link is String ? Uri.tryParse(link) : null;
      if (latest == null || parsedLink?.isAbsolute != true) {
        throw '版本信息无效';
      }
      if (epoch != updates.generation || !mounted) return;
      updates.packageUrl = null;
      updates.packageName = null;
      updates.portablePackageSha256 = null;
      if (compareReleaseVersions(tag, appVersion) > 0) {
        final windowsPackage = Platform.isWindows
            ? windowsReleasePackageName(
                tag,
                executable: File(
                  Platform.resolvedExecutable,
                ).resolveSymbolicLinksSync(),
                installedDirectory: windowsMsiInstallDirectory(),
              )
            : null;
        updates.version = latest.join('.');
        updates.url = link;
        final assets = raw['assets'];
        if (assets is List) {
          for (final asset in assets) {
            if (asset is! Map) continue;
            final name = asset['name'];
            final download = asset['browser_download_url'];
            if (name is! String || download is! String) continue;
            final parsedDownload = Uri.tryParse(download);
            if (parsedDownload == null ||
                !parsedDownload.isAbsolute ||
                !_isUpdatePackage(name, parsedDownload, tag, windowsPackage)) {
              continue;
            }
            if (windowsPackage?.endsWith('.zip') == true) {
              final digest = asset['digest'];
              if (digest is! String ||
                  !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest)) {
                continue;
              }
              updates.portablePackageSha256 = digest.substring(
                'sha256:'.length,
              );
            }
            updates.packageUrl = download;
            updates.packageName = name;
            break;
          }
        }
        updates.dismissed = false;
        updates.checkStatus = '发现新版 v${updates.version}';
      } else {
        updates.version = null;
        updates.url = null;
        updates.checkStatus = '已是最新版本';
        if (manual) toast('当前已是最新版本 v$appVersion');
      }
    } catch (e) {
      if (epoch == updates.generation && mounted) {
        updates.checkStatus = '检查更新失败';
        if (manual) toast('检查更新失败 · $e');
      }
    } finally {
      client.close(force: true);
      if (epoch == updates.generation) {
        updates.client = null;
        updates.checking = false;
        refresh();
      }
    }
  }

  bool _isUpdatePackage(
    String name,
    Uri download,
    String tag,
    String? windowsPackage,
  ) {
    if (windowsPackage != null) {
      return name == windowsPackage &&
          download ==
              Uri.https(
                'github.com',
                '/$releaseRepository/releases/download/$tag/$name',
              );
    }
    final lower = name.toLowerCase();
    if (Platform.isMacOS) {
      return lower.contains('macos-universal') && lower.endsWith('.dmg');
    }
    if (core.supportsAndroidUpdates) {
      return download.scheme == 'https' &&
          download.host == 'github.com' &&
          download.path.startsWith('/$releaseRepository/releases/download/') &&
          lower.startsWith('vkssh-android-arm64-') &&
          lower.endsWith('.apk');
    }
    return false;
  }

  Future<void> openUpdatePage() async {
    final link = updates.url;
    if (link == null) return;
    await openUrlOrCopy(link, '更新地址');
  }

  Future<void> openUrlOrCopy(String link, String label) async {
    if (await core.openUrl(link)) return;
    await Clipboard.setData(ClipboardData(text: link));
    toast('$label已复制到剪贴板');
  }

  Future<void> installUpdate() async {
    if (updates.checking || updates.downloading || updates.installing) return;
    final download = updates.packageUrl;
    final portableSha256 = updates.portablePackageSha256;
    final android = core.supportsAndroidUpdates;
    if (download == null || (!Platform.isWindows && !android)) {
      await openUpdatePage();
      return;
    }
    final parsed = Uri.tryParse(download);
    if (parsed == null || !parsed.isAbsolute) {
      await openUpdatePage();
      return;
    }
    Directory? windowsTemp;
    updates.downloading = true;
    updates.progress = null;
    updates.checkStatus = null;
    refresh();
    try {
      final File file;
      if (android) {
        final path = await _androidUpdate.invokeMethod<String>('downloadPath');
        if (path == null) throw '无法获取更新下载路径';
        if (!mounted) return;
        file = File(path);
        if (updates.cachedAndroidPackageUrl != download || !await file.exists()) {
          updates.cachedAndroidPackageUrl = null;
          await _downloadUpdate(parsed, file);
          updates.cachedAndroidPackageUrl = download;
        }
      } else {
        windowsTemp = await Directory.systemTemp.createTemp('vkssh-update-');
        final name = (updates.packageName ?? 'vkssh-update.msi').replaceAll(
          RegExp(r'[^A-Za-z0-9._-]'),
          '_',
        );
        file = File(paths.join(windowsTemp.path, name));
        if (mounted) await _downloadUpdate(parsed, file);
      }
      if (!mounted) {
        if (windowsTemp != null) await windowsTemp.delete(recursive: true);
        return;
      }

      updates.downloading = false;
      updates.installing = true;
      updates.progress = android ? null : 1;
      refresh();
      if (windowsTemp != null) {
        if (portableSha256 == null) {
          await _installWindowsMsi(file, windowsTemp);
        } else {
          await _installWindowsZip(file, windowsTemp, portableSha256);
        }
      } else {
        if (widget.seed == null && !cloud.temporary) {
          await core.request('save', {'data': data});
        }
        if (!mounted) return;
        await _androidUpdate.invokeMethod<void>('install');
      }
    } catch (e) {
      if (windowsTemp != null) {
        try {
          await windowsTemp.delete(recursive: true);
        } on FileSystemException {
          // The installer may already have removed the temporary directory.
        }
      }
      if (e is PlatformException && e.code == 'invalid_update') {
        updates.cachedAndroidPackageUrl = null;
      }
      final message = e is PlatformException ? e.message ?? e.code : e;
      updates.checkStatus = '更新失败 · $message';
      toast(updates.checkStatus!);
    } finally {
      updates.downloading = false;
      updates.installing = false;
      updates.progress = null;
      refresh();
    }
  }

  Future<void> _downloadUpdate(Uri uri, File file) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final partial = File('${file.path}.part');
    updates.client = client;
    const timeout = Duration(seconds: 30);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      request.headers.set(HttpHeaders.userAgentHeader, 'vkssh/$appVersion');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw '下载失败 · HTTP ${response.statusCode}';
      }
      final total = response.contentLength;
      var received = 0;
      final sink = partial.openWrite();
      try {
        await for (final chunk in response.timeout(timeout)) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            updates.progress = received / total;
            refresh();
          }
        }
      } finally {
        await sink.close();
      }
      if (received == 0 || (total > 0 && received != total)) {
        throw '下载文件不完整';
      }
      await partial.rename(file.path);
    } catch (_) {
      try {
        await partial.delete();
      } on FileSystemException {
        // The request may have failed before opening the file.
      }
      rethrow;
    } finally {
      client.close(force: true);
      if (identical(updates.client, client)) {
        updates.client = null;
      }
    }
  }

  String _windowsPowerShellPath() {
    final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    final full = paths.join(
      root,
      'System32',
      'WindowsPowerShell',
      'v1.0',
      'powershell.exe',
    );
    return File(full).existsSync() ? full : 'powershell.exe';
  }

  Future<void> _installWindowsZip(
    File zip,
    Directory temp,
    String sha256,
  ) async {
    final script = File(paths.join(temp.path, 'update-portable.ps1'));
    final source = await rootBundle.load('scripts/update-portable.ps1');
    await script.writeAsBytes(Uint8List.sublistView(source));
    await _launchWindowsUpdater(script, temp, [
      '-ZipPath',
      zip.path,
      '-AppPath',
      Platform.resolvedExecutable,
      '-Sha256',
      sha256,
    ]);
  }

  Future<void> _installWindowsMsi(File msi, Directory temp) async {
    final executable = Platform.resolvedExecutable;
    final installDir = File(executable).parent.path;
    final logPath = paths.join(Directory.systemTemp.path, 'vkssh-update.log');
    final msiLogPath = paths.join(Directory.systemTemp.path, 'vkssh-msi.log');
    final script = File(paths.join(temp.path, 'install-update.ps1'));
    await script.writeAsString(r'''
param(
  [int] $ParentPid,
  [string] $MsiPath,
  [string] $AppPath,
  [string] $InstallDir,
  [string] $TempPath,
  [string] $LogPath,
  [string] $MsiLogPath
)
$ErrorActionPreference = 'SilentlyContinue'
"vkssh updater started ($(Get-Date -Format 'o')) pid=$ParentPid installDir=$InstallDir" | Set-Content -LiteralPath $LogPath -Encoding UTF8
$waited = 0
while ($waited -lt 240 -and (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) {
  Start-Sleep -Milliseconds 250
  $waited++
}
Start-Sleep -Milliseconds 400
$cleanInstallDir = $InstallDir.TrimEnd('\')
if ($cleanInstallDir -match '^[A-Za-z]:$') {
  $cleanInstallDir = "$cleanInstallDir\\"
}
$msiexec = Join-Path $env:SystemRoot 'System32\msiexec.exe'
if (-not (Test-Path -LiteralPath $msiexec)) {
  $msiexec = 'msiexec.exe'
}
$arguments = "/i `"$MsiPath`" INSTALLDIR=`"$cleanInstallDir`" /passive /norestart /l*v `"$MsiLogPath`""
"running: $msiexec $arguments" | Add-Content -LiteralPath $LogPath -Encoding UTF8
try {
  # Explicitly request elevation so a per-machine MSI shows the UAC prompt.
  $result = Start-Process -FilePath $msiexec -Verb RunAs -ArgumentList $arguments -Wait -PassThru -ErrorAction Stop
  "msiexec exit code: $($result.ExitCode)" | Add-Content -LiteralPath $LogPath -Encoding UTF8
} catch {
  "msiexec error: $($_.Exception.Message)" | Add-Content -LiteralPath $LogPath -Encoding UTF8
}
$launchPath = $AppPath
if (-not (Test-Path -LiteralPath $launchPath)) {
  $savedDir = (Get-ItemProperty -Path 'HKLM:\Software\vkssh\Installer' -Name 'InstallDir' -ErrorAction SilentlyContinue).InstallDir
  if ($savedDir) {
    $candidate = Join-Path $savedDir 'vkssh.exe'
    if (Test-Path -LiteralPath $candidate) {
      $launchPath = $candidate
    }
  }
}
if (-not (Test-Path -LiteralPath $launchPath)) {
  $fallback = Join-Path $env:ProgramFiles 'vkssh\app\vkssh.exe'
  if (Test-Path -LiteralPath $fallback) {
    $launchPath = $fallback
  }
}
if (Test-Path -LiteralPath $launchPath) {
  "relaunching: $launchPath" | Add-Content -LiteralPath $LogPath -Encoding UTF8
  Start-Process -FilePath $launchPath -WorkingDirectory (Split-Path -Parent $launchPath) -ErrorAction SilentlyContinue
} else {
  "relaunch skipped: executable not found ($launchPath)" | Add-Content -LiteralPath $LogPath -Encoding UTF8
}
Remove-Item -LiteralPath $TempPath -Recurse -Force -ErrorAction SilentlyContinue
''');
    await _launchWindowsUpdater(script, temp, [
      '-MsiPath',
      msi.path,
      '-AppPath',
      executable,
      '-InstallDir',
      installDir,
      '-TempPath',
      temp.path,
      '-LogPath',
      logPath,
      '-MsiLogPath',
      msiLogPath,
    ]);
  }

  Future<void> _launchWindowsUpdater(
    File script,
    Directory temp,
    List<String> arguments,
  ) async {
    if (!await prepareExit()) {
      await temp.delete(recursive: true);
      return;
    }
    try {
      launchWindowsHiddenProcess(_windowsPowerShellPath(), [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script.path,
        '-ParentPid',
        '$pid',
        ...arguments,
      ], workingDirectory: Directory.systemTemp.path);
      exit(0);
    } catch (_) {
      exiting = false;
      rethrow;
    }
  }

  Widget updateNotice() {
    final version = updates.version;
    if (version == null || updates.url == null || updates.dismissed) {
      return const SizedBox.shrink();
    }
    const pill = BorderRadius.all(Radius.circular(999));
    final busy = updates.downloading || updates.installing;
    final portable = updates.portablePackageSha256 != null;
    final canAutoInstall = updates.packageUrl != null &&
        (Platform.isWindows || core.supportsAndroidUpdates);
    final percent = updates.progress == null
        ? null
        : (updates.progress! * 100).clamp(0, 100).round();
    final label = updates.installing
        ? (portable ? '更新中' : '安装中')
        : updates.downloading
        ? (percent == null
              ? '下载中'
              : compact
              ? '$percent%'
              : '下载中 $percent%')
        : (compact ? '更新' : '更新 v$version');
    return Tooltip(
      message: busy
          ? '正在准备更新，请稍候'
          : canAutoInstall
          ? (portable
                ? '发现新版 v$version，点击下载并更新便携版'
                : '发现新版 v$version，点击自动下载并安装')
          : '发现新版 v$version，点击打开下载页',
      child: Material(
        color: blue.withValues(alpha: dark ? .15 : .11),
        borderRadius: pill,
        child: InkWell(
          borderRadius: pill,
          hoverColor: blue.withValues(alpha: dark ? .14 : .10),
          onTap: busy || updates.checking
              ? null
              : canAutoInstall
              ? installUpdate
              : openUpdatePage,
          child: Container(
            key: const ValueKey('update-notice'),
            height: compact ? 32 : 28,
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 11),
            decoration: BoxDecoration(
              borderRadius: pill,
              border: Border.all(color: blue.withValues(alpha: dark ? .38 : .28)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy)
                  SizedBox(
                    width: 12.5,
                    height: 12.5,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: updates.progress,
                      color: blue,
                      backgroundColor: blue.withValues(alpha: .22),
                    ),
                  )
                else
                  ico(L.circleArrowUp, c: blue, size: 13.5),
                space(5),
                txt(label, c: blue, fs: 12, bold: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
