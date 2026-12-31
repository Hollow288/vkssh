import 'dart:io';
import 'dart:async';
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kSecondaryButton;
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart'
    show
        CellOffset,
        Terminal,
        TerminalKey,
        TerminalMouseButton,
        TerminalMouseButtonState,
        TerminalView,
        TerminalViewState;
import 'package:vkssh/main.dart';
import 'package:vkssh/engine.dart';

class Fixture extends Engine {
  int sid = 0;
  final pendingUpload = Completer<int>();
  bool desktop = true;
  @override
  bool get desktopWindow => desktop;
  @override
  bool get supportsFolderPicker => desktop;
  bool empty = false;
  int tick = 0, up = 0, down = 0;
  final writes = <String>[];
  final events = <String>[];
  final paths = <String>[];
  final previews = <String>[];
  List<String> remoteHistory = [];
  int historyRequests = 0;
  bool ftp = false;
  bool answered = false;
  int replies = 0;
  J? connectHost;
  @override
  void send(String op, [J args = const {}]) {
    if (op == 'connect' || op == 'close') events.add('$op-${args['sid']}');
    if (op == 'connect') {
      sid = args['sid'];
      ftp = args['kind'] == 'ftp';
      connectHost = args['host'];
    }
    if (op == 'sudoAnswer') {
      replies++;
      answered = args['value'] == 'one-time';
    }
    if (op == 'write') writes.add(args['text']);
  }

  @override
  Future<dynamic> request(String op, [J args = const {}]) async {
    if (op == 'upload') return pendingUpload.future;
    if (op == 'monitor') {
      final count = tick++;
      up += [
        300000,
        720000,
        520000,
        450000,
        1100000,
        420000,
        820000,
        910000,
        520000,
      ][count % 9];
      down += [
        980000,
        1120000,
        1760000,
        2240000,
        1200000,
        1480000,
        620000,
      ][count % 7];
      return 'cpu  ${100 + count * 100} 0 ${25 + count * 25} ${875 + count * 875} 0 0 0 0\n8388608 5354000 2097152 1572864\n104857600 34896609\n$up $down\nLinux 6.1.0-57-cloud-amd64 x86_64\n4\n${892800 + 3 * count}.5\n0.12 0.21 0.26\n 8.4 4572 nginx\n 2.8 6384 postgres\n 0.6 4802 sshd\n 0.2 22459 agent\n 0.1 0 rcu_preempt';
    }
    if (op == 'history') {
      historyRequests++;
      return [...remoteHistory];
    }
    if (op == 'preview') {
      previews.add(args['path']);
      return base64Encode(
        utf8.encode('# Deployment notes\n\nLast deployment successful.\n'),
      );
    }
    if (op == 'list') {
      paths.add(args['path']);
      if (empty) return <J>[];
      return [
        for (final name in [
          if (ftp) ...['.config', '.profile'],
          'config',
          'logs',
          'public',
          'README.md',
          'deploy.sh',
        ])
          <String, dynamic>{
            'name': name,
            'folder': !name.contains('.') || name == '.config',
            'mode': name.contains('.') && name != '.config' ? 33188 : 16877,
            'owner': 1000,
            'size': 1892,
            'time': 1773123345,
          },
      ];
    }
    throw StateError(op);
  }

  void output(String s) => event!({
    'event': 'data',
    'sid': sid,
    'bytes': base64Encode(utf8.encode(s)),
  });
}

class _SettingsEngine extends Engine {
  String? openedUrl;

  @override
  Future<bool> openUrl(String url) async {
    openedUrl = url;
    return true;
  }
}

class _AndroidUpdateFixture extends Fixture {
  @override
  bool get supportsAndroidUpdates => true;

  @override
  Future<bool> openUrl(String url) async => throw StateError(
    'Android update opened the release page instead of downloading the APK',
  );
}

class _ReleaseHttpOverrides extends HttpOverrides {}

Future<void> _openGeneralSettings(WidgetTester tester, Engine engine) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    DeskApp(
      engine: engine,
      seed: {
        'people': [blank('本地')],
        'ui': <String, dynamic>{},
      },
    ),
  );
  await tester.pumpAndSettle();
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.comma);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
  await tester.tap(find.text('通用'));
  await tester.pumpAndSettle();
}

class _RecordingMessenger extends BinaryMessenger {
  final sent = <MethodCall>[];
  static const _codec = JSONMethodCodec();

  @override
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    if (message != null) sent.add(_codec.decodeMethodCall(message));
    return null;
  }
}

Future<void> _doubleTapHost(
  WidgetTester tester,
  Finder card, {
  bool settle = true,
}) async {
  await tester.tap(card.first);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(card.first);
  await tester.pump(const Duration(milliseconds: 380));
  if (settle) await tester.pumpAndSettle();
}

Future<void> _editHost(
  WidgetTester tester,
  Finder card, {
  bool compact = false,
  bool settle = true,
}) async {
  TestGesture? mouse;
  if (!compact) {
    mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(card.first));
    await tester.pump();
  }
  final editBtn = find.descendant(
    of: card.first,
    matching: find.byTooltip('编辑主机'),
  );
  await tester.tap(
    editBtn.evaluate().isNotEmpty ? editBtn : find.byTooltip('编辑主机').first,
  );
  await mouse?.removePointer();
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('vkssh keeps legacy Windows profiles and prefers its own database', () {
    final tmp = Directory.systemTemp.createTempSync('vkssh-profile-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final current = '${tmp.path}\\vkssh';
    final legacy = '${tmp.path}\\SSH Desk';
    expect(windowsProfileDirectory(tmp.path), current);
    File('$legacy\\desk.sqlite').createSync(recursive: true);
    expect(windowsProfileDirectory(tmp.path), legacy);
    File('$current\\desk.sqlite').createSync(recursive: true);
    expect(windowsProfileDirectory(tmp.path), current);
  }, skip: !Platform.isWindows);
  test('0.4.0 palette schema', () {
    final old = jsonDecode(File('theme-example.json').readAsStringSync());
    expect(parsePalette(old)['ui']['green'], '#6CE1C9');
    old['ui']['green'] = 'url(file)';
    expect(() => parsePalette(old), throwsFormatException);
  });
  test('built-in themes follow schema and maintain legible contrast', () {
    Color parseHex(String hex) =>
        Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    final ids = <String>{};
    final names = <String>{};
    expect(builtinThemes.length, 8);
    for (final theme in builtinThemes) {
      expect(ids.add(theme.id), isTrue, reason: theme.id);
      expect(names.add(theme.name), isTrue, reason: theme.name);
      if (theme.palette.isEmpty) continue;
      final parsed = parsePalette(theme.palette);
      expect(parsed['name'], theme.name);
      expect(parsed['base'], theme.base);
      final uiMap = parsed['ui'] as Map<String, dynamic>;
      final ansiMap = parsed['ansi'] as Map<String, dynamic>;
      expect(
        contrast(parseHex(uiMap['ink']), parseHex(uiMap['paper'])),
        greaterThanOrEqualTo(7.0),
        reason: '${theme.id} ink/paper contrast',
      );
      expect(
        contrast(parseHex(uiMap['muted']), parseHex(uiMap['surface'])),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.id} muted/surface contrast',
      );
      expect(
        contrast(parseHex(uiMap['onaccent']), parseHex(uiMap['green'])),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.id} onaccent/green contrast',
      );
      expect(
        contrast(parseHex(ansiMap['foreground']), parseHex(uiMap['terminal'])),
        greaterThanOrEqualTo(7.0),
        reason: '${theme.id} terminal foreground/background contrast',
      );
    }
  });
  testWidgets('launch at login uses the Windows shortcut state', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var enabled = true;
    var rejectChange = false;
    messenger.setMockMethodCallHandler(platform, (call) async {
      switch (call.method) {
        case 'getLaunchAtLogin':
          return enabled;
        case 'setLaunchAtLogin':
          if (rejectChange) throw PlatformException(code: 'startup');
          enabled = call.arguments as bool;
          return enabled;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platform, null));

    await _openGeneralSettings(tester, _SettingsEngine());
    final toggle = find.byKey(const ValueKey('general-launch-at-login'));
    bool? displayedValue() => tester
        .widget<Semantics>(
          find.ancestor(of: toggle, matching: find.byType(Semantics)).first,
        )
        .properties
        .toggled;

    expect(displayedValue(), isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enabled, isFalse);
    expect(displayedValue(), isFalse);

    rejectChange = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(displayedValue(), isFalse);
    expect(find.textContaining('设置开机自启失败'), findsOneWidget);

    enabled = true;
    await tester.tap(find.text('外观与字体').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('通用'));
    await tester.pumpAndSettle();
    expect(displayedValue(), isTrue);
  }, skip: !Platform.isWindows);

  testWidgets('general settings opens GitHub and reports check failures', (
    tester,
  ) async {
    final engine = _SettingsEngine();
    await _openGeneralSettings(tester, engine);

    await tester.tap(find.byKey(const ValueKey('general-open-project')));
    expect(engine.openedUrl, 'https://github.com/Hollow288/vkssh');

    // Widget tests return HTTP 400 for network requests.
    await tester.tap(find.byKey(const ValueKey('general-check-update')));
    await tester.pumpAndSettle();
    expect(find.textContaining('当前版本 v$appVersion · 检查更新失败'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
  });

  testWidgets('built-in themes switch live in appearance settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DeskApp(
        engine: Fixture(),
        seed: {
          'people': [blank('本地')],
          'ui': <String, dynamic>{},
        },
      ),
    );
    await tester.pumpAndSettle();
    final desk = tester.state(find.byType(Desk)) as dynamic;
    desk.go(3);
    await tester.pumpAndSettle();

    for (final theme in builtinThemes) {
      expect(find.text(theme.name), findsOneWidget);
    }
    await tester.tap(find.text('东京夜'));
    await tester.pumpAndSettle();
    expect(desk.themeId, 'tokyo');
    expect(desk.dark, isTrue);
    expect(desk.black, const Color(0xff131520));

    await tester.tap(find.text('宣纸暖白'));
    await tester.pumpAndSettle();
    expect(desk.themeId, 'latte');
    expect(desk.dark, isFalse);
    expect(desk.black, const Color(0xfff4efe3));

    await tester.tap(find.text('晴岚靛白'));
    await tester.pumpAndSettle();
    expect(desk.themeId, 'indigo');
    expect(desk.dark, isFalse);
    expect(desk.black, const Color(0xffedf0f8));

    await tester.tap(find.text('琥珀暖炭'));
    await tester.pumpAndSettle();
    expect(desk.themeId, 'amber');
    expect(desk.dark, isTrue);
    expect(desk.black, const Color(0xff171412));

    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'appearance settings scrolls themes independently while keeping preview and font pinned',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = Fixture();
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [blank('本地')],
            'ui': <String, dynamic>{},
          },
        ),
      );
      await tester.pumpAndSettle();
      final desk = tester.state(find.byType(Desk)) as dynamic;
      desk.go(3);
      await tester.pumpAndSettle();

      final themeScroll = find.byKey(const ValueKey('appearance-theme-scroll'));
      final title = find.byKey(const ValueKey('settings-title'));
      final previewHeader = find.text('终端预览');
      final fontHeader = find.text('终端字体');
      final firstTheme = find.text(builtinThemes.first.name);

      expect(themeScroll, findsOneWidget);
      final titleBefore = tester.getTopLeft(title);
      final previewBefore = tester.getTopLeft(previewHeader);
      final fontBefore = tester.getTopLeft(fontHeader);
      final firstThemeBefore = tester.getTopLeft(firstTheme);

      await tester.drag(themeScroll, const Offset(0, -160));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(firstTheme).dy,
        lessThan(firstThemeBefore.dy - 40),
      );
      expect(tester.getTopLeft(title), titleBefore);
      expect(tester.getTopLeft(previewHeader), previewBefore);
      expect(tester.getTopLeft(fontHeader), fontBefore);

      await tester.tap(find.byTooltip('放大字号'));
      await tester.pumpAndSettle();
      expect(find.text('JetBrains Mono · 15 px'), findsOneWidget);

      // Narrow screen falls back to single-column scrolling cleanly.
      engine.desktop = false;
      tester.view.physicalSize = const Size(390, 720);
      await tester.pumpAndSettle();
      expect(themeScroll, findsNothing);
      expect(find.text('配色主题'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'command history merges remote history, live osc commands, dedup, search, refresh, and filters linked cd',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = Fixture()
        ..remoteHistory = ['git status', 'df -h', 'uname -a'];
      final host = <String, dynamic>{
        'id': 'h1',
        'name': 'prod',
        'ip': '10.0.0.1',
        'port': 22,
        'user': 'hollow',
        'auth': '密码',
        'secret': 'pw',
      };
      final profile = blank('本地')..['hosts'] = [host];
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      await tester.pumpAndSettle();
      final desk = tester.state(find.byType(Desk)) as dynamic;
      await _doubleTapHost(
        tester,
        find.byKey(const ValueKey('record-h1')),
        settle: false,
      );
      engine.event!({'event': 'ready', 'sid': engine.sid});
      engine.event!({
        'event': 'files',
        'home': '/home/hollow',
        'sid': engine.sid,
      });
      engine.event!({
        'event': 'history',
        'sid': engine.sid,
        'items': ['git status', 'df -h', 'uname -a'],
      });
      await tester.pumpAndSettle();

      await tester.tap(find.text('历史记录'));
      await tester.pumpAndSettle();
      expect(find.text('git status'), findsOneWidget);
      expect(find.text('df -h'), findsOneWidget);
      expect(find.text('uname -a'), findsOneWidget);

      // Simulate prompt ready and a locally typed command updating live.
      engine.output(
        '\x1b]777;desk;${base64Encode(utf8.encode("/home/hollow"))}\x07hollow@prod:~\$ \x1b]133;B\x07',
      );
      await tester.pump();
      final Session s = desk.active as Session;
      s.term.textInput('docker ps');
      s.term.keyInput(TerminalKey.enter);
      await tester.pump();
      expect(s.history.first, 'docker ps');
      expect(find.text('docker ps'), findsOneWidget);

      // OSC 777;hist captures real completed/edited command and deduplicates existing entries.
      engine.output(
        '\x1b]777;hist;${base64Encode(utf8.encode("systemctl status nginx"))}\x07'
        '\x1b]777;hist;${base64Encode(utf8.encode("df -h"))}\x07',
      );
      await tester.pump();
      expect(s.history, [
        'df -h',
        'systemctl status nginx',
        'docker ps',
        'git status',
        'uname -a',
      ]);

      // Linked directory cd is excluded from history (both local echo and OSC 777;hist).
      engine.output('\x1b]133;B\x07');
      await tester.pump();
      await tester.tap(find.text('文件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('config'));
      await tester.pump();
      const linkedCd = "cd -- '/home/hollow/config'";
      engine.output('\x1b]777;hist;${base64Encode(utf8.encode(linkedCd))}\x07');
      await tester.pump();
      expect(s.history.contains(linkedCd), isFalse);

      // Search filters history items cleanly.
      await tester.tap(find.text('历史记录'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('搜索历史'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(ValueKey('history-search-${s.id}')),
        'nginx',
      );
      await tester.pump();
      expect(find.text('systemctl status nginx'), findsOneWidget);
      expect(find.text('git status'), findsNothing);
      expect(find.text('1/5'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭搜索'));
      await tester.pumpAndSettle();

      // Manual refresh merges updated remote history while preserving session commands on top.
      engine.remoteHistory = [
        'tail -f /var/log/syslog',
        'df -h',
        'git status',
      ];
      await tester.tap(find.byTooltip('刷新历史'));
      await tester.pumpAndSettle();
      expect(engine.historyRequests, 1);
      expect(s.history, [
        'df -h',
        'systemctl status nginx',
        'docker ps',
        'tail -f /var/log/syslog',
        'git status',
      ]);

      await tester.pumpWidget(const SizedBox());
    },
  );
  test('release version comparison ignores the v prefix and suffix', () {
    final current = releaseVersionParts(appVersion)!;
    final newer = 'v${current[0]}.${current[1]}.${current[2] + 1}';
    expect(compareReleaseVersions(newer, appVersion), greaterThan(0));
    expect(compareReleaseVersions('0.6.0', 'v0.6.0'), 0);
    expect(compareReleaseVersions('0.5.9', appVersion), lessThan(0));
    expect(releaseVersionParts('v1.2.3-beta.1'), [1, 2, 3]);
    expect(releaseVersionParts('latest'), isNull);
  });
  test(
    'Windows updates use MSI only from the registered install directory',
    () {
      const installed = r'C:\Program Files\vkssh\app';
      expect(
        windowsReleasePackageName(
          'v0.7.3',
          executable: r'c:\program files\vkssh\app\vkssh.exe',
          installedDirectory: installed,
        ),
        'vkssh-Windows-x64-0.7.3.msi',
      );
      expect(
        windowsReleasePackageName(
          'v0.7.3',
          executable: r'C:\Program Files\vkssh\app-portable\vkssh.exe',
          installedDirectory: installed,
        ),
        'vkssh-Windows-x64-0.7.3.zip',
      );
      expect(
        windowsReleasePackageName(
          'v0.7.3',
          executable: r'D:\Portable Apps\vkssh.exe',
          installedDirectory: null,
        ),
        'vkssh-Windows-x64-0.7.3.zip',
      );
    },
  );
  test('Windows argument quoting preserves spaces, quotes, and backslashes', () {
    expect(quoteWindowsArgument(''), '""');
    expect(quoteWindowsArgument('powershell.exe'), 'powershell.exe');
    expect(
      quoteWindowsArgument(r'D:\Program Files\vkssh\app'),
      r'"D:\Program Files\vkssh\app"',
    );
    expect(
      quoteWindowsArgument(r'D:\Program Files\vkssh\'),
      r'"D:\Program Files\vkssh\\"',
    );
    expect(quoteWindowsArgument(r'a "b"\c'), r'"a \"b\"\c"');
  });
  test(
    'Windows hidden launcher runs PowerShell scripts with spaced arguments',
    () async {
      final work = Directory.systemTemp.createTempSync('vkssh-launcher-');
      final scriptDir = Directory('${work.path}\\dir with spaces')..createSync();
      final outFile = File('${work.path}\\result.txt');
      final script = File('${scriptDir.path}\\probe.ps1');
      script.writeAsStringSync(r'''
param([string] $InstallDir, [string] $TempPath, [string] $OutPath)
"installDir=$InstallDir" | Set-Content -LiteralPath $OutPath -Encoding UTF8
Remove-Item -LiteralPath $TempPath -Recurse -Force -ErrorAction SilentlyContinue
''');
      addTearDown(() {
        if (work.existsSync()) {
          work.deleteSync(recursive: true);
        }
      });
      final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final ps =
          '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
      final childPid = launchWindowsHiddenProcess(
        File(ps).existsSync() ? ps : 'powershell.exe',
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
          '-InstallDir',
          r'D:\Program Files\vkssh\app',
          '-TempPath',
          scriptDir.path,
          '-OutPath',
          outFile.path,
        ],
        workingDirectory: Directory.systemTemp.path,
      );
      expect(childPid, greaterThan(0));
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while ((!outFile.existsSync() || scriptDir.existsSync()) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(outFile.existsSync(), isTrue);
      expect(
        outFile.readAsStringSync().trim(),
        contains(r'installDir=D:\Program Files\vkssh\app'),
      );
      expect(scriptDir.existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );
  testWidgets('shows a centered newer release capsule in the top bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DeskApp(
        engine: Fixture(),
        seed: {
          'people': [blank('本地')],
          'ui': <String, dynamic>{},
        },
      ),
    );
    await tester.pumpAndSettle();
    final desk = tester.state(find.byType(Desk)) as dynamic;
    desk.updates.version = '0.6.1';
    desk.updates.url =
        'https://github.com/Hollow288/vkssh/releases/tag/v0.6.1';
    desk.refresh();
    await tester.pump();
    final button = find.byKey(const ValueKey('update-notice'));
    final icon = find.descendant(
      of: button,
      matching: find.byIcon(L.circleArrowUp),
    );
    final label = find.text('更新 v0.6.1');
    expect(button, findsOneWidget);
    expect(icon, findsOneWidget);
    expect(label, findsOneWidget);
    final buttonRect = tester.getRect(button);
    final contentRect = tester
        .getRect(icon)
        .expandToInclude(tester.getRect(label));
    expect((contentRect.center.dx - buttonRect.center.dx).abs(), lessThan(0.5));
    expect((contentRect.center.dy - buttonRect.center.dy).abs(), lessThan(1.0));

    desk.updates.downloading = true;
    desk.updates.progress = 0.65;
    desk.refresh();
    await tester.pump();
    expect(find.text('下载中 65%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Android update downloads before opening the installer and can retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final directory = Directory.systemTemp.createTempSync('vkssh-updater-test-');
    final apk = File('${directory.path}${Platform.pathSeparator}update.apk');
    final payload = utf8.encode('fixture APK');
    var requests = 0;
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests++;
        request.response.contentLength = payload.length;
        request.response.add(payload);
        await request.response.close();
      });
      return server;
    }))!;
    addTearDown(() async {
      await server.close(force: true);
      directory.deleteSync(recursive: true);
    });

    const channel = MethodChannel('dev.vkssh/android_update');
    final messenger = tester.binding.defaultBinaryMessenger;
    var installCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'downloadPath') return apk.path;
      if (call.method == 'install') {
        installCalls++;
        if (installCalls == 1) {
          throw PlatformException(code: 'install_permission', message: '需要安装权限');
        }
        return null;
      }
      throw MissingPluginException(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      DeskApp(
        engine: _AndroidUpdateFixture()..desktop = false,
        seed: {
          'people': [blank('本地')],
          'ui': <String, dynamic>{},
        },
      ),
    );
    await tester.pumpAndSettle();
    final desk = tester.state(find.byType(Desk)) as dynamic;
    desk.updates.version = '9.9.9';
    desk.updates.url = 'https://github.com/Hollow288/vkssh/releases/tag/v9.9.9';
    desk.updates.packageUrl = 'http://127.0.0.1:${server.port}/update.apk';
    desk.refresh();
    await tester.pump();

    Future<void> tapUpdate() async {
      final button = find.ancestor(
        of: find.byKey(const ValueKey('update-notice')),
        matching: find.byType(InkWell),
      );
      final onTap =
          tester.widget<InkWell>(button.first).onTap as Future<void> Function();
      await tester.runAsync(() async {
        await HttpOverrides.runWithHttpOverrides(onTap, _ReleaseHttpOverrides());
      });
      await tester.pumpAndSettle();
    }

    await tapUpdate();
    expect(installCalls, 1);
    expect(requests, 1);
    expect(apk.readAsBytesSync(), payload);
    expect(File('${apk.path}.part').existsSync(), isFalse);
    expect(find.text('更新失败 · 需要安装权限'), findsOneWidget);

    await tapUpdate();
    expect(installCalls, 2);
    expect(requests, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('keeps home cloud sync status beside the profile name on the left', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DeskApp(
        engine: Fixture(),
        seed: {
          'people': [blank('云端 · hollow')],
          'ui': <String, dynamic>{},
        },
      ),
    );
    await tester.pumpAndSettle();
    final desk = tester.state(find.byType(Desk)) as dynamic;
    desk.cloud.state = '已同步';
    desk.refresh();
    await tester.pump();

    final bar = find.byKey(const ValueKey('status-bar'));
    final profile = find.descendant(of: bar, matching: find.text('云端 · hollow'));
    final syncLabel = find.descendant(of: bar, matching: find.text('已同步'));
    final sessionCount = find.descendant(
      of: bar,
      matching: find.text('0 个 SSH 会话'),
    );
    expect(profile, findsOneWidget);
    expect(syncLabel, findsOneWidget);
    expect(sessionCount, findsOneWidget);

    final barRect = tester.getRect(bar);
    final profileRect = tester.getRect(profile);
    final syncRect = tester.getRect(syncLabel);
    final countRect = tester.getRect(sessionCount);
    expect(syncRect.left, greaterThan(profileRect.right));
    expect(syncRect.left - profileRect.right, lessThan(45));
    expect(syncRect.right, lessThan(barRect.center.dx));
    expect(countRect.left, greaterThan(barRect.center.dx));

    await tester.tap(syncLabel);
    await tester.pumpAndSettle();
    expect(desk.page, 4);
    await tester.pumpWidget(const SizedBox());
  });
  test('WindowsTextInputMessenger patches missing viewId and marked text rect', () async {
    const codec = JSONMethodCodec();
    final inner = _RecordingMessenger();
    final messenger = WindowsTextInputMessenger(inner, resolveViewId: () => 42);
    final ch = SystemChannels.textInput.name;

    await messenger.send(
      ch,
      codec.encodeMethodCall(
        const MethodCall('TextInput.setClient', [
          1,
          {'viewId': null, 'inputType': {'name': 'TextInputType.text'}},
        ]),
      ),
    );
    await messenger.send(
      ch,
      codec.encodeMethodCall(
        const MethodCall('TextInput.setEditableSizeAndTransform', {
          'width': -120.0,
          'height': 0.0,
          'transform': [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
        }),
      ),
    );
    await messenger.send(
      ch,
      codec.encodeMethodCall(
        const MethodCall('TextInput.setCaretRect', {
          'x': 310.0,
          'y': 120.0,
          'width': 8.0,
          'height': 18.0,
        }),
      ),
    );
    expect(inner.sent[0].method, 'TextInput.setClient');
    expect((inner.sent[0].arguments as List)[1]['viewId'], 42);
    expect(inner.sent[1].method, 'TextInput.setEditableSizeAndTransform');
    expect(inner.sent[1].arguments['width'], 1.0);
    expect(inner.sent[1].arguments['height'], 1.0);
    expect(
      inner.sent.any(
        (c) =>
            c.method == 'TextInput.setMarkedTextRect' &&
            c.arguments['x'] == 310.0 &&
            c.arguments['y'] == 120.0,
      ),
      isTrue,
    );

    // Clients that already provide viewId (such as EditableText) pass untouched.
    inner.sent.clear();
    await messenger.send(
      ch,
      codec.encodeMethodCall(
        const MethodCall('TextInput.setClient', [
          2,
          {'viewId': 7, 'inputType': {'name': 'TextInputType.text'}},
        ]),
      ),
    );
    await messenger.send(
      ch,
      codec.encodeMethodCall(
        const MethodCall('TextInput.setCaretRect', {
          'x': 10.0,
          'y': 20.0,
          'width': 2.0,
          'height': 14.0,
        }),
      ),
    );
    expect((inner.sent[0].arguments as List)[1]['viewId'], 7);
    expect(
      inner.sent.any((c) => c.method == 'TextInput.setMarkedTextRect'),
      isFalse,
    );
  });
  test('DeskMouseHandler emits standard XTerm wheel button IDs 64/65', () {
    final outputs = <String>[];
    final term = Terminal(mouseHandler: const DeskMouseHandler())
      ..onOutput = outputs.add;
    // Enable normal button+wheel tracking and SGR 1006 mode (like tmux mouse on).
    term.write('\x1b[?1000h\x1b[?1006h');
    expect(
      term.mouseInput(
        TerminalMouseButton.wheelUp,
        TerminalMouseButtonState.down,
        const CellOffset(10, 5),
      ),
      isTrue,
    );
    expect(
      term.mouseInput(
        TerminalMouseButton.wheelDown,
        TerminalMouseButtonState.down,
        const CellOffset(10, 5),
      ),
      isTrue,
    );
    expect(
      term.mouseInput(
        TerminalMouseButton.left,
        TerminalMouseButtonState.down,
        const CellOffset(10, 5),
      ),
      isTrue,
    );
    expect(
      term.mouseInput(
        TerminalMouseButton.left,
        TerminalMouseButtonState.up,
        const CellOffset(10, 5),
      ),
      isTrue,
    );
    expect(outputs, [
      '\x1b[<64;11;6M',
      '\x1b[<65;11;6M',
      '\x1b[<0;11;6M',
      '\x1b[<0;11;6m',
    ]);

    // Normal mode must report exact 1-based row (32 + y, not 32 + y + 1).
    outputs.clear();
    term.write('\x1b[?1006l');
    expect(
      term.mouseInput(
        TerminalMouseButton.wheelUp,
        TerminalMouseButtonState.down,
        const CellOffset(10, 5),
      ),
      isTrue,
    );
    expect(outputs, ['\x1b[M`+&']);
  });
  testWidgets(
    'Terminal mouse wheel sends SGR 64/65 with local coordinates in tmux',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = Fixture();
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'tmux-host',
        'id': 'tmux1',
        'ip': '192.0.2.40',
        'port': 22,
        'user': 'root',
        'auth': '密码',
        'secret': 'fixture',
        'proxy': 'direct',
      });
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      await tester.pumpAndSettle();
      await _doubleTapHost(tester, find.byKey(const ValueKey('record-tmux1')));
      engine.event!({'event': 'ready', 'sid': engine.sid});
      // Enter alt buffer + enable SGR mouse tracking (tmux set -g mouse on).
      engine.output('\x1b[?1049h\x1b[?1000h\x1b[?1006h');
      await tester.pumpAndSettle();

      final view = find.byType(TerminalView);
      final rect = tester.getRect(view);
      // Monitor sidebar is open on the left, so global x > 200 while local x is 16.
      expect(rect.left, greaterThan(200));
      final probe = rect.topLeft + const Offset(16, 20);
      engine.writes.clear();

      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: probe,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      expect(engine.writes, isNotEmpty);
      final upMatch = RegExp(r'^\x1b\[<64;(\d+);(\d+)M$').firstMatch(
        engine.writes.first,
      );
      expect(upMatch, isNotNull, reason: 'Got ${engine.writes}');
      // Local x=16 should map to a small column (< 10), not global x > 200.
      expect(int.parse(upMatch!.group(1)!), lessThan(10));
      expect(int.parse(upMatch.group(2)!), lessThan(5));

      engine.writes.clear();
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: probe,
          scrollDelta: const Offset(0, 100),
        ),
      );
      await tester.pump();
      expect(engine.writes, isNotEmpty);
      expect(engine.writes.first, matches(RegExp(r'^\x1b\[<65;\d+;\d+M$')));

      // Disable mouse mode in alt buffer -> wheel falls back to arrow keys.
      engine.output('\x1b[?1000l');
      await tester.pump();
      engine.writes.clear();
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: probe,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      expect(engine.writes, isNotEmpty);
      expect(engine.writes.first, '\x1b[A');

      // IME process key must never be swallowed by hardwareInput.
      engine.writes.clear();
      final termWidget = tester.widget<TerminalView>(view);
      final processResult = termWidget.onKeyEvent!(
        termWidget.focusNode!,
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyN,
          logicalKey: LogicalKeyboardKey.process,
          character: 'n',
          timeStamp: Duration.zero,
        ),
      );
      expect(processResult, KeyEventResult.ignored);
      expect(engine.writes, isEmpty);

      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Short tab close alignment, duplicate tab numbers, chart max height, SFTP spinner, and animated editor drawer',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = Fixture();
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'WAWO',
        'id': 'wawo1',
        'ip': '192.0.2.50',
        'port': 22,
        'user': 'root',
        'auth': '密码',
        'secret': 'fixture',
        'proxy': 'direct',
      });
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      await tester.pumpAndSettle();

      // 5. Host cards hide SSH/SFTP buttons, ignore single-click so double-click
      // never reflows the grid, reveal the edit button on hover, and slide-open
      // the editor drawer only when clicking the edit icon.
      final card = find.byKey(const ValueKey('record-wawo1'));
      final initialCardSize = tester.getSize(card);
      expect(find.byTooltip('SSH 连接'), findsNothing);
      expect(find.byTooltip('SFTP 连接'), findsNothing);
      expect(find.byTooltip('编辑主机'), findsNothing);

      // Single click on the host card must NOT open the editor drawer.
      await tester.tap(card);
      await tester.pump(const Duration(milliseconds: 350));
      final slot = find.byKey(const ValueKey('editor-drawer-slot'));
      expect(slot, findsNothing);

      // Hovering reveals the edit icon; clicking it opens the animated drawer.
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(card));
      await tester.pump();
      expect(find.byTooltip('编辑主机'), findsOneWidget);
      await tester.tap(find.byTooltip('编辑主机'));
      await mouse.removePointer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(slot, findsOneWidget);
      final midWidth = tester.getSize(slot).width;
      expect(midWidth, greaterThan(0));
      expect(midWidth, lessThan(336));
      expect(tester.getSize(card).width, closeTo(initialCardSize.width, 0.5));
      await tester.pumpAndSettle();
      expect(tester.getSize(slot).width, closeTo(336, 1));
      await tester.tap(find.byTooltip('关闭详情'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getSize(slot).width, lessThan(336));
      await tester.pumpAndSettle();
      expect(slot, findsNothing);

      // 1 & 2. Double-clicking a host opens the SSH tab directly:
      // close button is right-aligned in the tab, and traffic chart caps at <= 132px.
      await _doubleTapHost(tester, card);
      final sid1 = engine.sid;
      engine.event!({'event': 'ready', 'sid': sid1});
      await tester.pumpAndSettle();
      final closeBtn = find.byTooltip('关闭 WAWO');
      final tabMat = find
          .ancestor(of: closeBtn, matching: find.byType(Material))
          .first;
      final tabRect = tester.getRect(tabMat);
      final closeRect = tester.getRect(closeBtn);
      expect(tabRect.right - closeRect.right, lessThanOrEqualTo(8));

      final chartBox = find.byKey(const ValueKey('traffic-chart-box'));
      expect(chartBox, findsOneWidget);
      expect(tester.getSize(chartBox).height, lessThanOrEqualTo(132.5));

      // 3. Open the same host a second time -> labeled WAWO (1) and WAWO (2).
      await tester.tap(find.byKey(const ValueKey('open-hosts')));
      await tester.pumpAndSettle();
      await _doubleTapHost(tester, card);
      expect(find.text('WAWO (1)'), findsOneWidget);
      expect(find.text('WAWO (2)'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭 WAWO (1)'));
      await tester.pumpAndSettle();
      final tabs = find.byKey(const ValueKey('ssh-tabs'));
      expect(
        find.descendant(of: tabs, matching: find.text('WAWO')),
        findsOneWidget,
      );
      expect(find.text('WAWO (1)'), findsNothing);

      // 4. SFTP connecting banner renders spinner next to '<host> · 正在连接'.
      await tester.tap(find.byKey(const ValueKey('open-sftp')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WAWO').last);
      await tester.pump(const Duration(milliseconds: 100));
      final statusText = find.text('WAWO · 正在连接');
      final spinner = find.byKey(const ValueKey('sftp-connecting-spinner'));
      expect(statusText, findsOneWidget);
      expect(spinner, findsOneWidget);
      expect(
        tester.getRect(spinner).left,
        greaterThan(tester.getRect(statusText).right),
      );

      await tester.pumpWidget(const SizedBox());
    },
  );
  test('Traffic rate formatting and Y-axis ceiling scale cleanly', () {
    expect(formatTrafficRate(0), (value: '0.0', unit: 'KB/s', shortUnit: 'K'));
    expect(formatTrafficRate(2.5 / 1024), (
      value: '2.5',
      unit: 'KB/s',
      shortUnit: 'K',
    ));
    expect(formatTrafficRate(512 / 1024), (
      value: '512',
      unit: 'KB/s',
      shortUnit: 'K',
    ));
    expect(formatTrafficRate(1.25), (
      value: '1.25',
      unit: 'MB/s',
      shortUnit: 'M',
    ));
    expect(formatTrafficRate(24.6), (
      value: '24.6',
      unit: 'MB/s',
      shortUnit: 'M',
    ));
    expect(formatTrafficRate(2048), (
      value: '2.00',
      unit: 'GB/s',
      shortUnit: 'G',
    ));

    expect(formatTrafficTick(trafficCeiling(0)), '4 K');
    expect(formatTrafficTick(trafficCeiling(0) / 2), '2 K');
    expect(formatTrafficTick(trafficCeiling(6 / 1024)), '10 K');
    expect(formatTrafficTick(trafficCeiling(6 / 1024) / 2), '5 K');
    expect(formatTrafficTick(trafficCeiling(0.75)), '1 M');
    expect(formatTrafficTick(trafficCeiling(0.75) / 2), '0.5 M');
    expect(formatTrafficTick(trafficCeiling(1.4)), '2 M');
    expect(formatTrafficTick(trafficCeiling(1.4) / 2), '1 M');
    expect(formatTrafficTick(0), '0');

    final stats = ServerStats();
    expect(stats.showUp, isTrue);
    expect(stats.showDown, isTrue);
    stats.toggleTraffic(0);
    expect(stats.showUp, isFalse);
    expect(stats.showDown, isTrue);
    stats.toggleTraffic(1);
    expect(stats.showDown, isFalse);
    stats.toggleTraffic(0);
    expect(stats.showUp, isTrue);

    String sampleRaw(String memLine) =>
        'cpu  100 0 25 875 0 0 0 0\n$memLine\n104857600 34896609\n1000 2000\nLinux 6.1 x86_64\n4\n892800.5\n0.12 0.21 0.26\n 8.4 4572 nginx';

    stats.update(sampleRaw('8388608 5354000 2097152 1572864'), 12);
    expect(stats.hasSwap, isTrue);
    expect(stats.info[2], '0.5 / 2 GB');
    expect(stats.percent(2), '25%');
    expect(stats.load[2], closeTo(0.25, 1e-6));
    expect(stats.info[3], '33.28 / 100 GB');
    expect(stats.percent(3), '33%');

    stats.update(sampleRaw('8388608 5354000 524288 393216'), 12);
    expect(stats.hasSwap, isTrue);
    expect(stats.info[2], '128 / 512 MB');
    expect(stats.percent(2), '25%');

    stats.update(sampleRaw('8388608 5354000 1048576 1048576'), 12);
    expect(stats.hasSwap, isTrue);
    expect(stats.info[2], '0 / 1 GB');
    expect(stats.percent(2), '0%');

    stats.update(sampleRaw('8388608 5354000 0 0'), 12);
    expect(stats.hasSwap, isFalse);
    expect(stats.info[2], '未启用');
    expect(stats.percent(2), '—');
    expect(stats.load[2], 0);

    stats.update(sampleRaw('8388608 5354000'), 12);
    expect(stats.hasSwap, isFalse);
    expect(stats.info[2], '未启用');
    expect(stats.percent(2), '—');

    stats.update(sampleRaw('8388608 5354000 2097152 3000000'), 12);
    expect(stats.hasSwap, isTrue);
    expect(stats.load[2], 0);
    expect(stats.percent(2), '0%');
  });
  test('OS vector icons parse cleanly and aliases normalize', () {
    expect(normalizeOsId('Ubuntu'), 'ubuntu');
    expect(normalizeOsId('archlinux'), 'arch');
    expect(normalizeOsId('Darwin'), 'macos');
    expect(normalizeOsId('unknown-os'), isNull);
    expect(normalizeOsId(123), isNull);
    for (final spec in osSpecs.values) {
      final bounds = parseSvgPathData(spec.path).getBounds();
      // Skia Path.getBounds() returns the control-point hull, which can extend
      // a few units past the 24x24 viewBox on rotated conic/cubic arcs.
      expect(bounds.isEmpty, isFalse, reason: spec.id);
      expect(bounds.width, greaterThan(10), reason: spec.id);
      expect(bounds.height, greaterThan(10), reason: spec.id);
      expect(bounds.left, greaterThanOrEqualTo(-5), reason: spec.id);
      expect(bounds.top, greaterThanOrEqualTo(-5), reason: spec.id);
      expect(bounds.right, lessThanOrEqualTo(29), reason: spec.id);
      expect(bounds.bottom, lessThanOrEqualTo(29), reason: spec.id);
    }
  });
  setUpAll(() async {
    final fonts = {
      'Inter': 'assets/Inter.ttf',
      'MaterialIcons': 'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
      'Microsoft YaHei UI': 'C:/Windows/Fonts/msyh.ttc',
      'JetBrains Mono': 'assets/JetBrainsMono.ttf',
      'Fira Code': 'assets/FiraCode.ttf',
    };
    for (final f in fonts.entries) {
      if (!File(f.value).existsSync()) continue;
      await (FontLoader(f.key)..addFont(
            Future.value(ByteData.sublistView(File(f.value).readAsBytesSync())),
          ))
          .load();
    }
    for (final name in ['Lucide', 'LucideIcons']) {
      try {
        await (FontLoader('packages/lucide_icons_flutter/$name')..addFont(
              rootBundle.load(
                'packages/lucide_icons_flutter/assets/lucide.ttf',
              ),
            ))
            .load();
      } catch (_) {}
    }
  });
  testWidgets(
    'Auto-detected OS updates host icon and marks sync dirty only on change',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = Fixture();
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'node-1',
        'id': 'h1',
        'ip': '192.0.2.10',
        'port': 22,
        'user': 'root',
        'auth': '密码',
        'secret': 'fixture',
        'proxy': 'direct',
      });
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      Future<void> tap(Finder f, {bool settle = true}) async {
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 380));
        if (settle) await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('host-icon-h1-server')), findsOneWidget);
      await _doubleTapHost(tester, find.byKey(const ValueKey('record-h1')));
      engine.event!({'event': 'ready', 'sid': engine.sid});
      engine.event!({
        'event': 'os',
        'sid': engine.sid,
        'os': 'ubuntu',
        'label': 'Ubuntu 24.04 LTS',
      });
      await tester.pumpAndSettle();
      expect(profile['hosts'][0]['os'], 'ubuntu');
      expect(profile['sync']['dirty'], isTrue);
      await tap(find.byKey(const ValueKey('open-hosts')));
      expect(find.byKey(const ValueKey('host-icon-h1-ubuntu')), findsOneWidget);
      profile['sync']['dirty'] = false;
      engine.event!({
        'event': 'os',
        'sid': engine.sid,
        'os': 'ubuntu',
        'label': 'Ubuntu 24.04 LTS',
      });
      await tester.pumpAndSettle();
      expect(profile['sync']['dirty'], isFalse);
      await _editHost(tester, find.byKey(const ValueKey('record-h1')));
      engine.event!({
        'event': 'os',
        'sid': engine.sid,
        'os': 'debian',
        'label': 'Debian GNU/Linux 12',
      });
      await tester.pumpAndSettle();
      expect(profile['hosts'][0]['os'], 'debian');
      expect(profile['sync']['dirty'], isTrue);
      await tap(find.text('保存'));
      expect(profile['hosts'][0]['os'], 'debian');
      expect(find.byKey(const ValueKey('host-icon-h1-debian')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Terminal uses translucent selection/cursor and supports right-click paste',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bus =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var clip = 'echo hi\r\nwhoami';
      bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': clip};
        }
        return null;
      });
      addTearDown(
        () => bus.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      for (final mode in ['dark', 'light']) {
        final engine = Fixture();
        final profile = blank('本地');
        profile['hosts'].add(<String, dynamic>{
          'name': 'term-$mode',
          'id': 't-$mode',
          'ip': '192.0.2.20',
          'port': 22,
          'user': 'root',
          'auth': '密码',
          'secret': 'fixture',
          'proxy': 'direct',
        });
        await tester.pumpWidget(
          DeskApp(
            key: UniqueKey(),
            engine: engine,
            seed: {
              'people': [profile],
              'ui': <String, dynamic>{'theme': mode},
            },
          ),
        );
        await tester.pumpAndSettle();
        await _doubleTapHost(tester, find.byKey(ValueKey('record-t-$mode')));
        engine.event!({'event': 'ready', 'sid': engine.sid});
        engine.output('root@host:~# ');
        await tester.pumpAndSettle();
        final view = find.byType(TerminalView);
        final tv = tester.widget<TerminalView>(view);
        expect(tv.theme.selection.a, lessThan(0.6));
        expect(tv.theme.selection.a, greaterThan(0.15));
        expect(tv.theme.cursor.a, lessThan(0.7));
        expect(tv.theme.cursor.a, greaterThan(0.25));
        if (mode == 'dark') {
          tv.controller!.setSelection(
            tv.terminal.buffer.createAnchor(0, 0),
            tv.terminal.buffer.createAnchor(4, 0),
          );
          expect(tv.controller!.selection, isNotNull);
          await tester.tap(view, buttons: kSecondaryButton);
          await tester.pumpAndSettle();
          expect(find.text('确认粘贴多行内容'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('paste-guard-confirm')));
          await tester.pumpAndSettle();
          expect(tv.controller!.selection, isNull);
          expect(engine.writes, ['echo hi\rwhoami']);
          engine.writes.clear();
          clip = '';
          await tester.tap(view, buttons: kSecondaryButton);
          await tester.pumpAndSettle();
          expect(engine.writes, isEmpty);
        }
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
  testWidgets('Android keyboard Enter submits a command in a tmux pane', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final engine = Fixture()..desktop = false;
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Android tmux',
      'id': 'android-tmux',
      'ip': '192.0.2.90',
      'port': 22,
      'user': 'root',
      'auth': '密码',
      'secret': 'fixture',
      'proxy': 'direct',
    });
    await tester.pumpWidget(
      DeskApp(
        engine: engine,
        seed: {
          'people': [profile],
          'ui': <String, dynamic>{},
        },
      ),
    );
    await tester.pumpAndSettle();

    await _doubleTapHost(
      tester,
      find.byKey(const ValueKey('record-android-tmux')),
    );
    engine.event!({'event': 'ready', 'sid': engine.sid});
    engine.output('\x1b[?1049h');
    await tester.pumpAndSettle();

    final view = find.byType(TerminalView);
    final state = tester.state<TerminalViewState>(view);
    state.requestKeyboard();
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);

    // xterm seeds the compact keyboard buffer with two spaces for backspace.
    void commit(String text) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: '  $text',
          selection: TextSelection.collapsed(offset: 2 + text.length),
        ),
      );
    }

    commit('/clear');
    await tester.pump();
    expect(engine.writes, ['/clear']);
    commit('\n');
    await tester.pump();
    expect(engine.writes, ['/clear', '\r']);
    expect(
      tester.widget<TerminalView>(view).keyboardType,
      TextInputType.multiline,
    );

    commit('\r\n');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter, platform: 'android');
    expect(engine.writes, ['/clear', '\r', '\r', '\r', '\r']);

    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'android',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ, platform: 'android');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'android',
    );
    expect(engine.writes, ['\n']);

    final terminal = tester.widget<TerminalView>(view).terminal;
    engine.writes.clear();
    terminal.paste('\n');
    terminal.setBracketedPasteMode(true);
    terminal.paste('first\nsecond');
    expect(engine.writes, ['\n', '\x1b[200~first\nsecond\x1b[201~']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 400));
  });

  test('Mobile virtual modifier character transform works cleanly', () {
    expect(applyVirtualModifiers('c', ctrl: true, alt: false), '\x03');
    expect(applyVirtualModifiers(' ', ctrl: true, alt: false), '\x00');
    expect(applyVirtualModifiers('[', ctrl: true, alt: false), '\x1b');
    expect(applyVirtualModifiers('b', ctrl: false, alt: true), '\x1bb');
    expect(applyVirtualModifiers('c', ctrl: true, alt: true), '\x1b\x03');
    expect(
      applyVirtualModifiers('a', ctrl: false, alt: false, shift: true),
      'A',
    );
    expect(
      applyVirtualModifiers('/', ctrl: false, alt: false, shift: true),
      '?',
    );
    expect(
      applyVirtualModifiers('a', ctrl: false, alt: true, shift: true),
      '\x1bA',
    );
    expect(
      applyVirtualModifiers('\r', ctrl: false, alt: false, shift: true),
      '\x1b[13;2u',
    );
    expect(
      applyVirtualModifiers('\n', ctrl: false, alt: false, shift: true),
      '\x1b[13;2u',
    );
    expect(
      applyVirtualModifiers('\r', ctrl: false, alt: true, shift: false),
      '\x1b\r',
    );
    expect(
      applyVirtualModifiers('\t', ctrl: false, alt: false, shift: true),
      '\x1b[Z',
    );
    expect(
      applyVirtualModifiers('hello', ctrl: true, alt: false, shift: true),
      isNull,
    );
  });
  testWidgets(
    'Mobile terminal supports press-and-hold, sticky, and locked Ctrl/Alt/Shift',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = Fixture()..desktop = false;
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'mobile-ssh',
        'id': 'm1',
        'ip': '192.0.2.30',
        'port': 22,
        'user': 'root',
        'auth': '密码',
        'secret': 'fixture',
        'proxy': 'direct',
      });
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      await tester.pumpAndSettle();
      await _doubleTapHost(tester, find.byKey(const ValueKey('record-m1')));
      engine.event!({'event': 'ready', 'sid': engine.sid});
      engine.output('root@host:~# ');
      await tester.pumpAndSettle();

      final ctrlFinder = find.byKey(const ValueKey('mobile-key-ctrl'));
      final altFinder = find.byKey(const ValueKey('mobile-key-alt'));
      final shiftFinder = find.byKey(const ValueKey('mobile-key-shift'));
      final tv = tester.widget<TerminalView>(find.byType(TerminalView));
      expect(ctrlFinder, findsOneWidget);
      expect(altFinder, findsOneWidget);
      expect(shiftFinder, findsOneWidget);
      expect(find.byKey(const ValueKey('dock-panel')), findsNothing);

      // 1. Hold Ctrl while pressing Left arrow and typing 'c', then release Ctrl.
      final holdCtrl = await tester.startGesture(tester.getCenter(ctrlFinder));
      await tester.pump();
      await tester.tap(find.byTooltip('arrowLeft'));
      await tester.pump();
      tv.terminal.textInput('c');
      await tester.pump();
      await holdCtrl.up();
      await tester.pump();
      tv.terminal.textInput('c');
      await tester.pump();
      expect(engine.writes, ['\x1b[1;5D', '\x03', 'c']);
      engine.writes.clear();

      // 2. Quick tap Ctrl (one-shot sticky), then type 'd', then plain 'd'.
      await tester.tap(ctrlFinder);
      await tester.pump();
      tv.terminal.textInput('d');
      await tester.pump();
      tv.terminal.textInput('d');
      await tester.pump();
      expect(engine.writes, ['\x04', 'd']);
      engine.writes.clear();

      // 3. Long-press Ctrl to lock, send multiple Ctrl keys, then tap to unlock.
      final lockCtrl = await tester.startGesture(tester.getCenter(ctrlFinder));
      await tester.pump(const Duration(milliseconds: 500));
      await lockCtrl.up();
      await tester.pump();
      tv.terminal.textInput('a');
      tv.terminal.textInput('e');
      await tester.pump();
      await tester.tap(ctrlFinder);
      await tester.pump();
      tv.terminal.textInput('a');
      await tester.pump();
      expect(engine.writes, ['\x01', '\x05', 'a']);
      engine.writes.clear();

      // 4. Double-tap Ctrl locks it too; drag cancels hold without toggling.
      await tester.tap(ctrlFinder);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(ctrlFinder);
      await tester.pump();
      tv.terminal.textInput('b');
      tv.terminal.textInput('n');
      await tester.pump();
      expect(engine.writes, ['\x02', '\x0e']);
      engine.writes.clear();
      final dragCtrl = await tester.startGesture(tester.getCenter(ctrlFinder));
      await tester.pump();
      await dragCtrl.moveBy(const Offset(24, 0));
      await dragCtrl.up();
      await tester.pump();
      // Still locked after drag cancel, then tap unlocks.
      tv.terminal.textInput('w');
      await tester.pump();
      await tester.tap(ctrlFinder);
      await tester.pump();
      tv.terminal.textInput('w');
      await tester.pump();
      expect(engine.writes, ['\x17', 'w']);
      engine.writes.clear();

      // 5. Hold Alt while typing 'b', then release Alt.
      final holdAlt = await tester.startGesture(tester.getCenter(altFinder));
      await tester.pump();
      tv.terminal.textInput('b');
      await tester.pump();
      await holdAlt.up();
      await tester.pump();
      expect(engine.writes, ['\x1bb']);
      engine.writes.clear();

      // 6. Sticky Shift + Tab (Backtab) and Shift + Enter (CSI u), then plain keys.
      await tester.tap(shiftFinder);
      await tester.pump();
      await tester.tap(find.text('Tab'));
      await tester.pump();
      await tester.tap(find.text('Tab'));
      await tester.pump();
      await tester.tap(shiftFinder);
      await tester.pump();
      tv.terminal.keyInput(TerminalKey.enter);
      await tester.pump();
      tv.terminal.keyInput(TerminalKey.enter);
      await tester.pump();
      expect(engine.writes, ['\x1b[Z', '\t', '\x1b[13;2u', '\r']);
      engine.writes.clear();

      // 7. Hold Shift + Arrow/nav/text works both outside and inside tmux alt screen.
      final holdShift = await tester.startGesture(tester.getCenter(shiftFinder));
      await tester.pump();
      await tester.tap(find.byTooltip('arrowUp'));
      await tester.pump();
      await tester.tap(find.byTooltip('arrowLeft'));
      await tester.pump();
      tv.terminal.textInput('a');
      await tester.pump();
      await holdShift.up();
      await tester.pump();
      expect(engine.writes, ['\x1b[1;2A', '\x1b[1;2D', 'A']);
      engine.writes.clear();

      // 8. Ctrl + Shift combo and tmux alt-screen Shift + PgUp/PgDown/Tab.
      engine.output('\x1b[?1049h');
      await tester.pump();
      await tester.tap(ctrlFinder);
      await tester.tap(shiftFinder);
      await tester.pump();
      await tester.tap(find.byTooltip('arrowLeft'));
      await tester.pump();
      final lockShift = await tester.startGesture(tester.getCenter(shiftFinder));
      await tester.pump(const Duration(milliseconds: 500));
      await lockShift.up();
      await tester.pump();
      tv.terminal.keyInput(TerminalKey.pageUp);
      tv.terminal.keyInput(TerminalKey.pageDown);
      tv.terminal.keyInput(TerminalKey.tab);
      await tester.pump();
      await tester.tap(shiftFinder);
      await tester.pump();
      expect(engine.writes, ['\x1b[1;6D', '\x1b[5;2~', '\x1b[6;2~', '\x1b[Z']);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
  testWidgets('Windows keyboard, IME and focus after quick command', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final engine = Fixture();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Keyboard',
      'id': uid(),
      'ip': '127.0.0.1',
      'port': 22,
      'user': 'tester',
      'secret': 'fixture',
      'auth': '密码',
      'monitor': false,
    });
    await tester.pumpWidget(
      DeskApp(
        engine: engine,
        seed: {
          'people': [profile],
          'ui': <String, dynamic>{},
        },
      ),
    );
    Future<void> tap(Finder f) async {
      await tester.tap(f.first);
      await tester.pump(const Duration(milliseconds: 380));
      await tester.pumpAndSettle();
    }

    Future<void> key(LogicalKeyboardKey k, [String? char]) async {
      await tester.sendKeyEvent(k, platform: 'windows', character: char);
      await tester.pump();
    }

    await _doubleTapHost(
      tester,
      find.byKey(ValueKey("record-${profile['hosts'][0]['id']}")),
    );
    engine.event!({
      'event': 'fingerprint',
      'sid': engine.sid,
      'endpoint': 'fixture',
      'fp': 'fixture',
    });
    await tester.pumpAndSettle();
    await tap(find.text('信任并连接'));
    engine.event!({'event': 'ready', 'sid': engine.sid});
    engine.output('\x1b[?2004h\x1b]133;B\x07');
    await tester.pumpAndSettle();
    final view = find.byType(TerminalView);
    expect(
      tester.widget<TerminalView>(view).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    await key(LogicalKeyboardKey.keyP, 'p');
    expect(engine.writes, ['p']);
    await key(LogicalKeyboardKey.backspace);
    expect(engine.writes.last, anyOf('\b', '\x7f'));
    engine.writes.clear();
    await tap(find.text('快捷指令'));
    await tap(find.text('当前目录'));
    expect(engine.writes, ['pwd']);
    await key(LogicalKeyboardKey.space, ' ');
    await key(LogicalKeyboardKey.minus, '-');
    await key(LogicalKeyboardKey.keyP, 'P');
    await key(LogicalKeyboardKey.enter);
    expect(engine.writes.join(), 'pwd -P\r');
    await key(LogicalKeyboardKey.tab);
    expect(engine.writes.last, '\t');
    await key(LogicalKeyboardKey.arrowLeft);
    expect(engine.writes.last, '\x1b[D');
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await key(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    expect(engine.writes.last, '\x03');
    await tap(find.text('主机'));
    await tap(find.byType(TextFormField));
    engine.writes.clear();
    await key(LogicalKeyboardKey.keyX, 'x');
    expect(engine.writes, isEmpty);
    await tap(find.text('Keyboard'));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ni',
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump();
    await key(LogicalKeyboardKey.keyI, 'i');
    expect(engine.writes, isEmpty);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '你',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();
    expect(engine.writes, ['你']);
    final ts = tester.widget<TerminalView>(view).textStyle;
    expect(ts.fontFamily, 'JetBrains Mono');
    expect(ts.toTextStyle().fontWeight?.value, 450);
    expect(ts.toTextStyle(bold: true).fontWeight?.value, 650);
    expect(
      find.ancestor(
        of: find.text('全部指令'),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    await tap(find.text('系统检查'));
    expect(
      find.ancestor(
        of: find.text('全部指令'),
        matching: find.byType(InkWell),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('系统检查'),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    await tap(find.text('新建文件夹'));
    await tester.enterText(find.byType(TextFormField).last, '二级目录');
    await tap(find.text('保存'));
    expect(find.byType(TerminalView), findsOneWidget);
    await tap(find.text('二级目录'));
    await tap(find.text('新建指令'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), '测试命令');
    await tester.enterText(fields.last, 'echo desk');
    await tap(find.text('保存'));
    expect(find.byTooltip('填入终端'), findsNothing);
    engine.writes.clear();
    await tap(find.text('测试命令'));
    expect(engine.writes, ['echo desk']);
    engine.writes.clear();
    await tap(find.byTooltip('直接运行'));
    expect(engine.writes, ['echo desk', '\r']);
    await tap(find.text('全部指令'));
    expect(
      find.ancestor(
        of: find.text('全部指令'),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Snippet management confirms deletions and preserves unrelated items',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final profile = blank('本地');
      final items = profile['items'] as List;
      items.add(<String, dynamic>{
        'dir': true,
        'id': 'deep',
        'name': '子文件夹',
        'parent': 'sys',
      });
      items.add(<String, dynamic>{
        'cmd': 'test',
        'id': 'cmd',
        'name': '检查',
        'parent': 'deep',
      });
      await tester.pumpWidget(
        DeskApp(
          engine: Fixture(),
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      await tap(find.text('快捷指令'));
      await tap(find.byTooltip('编辑指令'));
      expect(find.text('指令详情'), findsOneWidget);
      await tap(find.byTooltip('删除文件夹'));
      await tap(find.text('取消'));
      expect(items.length, 6);
      await tap(find.byTooltip('删除文件夹'));
      await tap(find.text('删除全部'));
      expect(items.length, 1);
      expect(items.single['cmd'], 'pwd');
      expect(find.text('指令详情'), findsOneWidget);
      await tap(find.byTooltip('删除指令'));
      await tap(find.text('删除'));
      expect(items, isEmpty);
      expect(find.text('指令详情'), findsNothing);
      expect(find.text('当前文件夹为空'), findsOneWidget);
      expect(profile['sync']['dirty'], isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Window gestures only on empty space and size controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final calls = <String>[];
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(platform, null));
    await tester.pumpWidget(
      DeskApp(
        engine: Fixture(),
        seed: {
          'people': [blank('本地')],
          'ui': <String, dynamic>{},
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('最小化'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('最大化窗口'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(495, 21));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.tapAt(const Offset(495, 21));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('菜单'));
    await tester.pump();
    expect(find.text('退出').hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(485, 21), const Offset(70, 0));
    await tester.pumpAndSettle();
    expect(find.text('退出'), findsNothing);
    expect(calls, [
      'minimize',
      'toggleMaximize',
      'toggleMaximize',
      'dragWindow',
    ]);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Credentials, local default and direct exit',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final engine = Fixture();
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'work',
        'id': 'h1',
        'ip': '192.0.2.1',
        'port': 22,
        'user': 'test',
        'auth': '密码',
        'secret': 'ssh-fixture',
        'integrate': '',
        'proxy': 'direct',
      });
      final seed = <String, dynamic>{
        'people': [profile, blank('第二个配置')],
        'user': 0,
        'ui': <String, dynamic>{},
      };
      await tester.pumpWidget(DeskApp(engine: engine, seed: seed));
      Future<void> tap(Finder f, {bool settle = true}) async {
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 380));
        if (settle) await tester.pumpAndSettle();
      }

      final calls = <String>[];
      final bus =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final channel in [platform, SystemChannels.platform]) {
        bus.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
        addTearDown(() => bus.setMockMethodCallHandler(channel, null));
      }
      await _editHost(tester, find.byKey(const ValueKey('record-h1')));
      bool obscured() => tester
          .widgetList<EditableText>(find.byType(EditableText))
          .singleWhere((e) => e.controller.text == 'ssh-fixture')
          .obscureText;
      expect(obscured(), isTrue);
      await tap(find.byTooltip('显示密码'));
      expect(obscured(), isFalse);
      await tap(find.byTooltip('关闭详情'));
      await _editHost(tester, find.byKey(const ValueKey('record-h1')));
      expect(obscured(), isTrue);
      await tap(find.byKey(const ValueKey('host-more')));
      expect(find.text('终端目录集成'), findsNothing);
      final choice = find.byKey(const ValueKey('choice-elevate'));
      await tester.tap(choice);
      await tester.pump();
      expect(find.textContaining('RHEL').hitTestable(), findsOneWidget);
      await tester.dragFrom(const Offset(485, 21), const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(calls, contains('dragWindow'));
      expect(find.textContaining('RHEL'), findsNothing);
      await tap(choice);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.textContaining('RHEL'), findsNothing);
      await tap(choice);
      await tap(find.textContaining('Ubuntu'));
      expect(find.text('sudo 密码'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'one-time');
      await tap(find.text('保存'));
      expect(profile['hosts'][0]['sudoPassword'], 'one-time');
      expect(profile['hosts'][0]['integrate'], 'bash');
      profile['hosts'][0]['integrate'] = '';
      await _doubleTapHost(tester, find.byKey(const ValueKey('record-h1')));
      final ssh = engine.sid;
      expect(engine.connectHost!['integrate'], 'bash');
      expect(engine.connectHost!.containsKey('sudoPassword'), isFalse);
      engine.event!({'event': 'sudoPrompt', 'sid': ssh});
      engine.event!({'event': 'ready', 'sid': ssh});
      engine.event!({'event': 'files', 'home': '/home/test', 'sid': ssh});
      await tester.pumpAndSettle();
      expect(engine.replies, 0);
      await tap(find.text('test'));
      final input = find.byKey(const ValueKey('path-input-remote'));
      await tester.enterText(input, '/srv/data');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(engine.paths.last, '/srv/data');
      expect(engine.writes, isEmpty);
      await tap(find.byKey(const ValueKey('open-sftp')));
      await tap(find.text('work').last, settle: false);
      final ftp = engine.sid;
      expect(engine.connectHost!.containsKey('sudoPassword'), isFalse);
      engine.event!({'event': 'sudoPrompt', 'sid': ftp});
      engine.event!({'event': 'sudoPrompt', 'sid': ftp});
      await tester.pump(const Duration(milliseconds: 250));
      expect(engine.replies, 1);
      expect(engine.answered, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      engine.event!({
        'event': 'files',
        'home': '/root',
        'sudo': true,
        'sid': ftp,
      });
      await tester.pumpAndSettle();
      await tap(find.byTooltip('菜单'));
      await tap(find.text('账户与同步'));
      expect(find.byKey(const ValueKey('choice-profile')), findsNothing);
      expect(find.text('本地配置'), findsNothing);
      expect(find.text('本地加密备份'), findsNothing);
      expect(seed['user'], 0);
      expect(engine.events, ['connect-$ssh', 'connect-$ftp']);
      await tap(find.byKey(const ValueKey('open-hosts')));
      await _editHost(tester, find.byKey(const ValueKey('record-h1')));
      await tap(find.byKey(const ValueKey('host-more')));
      expect(find.byTooltip('显示sudo 密码'), findsOneWidget);
      await tap(choice);
      await tap(find.text('登录用户'));
      expect(find.byTooltip('显示sudo 密码'), findsNothing);
      await tap(find.text('保存'));
      expect(profile['hosts'][0].containsKey('sudoPassword'), isFalse);
      await tap(find.byTooltip('关闭窗口'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, contains('SystemNavigator.pop'));
      expect(engine.events, [
        'connect-$ssh',
        'connect-$ftp',
        'close-$ssh',
        'close-$ftp',
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'One pinned transfer page, no duplicate connections, safe switching',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final dir = Directory.systemTemp.createTempSync('desk-ftp-');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/sample.txt').writeAsStringSync('demo');
      final engine = Fixture()..staging = dir.path;
      final profile = blank('本地');
      for (final n in ['alpha', 'beta']) {
        profile['hosts'].add(<String, dynamic>{
          'name': n,
          'id': n,
          'ip': 'example.invalid',
          'port': 22,
          'user': 'test',
          'auth': '密码',
          'secret': 'fixture',
        });
      }
      await tester.pumpWidget(
        DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      Future<void> tap(Finder f, {bool settle = true}) async {
        await tester.tap(f);
        await tester.pump(const Duration(milliseconds: 380));
        if (settle) await tester.pumpAndSettle();
      }

      final home = find.byKey(const ValueKey('open-hosts'));
      final ftp = find.byKey(const ValueKey('open-sftp'));
      await tap(ftp);
      await tap(ftp);
      await tap(find.byKey(const ValueKey('sftp-left-pick-local')));
      await tap(find.text('alpha'), settle: false);
      final first = engine.sid;
      void ready() => engine.event!({
        'event': 'files',
        'home': '/home/test',
        'sid': engine.sid,
      });
      ready();
      await tester.pumpAndSettle();
      for (
        var i = 0;
        i < 20 && find.text('sample.txt').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byTooltip('上传 sample.txt'), findsNothing);
      await tester.tap(
        find.text('sample.txt'),
        kind: ui.PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(EntryMenuItem, '传输到右侧'));
      await tap(home);
      await tap(ftp);
      expect(engine.events, ['connect-$first']);
      expect(find.text('上传中'), findsOneWidget);
      engine.pendingUpload.complete(4);
      await tester.pumpAndSettle();
      await tap(home);
      await tap(ftp);
      expect(engine.sid, first);
      await tap(find.byTooltip('断开 SFTP'));
      await tap(find.text('beta'), settle: false);
      final second = engine.sid;
      expect(second, isNot(first));
      expect(engine.events, [
        'connect-$first',
        'close-$first',
        'connect-$second',
      ]);
      ready();
      await tester.pumpAndSettle();
      engine.event!({'event': 'closed', 'sid': first, 'reason': 'stale'});
      await tester.pumpAndSettle();
      expect(find.text('已完成'), findsOneWidget);
      expect(find.text('beta'), findsOneWidget);
      expect(find.byTooltip('关闭 beta'), findsNothing);
      await tap(find.byTooltip('断开 SFTP'));
      expect(engine.events.last, 'close-$second');
      expect(find.text('远程服务器'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Overflow tabs, wheel and arrows, fixed divider, desktop shortcuts',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final engine = Fixture();
      if (Platform.environment['DESK_SHOTS'] != null) {
        final disabled = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = disabled);
      }
      final screen = GlobalKey();
      final profile = blank('本地');
      for (final n in [
        'web-01',
        'db-sg-prod',
        'JP Tokyo',
        'staging',
        'us-west',
        'backup-01',
        'worker-02',
        'cache-hk',
        'dev-01',
        'web-02',
      ]) {
        profile['hosts'].add(<String, dynamic>{
          'name': n,
          'id': n,
          'ip': 'example.invalid',
          'port': 22,
          'user': 'test',
          'auth': '密码',
          'secret': 'fixture',
          'monitor': false,
        });
      }
      await tester.pumpWidget(
        RepaintBoundary(
          key: screen,
          child: DeskApp(
            engine: engine,
            seed: {
              'people': [profile],
              'ui': <String, dynamic>{'theme': 'light'},
            },
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
      }

      Future<void> shortcut(
        LogicalKeyboardKey key, {
        bool shift = false,
      }) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      final divider = find.byKey(const ValueKey('tab-divider'));
      final tabBar = find.byKey(const ValueKey('ssh-tabs'));
      final origin = tester.getCenter(divider);
      for (final h in profile['hosts']) {
        await tap(find.byTooltip('新建会话'));
        await tap(find.widgetWithText(MenuItemButton, h['name']));
        engine.event!({'event': 'ready', 'sid': engine.sid});
        await tester.pumpAndSettle();
      }
      engine.event!({
        'event': 'files',
        'home': '/home/test',
        'sid': engine.sid,
      });
      engine.output(
        'Linux web-02 6.1.0-57-cloud-amd64 x86_64\r\n\r\n\x1b[32mtest@web-02\x1b[0m:\x1b[34m~\x1b[0m\$ ls -F\r\n\x1b[34mconfig/   logs/   public/   \x1b[0mREADME.md   \x1b[32mdeploy.sh*\x1b[0m\r\n\x1b[32mtest@web-02\x1b[0m:\x1b[34m~\x1b[0m\$ ',
      );
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 3));
      }
      await tester.pump();
      expect(find.byTooltip('向左滚动标签'), findsOneWidget);
      expect(find.byKey(const ValueKey('monitor-rail')), findsOneWidget);
      expect(
        find
            .descendant(of: tabBar, matching: find.text('web-02'))
            .hitTestable(),
        findsOneWidget,
      );
      final scrollable = find.descendant(
        of: tabBar,
        matching: find.byType(Scrollable),
      );
      final pos = tester.state<ScrollableState>(scrollable).position;
      final end = pos.pixels;
      expect(end, greaterThan(350));
      if (Platform.environment['DESK_SHOTS'] != null) {
        await tester.runAsync(() async {
          final r =
              screen.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final img = await r.toImage(pixelRatio: 1);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/tabs-1100.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          img.dispose();
        });
      }
      Future<void> wheel(double dx, double dy) async {
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            position: tester.getCenter(tabBar),
            scrollDelta: Offset(dx, dy),
          ),
        );
        await tester.pumpAndSettle();
      }

      await wheel(0, -150);
      expect(pos.pixels, closeTo(end - 150, .1));
      await wheel(70, 0);
      expect(pos.pixels, closeTo(end - 80, .1));
      await tap(find.byTooltip('向左滚动标签'));
      expect(pos.pixels, lessThan(end - 230));
      await tap(find.byTooltip('向右滚动标签'));
      expect(pos.pixels, greaterThan(end - 230));
      final lastOffset = pos.pixels;
      final gesture = await tester.createGesture(
        kind: ui.PointerDeviceKind.trackpad,
      );
      await gesture.panZoomStart(tester.getCenter(tabBar));
      await gesture.panZoomUpdate(
        tester.getCenter(tabBar),
        pan: const Offset(0, 60),
      );
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      expect(pos.pixels, lessThan(lastOffset));
      await wheel(0, -3000);
      expect(pos.pixels, 0);
      expect(find.text('web-01').hitTestable(), findsOneWidget);
      expect(tester.getCenter(divider), origin);
      await tap(find.text('web-01'));
      await shortcut(LogicalKeyboardKey.digit2);
      expect(find.text('远程服务器'), findsOneWidget);
      await shortcut(LogicalKeyboardKey.digit1);
      expect(find.byKey(const ValueKey('record-web-01')), findsOneWidget);
      await shortcut(LogicalKeyboardKey.comma);
      expect(find.text('账户与同步'), findsWidgets);
      await shortcut(LogicalKeyboardKey.keyN, shift: true);
      expect(find.byTooltip('关闭详情'), findsOneWidget);
      expect(engine.writes, isEmpty);
      await tap(find.byTooltip('关闭详情'));
      for (final h in (profile['hosts'] as List).take(8)) {
        await tap(find.byTooltip('关闭 ${h['name']}'));
      }
      expect(find.byTooltip('向右滚动标签'), findsNothing);
      expect(tester.getCenter(divider), origin);
      await tester.pumpWidget(const SizedBox());
      debugDisableShadows = true;
    },
  );
  for (final size in [
    const Size(1534, 817),
    const Size(1377, 681),
    const Size(960, 620),
    const Size(1264, 681),
    const Size(1280, 720),
    const Size(390, 844),
    const Size(320, 568),
    const Size(844, 390),
    const Size(820, 680),
  ]) {
    testWidgets('vkssh $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      if (Platform.environment['DESK_SHOTS'] != null) {
        final disabled = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = disabled);
      }
      final screen = GlobalKey();
      final temp = Directory.systemTemp.createTempSync('desk-views-');
      addTearDown(() => temp.deleteSync(recursive: true));
      Directory('${temp.path}/backups').createSync();
      File('${temp.path}/.editorconfig').writeAsStringSync('root = true');
      File('${temp.path}/notes.txt').writeAsStringSync('example');
      final engine = Fixture()
        ..staging = temp.path
        ..desktop = size.width >= 760 && size.height >= 520;
      final light =
          size.width == 1534 ||
          size.width == 1264 ||
          size.width == 820 ||
          size.width == 1377 ||
          size.width == 960;
      final name = light ? 'Tokyo Edge JPCR-Zero' : 'hk-web-01';
      final profile = blank('本地');
      for (final h in [
        (name, '203.0.113.24', '生产环境'),
        ('sg-db-01', '198.51.100.18', '生产环境'),
        ('staging', '192.0.2.36', '测试环境'),
      ]) {
        profile['hosts'].add({
          'name': h.$1,
          'ip': h.$2,
          'group': h.$3,
          'user': 'hollow',
          'id': uid(),
          'port': 22,
          'proxy': 'direct',
          'auth': '密码',
          'secret': 'temporary fixture',
          'monitor': false,
          'integrate': 'bash',
          'elevate': h.$1 == name ? '/usr/lib/openssh/sftp-server' : '',
        });
      }
      await tester.pumpWidget(
        RepaintBoundary(
          key: screen,
          child: DeskApp(
            engine: engine,
            seed: {
              'people': [profile, blank('个人服务器'), blank('开发环境')],
              'ui': <String, dynamic>{'theme': light ? 'light' : 'dark'},
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> shot(String label) async {
        expect(tester.takeException(), isNull);
        if (Platform.environment['DESK_SHOTS'] == null) return;
        await tester.runAsync(() async {
          final r =
              screen.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final img = await r.toImage(pixelRatio: 1);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/$label-${size.width.toInt()}.png',
          ).writeAsBytes(png!.buffer.asUint8List());
        });
      }

      Future<void> tap(Finder f, {bool settle = true}) async {
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 380));
        if (settle) await tester.pumpAndSettle();
      }

      Future<void> checkFileMenu(
        Finder file,
        String label, {
        int expectedItems = 5,
      }) async {
        final row = find
            .ancestor(of: file, matching: find.byType(Material))
            .first;
        final original = tester.widget<Material>(row).color;
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        final location = tester.getCenter(file);
        await mouse.addPointer(location: location);
        await mouse.down(location);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(tester.widget<Material>(row).color, isNot(original));
        final items = find.byType(EntryMenuItem, skipOffstage: false);
        expect(items, findsNWidgets(expectedItems));
        // Context menus open to the right of the pointer when there is room.
        expect(tester.getRect(items.first).left, greaterThan(location.dx));
        expect(tester.getSize(items.first).height, lessThanOrEqualTo(34));
        final rename = find.widgetWithText(EntryMenuItem, '重命名');
        await mouse.moveTo(tester.getCenter(rename));
        await tester.pumpAndSettle();
        await shot(label);
        await mouse.removePointer();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(items, findsNothing);
        expect(tester.widget<Material>(row).color, original);
      }

      final firstCard = find.byKey(
        ValueKey("record-${profile['hosts'][0]['id']}"),
      );
      final initialSize = tester.getSize(firstCard);
      expect(
        find.byTooltip('关闭窗口'),
        engine.desktop ? findsOneWidget : findsNothing,
      );
      await shot('hosts');
      await _editHost(
        tester,
        firstCard,
        compact: size.width < 761 || (size.width <= 1024 && size.height < 520),
      );
      await shot('edit');
      if (engine.desktop) {
        expect(tester.getSize(firstCard), initialSize);
      }
      expect(find.text('连接 SFTP'), findsNothing);
      expect(find.text('独立 SFTP 身份'), findsNothing);
      final more = find.byKey(const ValueKey('host-more'));
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await shot('more');
      await tap(more);
      expect(find.text('Linux 资源监控'), findsNothing);
      expect(find.text('独立 SFTP 身份'), findsOneWidget);
      await shot('advanced');
      final choice = find.byKey(const ValueKey('choice-elevate'));
      expect(tester.getSize(choice).height, engine.desktop ? 36 : 42);
      await tap(choice);
      expect(find.text('登录用户'), findsOneWidget);
      await shot('choices');
      await tap(find.text('登录用户'));
      await tap(find.text('收起设置'));
      expect(find.text('独立 SFTP 身份'), findsNothing);
      await tap(find.byTooltip('关闭详情'));
      await tap(find.byTooltip('菜单'));
      await shot('menu');
      await tap(find.text('设置'));
      await shot('settings');
      await tap(find.text('账户与同步'));
      await shot('vault');
      await tap(find.text('主机'));
      await tap(find.text('快捷指令'));
      await shot('snippets');
      expect(find.byTooltip('删除指令'), findsOneWidget);
      expect(find.byTooltip('删除文件夹'), findsOneWidget);
      await tap(find.text('系统检查'));
      await tap(find.text('新建指令'));
      await shot('snip');
      await tap(find.byTooltip('关闭详情'));
      await tap(find.text('SFTP'));
      await tap(find.byKey(const ValueKey('sftp-left-pick-local')));
      expect(find.text('sudo → root'), findsOneWidget);
      for (
        int retry = 0;
        retry < 30 && find.text('backups').evaluate().isEmpty;
        retry++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      expect(find.text('backups'), findsOneWidget);
      await shot('sftp');
      if (size.width == 390 || size.width == 1377) {
        await tap(find.byKey(const ValueKey('path-bar-local')));
        final localPath = find.byKey(const ValueKey('path-input-local'));
        expect(tester.widget<TextField>(localPath).controller!.text, temp.path);
        expect(find.byType(AlertDialog), findsNothing);
        if (size.width == 390) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 265);
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(localPath).focusNode!.hasFocus,
            isTrue,
          );
        }
        if (size.width == 1377) {
          await tester.enterText(localPath, r'C:\Apps');
          await tester.pump();
          await shot('local-path');
        }
        await tester.enterText(localPath, 'backups');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        tester.view.resetViewInsets();
        for (
          int i = 0;
          i < 30 && find.text('notes.txt').evaluate().isNotEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.text('notes.txt'), findsNothing);
        await tap(find.text('backups'));
        expect(
          tester.widget<TextField>(localPath).controller!.text,
          endsWith('backups'),
        );
        await tester.enterText(localPath, temp.path);
        await tap(find.byTooltip('打开路径'));
        for (
          int i = 0;
          i < 30 && find.text('notes.txt').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump();
        }
        expect(find.text('notes.txt'), findsOneWidget);
      }
      expect(find.byTooltip('断开本地'), findsOneWidget);
      if (size.height < 650) await tap(find.byTooltip('展开传输记录'));
      expect(find.text('暂无传输记录'), findsOneWidget);
      await tap(find.byTooltip('收起传输记录'));
      expect(find.text('暂无传输记录'), findsNothing);
      if (size.height >= 650) await tap(find.byTooltip('展开传输记录'));
      await tester.enterText(find.byType(TextFormField).first, '203.0.113');
      await tester.pumpAndSettle();
      expect(find.text('sg-db-01'), findsNothing);
      if (size.width <= 390) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 265);
        await tester.pump();
        expect(tester.testTextInput.hasAnyClients, isTrue);
        await shot('sftp-search');
        tester.view.resetViewInsets();
        await tester.pump();
      }
      await tap(find.text(name), settle: false);
      if (size.width == 1280 || size.width == 390) {
        engine.event!({'event': 'sudoPrompt', 'sid': engine.sid});
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('sudo 密码（仅本次）'), findsOneWidget);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText).last)
              .obscureText,
          isTrue,
        );
        await shot('sudo');
        await tester.enterText(find.byType(TextFormField).last, 'one-time');
        await tap(find.text('确认'), settle: false);
        expect(engine.answered, isTrue);
        expect(jsonEncode(profile), isNot(contains('one-time')));
      }
      engine.event!({
        'event': 'files',
        'home': '/root',
        'sudo': true,
        'sid': engine.sid,
      });
      await tester.pumpAndSettle();
      expect(find.text('hollow → root (sudo)'), findsOneWidget);
      expect(engine.paths.last, '/root');
      await shot('connected');
      if (size.width == 1377 || size.width == 390 || size.width == 1280) {
        final remotePath = find.byKey(const ValueKey('path-input-remote'));
        await tap(find.text('root'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          tester.widget<TextField>(remotePath).controller!.selection,
          const TextSelection(baseOffset: 0, extentOffset: 5),
        );
        if (size.width == 390) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 265);
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(remotePath).focusNode!.hasFocus,
            isTrue,
          );
        }
        await tester.enterText(remotePath, '/srv/www');
        await tester.pump();
        await shot('path');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(engine.paths.last, '/srv/www');
        await tap(find.text('www'));
        await tester.enterText(remotePath, '/tmp');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(remotePath, findsNothing);
        expect(engine.paths.last, '/srv/www');
        await tap(find.text('www'));
        await tester.enterText(remotePath, '~');
        await tap(find.byTooltip('打开路径'));
        expect(engine.paths.last, '/root');
      }
      if (size.width > 1100 || size.width == 390) {
        Future<void> doubleTap(Finder f) async {
          await tester.tap(f.first);
          await tester.pump(const Duration(milliseconds: 90));
          await tester.tap(f.first);
          await tester.pumpAndSettle();
        }

        if (size.width == 390) await tap(find.byTooltip('收起传输记录'));
        expect(find.text('.config'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('.config')).style!.color,
          isNot(tester.widget<Text>(find.text('config')).style!.color),
        );
        await tap(find.byTooltip('选择 .config'));
        expect(find.textContaining('已选 1'), findsOneWidget);
        await tap(find.text('config'));
        expect(find.textContaining('已选 2'), findsOneWidget);
        expect(engine.paths.last, '/root');
        await tap(find.byTooltip('不显示隐藏文件').last);
        expect(find.text('.config'), findsNothing);
        expect(find.textContaining('已选 1'), findsOneWidget);
        await tap(find.byTooltip('显示隐藏文件'));
        await tap(find.byTooltip('全选').last);
        expect(find.textContaining('已选 7'), findsOneWidget);
        await tap(find.byTooltip('全选').last);
        expect(find.textContaining('已选'), findsNothing);
        await doubleTap(find.text('config'));
        expect(engine.paths.last, '/root/config');
        await tap(find.byTooltip('选择 logs'));
        await tap(find.byTooltip('选择 .config'));
        if (size.width > 1100) {
          final where = tester.getCenter(find.text('root'));
          final mouse = await tester.createGesture(
            kind: ui.PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(where);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 235));
          expect(tester.getCenter(find.text('root')), where);
          await shot('hover');
          await mouse.removePointer();
        } else {
          await shot('selected');
        }
        await tap(find.text('root'));
        expect(engine.paths.last, '/root');
        expect(find.textContaining('已选'), findsNothing);
        final file = find.text('README.md');
        if (size.width == 390) {
          await tester.drag(find.text('logs'), const Offset(0, -130));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(file);
        await tester.pumpAndSettle();
        await tap(file);
        expect(engine.previews, isEmpty);
        if (size.width > 1100) {
          for (final action in ['查看', '下载', '重命名', '删除']) {
            expect(find.byTooltip('$action README.md'), findsNothing);
          }
          await checkFileMenu(file, 'sftp-file-menu', expectedItems: 6);
          expect(find.textContaining('已选 1'), findsOneWidget);
        }
        await doubleTap(file);
        expect(engine.previews, ['/root/README.md']);
        expect(find.textContaining('Deployment notes'), findsOneWidget);
        await shot('preview');
        await tap(find.byTooltip('关闭预览'));
      }
      if (size.width > 1100) {
        expect(find.text('切换主机'), findsNothing);
        expect(find.byTooltip('关闭 $name'), findsNothing);
        final id = engine.sid;
        await tap(find.byKey(const ValueKey('open-hosts')));
        await tap(find.byKey(const ValueKey('open-sftp')));
        expect(engine.sid, id);
        expect(engine.events, ['connect-$id']);
        expect(find.text('hollow → root (sudo)'), findsOneWidget);
        await tap(find.byTooltip('断开 SFTP'));
        expect(engine.events, ['connect-$id', 'close-$id']);
        expect(find.text('远程服务器'), findsOneWidget);
      }
      if (find.text('主机').evaluate().isEmpty) {
        await tap(find.byTooltip('菜单'));
      }
      await tap(find.text('主机'));
      await _doubleTapHost(tester, firstCard);
      engine.event!({'event': 'ready', 'sid': engine.sid});
      engine.event!({
        'event': 'files',
        'home': '/home/hollow',
        'sid': engine.sid,
      });
      await tester.pump();
      if (light) {
        engine.empty = true;
        engine.output(
          '\x1b]777;desk;${base64Encode(utf8.encode("/home/demo"))}\x07demo@jpcr-zero:~\$ \x1b]133;B\x07',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await shot('reference');
        expect(find.text('空目录'), findsOneWidget);
        engine.empty = false;
        engine.output('\x1b[2J\x1b[H');
      }
      const prompt = '\x1b[32mhollow@hk-web-01\x1b[0m:\x1b[34m~/src\x1b[0m\$ ';
      engine.output(
        'Linux hk-web-01 6.8.0 x86_64\r\n\r\n${prompt}ls -F\r\n\x1b[34mconfig/   logs/   public/   \x1b[0mREADME.md   \x1b[32mdeploy.sh*\x1b[0m\r\n${prompt}pwd\r\n/home/hollow/src\r\n',
      );
      engine.output(
        '\x1b]777;desk;${base64Encode(utf8.encode("/home/hollow/src"))}\x07$prompt\x1b]133;B\x07',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(engine.paths.last, '/home/hollow/src');
      for (int tick = 0; tick < 21; tick++) {
        await tester.pump(const Duration(seconds: 3));
      }
      await tester.pump();
      await shot('terminal');
      if (size.width > 1100) {
        final file = find.text('README.md');
        await tester.ensureVisible(file);
        await tester.pumpAndSettle();
        await checkFileMenu(file, 'ssh-file-menu');
        await tester.tap(file);
        await tester.pump(const Duration(milliseconds: 90));
        await tester.tap(file);
        await tester.pumpAndSettle();
        expect(engine.previews.last, '/home/hollow/src/README.md');
        expect(find.textContaining('已复制文件路径'), findsNothing);
        await tap(find.byTooltip('关闭预览'));
        await tester.ensureVisible(find.text('config'));
        await tester.pumpAndSettle();
      }
      if (!engine.desktop) {
        expect(find.byKey(const ValueKey('dock-panel')), findsNothing);
        expect(find.byTooltip('监控'), findsOneWidget);
        expect(find.byTooltip('文件面板'), findsOneWidget);
        expect(find.byKey(const ValueKey('mobile-key-shift')), findsOneWidget);
        expect(find.text('33%'), findsNothing);
      }
      if (size.width == 320 || size.width == 390) {
        await tap(find.byTooltip('监控'));
        expect(find.text('Swap'), findsOneWidget);
        expect(find.text('0.5 / 2 GB'), findsOneWidget);
        expect(find.text('60 秒前'), findsNothing);
        expect(find.text('现在'), findsNothing);
        Navigator.of(tester.element(find.text('Swap'))).pop();
        await tester.pumpAndSettle();

        await tap(find.byTooltip('文件面板'));
        expect(find.byKey(const ValueKey('dock-panel')), findsOneWidget);
        await tap(find.text('src'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 265);
        await tester.pumpAndSettle();
        final remotePath = find.byKey(const ValueKey('path-input-remote'));
        expect(
          tester.widget<TextField>(remotePath).focusNode!.hasFocus,
          isTrue,
        );
        await tester.enterText(remotePath, '/etc');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(engine.paths.last, '/home/hollow/src');
      }
      if (engine.desktop) {
        final rail = find.byKey(const ValueKey('monitor-rail'));
        expect(
          find.descendant(of: rail, matching: find.byType(Scrollable)),
          findsNothing,
        );
        expect(
          find.descendant(of: rail, matching: find.text('Swap')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: rail, matching: find.text('0.5 / 2 GB')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: rail, matching: find.text('60 秒前')),
          findsNothing,
        );
        expect(
          find.descendant(of: rail, matching: find.text('现在')),
          findsNothing,
        );
        final last = find.text('rcu_preempt');
        expect(
          tester.getBottomLeft(last).dy,
          lessThan(tester.getBottomLeft(rail).dy),
        );
        final before = tester.getTopLeft(last);
        await tester.drag(rail, const Offset(0, -95));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(last), before);
      }
      if (size.height > 400) {
        await tap(
          size.width < 370 ? find.byTooltip('快捷指令') : find.text('快捷指令'),
        );
        expect(find.text('系统检查'), findsOneWidget);
        expect(find.text('2 项'), findsOneWidget);
        expect(find.text('df -h'), findsNothing);
        await shot('commands');
        await tap(find.text('系统检查'));
        expect(find.text('df -h'), findsOneWidget);
        await tap(find.byTooltip('上一级'));
        await tap(size.width < 370 ? find.byTooltip('文件') : find.text('文件'));
      }
      if (size.width > 1100) {
        expect(find.text('平均负载'), findsOneWidget);
        expect(find.text('所有者'), findsOneWidget);
        expect(find.text('drwxr-xr-x'), findsWidgets);
        await tap(find.byTooltip('搜索文件'));
        await tester.enterText(
          find.byType(TextFormField).first,
          'not-in-folder',
        );
        await tester.pump();
        expect(find.text('未找到匹配的文件'), findsOneWidget);
        await tap(find.byTooltip('关闭搜索'));
        await tap(find.byTooltip('按大小排序'));
        expect(find.byTooltip('收起面板'), findsNothing);
        expect(find.byTooltip('展开面板'), findsNothing);
        final dockPanel = find.byKey(const ValueKey('dock-panel'));
        final resizeHandle = find.byKey(const ValueKey('dock-resize-handle'));
        final termPadding = find.byKey(const ValueKey('terminal-padding'));
        expect(dockPanel, findsOneWidget);
        expect(resizeHandle, findsOneWidget);
        final defaultDockHeight = tester.getSize(dockPanel).height;
        final expandedTermHeight = tester.getSize(termPadding).height;
        await tester.drag(resizeHandle, const Offset(0, -60));
        await tester.pumpAndSettle();
        final resizedDockHeight = tester.getSize(dockPanel).height;
        expect(resizedDockHeight, greaterThan(defaultDockHeight + 20));
        await tap(find.byTooltip('收起下方面板'));
        expect(dockPanel, findsNothing);
        expect(resizeHandle, findsNothing);
        expect(find.byTooltip('最大化面板'), findsNothing);
        expect(find.text('快捷指令'), findsNothing);
        expect(find.text('历史记录'), findsNothing);
        expect(
          tester.getSize(termPadding).height,
          greaterThan(expandedTermHeight + defaultDockHeight - 10),
        );
        await tap(find.byTooltip('展开下方面板'));
        expect(dockPanel, findsOneWidget);
        expect(resizeHandle, findsOneWidget);
        expect(tester.getSize(dockPanel).height, resizedDockHeight);
        await tester.tap(resizeHandle);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(resizeHandle);
        await tester.pumpAndSettle();
        expect(tester.getSize(dockPanel).height, defaultDockHeight);
        await tap(find.byTooltip('最大化面板'));
        expect(resizeHandle, findsNothing);
        await tap(find.byTooltip('还原面板'));
        expect(resizeHandle, findsOneWidget);
        await tap(find.byTooltip('专注模式'));
        expect(find.text('平均负载'), findsNothing);
        expect(dockPanel, findsNothing);
        await tap(find.byTooltip('退出专注模式'));
        expect(dockPanel, findsOneWidget);
        await tester.tap(find.byTooltip('按内存排序'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('traffic-toggle-0')));
        await tester.pumpAndSettle();
        expect(find.byTooltip('点击显示上传曲线'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('traffic-toggle-0')));
        await tester.pumpAndSettle();
        expect(find.byTooltip('点击隐藏上传曲线'), findsOneWidget);
      }
      if (size.width <= 390) {
        final dockPanel = find.byKey(const ValueKey('dock-panel'));
        expect(dockPanel, findsOneWidget);
        expect(find.byTooltip('收起面板'), findsNothing);
        expect(find.byTooltip('展开面板'), findsNothing);
        await tap(find.byTooltip('文件面板'));
        expect(dockPanel, findsNothing);
        await tap(find.byTooltip('文件面板'));
        expect(dockPanel, findsOneWidget);
        tester.view.viewInsets = const FakeViewPadding(bottom: 265);
        await tester.pump();
        await shot('keyboard');
        tester.view.resetViewInsets();
        await tester.pump();
      }
      if (size.height > 400) {
        await tester.tap(find.text('config'));
        await tester.pump();
        expect(
          engine.writes.join(),
          contains("cd -- '/home/hollow/src/config'"),
        );
        engine.writes.clear();
        await tester.tap(find.text('logs'));
        await tester.pump();
        expect(
          engine.writes,
          isEmpty,
          reason: 'Never inject into a busy prompt',
        );
      }
      await tester.pumpWidget(const SizedBox());
      debugDisableShadows = true;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }
}
