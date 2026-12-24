import 'dart:io';
import 'dart:convert';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/main.dart';
import 'package:vkssh/engine.dart';
import 'package:xterm/xterm.dart' show TerminalView;

void main() {
  final dll = Platform.environment['DESK_TEST_DLL'];
  testWidgets('Windows keyboard and SFTP queue through the loopback SSH server', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    late Process service;
    late Directory dir;
    late Engine core;
    late J server;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('desk-keys-');
      service = await Process.start('node', [
        'tests/loopback.cjs',
        '--keyboard',
      ]);
      server = jsonDecode(
        await service.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first,
      );
      core = Engine(libraryPath: dll, storagePath: '${dir.path}/local');
      await core.open();
      core.downloadDir = core.staging;
    });
    Future<void> waitFor(bool Function() check) async {
      for (var i = 0; i < 120 && !check(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(check(), isTrue);
    }

    bool queueIdle() {
      final button = find.descendant(
        of: find.byTooltip('清空记录'),
        matching: find.byType(TextButton),
      );
      return button.evaluate().isNotEmpty &&
          tester.widget<TextButton>(button).onPressed != null;
    }

    Future<void> tap(Finder f, {bool settle = true}) async {
      await tester.tap(f.first);
      await tester.pump(const Duration(milliseconds: 400));
      if (settle) await tester.pumpAndSettle();
    }

    Future<void> fileAction(Finder row, String action) async {
      final mouse = await tester.startGesture(
        tester.getCenter(row),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await mouse.up();
      await mouse.removePointer();
      await tester.pumpAndSettle();
      final option = find.widgetWithText(EntryMenuItem, action);
      expect(tester.widget<EntryMenuItem>(option).enabled, isTrue);
      await tester.tap(option);
      await tester.pump();
    }

    try {
      final profile = blank('本地');
      profile['hosts'].add(<String, dynamic>{
        'name': 'Keyboard',
        'id': uid(),
        'ip': '127.0.0.1',
        'port': server['port'],
        'user': 'tester',
        'secret': server['password'],
        'auth': '密码',
        'monitor': false,
        'proxy': 'direct',
        'integrate': '',
      });
      profile['hosts'].add(<String, dynamic>{
        ...profile['hosts'][0],
        'id': uid(),
        'name': 'SFTP fixture',
        'user': 'prompt',
        'elevate': '/usr/lib/openssh/sftp-server',
      });
      await tester.pumpWidget(
        DeskApp(
          engine: core,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      final keyboardCard = find.byKey(
        ValueKey("record-${profile['hosts'][0]['id']}"),
      );
      await tester.tap(keyboardCard);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(keyboardCard);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await waitFor(() => find.text('信任并连接').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tap(find.text('信任并连接'));
      String screen() => tester
          .widget<TerminalView>(find.byType(TerminalView))
          .terminal
          .buffer
          .getText();
      await waitFor(() => screen().contains('test shell'));
      await tap(find.text('快捷指令'));
      await tap(find.text('当前目录'));
      for (final k in [
        (LogicalKeyboardKey.space, ' '),
        (LogicalKeyboardKey.minus, '-'),
        (LogicalKeyboardKey.keyP, 'P'),
        (LogicalKeyboardKey.enter, null),
      ]) {
        await tester.sendKeyEvent(k.$1, character: k.$2, platform: 'windows');
        await tester.pump();
      }
      await waitFor(() => screen().contains('received=pwd -P!'));
      await tap(find.text('文件'));
      await waitFor(() => find.text('demo').evaluate().isNotEmpty);
      await fileAction(find.text('demo'), '编辑');
      final editor = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await waitFor(() => editor.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.enterText(editor, 'fixture edit');
      await tap(find.text('保存'));
      await waitFor(() => core.requests.isEmpty);
      await fileAction(find.text('demo'), '查看');
      await waitFor(() => find.text('fixture edit').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('关闭预览'));

      // The loopback SFTP stub appends each write to the same test stream.
      // Selecting two files must send them sequentially without losing bytes.
      await tester.runAsync(() async {
        await Directory(core.staging).create(recursive: true);
        await File('${core.staging}/a.txt').writeAsString('first');
        await File('${core.staging}/b.txt').writeAsString('second');
      });
      await tap(find.text('SFTP'));
      await tap(find.byKey(const ValueKey('sftp-left-pick-local')));
      await waitFor(() => find.text('a.txt').evaluate().isNotEmpty);
      await tap(find.byTooltip('全选'));
      expect(find.textContaining('已选 2'), findsOneWidget);
      await tap(find.text('Keyboard').last, settle: false);
      await waitFor(() => find.text('demo').evaluate().isNotEmpty);
      expect(find.textContaining('已选 2'), findsOneWidget);
      await tap(find.text('传输').first);
      await waitFor(() => find.text('已完成').evaluate().length == 2);
      // The directory refresh finishes after all job statuses are updated.
      await waitFor(queueIdle);
      final remoteDemo = find.byTooltip('选择 demo').last;
      await fileAction(remoteDemo, '下载');
      await waitFor(() => find.text('已完成').evaluate().length == 3);
      await waitFor(queueIdle);
      await waitFor(() => find.text('demo').evaluate().length >= 3);
      await tester.runAsync(() async {
        expect(
          await File('${core.staging}/demo').readAsString(),
          'firstsecond',
        );
      });
      await fileAction(remoteDemo, '下载');
      await waitFor(() => find.text('失败').evaluate().isNotEmpty);
      await waitFor(queueIdle);
      await tap(find.byTooltip('清空记录'));
      expect(find.text('暂无传输记录'), findsOneWidget);

      await tester.runAsync(() async {
        await Directory('${core.staging}/.folder').create();
        await File('${core.staging}/.folder/pixel.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );

        final hidden = await File(
          '${core.staging}/.folder/native.txt',
        ).writeAsString('hidden attribute');
        expect(
          (await Process.run('attrib.exe', ['+h', hidden.path])).exitCode,
          0,
        );
      });
      await tap(find.byTooltip('刷新').first);
      await waitFor(() => find.text('.folder').evaluate().isNotEmpty);
      await tap(find.text('.folder'));
      expect(find.textContaining('已选 1'), findsOneWidget);
      expect(find.text('native.txt'), findsNothing);
      Future<void> doubleTap(String name) async {
        await tester.tap(find.text(name).first);
        await tester.pump(const Duration(milliseconds: 90));
        await tester.tap(find.text(name).first);
        await tester.pump();
      }

      await doubleTap('.folder');
      await waitFor(() => find.text('native.txt').evaluate().isNotEmpty);
      await tap(find.byTooltip('不显示隐藏文件').first);
      expect(find.text('native.txt'), findsNothing);
      await tap(find.byTooltip('显示隐藏文件').first);
      await doubleTap('native.txt');
      await waitFor(() => find.text('hidden attribute').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('关闭预览'));
      await doubleTap('pixel.png');
      await waitFor(() => find.byType(InteractiveViewer).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('关闭预览'));
      await tap(find.byTooltip('上一级目录').first);
      await waitFor(() => find.text('a.txt').evaluate().isNotEmpty);

      // Drive the actual Dart -> DLL -> SSH permission prompt, and return a
      // synthetic test response unrelated to the SSH authentication secret.
      await tap(find.byTooltip('断开 SFTP'));
      await tap(find.text('SFTP fixture'), settle: false);
      await waitFor(() => find.text('sudo 密码（仅本次）').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(find.byType(TextFormField).last, 'fixture-answer');
      await tap(find.text('确认'), settle: false);
      await waitFor(() => find.text('readme.txt').evaluate().isNotEmpty);
      expect(find.text('prompt → root (sudo)'), findsOneWidget);
      await doubleTap('readme.txt');
      await waitFor(() => find.text('read only preview').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('关闭预览'));
      await tap(find.byTooltip('选择 notes'));
      await tap(find.byTooltip('选择 readme.txt'));
      expect(find.textContaining('已选 2'), findsOneWidget);
      await tap(find.text('传输').last);
      await waitFor(
        () =>
            find.text('有跳过').evaluate().isNotEmpty &&
            find.text('已完成').evaluate().isNotEmpty,
      );
      await tester.runAsync(() async {
        expect(
          await File('${core.staging}/notes/.example').readAsString(),
          'local fixture\n',
        );
        expect(
          await File('${core.staging}/readme.txt').readAsString(),
          'read only preview',
        );
        expect(await Directory('${core.staging}/notes/empty').exists(), isTrue);
      });
      expect(jsonEncode(profile), isNot(contains('fixture-answer')));
      await tap(find.byTooltip('断开 SFTP'));
      profile['hosts'][1]['sudoPassword'] = 'fixture-answer';
      await tap(find.text('SFTP fixture'), settle: false);
      await waitFor(
        () => find.text('prompt → root (sudo)').evaluate().isNotEmpty,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('sudo 密码（仅本次）'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        core.stop();
        await service.stdin.close();
        await service.exitCode.timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            service.kill();
            return -1;
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await dir.delete(recursive: true);
      });
    }
  }, skip: dll == null || !Platform.isWindows);
}
