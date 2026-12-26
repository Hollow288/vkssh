part of 'main.dart';

const appVersion = '0.6.3';
const releaseRepository = 'Hollow288/vkssh';
const projectUrl = 'https://github.com/$releaseRepository';

class UpdateState {
  HttpClient? client;
  Timer? timer;
  int generation = 0;
  bool checking = false, dismissed = false;
  bool downloading = false, installing = false;
  double? progress;
  String? version, url, packageUrl, packageName;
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

extension _Update on _Desk {
  void beginUpdateChecks() {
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
      if (compareReleaseVersions(tag, appVersion) > 0) {
        updates.version = latest.join('.');
        updates.url = link;
        updates.packageUrl = null;
        updates.packageName = null;
        final assets = raw['assets'];
        if (assets is List) {
          for (final asset in assets) {
            if (asset is! Map) continue;
            final name = asset['name'];
            final download = asset['browser_download_url'];
            if (name is! String || download is! String) continue;
            final parsedDownload = Uri.tryParse(download);
            if (parsedDownload?.isAbsolute != true ||
                !_isInstallerForCurrentPlatform(name)) {
              continue;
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
        updates.packageUrl = null;
        updates.packageName = null;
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

  bool _isInstallerForCurrentPlatform(String name) {
    final lower = name.toLowerCase();
    if (Platform.isWindows) {
      return lower.contains('windows-x64') && lower.endsWith('.msi');
    }
    if (Platform.isMacOS) {
      return lower.contains('macos-universal') && lower.endsWith('.dmg');
    }
    if (Platform.isAndroid) {
      return lower.contains('android-arm64') && lower.endsWith('.apk');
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
    final download = updates.packageUrl;
    if (download == null || !Platform.isWindows) {
      await openUpdatePage();
      return;
    }
    if (updates.downloading || updates.installing) return;
    final parsed = Uri.tryParse(download);
    if (parsed == null || !parsed.isAbsolute) {
      await openUpdatePage();
      return;
    }
    final temp = await Directory.systemTemp.createTemp('vkssh-update-');
    final name = (updates.packageName ?? 'vkssh-update.msi').replaceAll(
      RegExp(r'[^A-Za-z0-9._-]'),
      '_',
    );
    final file = File(paths.join(temp.path, name));
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    updates.client = client;
    updates.downloading = true;
    updates.progress = null;
    refresh();
    try {
      final request = await client.getUrl(parsed);
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      request.headers.set(HttpHeaders.userAgentHeader, 'vkssh/$appVersion');
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != 200) {
        throw '下载失败 · HTTP ${response.statusCode}';
      }
      final total = response.contentLength;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 30),
        )) {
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
      if (received == 0 ||
          (total > 0 && received != total) ||
          !await file.exists()) {
        throw '下载文件不完整';
      }
      updates.downloading = false;
      updates.installing = true;
      updates.progress = 1;
      refresh();
      await _installWindowsMsi(file, temp);
    } catch (e) {
      updates.downloading = false;
      updates.installing = false;
      updates.progress = null;
      refresh();
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
      if (mounted) toast('自动更新失败 · $e');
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
    if (!await prepareExit()) {
      updates.installing = false;
      updates.progress = null;
      refresh();
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
      return;
    }
    try {
      launchWindowsHiddenProcess(
        _windowsPowerShellPath(),
        [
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
        ],
        workingDirectory: Directory.systemTemp.path,
      );
      exit(0);
    } catch (e) {
      exiting = false;
      updates.installing = false;
      updates.progress = null;
      refresh();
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
    final canAutoInstall = Platform.isWindows && updates.packageUrl != null;
    final percent = updates.progress == null
        ? null
        : (updates.progress! * 100).clamp(0, 100).round();
    final label = updates.installing
        ? '安装中'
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
          ? '发现新版 v$version，点击自动下载并安装'
          : '发现新版 v$version，点击打开下载页',
      child: Material(
        color: blue.withValues(alpha: dark ? .15 : .11),
        borderRadius: pill,
        child: InkWell(
          borderRadius: pill,
          hoverColor: blue.withValues(alpha: dark ? .14 : .10),
          onTap: busy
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
