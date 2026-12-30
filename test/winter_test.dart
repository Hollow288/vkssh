import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/engine.dart';
import 'package:vkssh/main.dart';

class _WinterFixture extends Engine {
  _WinterFixture({this.desktop = true});
  int sid = 0;
  final bool desktop;

  @override
  bool get desktopWindow => desktop;

  @override
  bool get supportsFolderPicker => desktop;

  @override
  void send(String op, [J args = const {}]) {
    if (op == 'connect') {
      sid = args['sid'];
    }
  }

  @override
  Future<dynamic> request(String op, [J args = const {}]) async {
    if (op == 'monitor') {
      return 'cpu  320 0 80 3600 0 0 0 0\n'
          '12247367 6343884 4194304 3145728\n'
          '123638644 63000000\n'
          '710656 2580480\n'
          'Linux 6.12.38+deb13-amd64 x86_64\n'
          '4\n'
          '2934000.0\n'
          '0.17 0.19 0.18\n'
          ' 1.9 4572 minio\n'
          ' 1.1 6384 mysqld\n'
          ' 0.9 4802 java\n'
          ' 0.7 22459 qbittorrent-nox\n'
          ' 0.6 9921 qq';
    }
    if (op == 'history') {
      return [
        "cd -- '/root'",
        "cd -- '/root/fail2ban-before-remove85-20261222T100126Z'",
        'tmux attach -t agy',
        'tmux attach -t codex',
        'bash <(curl -sL https://run.NodeQuality.com)',
        'ls',
      ];
    }
    if (op == 'list') return <J>[];
    return null;
  }

  void readyAndWrite(String output) {
    event!({'event': 'ready', 'sid': sid, 'home': '/root'});
    event!({
      'event': 'data',
      'sid': sid,
      'bytes': base64Encode(utf8.encode(output)),
    });
  }
}

J _sampleSeed({String theme = 'indigo', Map<String, dynamic>? winter}) => {
  'user': 0,
  'ui': <String, dynamic>{
    'theme': theme,
    'winter': ?winter,
  },
  'people': [
    {
      ...blank('本地'),
      'hosts': [
        {
          'id': 'host1',
          'name': 'Bero-Host DE-49o',
          'ip': '89.106.76.15',
          'port': 22,
          'user': 'root',
          'group': '',
          'proxy': 'direct',
          'auth': '密码',
          'secret': 'test-secret',
          'os': 'debian',
        },
      ],
    },
  ],
};

Future<void> _capturePng(WidgetTester tester, String filePath) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture-root')),
  );
  final image = await boundary.toImage(pixelRatio: 1.5);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final file = File(filePath);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(byteData!.buffer.asUint8List());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final fonts = {
      'Inter': 'assets/Inter.ttf',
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

  test('WinterConfig parses defaults and sanitizes malformed values', () {
    final defaults = WinterConfig.fromUi({});
    expect(defaults.enabled, isFalse);
    expect(defaults.snowfall, isTrue);
    expect(defaults.snowdrift, isTrue);
    expect(defaults.frost, isTrue);
    expect(defaults.intensity, 'normal');
    expect(defaults.snowPosition, 'top');
    expect(defaults.active, isFalse);

    final winDefaults = WinterConfig.fromUi({}, supportsOutside: true);
    expect(winDefaults.snowPosition, 'outside');

    final fallbackPos = WinterConfig.fromUi({
      'winter': {'enabled': true, 'snowPosition': 'outside'},
    }, supportsOutside: false);
    expect(fallbackPos.snowPosition, 'top');

    final parsed = WinterConfig.fromUi({
      'winter': {
        'enabled': true,
        'snowfall': false,
        'snowdrift': true,
        'frost': true,
        'intensity': 'invalid',
        'snowPosition': 'unknown',
      },
    });
    expect(parsed.enabled, isTrue);
    expect(parsed.snowfall, isFalse);
    expect(parsed.snowdrift, isTrue);
    expect(parsed.frost, isTrue);
    expect(parsed.intensity, 'normal');
    expect(parsed.snowPosition, 'top');
    expect(parsed.active, isTrue);

    final roundTrip = WinterConfig.fromUi({'winter': parsed.toJson()});
    expect(roundTrip, parsed);
  });

  testWidgets('winter controls configure layers, persist state, and keep UI clickable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final crownCalls = <Map<String, dynamic>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platform, (
      call,
    ) async {
      if (call.method == 'setWinterCrown' && call.arguments is Map) {
        crownCalls.add(Map<String, dynamic>.from(call.arguments as Map));
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        platform,
        null,
      ),
    );

    final seed = _sampleSeed(theme: 'indigo');
    final fx = _WinterFixture();
    await tester.pumpWidget(DeskApp(seed: seed, engine: fx));
    await tester.pumpAndSettle();

    // Off by default: neither winter paint layer is mounted.
    expect(find.byKey(const ValueKey('winter-frost-layer')), findsNothing);
    expect(find.byKey(const ValueKey('winter-snow-layer')), findsNothing);

    // Open settings -> Experimental.
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    // Winter settings moved out of Appearance & Font into Experimental.
    expect(find.text('冰雪特效'), findsNothing);
    expect(find.text('实验性'), findsOneWidget);
    await tester.tap(find.text('实验性'));
    await tester.pumpAndSettle();

    expect(find.text('冰雪特效'), findsOneWidget);
    expect(find.byKey(const ValueKey('winter-enabled')), findsOneWidget);

    // Enable winter effect: on Windows desktop defaults to 'outside' crown + frost.
    await tester.tap(find.byKey(const ValueKey('winter-enabled')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('winter-frost-layer')), findsOneWidget);
    expect((seed['ui']['winter'] as Map)['enabled'], isTrue);
    if (Platform.isWindows) {
      expect((seed['ui']['winter'] as Map)['snowPosition'], 'outside');
      expect(crownCalls.any((m) => m['enabled'] == true), isTrue);
      // External crown handles snowdrift/snowfall -> zero internal snow ticker running!
      expect(find.byKey(const ValueKey('winter-snow-layer')), findsNothing);
    }

    // Switch to internal 'bar' mode and verify internal snowdrift + snowfall mount.
    await tester.tap(find.byKey(const ValueKey('winter-position-bar')));
    await tester.pump(const Duration(milliseconds: 80));
    expect((seed['ui']['winter'] as Map)['snowPosition'], 'bar');
    expect(find.byKey(const ValueKey('winter-snow-layer')), findsOneWidget);
    expect(find.byKey(const ValueKey('winter-snowfall-layer')), findsOneWidget);
    if (Platform.isWindows) {
      expect(crownCalls.last['enabled'], isFalse);
    }

    // Toggle intensity while overlay is active (proves IgnorePointer).
    await tester.tap(find.byKey(const ValueKey('winter-intensity-heavy')));
    await tester.pump(const Duration(milliseconds: 50));
    expect((seed['ui']['winter'] as Map)['intensity'], 'heavy');

    // Disable snowfall while keeping frost & snowdrift: pumpAndSettle must finish cleanly!
    await tester.tap(find.byKey(const ValueKey('winter-snowfall')));
    await tester.pumpAndSettle();
    expect((seed['ui']['winter'] as Map)['snowfall'], isFalse);
    expect(find.byKey(const ValueKey('winter-frost-layer')), findsOneWidget);
    expect(find.byKey(const ValueKey('winter-snow-layer')), findsOneWidget);
    expect(find.byKey(const ValueKey('winter-snowfall-layer')), findsNothing);

    // Disable frost only.
    await tester.tap(find.byKey(const ValueKey('winter-frost')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('winter-frost-layer')), findsNothing);
    expect(find.byKey(const ValueKey('winter-snow-layer')), findsOneWidget);

    // Turn master switch off and confirm layers unmount cleanly.
    await tester.tap(find.byKey(const ValueKey('winter-enabled')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('winter-frost-layer')), findsNothing);
    expect(find.byKey(const ValueKey('winter-snow-layer')), findsNothing);
  });

  testWidgets('winter settings render cleanly in compact layout without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final seed = _sampleSeed(
      theme: 'dark',
      winter: {
        'enabled': true,
        'snowfall': false,
        'snowdrift': true,
        'frost': true,
        'intensity': 'light',
        'snowPosition': 'top',
      },
    );
    final fx = _WinterFixture(desktop: false);
    await tester.pumpWidget(DeskApp(seed: seed, engine: fx));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('实验性'));
    await tester.pumpAndSettle();

    expect(find.text('冰雪特效'), findsOneWidget);
    expect(find.byKey(const ValueKey('winter-frost-layer')), findsOneWidget);
    expect(find.byKey(const ValueKey('winter-snow-layer')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  final previewDir = Platform.environment['WINTER_PREVIEW_DIR'];
  testWidgets(
    'render visual winter previews when WINTER_PREVIEW_DIR is set',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Future<void> renderWorkspace({
        required String filename,
        required String theme,
        required String snowPosition,
        String intensity = 'normal',
      }) async {
        final fx = _WinterFixture();
        final seed = _sampleSeed(
          theme: theme,
          winter: {
            'enabled': true,
            'snowfall': true,
            'snowdrift': true,
            'frost': true,
            'intensity': intensity,
            'snowPosition': snowPosition,
          },
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture-root'),
            child: DeskApp(key: ValueKey(filename), seed: seed, engine: fx),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        // Double tap host card to open SSH workspace.
        final hostCard = find.text('Bero-Host DE-49o');
        await tester.tap(hostCard.first);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(hostCard.first);
        await tester.pump(const Duration(milliseconds: 350));

        fx.readyAndWrite(
          'Linux kvm17868 6.12.38+deb13-amd64 #1 SMP PREEMPT_DYNAMIC Debian 6.12.38-1 (2025-07-16) x86_64\r\n\r\n'
          'The programs included with the Debian GNU/Linux system are free software;\r\n'
          'the exact distribution terms for each program are described in the\r\n'
          'individual files in /usr/share/doc/*/copyright.\r\n\r\n'
          'Debian GNU/Linux comes with ABSOLUTELY NO WARRANTY, to the extent\r\n'
          'permitted by applicable law.\r\n'
          'root@kvm17868:~# ',
        );
        // Step snowfall animation forward so snowflakes & snowdrift settle naturally.
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 33));
        }

        // Open history tab in dock for closer parity with user's screenshot.
        final historyTab = find.text('历史记录');
        if (historyTab.evaluate().isNotEmpty) {
          await tester.tap(historyTab.first);
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 33));
          }
        }

        await tester.runAsync(() => _capturePng(tester, '$previewDir/$filename'));
      }

      await renderWorkspace(
        filename: '01_indigo_top.png',
        theme: 'indigo',
        snowPosition: 'top',
      );
      await renderWorkspace(
        filename: '02_indigo_bar.png',
        theme: 'indigo',
        snowPosition: 'bar',
      );
      await renderWorkspace(
        filename: '03_dark_top.png',
        theme: 'dark',
        snowPosition: 'top',
      );
      await renderWorkspace(
        filename: '04_nord_bar.png',
        theme: 'nord',
        snowPosition: 'bar',
        intensity: 'heavy',
      );

      // Capture Appearance page (short height to verify scrollbar clearance)
      // and the new Experimental settings page.
      final fx = _WinterFixture();
      final seed = _sampleSeed(
        theme: 'indigo',
        winter: {
          'enabled': true,
          'snowfall': true,
          'snowdrift': true,
          'frost': true,
          'intensity': 'normal',
          'snowPosition': 'top',
        },
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture-root'),
          child: DeskApp(key: const ValueKey('settings-preview'), seed: seed, engine: fx),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('菜单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Scroll left & right columns slightly so scrollbars appear in preview.
      final themeScroll = find.byKey(const ValueKey('appearance-theme-scroll'));
      await tester.drag(themeScroll, const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => _capturePng(tester, '$previewDir/05_appearance_scrollbar.png'),
      );

      await tester.tap(find.text('通用'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      await tester.runAsync(
        () => _capturePng(tester, '$previewDir/07_general_ui.png'),
      );

      await tester.tap(find.text('实验性'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      await tester.runAsync(
        () => _capturePng(tester, '$previewDir/06_experimental_ui.png'),
      );
    },
    skip: previewDir == null || previewDir.isEmpty,
  );
}
