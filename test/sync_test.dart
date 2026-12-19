import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/main.dart';
import 'package:vkssh/engine.dart';

class LocalNetwork extends HttpOverrides {}

void main() {
  final path = Platform.environment['DESK_TEST_DLL'];
  final serviceDir = Platform.environment['VKSSH_SERVICE_DIR'];
  final entry = File('${serviceDir ?? '../vkssh-service'}/sync.cjs').absolute;
  final missingService = serviceDir == null && !entry.existsSync();
  testWidgets('Native sync, auto push and second profile pull', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    late Process service;
    late Directory dir;
    late Engine core;
    late J server;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('desk-sync-');
      service = await Process.start('node', [
        'tests/sync_server.cjs',
        '${dir.path}/cloud',
        entry.path,
      ]);
      server = jsonDecode(
        await service.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first,
      );
      core = Engine(libraryPath: path, storagePath: '${dir.path}/local');
      await core.open();
    });
    Future<void> tap(Finder f) async {
      await tester.tap(f.first);
      await tester.pump(const Duration(milliseconds: 380));
      await tester.pumpAndSettle();
    }

    Future<void> invoke(String name, J profile, int rev) async {
      final b = tester.widget<TextButton>(
        find.widgetWithText(TextButton, name).first,
      );
      await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          b.onPressed!();
          for (int i = 0; i < 100 && profile['sync']['rev'] != rev; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }, LocalNetwork()),
      );
      await tester.pumpAndSettle();
      expect(profile['sync']['rev'], rev);
      expect(profile['sync']['dirty'], isFalse);
    }

    Future<void> login(J profile, int rev) async {
      await tester.pumpWidget(
        DeskApp(
          key: UniqueKey(),
          engine: core,
          seed: {
            'people': [profile],
            'ui': <String, dynamic>{},
          },
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.byTooltip('菜单'));
      await tap(find.text('设置'));
      await tap(find.text('账户与同步'));
      final fields = find.byType(TextFormField);
      for (final e in [
        'http://127.0.0.1:${server['port']}',
        'demo',
        server['token'],
        'phrase-${server['token']}',
      ].indexed) {
        await tester.enterText(fields.at(e.$1), e.$2);
      }
      await invoke('登录并同步', profile, rev);
    }

    try {
      final first = blank('first');
      first['hosts'].add({
        'id': uid(),
        'name': 'testhost',
        'user': 'demo',
        'ip': '192.0.2.1',
        'port': 22,
        'auth': '密码',
        'secret': uid(),
        'sudoPassword': uid(),
        'elevate': '/usr/lib/openssh/sftp-server',
        'proxy': 'direct',
        'os': 'ubuntu',
      });
      await login(first, 1);
      await tap(find.text('主机'));
      await tap(find.text('testhost'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'testhost'),
        'renamed',
      );
      await invoke('保存', first, 2);
      expect(first['hosts'].first['name'], 'renamed');
      final second = blank('second');
      await login(second, 2);
      expect(second['hosts'].first['name'], 'renamed');
      expect(second['hosts'].first['os'], 'ubuntu');
      expect(second['hosts'].first['secret'], first['hosts'].first['secret']);
      expect(
        second['hosts'].first['sudoPassword'],
        first['hosts'].first['sudoPassword'],
      );
      // The service can store data in SQLite and its WAL, or a JSON file.
      final files = Directory('${dir.path}/cloud').listSync().whereType<File>();
      expect(files, isNotEmpty);
      for (final file in files) {
        // The generated credentials are ASCII. Preserve all bytes in binary files.
        final content = latin1.decode(file.readAsBytesSync());
        expect(content, isNot(contains(first['hosts'].first['sudoPassword'])));
        expect(content, isNot(contains(first['hosts'].first['secret'])));
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await core.request('lock');
        core.stop();
        await service.stdin.close();
        await service.exitCode.timeout(const Duration(seconds: 5));
        await dir.delete(recursive: true);
      });
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  }, skip: path == null || !Platform.isWindows || missingService);
}
