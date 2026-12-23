import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kPrimaryButton, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/engine.dart';
import 'package:vkssh/main.dart';
import 'package:xterm/xterm.dart';

class _InteractionFixtureEngine extends Engine {
  int sid = 0;
  final writes = <String>[];
  final openedUrls = <String>[];

  @override
  bool get desktopWindow => false;

  @override
  Future<J> open() async => {};

  @override
  void send(String op, [J args = const {}]) {
    if (op == 'connect') sid = args['sid'] as int;
    if (op == 'write') writes.add(args['text'] as String);
  }

  @override
  Future<dynamic> request(String op, [J args = const {}]) async => true;

  @override
  Future<bool> openUrl(String url) async {
    final parsed = parseExternalHttpUrl(url);
    if (parsed == null) return false;
    openedUrls.add(parsed);
    return true;
  }

  @override
  void stop() {}

  void output(String data) => event!({
    'event': 'data',
    'sid': sid,
    'bytes': base64Encode(utf8.encode(data)),
  });
}

void main() {
  test('parseExternalHttpUrl allows only valid http/https URLs', () {
    expect(
      parseExternalHttpUrl(
        'https://docs.devin.ai/admin/billing/self-serve#how-quotas-work',
      ),
      'https://docs.devin.ai/admin/billing/self-serve#how-quotas-work',
    );
    expect(
      parseExternalHttpUrl('HTTP://example.com:8080/a?b=1&c=2#frag'),
      'http://example.com:8080/a?b=1&c=2#frag',
    );
    expect(parseExternalHttpUrl('file:///etc/passwd'), isNull);
    expect(parseExternalHttpUrl('javascript:alert(1)'), isNull);
    expect(parseExternalHttpUrl('ms-msdt:/id'), isNull);
    expect(parseExternalHttpUrl('/relative/path'), isNull);
    expect(parseExternalHttpUrl('https://'), isNull);
    expect(parseExternalHttpUrl('https://...'), isNull);
    expect(parseExternalHttpUrl('https://example.com/bad url'), isNull);
    expect(parseExternalHttpUrl('https://example.com/\x07bell'), isNull);
  });

  test('detectPlainTerminalLink handles CJK alignment, delimiters, wrapping, and pane borders', () {
    final term = Terminal(maxLines: 500);
    term.resize(150, 20);
    term.write(
      'Devin 额度规则 (https://docs.devin.ai/admin/billing/self-serve#how-quotas-work) · 模型单价 (https://docs.devin.ai/desktop/models#self-serve)\r\n',
    );
    term.write(
      'Wiki (https://en.wikipedia.org/wiki/Foo_(bar)), 打开https://example.com/a/b查看.\r\n',
    );
    // Exact column of '(' after 'Devin 额度规则 ' = 6 + 8 + 1 = 15; 'h' starts at col 16.
    expect(detectPlainTerminalLink(term, const CellOffset(15, 0)), isNull);
    final first = detectPlainTerminalLink(term, const CellOffset(16, 0));
    expect(
      first?.url,
      'https://docs.devin.ai/admin/billing/self-serve#how-quotas-work',
    );
    expect(first!.segments, [
      const TerminalLinkSegment(row: 0, startCol: 16, endCol: 78),
    ]);
    // Closing ')' at col 78 is excluded.
    expect(detectPlainTerminalLink(term, const CellOffset(78, 0)), isNull);

    // Second URL on the same line after wide CJK chars.
    final second = detectPlainTerminalLink(term, const CellOffset(95, 0));
    expect(second?.url, 'https://docs.devin.ai/desktop/models#self-serve');

    // Balanced parentheses preserved; outer ')' and trailing ',' stripped.
    final wiki = detectPlainTerminalLink(term, const CellOffset(10, 1));
    expect(wiki?.url, 'https://en.wikipedia.org/wiki/Foo_(bar)');
    // URL directly touching CJK text without spaces stops cleanly before CJK.
    final cjkAdjacent = detectPlainTerminalLink(term, const CellOffset(58, 1));
    expect(cjkAdjacent?.url, 'https://example.com/a/b');

    // Main-buffer auto-wrapped URL across two lines.
    final wrapTerm = Terminal(maxLines: 100);
    wrapTerm.resize(30, 10);
    wrapTerm.write('Link: https://docs.devin.ai/admin/billing/self-serve#top\r\n');
    final wrapRow0 = detectPlainTerminalLink(wrapTerm, const CellOffset(10, 0));
    final wrapRow1 = detectPlainTerminalLink(wrapTerm, const CellOffset(5, 1));
    expect(wrapRow0?.url, 'https://docs.devin.ai/admin/billing/self-serve#top');
    expect(wrapRow1, wrapRow0);
    expect(wrapRow0!.segments.length, 2);

    // Alt-buffer (tmux) soft-wrapped URL without isWrapped flag + box-drawing pane border isolation.
    final altTerm = Terminal(maxLines: 100);
    altTerm.resize(30, 10);
    altTerm.write('\x1b[?1049h');
    altTerm.write('\x1b[1;1Hhttps://example.com/very/long/');
    altTerm.write('\x1b[2;1Hsegment/page?x=1&y=2 done');
    altTerm.write('\x1b[4;1Hhttps://left.example│rightpane');
    final altWrap = detectPlainTerminalLink(altTerm, const CellOffset(3, 1));
    expect(altWrap?.url, 'https://example.com/very/long/segment/page?x=1&y=2');
    expect(altWrap!.segments.length, 2);
    final paneLeft = detectPlainTerminalLink(altTerm, const CellOffset(5, 3));
    expect(paneLeft?.url, 'https://left.example');
    expect(detectPlainTerminalLink(altTerm, const CellOffset(21, 3)), isNull);
  });

  test('TerminalLinkTracker tracks OSC 8 links, wide chars, last-col wrap, ids, and invalidates stale cells', () {
    final tracker = TerminalLinkTracker();
    final term = Terminal(maxLines: 100);
    term.resize(40, 10);
    term.onPrivateOSC = (code, args) {
      if (code == '8') tracker.handleOsc8(term, args);
    };

    // ST terminator + CJK wide characters.
    term.write(
      'See \x1b]8;;https://docs.devin.ai/admin/billing/self-serve#how-quotas-work\x1b\\Devin 额度规则\x1b]8;;\x1b\\ ok\r\n',
    );
    // 'See ' = 4 cols, 'Devin 额度规则' = 6 + 8 = 14 cols => cols 4..18.
    final hit = tracker.hitTest(term, const CellOffset(12, 0));
    expect(hit?.isOsc8, isTrue);
    expect(
      hit?.url,
      'https://docs.devin.ai/admin/billing/self-serve#how-quotas-work',
    );
    expect(hit!.segments, [
      const TerminalLinkSegment(row: 0, startCol: 4, endCol: 18),
    ]);
    expect(tracker.hitTest(term, const CellOffset(18, 0)), isNull);

    // BEL terminator + semicolon in URI + id grouping.
    term.write(
      '\x1b]8;id=grp1;https://example.com/a;b=1\x07part1\x1b]8;;\x07 '
      '\x1b]8;id=grp1;https://example.com/a;b=1\x07part2\x1b]8;;\x07\r\n',
    );
    final grouped = tracker.hitTest(term, const CellOffset(1, 1));
    expect(grouped?.url, 'https://example.com/a;b=1');
    expect(grouped!.segments.length, 2);

    // Unsafe schemes ignored.
    term.write('\x1b]8;;javascript:alert(1)\x07bad\x1b]8;;\x07\r\n');
    expect(tracker.hitTest(term, const CellOffset(1, 2)), isNull);

    // Last-column boundary (pending-wrap) in alt buffer + staleness check on overwrite.
    term.write('\x1b[?1049h\x1b[1;36H\x1b]8;;https://edge.example\x1b\\12345\x1b]8;;\x1b\\');
    final edge = tracker.hitTest(term, const CellOffset(39, 0));
    expect(edge?.url, 'https://edge.example');
    expect(edge!.segments, [
      const TerminalLinkSegment(row: 0, startCol: 35, endCol: 40),
    ]);
    // Overwrite row 0 in place (simulating tmux scrolling a pane).
    term.write('\x1b[1;36Hhello');
    expect(tracker.hitTest(term, const CellOffset(37, 0)), isNull);

    tracker.clear();
  });

  test('selectTerminalCellRange handles bidirectional, multiline, and CJK wide-char boundaries', () {
    final term = Terminal(maxLines: 100);
    term.resize(40, 10);
    final controller = TerminalController();
    addTearDown(controller.dispose);
    term.write('你好世界 hello\r\nsecond line\r\n');

    // Forward selection starting on right half of '你' (col 1) to left half of '世' (col 4).
    selectTerminalCellRange(
      term,
      controller,
      const CellOffset(1, 0),
      const CellOffset(4, 0),
    );
    expect(term.buffer.getText(controller.selection), '你好世');

    // Backward selection (right-to-left) from col 5 ('世' right half) to col 0 ('你').
    selectTerminalCellRange(
      term,
      controller,
      const CellOffset(5, 0),
      const CellOffset(0, 0),
    );
    expect(term.buffer.getText(controller.selection), '你好世');

    // Multi-line down-and-left selection includes the final cell at (2, 1).
    selectTerminalCellRange(
      term,
      controller,
      const CellOffset(9, 0),
      const CellOffset(2, 1),
    );
    expect(term.buffer.getText(controller.selection), 'hello\nsec');
  });

  test('DeskMouseHandler bypasses reporting when shouldBypass is true and decodeOsc52Payload validates safely', () {
    var bypass = true;
    final outputs = <String>[];
    final term = Terminal(
      mouseHandler: DeskMouseHandler(shouldBypass: () => bypass),
    )..onOutput = outputs.add;
    term.write('\x1b[?1000h\x1b[?1006h');

    expect(
      term.mouseInput(
        TerminalMouseButton.left,
        TerminalMouseButtonState.down,
        const CellOffset(4, 2),
      ),
      isFalse,
    );
    expect(outputs, isEmpty);

    bypass = false;
    expect(
      term.mouseInput(
        TerminalMouseButton.left,
        TerminalMouseButtonState.down,
        const CellOffset(4, 2),
      ),
      isTrue,
    );
    expect(outputs, ['\x1b[<0;5;3M']);

    expect(
      decodeOsc52Payload(['c', base64Encode(utf8.encode('tmux 复制'))]),
      'tmux 复制',
    );
    expect(decodeOsc52Payload(['c', '?']), isNull);
    expect(decodeOsc52Payload(['c', '']), isNull);
  });

  testWidgets('Tmux Shift+Left-Drag selects and copies cleanly, Shift+Right-Click pastes, and links open in browser', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var clipboardText = 'initial-clip';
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

    final engine = _InteractionFixtureEngine();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Tmux Codex',
      'id': 'tc1',
      'ip': '192.0.2.88',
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

    final hostCard = find.byKey(const ValueKey('record-tc1'));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();

    engine.event!({'event': 'ready', 'sid': engine.sid});
    // Simulate tmux alt-buffer + mouse mode (1000+1002+1006) + OSC 8 + plain URL.
    engine.output(
      '\x1b[?1049h\x1b[?1000h\x1b[?1002h\x1b[?1006h'
      '\x1b[1;1HHello tmux world!\r\n'
      '\x1b]8;;https://docs.devin.ai/desktop/models#self-serve\x1b\\Devin 额度规则\x1b]8;;\x1b\\ '
      '(https://docs.devin.ai/admin/billing/self-serve#how-quotas-work)\r\n',
    );
    await tester.pumpAndSettle();

    final viewFinder = find.byType(TerminalView);
    final viewState = tester.state<TerminalViewState>(viewFinder);
    final render = viewState.renderTerminal;
    final cellSize = render.cellSize;
    Offset cellCenter(int col, int row) {
      final topLeft = render.localToGlobal(
        render.getOffset(CellOffset(col, row)),
      );
      return topLeft + Offset(cellSize.width * 0.5, cellSize.height * 0.5);
    }

    // 1. Shift + Left-Click-Drag in tmux (pausing >100ms, releasing Shift mid-drag):
    // must NOT leak any mouse escape sequences to tmux and must select exact text.
    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    final drag = await tester.startGesture(
      cellCenter(6, 0),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump(const Duration(milliseconds: 150));
    await drag.moveTo(cellCenter(9, 0));
    await tester.pump();
    // Release Shift before releasing mouse button.
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await drag.up();
    await drag.removePointer();
    await tester.pump();

    expect(engine.writes, isEmpty);
    final tv = tester.widget<TerminalView>(viewFinder);
    expect(tv.controller!.selection, isNotNull);
    expect(tv.terminal.buffer.getText(tv.controller!.selection), 'tmux');

    // 2. Shift + Click extends selection without leaking clicks to tmux.
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    final extTap = await tester.startGesture(
      cellCenter(15, 0),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump(const Duration(milliseconds: 40));
    await extTap.up();
    await extTap.removePointer();
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(engine.writes, isEmpty);
    expect(tv.terminal.buffer.getText(tv.controller!.selection), 'tmux world');

    // 3. Ctrl+C copies the selection (without sending \x03 even on key repeat) and clears it.
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyC, platform: 'windows');
    await tester.sendKeyRepeatEvent(
      LogicalKeyboardKey.keyC,
      platform: 'windows',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyC, platform: 'windows');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.pump();

    expect(clipboardText, 'tmux world');
    expect(engine.writes, isEmpty);
    expect(tv.controller!.selection, isNull);

    // 4. Subsequent Ctrl+C with NO selection sends \x03 to tmux as usual.
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC, platform: 'windows');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(engine.writes, ['\x03']);

    // 5. Shift + Right-Click in tmux bypasses tmux mouse reporting and pastes clipboard.
    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    final shiftRight = await tester.startGesture(
      cellCenter(2, 0),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await shiftRight.up();
    await shiftRight.removePointer();
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pumpAndSettle();
    expect(engine.writes, ['tmux world']);

    // 6. Plain Right-Click in tmux (without Shift) reports to tmux instead of pasting.
    engine.writes.clear();
    final plainRight = await tester.startGesture(
      cellCenter(2, 0),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await plainRight.up();
    await plainRight.removePointer();
    await tester.pump();
    expect(engine.writes, ['\x1b[<2;3;1M', '\x1b[<2;3;1m']);

    // 7. Shift + Wheel in alt buffer does NOT send wheel or arrow keys to tmux.
    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: cellCenter(2, 0),
        scrollDelta: const Offset(0, -100),
      ),
    );
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(engine.writes, isEmpty);

    // 8. OSC 52 from tmux updates clipboard; OSC 52 '?' query sends nothing back.
    engine.writes.clear();
    engine.output('\x1b]52;c;${base64Encode(utf8.encode('osc52-ok'))}\x07');
    engine.output('\x1b]52;c;?\x07');
    await tester.pump();
    expect(clipboardText, 'osc52-ok');
    expect(engine.writes, isEmpty);

    // 9. Hovering a plain-text URL shows preview pill and pointer cursor;
    // pressing Shift hides preview and switches back to selection mode.
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(cellCenter(22, 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('terminal-link-preview')), findsOneWidget);
    expect(
      find.text('https://docs.devin.ai/admin/billing/self-serve#how-quotas-work'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<MouseRegion>(find.byKey(const ValueKey('terminal-link-hover')))
          .cursor,
      SystemMouseCursors.click,
    );

    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('terminal-link-preview')), findsNothing);
    expect(
      tester
          .widget<MouseRegion>(find.byKey(const ValueKey('terminal-link-hover')))
          .cursor,
      MouseCursor.defer,
    );
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('terminal-link-preview')), findsOneWidget);

    // 10. Clicking plain-text URL opens browser without sending click to tmux.
    engine.writes.clear();
    engine.openedUrls.clear();
    await mouse.down(cellCenter(22, 1));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.pump();
    expect(engine.openedUrls, [
      'https://docs.devin.ai/admin/billing/self-serve#how-quotas-work',
    ]);
    expect(engine.writes, isEmpty);

    // 11. Hovering & clicking OSC 8 link 'Devin 额度规则' opens its hidden target URL.
    await tester.pump(const Duration(milliseconds: 350));
    await mouse.moveTo(cellCenter(2, 1));
    await tester.pump();
    expect(
      find.text('https://docs.devin.ai/desktop/models#self-serve'),
      findsOneWidget,
    );
    engine.openedUrls.clear();
    engine.writes.clear();
    await mouse.down(cellCenter(2, 1));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.pump();
    expect(engine.openedUrls, [
      'https://docs.devin.ai/desktop/models#self-serve',
    ]);
    expect(engine.writes, isEmpty);

    // 12. Dragging across a URL selects text and must NOT open the URL.
    await tester.pump(const Duration(milliseconds: 350));
    engine.openedUrls.clear();
    await mouse.down(cellCenter(20, 1));
    await mouse.moveTo(cellCenter(28, 1));
    await mouse.up();
    await tester.pump();
    expect(engine.openedUrls, isEmpty);
    expect(tv.controller!.selection, isNotNull);

    // 13. Shift + Click on a URL must NOT open it and must NOT send click to tmux.
    tv.controller!.clearSelection();
    await tester.pump(const Duration(milliseconds: 350));
    engine.openedUrls.clear();
    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await mouse.down(cellCenter(22, 1));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(engine.openedUrls, isEmpty);
    expect(engine.writes, isEmpty);

    // 14. Plain click on a non-link cell in tmux still sends SGR mouse click to tmux.
    await tester.pump(const Duration(milliseconds: 350));
    engine.writes.clear();
    await mouse.moveTo(cellCenter(1, 0));
    await mouse.down(cellCenter(1, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.pump();
    expect(engine.writes, ['\x1b[<0;2;1M', '\x1b[<0;2;1m']);

    // 15. Plain click on a link while selection is active clears selection without opening;
    // Ctrl+Click opens immediately even with active selection.
    await tester.pump(const Duration(milliseconds: 350));
    selectTerminalCellRange(
      tv.terminal,
      tv.controller!,
      const CellOffset(0, 0),
      const CellOffset(4, 0),
    );
    await tester.pump();
    engine.openedUrls.clear();
    await mouse.moveTo(cellCenter(22, 1));
    await mouse.down(cellCenter(22, 1));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.pump();
    expect(engine.openedUrls, isEmpty);
    expect(tv.controller!.selection, isNull);

    await tester.pump(const Duration(milliseconds: 350));
    selectTerminalCellRange(
      tv.terminal,
      tv.controller!,
      const CellOffset(0, 0),
      const CellOffset(4, 0),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await mouse.down(cellCenter(22, 1));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await mouse.removePointer();
    await tester.pump();
    expect(engine.openedUrls, [
      'https://docs.devin.ai/admin/billing/self-serve#how-quotas-work',
    ]);

    // 16. Ctrl+Insert copies active selection and Shift+Insert pastes clipboard.
    selectTerminalCellRange(
      tv.terminal,
      tv.controller!,
      const CellOffset(0, 0),
      const CellOffset(4, 0),
    );
    await tester.pump();
    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.insert, platform: 'windows');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(clipboardText, 'Hello');
    expect(engine.writes, isEmpty);

    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.insert, platform: 'windows');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pumpAndSettle();
    expect(engine.writes, ['Hello']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 400));
  });

  test('DeskTerminal keeps BufferLine anchors attached after scrollUp, scrollDown, deleteLines, wrap, and CSI 3 J', () {
    // Verify the underlying xterm 4.0 bug exists on plain Terminal for documentation.
    final raw = Terminal(maxLines: 100)..resize(40, 6);
    raw.write('\x1b[?1049h');
    for (var i = 0; i < 12; i++) {
      raw.write('line-$i\r\n');
    }
    expect(raw.buffer.lines[0].attached, isFalse);

    // DeskTerminal keeps all rows attached and indexed after every scroll op.
    final tracker = TerminalLinkTracker();
    final term = DeskTerminal(maxLines: 100)..resize(40, 6);
    term.onPrivateOSC = (code, args) {
      if (code == '8') tracker.handleOsc8(term, args);
    };
    final controller = TerminalController();
    addTearDown(controller.dispose);

    void assertAllAttached() {
      final lines = term.buffer.lines;
      for (var i = 0; i < lines.length; i++) {
        expect(lines[i].attached, isTrue, reason: 'row $i detached');
        expect(lines[i].index, i, reason: 'row $i index mismatch');
      }
    }

    term.write('\x1b[?1049h');
    for (var i = 0; i < 12; i++) {
      if (i == 9) {
        term.write(
          '\x1b]8;;https://docs.devin.ai/desktop/models#self-serve\x1b\\Devin 模型单价\x1b]8;;\x1b\\\r\n',
        );
      } else {
        term.write('line-$i\r\n');
      }
    }
    assertAllAttached();

    // Select on a scrolled row -> selection must stay valid and readable.
    selectTerminalCellRange(
      term,
      controller,
      const CellOffset(0, 1),
      const CellOffset(5, 1),
    );
    expect(controller.selection, isNotNull);
    expect(term.buffer.getText(controller.selection), 'line-8');

    // OSC 8 link scrolled up from row 5 to row 2 must still hit-test cleanly.
    final scrolledLink = tracker.hitTest(term, const CellOffset(2, 2));
    expect(scrolledLink?.isOsc8, isTrue);
    expect(
      scrolledLink?.url,
      'https://docs.devin.ai/desktop/models#self-serve',
    );

    // Further scrollUp (CSI S), scrollDown (CSI T), deleteLines (CSI M), DECSTBM, and auto-wrap.
    term.write('\x1b[2S');
    assertAllAttached();
    term.write('\x1b[1T');
    assertAllAttached();
    term.write('\x1b[2;5r\x1b[2;1H\x1b[1M\x1b[r');
    assertAllAttached();
    term.write('\x1b[6;1H${'x' * 45}');
    assertAllAttached();

    // Main buffer CSI 3 J (trimStart) must also keep line indices accurate.
    term.write('\x1b[?1049l');
    for (var i = 0; i < 20; i++) {
      term.write('main-$i\r\n');
    }
    term.write('\x1b[3J');
    assertAllAttached();
    selectTerminalCellRange(
      term,
      controller,
      const CellOffset(0, 0),
      const CellOffset(5, 0),
    );
    expect(controller.selection, isNotNull);
    expect(term.buffer.getText(controller.selection), isNotEmpty);

    tracker.clear();
  });

  testWidgets('Live scrolled tmux pane supports Shift+Left-Drag, plain Left-Drag, and scrolled OSC 8 clicks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var clipboardText = '';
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

    final engine = _InteractionFixtureEngine();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Scrolled Tmux',
      'id': 'st1',
      'ip': '192.0.2.89',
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

    final hostCard = find.byKey(const ValueKey('record-st1'));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();

    engine.event!({'event': 'ready', 'sid': engine.sid});
    // Simulate tmux alt-buffer + mouse mode + heavy scrolling output (Screenshot 1 state).
    final buf = StringBuffer('\x1b[?1049h\x1b[?1000h\x1b[?1002h\x1b[?1006h');
    for (var i = 0; i < 40; i++) {
      if (i == 30) {
        buf.write(
          'Rate 0.95 / 0.97 \x1b]8;;https://www.workbuddy.ai/profile/plans-usage\x1b\\WorkBuddy 消耗明细\x1b]8;;\x1b\\\r\n',
        );
      } else {
        buf.write('output-line-$i sample text\r\n');
      }
    }
    engine.output(buf.toString());
    await tester.pumpAndSettle();

    final viewFinder = find.byType(TerminalView);
    final viewState = tester.state<TerminalViewState>(viewFinder);
    final tv = tester.widget<TerminalView>(viewFinder);
    final render = viewState.renderTerminal;
    final cellSize = render.cellSize;

    // Locate the scrolled row containing 'Rate 0.95 / 0.97'.
    var targetRow = -1;
    for (var r = 0; r < tv.terminal.buffer.lines.length; r++) {
      if (tv.terminal.buffer.lines[r].getText().contains('Rate 0.95 / 0.97')) {
        targetRow = r;
        break;
      }
    }
    expect(targetRow, greaterThanOrEqualTo(0));

    Offset cellCenter(int col, int row) {
      final topLeft = render.localToGlobal(
        render.getOffset(CellOffset(col, row)),
      );
      return topLeft + Offset(cellSize.width * 0.5, cellSize.height * 0.5);
    }

    // 1. Shift + Left-Drag on scrolled row in live tmux pane works and copies via Ctrl+C.
    engine.writes.clear();
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    final shiftDrag = await tester.startGesture(
      cellCenter(5, targetRow),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await shiftDrag.moveTo(cellCenter(15, targetRow));
    await shiftDrag.up();
    await shiftDrag.removePointer();
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(engine.writes, isEmpty);
    expect(tv.controller!.selection, isNotNull);
    expect(tv.terminal.buffer.getText(tv.controller!.selection), '0.95 / 0.97');

    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC, platform: 'windows');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.pump();
    expect(clipboardText, '0.95 / 0.97');
    expect(engine.writes, isEmpty);

    // 2. Plain Left-Drag on scrolled row also selects cleanly.
    final plainDrag = await tester.startGesture(
      cellCenter(0, targetRow),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await plainDrag.moveTo(cellCenter(3, targetRow));
    await plainDrag.up();
    await plainDrag.removePointer();
    await tester.pump();
    expect(tv.controller!.selection, isNotNull);
    expect(tv.terminal.buffer.getText(tv.controller!.selection), 'Rate');

    // 3. Scrolled OSC 8 hyperlink on that row is still clickable.
    tv.controller!.clearSelection();
    await tester.pump(const Duration(milliseconds: 350));
    engine.openedUrls.clear();
    final click = await tester.startGesture(
      cellCenter(20, targetRow),
      kind: ui.PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump(const Duration(milliseconds: 30));
    await click.up();
    await click.removePointer();
    await tester.pump();
    expect(engine.openedUrls, ['https://www.workbuddy.ai/profile/plans-usage']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 400));
  });
}
