import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/engine.dart';
import 'package:vkssh/main.dart';

class _ItalicFixtureEngine extends Engine {
  @override
  bool get desktopWindow => false;
  @override
  Future<J> open() async => {};
  @override
  void send(String op, [J args = const {}]) {}
  @override
  Future<dynamic> request(String op, [J args = const {}]) async => true;
  @override
  void stop() {}
}

void main() {
  test('DeskTerminalStyle avoids Windows double-skew italic simulation', () {
    final win = DeskTerminalStyle(
      fontFamily: 'JetBrains Mono',
      fontSize: 14,
      height: 1.28,
      customItalic: true,
    );
    final placeholder = win.toTextStyle(
      color: Colors.white,
      bold: true,
      italic: true,
      underline: true,
    );
    expect(placeholder.fontStyle, FontStyle.normal);
    expect(placeholder.color, Colors.transparent);
    expect(placeholder.decoration, TextDecoration.none);

    final overlay = win.toItalicOverlayStyle(
      color: Colors.white,
      bold: true,
      underline: true,
    );
    expect(overlay.fontStyle, FontStyle.normal);
    expect(overlay.color, Colors.white);
    expect(overlay.fontWeight, const FontWeight(650));
    expect(overlay.decoration, TextDecoration.underline);
    if (Platform.isWindows) {
      expect(overlay.fontFamilyFallback, contains('Microsoft YaHei UI'));
    }

    final native = DeskTerminalStyle(
      fontFamily: 'JetBrains Mono',
      fontSize: 14,
      height: 1.28,
      customItalic: false,
    );
    final nativeItalic = native.toTextStyle(color: Colors.white, italic: true);
    expect(nativeItalic.fontStyle, FontStyle.italic);
    expect(nativeItalic.color, Colors.white);
  });

  testWidgets('Windows terminal mounts italic overlay for italic ANSI output', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _ItalicFixtureEngine();
    final profile = blank('本地');
    profile['hosts'].add(<String, dynamic>{
      'name': 'Italic Host',
      'id': 'it1',
      'ip': '192.0.2.41',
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
    final hostCard = find.byKey(const ValueKey('record-it1'));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(hostCard);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();
    engine.event!({'event': 'ready', 'sid': 1});
    engine.event!({
      'event': 'data',
      'sid': 1,
      'bytes': base64Encode(utf8.encode('\x1b[1;3m最简版 (单轮对话)\x1b[0m\r\n')),
    });
    await tester.pump();

    if (Platform.isWindows) {
      expect(
        find.byKey(const ValueKey('terminal-italic-overlay')),
        findsOneWidget,
      );
    }

    await tester.pumpWidget(const SizedBox());
  });
}
