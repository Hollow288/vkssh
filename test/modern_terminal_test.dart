import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/engine.dart';
import 'package:vkssh/main.dart';
import 'package:xterm/xterm.dart';

class _ModernFixtureEngine extends Engine {
  int lastSid = 0;
  final writes = <String>[];
  final connects = <int>[];

  @override
  bool get desktopWindow => false;

  @override
  Future<J> open() async => {};

  @override
  void send(String op, [J args = const {}]) {
    if (op == 'connect') {
      lastSid = args['sid'] as int;
      connects.add(lastSid);
    }
    if (op == 'write') writes.add(args['text'] as String);
  }

  @override
  Future<dynamic> request(String op, [J args = const {}]) async => true;

  @override
  void stop() {}

  void output(String data, {int? sid}) => event!({
    'event': 'data',
    'sid': sid ?? lastSid,
    'bytes': base64Encode(utf8.encode(data)),
  });
}

Future<void> _openHost(
  WidgetTester tester,
  _ModernFixtureEngine engine,
  String id,
) async {
  final card = find.byKey(ValueKey('record-$id'));
  await tester.tap(card);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(card);
  await tester.pump(const Duration(milliseconds: 380));
  await tester.pumpAndSettle();
  engine.event!({'event': 'ready', 'sid': engine.lastSid});
  await tester.pump();
}

void main() {
  test('shouldConfirmTerminalPaste handles single-line, multi-line, and bracketed paste', () {
    expect(shouldConfirmTerminalPaste('ls -la', bracketedPaste: false), isFalse);
    expect(shouldConfirmTerminalPaste('ls -la', bracketedPaste: true), isFalse);
    expect(shouldConfirmTerminalPaste('ls -la\n', bracketedPaste: false), isTrue);
    expect(shouldConfirmTerminalPaste('ls -la\n', bracketedPaste: true), isFalse);
    expect(
      shouldConfirmTerminalPaste('echo one\necho two', bracketedPaste: false),
      isTrue,
    );
    expect(
      shouldConfirmTerminalPaste('echo one\necho two', bracketedPaste: true),
      isTrue,
    );
  });

  test('ShortcutSpec parses, encodes, and validates safety rules', () {
    final copy = ShortcutSpec.parse('Ctrl+Shift+C');
    expect(copy, const ShortcutSpec(key: 'KeyC', ctrl: true, shift: true));
    expect(copy!.encode(), 'Ctrl+Shift+C');
    expect(ShortcutSpec.validateCustom(copy), isNull);

    // Reject bare letter (no modifier) and bare Ctrl+letter (shell/vim/tmux conflict).
    expect(
      ShortcutSpec.validateCustom(const ShortcutSpec(key: 'KeyF')),
      isNotNull,
    );
    expect(
      ShortcutSpec.validateCustom(const ShortcutSpec(key: 'KeyA', ctrl: true)),
      isNotNull,
    );
    expect(
      ShortcutSpec.validateCustom(const ShortcutSpec(key: 'KeyV', ctrl: true)),
      isNotNull,
    );
    expect(
      ShortcutSpec.validateCustom(const ShortcutSpec(key: 'Space', ctrl: true)),
      isNotNull,
    );
    // Ctrl + digit/symbol and Ctrl+Alt+letter are valid.
    expect(
      ShortcutSpec.validateCustom(const ShortcutSpec(key: 'Digit1', ctrl: true)),
      isNull,
    );
    expect(
      ShortcutSpec.validateCustom(
        const ShortcutSpec(key: 'KeyF', ctrl: true, alt: true),
      ),
      isNull,
    );
  });

  test('searchTerminalBuffer finds plain, case-sensitive, regex, CJK, and wrapped matches', () {
    final term = DeskTerminal(maxLines: 200)..resize(20, 10);
    term.write('Hello 世界 error\r\n');
    term.write('ERROR 12345\r\n');
    term.write('prefix_wrapped_target_end\r\n');

    final ci = searchTerminalBuffer(term, 'error');
    expect(ci.error, isNull);
    expect(ci.matches.length, 2);
    expect(ci.matches[0].firstRow, 0);
    // 'Hello ' (6) + '世界' (4) + ' ' (1) = col 11
    expect(ci.matches[0].firstCol, 11);
    expect(ci.matches[1].firstRow, 1);
    expect(ci.matches[1].firstCol, 0);

    final cs = searchTerminalBuffer(term, 'ERROR', caseSensitive: true);
    expect(cs.matches.length, 1);
    expect(cs.matches[0].firstRow, 1);

    final rx = searchTerminalBuffer(term, r'ERROR \d+', useRegex: true);
    expect(rx.error, isNull);
    expect(rx.matches.length, 1);

    final badRx = searchTerminalBuffer(term, '[unclosed', useRegex: true);
    expect(badRx.error, isNotNull);
    expect(badRx.matches, isEmpty);

    // Wrapped line match spans row 2 and row 3.
    final wrapped = searchTerminalBuffer(term, 'wrapped_target_end');
    expect(wrapped.matches.length, 1);
    expect(wrapped.matches[0].segments.length, 2);
  });

  test('TermSink Mode 2026 buffers synchronized frames across split chunks and preserves compound modes', () async {
    final term = DeskTerminal(maxLines: 100)..resize(40, 10);
    final focusModes = <bool>[];
    final cursorStyles = <int>[];
    final decrqms = <int>[];
    final scanner = TerminalQueryScanner(
      onFocusReportingMode: focusModes.add,
      onCursorStyle: cursorStyles.add,
      onDecrqmQuery: decrqms.add,
    );
    final sink = TermSink(
      term,
      scanner: scanner,
      syncTimeout: const Duration(milliseconds: 40),
    );
    addTearDown(sink.dispose);

    // Split CSI ? 1004 ; 2026 h across chunks.
    sink.write('before ');
    expect(term.buffer.getText(), contains('before '));
    sink.write('\x1b[?1004;20');
    sink.write('26h');
    expect(focusModes, [true]);
    expect(sink.syncActive, isTrue);

    // Writes during active sync are buffered until 2026l.
    sink.write('frame-part-1 ');
    sink.write('frame-part-2');
    expect(term.buffer.getText(), isNot(contains('frame-part-1')));

    // Split CSI ? 2026 l releases the full frame atomically.
    sink.write('\x1b[?202');
    sink.write('6l');
    expect(sink.syncActive, isFalse);
    expect(term.buffer.getText(), contains('frame-part-1 frame-part-2'));

    // DECSCUSR and DECRQM scan cleanly.
    sink.write('\x1b[5 q\x1b[?2026\$p\x1b[?1004\$p');
    expect(cursorStyles, [5]);
    expect(decrqms, [2026, 1004]);

    // Safety timeout flushes stalled sync frames automatically.
    sink.write('\x1b[?2026hstalled-frame');
    expect(term.buffer.getText(), isNot(contains('stalled-frame')));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(sink.syncActive, isFalse);
    expect(term.buffer.getText(), contains('stalled-frame'));
  });

  testWidgets('Ctrl+A/Ctrl+V pass through, Paste Guard protects multi-line paste, Search and Zoom work, and Disconnect retains output', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var clipboardText = 'single-line';
    bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String;
        return null;
      }
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': clipboardText};
      }
      return null;
    });
    addTearDown(
      () => bus.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final engine = _ModernFixtureEngine();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Modern Host',
      'id': 'mh1',
      'ip': '192.0.2.91',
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
    await _openHost(tester, engine, 'mh1');

    engine.output('alpha line\r\nBETA needle\r\nalpha needle\r\n');
    await tester.pump();
    engine.writes.clear();

    // 1. Ctrl+A and Ctrl+V are passed to remote terminal (not hijacked).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(engine.writes, ['\x01', '\x16']);

    // 2. Ctrl+Shift+V pastes single-line immediately without dialog.
    engine.writes.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pumpAndSettle();
    expect(find.text('确认粘贴多行内容'), findsNothing);
    expect(engine.writes, ['single-line']);

    // 3. Multi-line clipboard triggers Paste Guard dialog; Cancel aborts, Confirm sends.
    engine.writes.clear();
    clipboardText = 'cmd1\ncmd2';
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pumpAndSettle();
    expect(find.text('确认粘贴多行内容'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('paste-guard-cancel')));
    await tester.pumpAndSettle();
    expect(engine.writes, isEmpty);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('paste-guard-confirm')));
    await tester.pumpAndSettle();
    expect(engine.writes, ['cmd1\ncmd2']);

    // 4. Ctrl+Shift+F opens Terminal Search, counts matches, and Esc closes it.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('terminal-search-bar')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('terminal-search-input')),
      'needle',
    );
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('terminal-search-prev')));
    await tester.pump();
    expect(find.text('1/2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape, platform: 'windows');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('terminal-search-bar')), findsNothing);

    // 5. Font zoom via Ctrl+= / Ctrl+- / Ctrl+0 and Ctrl+Wheel.
    final desk = tester.state(find.byType(Desk)) as dynamic;
    final initialSize = desk.size as double;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.equal, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(desk.size, initialSize + 1);
    expect(find.byKey(const ValueKey('terminal-zoom-hud')), findsOneWidget);

    final termCenter = tester.getCenter(find.byType(TerminalView));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    tester.binding.handlePointerEvent(
      PointerScrollEvent(position: termCenter, scrollDelta: const Offset(0, -100)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(desk.size, initialSize + 2);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(desk.size, initialSize);

    // 6. Mode 1004 focus reporting, DECRQM, and DECSCUSR cursor shape.
    engine.writes.clear();
    engine.output('\x1b[?1004h\x1b[?2026\$p\x1b[5 q');
    await tester.pump();
    expect(engine.writes, contains('\x1b[?2026;2\$y'));
    expect(
      tester.widget<TerminalView>(find.byType(TerminalView)).cursorType,
      TerminalCursorType.verticalBar,
    );
    engine.output('\x1b[0 q');
    await tester.pump();
    expect(
      tester.widget<TerminalView>(find.byType(TerminalView)).cursorType,
      TerminalCursorType.block,
    );

    // 7. Disconnect retains terminal output with zero overlay occlusion and shows
    // status-bar pill + inline reconnect button, while monitor rail dims gray with red 已离线 badge.
    engine.event!({'event': 'closed', 'sid': engine.lastSid, 'reason': '连接已关闭'});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('status-bar-disconnected')), findsOneWidget);
    expect(find.byKey(const ValueKey('status-bar-reconnect')), findsOneWidget);
    expect(find.byKey(const ValueKey('monitor-offline-badge')), findsOneWidget);
    expect(find.text('已离线'), findsOneWidget);
    expect(find.textContaining('停更'), findsNothing);
    expect(find.textContaining('快照'), findsNothing);
    final tv = tester.widget<TerminalView>(find.byType(TerminalView));
    expect(tv.autoResize, isFalse);
    expect(tv.terminal.buffer.getText(), contains('BETA needle'));
    // Still selectable and copyable after disconnect!
    selectTerminalCellRange(
      tv.terminal,
      tv.controller!,
      const CellOffset(0, 1),
      const CellOffset(3, 1),
    );
    await tester.pump();
    tv.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(clipboardText, 'BETA');

    // Reconnect button in status bar starts a fresh connection in-place.
    final connectsBefore = engine.connects.length;
    await tester.tap(find.byKey(const ValueKey('status-bar-reconnect')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(engine.connects.length, connectsBefore + 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1300));
  });

  testWidgets('Shortcuts settings allows customizing editable shortcuts, blocks unsafe/conflicting ones, and locks reserved shortcuts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _ModernFixtureEngine();
    final profile = blank('本地');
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
    desk.go(8);
    await tester.pumpAndSettle();

    expect(find.text('快捷键'), findsWidgets);
    expect(find.text('系统保留（不可自定义）'), findsOneWidget);
    expect(find.text('智能复制 / 发送中断 (SIGINT)'), findsOneWidget);

    // Click to record custom shortcut for "终端内搜索" (term.find).
    final findBtn = find.byKey(const ValueKey('shortcut-bind-term.find'));
    await tester.ensureVisible(findBtn);
    await tester.tap(findBtn);
    await tester.pump();
    expect(find.text('等待按键…'), findsOneWidget);

    // Attempt unsafe bare Ctrl+A -> rejected with clear warning.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(find.textContaining('单 Ctrl + 字母'), findsOneWidget);

    // Attempt duplicate Ctrl+1 (already bound to nav.hosts) -> rejected.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(find.textContaining('打开主机页'), findsWidgets);

    // Bind valid Ctrl+Alt+F -> saved cleanly and rendered on the keycap.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft, platform: 'windows');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft, platform: 'windows');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
    await tester.pump();
    expect(find.text('Ctrl+Alt+F'), findsOneWidget);
    expect(desk.ui['shortcuts']['term.find'], 'Ctrl+Alt+F');
    expect(find.byKey(const ValueKey('shortcuts-reset-all')), findsOneWidget);

    // Reset all restores default Ctrl+Shift+F.
    final resetAll = find.byKey(const ValueKey('shortcuts-reset-all'));
    await tester.ensureVisible(resetAll);
    await tester.pumpAndSettle();
    await tester.tap(resetAll);
    await tester.pump();
    await tester.ensureVisible(findBtn);
    await tester.pumpAndSettle();
    expect(find.text('Ctrl+Shift+F'), findsOneWidget);
    expect(desk.ui['shortcuts'], isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Vertical bar and underline cursors render visibly at the actual cursor row (not row 0) and search bar centers text vertically', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final shape in ['bar', 'underline']) {
      final engine = _ModernFixtureEngine();
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'Cursor $shape',
        'id': 'cur-$shape',
        'ip': '192.0.2.95',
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
            key: UniqueKey(),
            engine: engine,
            seed: {
              'people': [profile],
              'ui': <String, dynamic>{'theme': 'indigo', 'cursorShape': shape},
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openHost(tester, engine, 'cur-$shape');

      // Move cursor to row 3, col 4 (leave row 0..2 completely empty).
      engine.output('\x1b[4;5H');
      await tester.pump();

      final viewState = tester.state<TerminalViewState>(
        find.byType(TerminalView),
      );
      final render = viewState.renderTerminal;
      final cellSize = render.cellSize;
      final row3Origin = render.localToGlobal(
        render.getOffset(const CellOffset(4, 3)),
      );
      final row0Origin = render.localToGlobal(
        render.getOffset(const CellOffset(4, 0)),
      );

      final counts = await tester.runAsync(() async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        final bytes = byteData!.buffer.asUint8List();
        int countNonBg(Offset origin) {
          final left = origin.dx.floor().clamp(0, 1279);
          final top = origin.dy.floor().clamp(0, 719);
          final right = (origin.dx + cellSize.width).ceil().clamp(left, 1280);
          final bottom = (origin.dy + cellSize.height).ceil().clamp(top, 720);
          var n = 0;
          for (var y = top; y < bottom; y++) {
            for (var x = left; x < right; x++) {
              final i = (y * 1280 + x) * 4;
              final c = Color.fromARGB(255, bytes[i], bytes[i + 1], bytes[i + 2]);
              if (terminalContrastRatio(c, const Color(0xffedf0f8)) >= 3.0) {
                n++;
              }
            }
          }
          return n;
        }
        return (row3: countNonBg(row3Origin), row0: countNonBg(row0Origin));
      });

      expect(counts!.row3, greaterThan(10), reason: '$shape cursor missing at row 3');
      expect(counts.row0, 0, reason: '$shape cursor leaked to row 0');

      if (shape == 'bar') {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF, platform: 'windows');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: 'windows');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, platform: 'windows');
        await tester.pumpAndSettle();
        final barRect = tester.getRect(find.byKey(const ValueKey('terminal-search-bar')));
        final inputRect = tester.getRect(find.byKey(const ValueKey('terminal-search-input')));
        expect((barRect.center.dy - inputRect.center.dy).abs(), lessThanOrEqualTo(1.5));
      }

      await tester.pumpWidget(const SizedBox());
    }
  });
}
