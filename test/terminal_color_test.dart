import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/engine.dart';
import 'package:vkssh/main.dart';
import 'package:xterm/xterm.dart' show TerminalTheme, TerminalView;

class _ProtocolFixtureEngine extends Engine {
  final sent = <(String, J)>[];

  @override
  bool get desktopWindow => false;
  @override
  Future<J> open() async => {};
  @override
  void send(String op, [J args = const {}]) {
    sent.add((op, Map<String, dynamic>.from(args)));
  }

  @override
  Future<dynamic> request(String op, [J args = const {}]) async => true;
  @override
  void stop() {}
}

void main() {
  test('TerminalQueryScanner parses OSC 10/11/12/4 and CSI 996/2031 across chunks', () {
    final events = <String>[];
    final scanner = TerminalQueryScanner(
      onOscColorQuery: (code, term) =>
          events.add('osc:$code:${term == '\x07' ? 'BEL' : 'ST'}'),
      onOscPaletteQuery: (idx, term) =>
          events.add('pal:$idx:${term == '\x07' ? 'BEL' : 'ST'}'),
      onColorSchemeQuery: () => events.add('scheme:?'),
      onColorSchemeMode: (enabled) => events.add('mode:$enabled'),
    );

    const payload =
        'hello'
        '\x1b]10;?\x1b\\'
        '\x1b]11;?\x07'
        '\x1b]10;?;?;?\x1b\\'
        '\x1b]4;0;?;236;?\x07'
        '\x1b]11;rgb:0000/0000/0000\x07'
        '\x1bPtmux;\x1b\x1b]11;?\x07\x1b\\'
        '\x1b[?996n'
        '\x1b[?1004;2031h'
        '\x1b[?2031l';

    // Feed single code units to verify arbitrary packet split resilience.
    for (var i = 0; i < payload.length; i++) {
      scanner.scan(payload[i]);
    }

    expect(events, [
      'osc:10:ST',
      'osc:11:BEL',
      'osc:10:ST',
      'osc:11:ST',
      'osc:12:ST',
      'pal:0:BEL',
      'pal:236:BEL',
      'scheme:?',
      'mode:true',
      'mode:false',
    ]);
  });

  test('OSC RGB formatter and low-contrast rescue match light/dark themes', () {
    expect(formatOscRgb(const Color(0xffe7eef1)), 'rgb:e7e7/eeee/f1f1');
    expect(formatOscRgb(const Color(0xff253748)), 'rgb:2525/3737/4848');
    expect(formatOscRgb(const Color(0x73324957)), 'rgb:3232/4949/5757');
    expect(formatColorSchemeReport(true), '\x1b[?997;1n');
    expect(formatColorSchemeReport(false), '\x1b[?997;2n');

    final lightTheme = TerminalTheme(
      cursor: const Color(0x73324957),
      selection: const Color(0x4d2f7ec8),
      foreground: const Color(0xff253748),
      background: const Color(0xffe7eef1),
      black: const Color(0xff17191c),
      white: const Color(0xffe1e5e9),
      red: const Color(0xffb13245),
      green: const Color(0xff087659),
      yellow: const Color(0xff97620d),
      blue: const Color(0xff205cbe),
      magenta: const Color(0xffa04677),
      cyan: const Color(0xff087986),
      brightBlack: const Color(0xff5b7080),
      brightRed: const Color(0xffae302e),
      brightGreen: const Color(0xff087451),
      brightYellow: const Color(0xff8c5808),
      brightBlue: const Color(0xff2556ac),
      brightMagenta: const Color(0xff9b3c70),
      brightCyan: const Color(0xff067685),
      brightWhite: Colors.white,
      searchHitBackground: const Color(0xff3979cb),
      searchHitBackgroundCurrent: const Color(0xff007964),
      searchHitForeground: const Color(0xffe7eef1),
    );

    expect(terminalIsDark(lightTheme), isFalse);
    // Exact Codex dark composer box (#303030 = ANSI 236) on light theme fg.
    final boxBg = resolveAnsiPaletteColor(lightTheme, 236);
    expect(boxBg, const Color(0xff303030));
    expect(
      terminalContrastRatio(lightTheme.foreground, boxBg),
      lessThan(TerminalItalicOverlayPainter.minDefaultFgContrast),
    );
    final rescued = resolveContrastingForeground(boxBg, lightTheme);
    expect(terminalContrastRatio(rescued, boxBg), greaterThan(7.0));

    // Light box on dark theme should rescue to dark foreground.
    final rescuedOnLight = resolveContrastingForeground(
      const Color(0xffdadada),
      lightTheme,
    );
    expect(
      terminalContrastRatio(rescuedOnLight, const Color(0xffdadada)),
      greaterThan(7.0),
    );
  });

  test('Minimum contrast rescue protects unreadable text while preserving palette colors', () {
    const indigoBg = Color(0xffedf0f8);
    // White / brightWhite on 晴岚靛白 background (e.g. TcpQuality "9929") get rescued.
    final rescuedWhite = resolveContrastingTextColor(
      const Color(0xffe6eaf5),
      indigoBg,
    );
    expect(rescuedWhite, isNotNull);
    expect(
      terminalContrastRatio(rescuedWhite!, indigoBg),
      greaterThanOrEqualTo(TerminalItalicOverlayPainter.minTextContrast),
    );
    // Near-neutral cool white stays near-neutral dark slate rather than saturated blue.
    expect((rescuedWhite.b - rescuedWhite.r).abs(), lessThan(0.08));

    final rescuedBrightWhite = resolveContrastingTextColor(
      Colors.white,
      indigoBg,
    );
    expect(rescuedBrightWhite, isNotNull);
    expect(
      terminalContrastRatio(rescuedBrightWhite!, indigoBg),
      greaterThanOrEqualTo(TerminalItalicOverlayPainter.minTextContrast),
    );

    // Every built-in chromatic ANSI color in 晴岚靛白 stays untouched.
    final indigoPalette =
        builtinThemeById('indigo')!.palette['ansi'] as Map<String, dynamic>;
    for (final key in [
      'foreground',
      'black',
      'red',
      'green',
      'yellow',
      'blue',
      'magenta',
      'cyan',
      'brightBlack',
      'brightRed',
      'brightGreen',
      'brightYellow',
      'brightBlue',
      'brightMagenta',
      'brightCyan',
    ]) {
      final hex = indigoPalette[key] as String;
      final c = Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
      expect(
        resolveContrastingTextColor(c, indigoBg),
        isNull,
        reason: 'indigo ansi.$key ($hex) should remain untouched',
      );
    }

    // White text on dark colored background (e.g. blue bg) remains crisp white.
    expect(
      resolveContrastingTextColor(
        const Color(0xffe6eaf5),
        const Color(0xff2165d1),
      ),
      isNull,
    );

    // Dark theme black / dark chromatic colors get lifted with hue preserved.
    const darkBg = Color(0xff0b0c0e);
    final rescuedBlack = resolveContrastingTextColor(
      const Color(0xff17191c),
      darkBg,
    );
    expect(rescuedBlack, isNotNull);
    expect(
      terminalContrastRatio(rescuedBlack!, darkBg),
      greaterThanOrEqualTo(TerminalItalicOverlayPainter.minTextContrast),
    );
    expect((rescuedBlack.b - rescuedBlack.r).abs(), lessThan(0.05));

    final rescuedRed = resolveContrastingTextColor(
      const Color(0xff5f0000),
      darkBg,
    );
    expect(rescuedRed, isNotNull);
    expect(
      terminalContrastRatio(rescuedRed!, darkBg),
      greaterThanOrEqualTo(TerminalItalicOverlayPainter.minTextContrast),
    );
    expect(rescuedRed.r, greaterThan(rescuedRed.g + 0.5));
    expect(rescuedRed.r, greaterThan(rescuedRed.b + 0.5));

    final rescuedNavy = resolveContrastingTextColor(
      const Color(0xff00005f),
      darkBg,
    );
    expect(rescuedNavy, isNotNull);
    expect(
      terminalContrastRatio(rescuedNavy!, darkBg),
      greaterThanOrEqualTo(TerminalItalicOverlayPainter.minTextContrast),
    );
    expect(rescuedNavy.b, greaterThan(rescuedNavy.r + 0.3));

    // Block/Powerline graphics are excluded from contrast rewriting, normal text is not.
    expect(isTerminalGraphicCodepoint(0x2588), isTrue); // █
    expect(isTerminalGraphicCodepoint(0x2580), isTrue); // ▀
    expect(isTerminalGraphicCodepoint(0xE0B0), isTrue); // Powerline arrow
    expect(isTerminalGraphicCodepoint('9'.codeUnitAt(0)), isFalse);
    expect(isTerminalGraphicCodepoint(0x2500), isFalse); // ─
  });

  testWidgets('First launch defaults to 晴岚靛白 and rescues white ANSI text on light background', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _ProtocolFixtureEngine();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Indigo Default Host',
      'id': 'id1',
      'ip': '192.0.2.77',
      'port': 22,
      'user': 'root',
      'auth': '密码',
      'secret': 'fixture',
      'proxy': 'direct',
    });

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: DeskApp(
          engine: engine,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final desk = tester.state(find.byType(Desk)) as dynamic;
    expect(desk.themeId, 'indigo');
    expect(desk.dark, isFalse);
    expect(desk.black, const Color(0xffedf0f8));

    final hostCard = find.byKey(const ValueKey('record-id1'));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();

    final connect = engine.sent.lastWhere((e) => e.$1 == 'connect').$2;
    expect(connect['dark'], isFalse);

    engine.event!({'event': 'ready', 'sid': 1});
    engine.event!({
      'event': 'data',
      'sid': 1,
      'bytes': base64Encode(utf8.encode('\x1b[37m9929\x1b[0m\r\n')),
    });
    await tester.pump();

    // Verify rendered pixels over "9929" contain clearly legible dark-rescued strokes
    // rather than near-invisible #e6eaf5 on #edf0f8.
    final terminalRect = tester.getRect(find.byType(TerminalView));
    final darkPixelCount = await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      image.dispose();
      final bytes = byteData!.buffer.asUint8List();
      final left = terminalRect.left.round().clamp(0, 1279);
      final top = terminalRect.top.round().clamp(0, 719);
      final right = (left + 60).clamp(left, 1280);
      final bottom = (top + 28).clamp(top, 720);
      var count = 0;
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          final i = (y * 1280 + x) * 4;
          final c = Color.fromARGB(255, bytes[i], bytes[i + 1], bytes[i + 2]);
          if (terminalContrastRatio(c, const Color(0xffedf0f8)) >= 3.0) {
            count++;
          }
        }
      }
      return count;
    });
    expect(darkPixelCount, greaterThan(15));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Light theme replies to OSC 10/11/12/4, CSI 996, and pushes Mode 2031 updates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _ProtocolFixtureEngine();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Tmux Host',
      'id': 'tm1',
      'ip': '192.0.2.55',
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
          'ui': <String, dynamic>{'theme': 'light'},
        },
      ),
    );
    await tester.pumpAndSettle();

    final hostCard = find.byKey(const ValueKey('record-tm1'));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();

    final connect = engine.sent.lastWhere((e) => e.$1 == 'connect').$2;
    expect(connect['dark'], isFalse);

    engine.event!({'event': 'ready', 'sid': 1});
    await tester.pump();
    engine.sent.clear();

    // Simulate tmux startup probes + Codex dark composer fallback draw.
    const probeAndDraw =
        '\x1b]10;?\x1b\\'
        '\x1b]11;?\x1b\\'
        '\x1b]12;?\x07'
        '\x1b]4;236;?\x1b\\'
        '\x1b[?996n'
        '\x1b[?2031h'
        '\x1b[48;5;236m\x1b[2m> Ask Codex to do anything\x1b[0m\r\n';
    engine.event!({
      'event': 'data',
      'sid': 1,
      'bytes': base64Encode(utf8.encode(probeAndDraw)),
    });
    await tester.pump();

    final writes = engine.sent
        .where((e) => e.$1 == 'write')
        .map((e) => e.$2['text'] as String)
        .toList();
    expect(writes, [
      '\x1b]10;rgb:2525/3737/4848\x1b\\',
      '\x1b]11;rgb:e7e7/eeee/f1f1\x1b\\',
      '\x1b]12;rgb:3232/4949/5757\x07',
      '\x1b]4;236;rgb:3030/3030/3030\x1b\\',
      '\x1b[?997;2n',
    ]);
    expect(find.byKey(const ValueKey('terminal-italic-overlay')), findsOneWidget);
    expect(find.byKey(const ValueKey('terminal-clip')), findsOneWidget);
    expect(find.byKey(const ValueKey('terminal-padding')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('terminal-clip')),
        matching: find.byType(TerminalView),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<TerminalView>(find.byType(TerminalView)).padding,
      EdgeInsets.zero,
    );

    // Switch theme to dark in Settings and verify Mode 2031 notification fires.
    engine.sent.clear();
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('曜石黑'));
    await tester.pumpAndSettle();

    final pushed = engine.sent
        .where((e) => e.$1 == 'write')
        .map((e) => e.$2['text'] as String)
        .toList();
    expect(pushed, ['\x1b[?997;1n']);

    // Query OSC 11 again after switching to dark theme.
    engine.sent.clear();
    engine.event!({
      'event': 'data',
      'sid': 1,
      'bytes': base64Encode(utf8.encode('\x1b]11;?\x1b\\')),
    });
    await tester.pump();
    final darkReply = engine.sent
        .where((e) => e.$1 == 'write')
        .map((e) => e.$2['text'] as String)
        .toList();
    expect(darkReply, ['\x1b]11;rgb:0b0b/0c0c/0e0e\x1b\\']);

    await tester.pumpWidget(const SizedBox());
  });

  test('balancedTerminalPadding splits sub-row remainder without losing rows', () {
    const base = EdgeInsets.fromLTRB(8, 4, 9, 2);
    // Exact user case: 613px viewport with 18px rows -> 33 rows, 13px remainder.
    final balanced = balancedTerminalPadding(
      viewportHeight: 613,
      cellHeight: 18,
      base: base,
    );
    expect(balanced.left, 8);
    expect(balanced.right, 9);
    expect(balanced.top, 9);
    expect(balanced.bottom, 9);
    expect((613 - balanced.vertical) ~/ 18, 33);

    // Exhaustive check across fractional heights: never loses a row and keeps top/bottom balanced.
    for (var h = 100.0; h <= 640.0; h += 0.5) {
      final baseRows = (h - base.vertical) ~/ 17.92;
      final pad = balancedTerminalPadding(
        viewportHeight: h,
        cellHeight: 17.92,
        base: base,
      );
      final actualRows = (h - pad.vertical) ~/ 17.92;
      expect(actualRows, baseRows, reason: 'height=$h');
      final visualBottom = h - pad.top - actualRows * 17.92;
      expect((pad.top - visualBottom).abs(), lessThanOrEqualTo(2.0), reason: 'height=$h');
    }
  });
}
