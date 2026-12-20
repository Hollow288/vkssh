part of 'main.dart';

const appVersion = '0.5.10';
const releaseRepository = 'Hollow288/vkssh';

class UpdateState {
  HttpClient? client;
  Timer? timer;
  int generation = 0;
  bool checking = false, dismissed = false;
  String? version, url;

  bool get available => version != null && url != null;

  void dispose() {
    generation++;
    client?.close(force: true);
    client = null;
    timer?.cancel();
    timer = null;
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
    if (updates.checking) return;
    final epoch = ++updates.generation;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    updates.client = client;
    updates.checking = true;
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
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) {
        throw 'GitHub 返回 ${response.statusCode}';
      }
      final bytes = BytesBuilder();
      await for (final chunk in response.timeout(const Duration(seconds: 8))) {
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
        updates.dismissed = false;
      } else {
        updates.version = null;
        updates.url = null;
        if (manual) toast('当前已是最新版本 v$appVersion');
      }
    } catch (e) {
      if (manual && mounted) toast('检查更新失败 · $e');
    } finally {
      client.close(force: true);
      if (epoch == updates.generation) {
        updates.client = null;
        updates.checking = false;
        refresh();
      }
    }
  }

  Future<void> openUpdatePage() async {
    final link = updates.url;
    if (link == null) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [
          link,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [link], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [
          link,
        ], mode: ProcessStartMode.detached);
      } else {
        await Clipboard.setData(ClipboardData(text: link));
        toast('更新地址已复制到剪贴板');
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: link));
      toast('更新地址已复制到剪贴板');
    }
  }

  Widget updateNotice() {
    final version = updates.version;
    if (version == null || updates.url == null || updates.dismissed) {
      return const SizedBox.shrink();
    }
    return Tooltip(
      message: '发现新版 v$version，点击打开下载页',
      child: Material(
        color: blue.withValues(alpha: dark ? .19 : .12),
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: openUpdatePage,
          child: Container(
            height: compact ? 34 : 30,
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 9),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: blue.withValues(alpha: .35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ico(L.download, c: blue, size: 15),
                space(5),
                txt(
                  compact ? '更新' : 'v$version 可更新',
                  c: blue,
                  fs: 12,
                  bold: true,
                ),
                space(3),
                GestureDetector(
                  onTap: () {
                    updates.dismissed = true;
                    refresh();
                  },
                  child: ico(L.x, c: blue, size: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
