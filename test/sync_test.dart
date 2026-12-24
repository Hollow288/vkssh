import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/main.dart';
import 'package:vkssh/engine.dart';

// Keep the real vault transport, but keep app update checks off the internet.
class LocalNetwork extends HttpOverrides {
  bool offline = false;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (uri) {
          if (uri.host != '127.0.0.1' || offline) {
            throw const SocketException('Offline');
          }
          return 'DIRECT';
        };
}

J profile(String label) => blank(label)
  ..['hosts'] = [
    {
      'id': uid(),
      'name': 'host-$label',
      'user': 'tester',
      'ip': '192.0.2.1',
      'port': 22,
      'auth': '密码',
      'secret': uid(),
      'sudoPassword': uid(),
      'elevate': '/usr/lib/openssh/sftp-server',
      'proxy': 'direct',
      'os': 'ubuntu',
    },
  ]
  ..['proxies'] = [
    {
      'id': uid(),
      'name': 'proxy-$label',
      'type': 'SOCKS5',
      'ip': '192.0.2.2',
      'port': 1080,
      'user': 'proxyuser',
      'psecret': uid(),
    },
  ]
  ..['items'] = [
    {'name': 'folder-$label', 'id': 'folder', 'parent': '', 'dir': true},
    {
      'name': 'cmd-$label',
      'id': uid(),
      'parent': 'folder',
      'cmd': 'echo $label',
    },
  ]
  ..['known'] = {'server-$label': uid()};

J snapshot(J p) => {for (final k in collections) k: p[k]};

class SyncFixture {
  SyncFixture(this.tester);
  final WidgetTester tester;
  final network = LocalNetwork();
  late Directory dir;
  late Process service;
  late String url, token, secondToken;
  final phrase = uid();
  final local = <String, dynamic>{
    'people': [profile('First'), profile('A')],
    'user': 1,
    'ui': <String, dynamic>{},
  };
  final remote = profile('B');
  Engine engine([String device = 'local']) => Engine(
    libraryPath: Platform.environment['DESK_TEST_DLL'],
    storagePath: '${dir.path}/$device',
  );

  dynamic get desk => tester.state(find.byType(Desk)) as dynamic;
  J get current => desk.p;
  SyncState get cloud => desk.cloud;

  Future<void> start(File entry, {bool empty = false}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final original = HttpOverrides.current;
    HttpOverrides.global = network;
    addTearDown(() => HttpOverrides.global = original);
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('vkssh-sync-');
      addTearDown(() => dir.delete(recursive: true));
      service = await Process.start('node', [
        'tests/sync_server.cjs',
        '${dir.path}/cloud',
        entry.path,
      ]);
      addTearDown(() async {
        await service.stdin.close();
        await service.exitCode.timeout(const Duration(seconds: 10));
      });
      service.stderr.transform(utf8.decoder).listen((_) {});
      final server = jsonDecode(
        await service.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first
            .timeout(const Duration(seconds: 90)),
      );
      url = 'http://127.0.0.1:${server['port']}';
      token = server['token'];
      secondToken = server['secondToken'];
      final core = engine();
      await core.open();
      try {
        await core.request('save', {'data': local});
        if (!empty) {
          final box = await core.request('seal', {
            'data': snapshot(remote),
            'phrase': phrase,
            'legacy': true,
          });
          final client = HttpClient();
          try {
            final req = await client.putUrl(Uri.parse('$url/vault/demo'));
            req.headers.set('Authorization', 'Bearer $token');
            req.headers.contentType = ContentType.json;
            req.write(jsonEncode({'rev': 0, 'box': box}));
            final res = await req.close();
            await res.drain<void>();
            expect(res.statusCode, 200);
          } finally {
            client.close(force: true);
          }
        }
      } finally {
        await core.request('lock');
        core.stop();
      }
    });
  }

  // Inspect the decrypted database with a fresh engine while the app is closed.
  Future<J> readDisk({J? expectedUpload}) async =>
      (await tester.runAsync(() async {
        final core = engine();
        final data = await core.open();
        try {
          if (expectedUpload != null) {
            // Check the whole wire payload before the client's field filtering.
            final client = HttpClient();
            try {
              final req = await client.getUrl(Uri.parse('$url/vault/demo'));
              req.headers.set('Authorization', 'Bearer $token');
              final res = await req.close();
              expect(res.statusCode, 200);
              final raw = jsonDecode(await res.transform(utf8.decoder).join());
              expect(raw['rev'], expectedUpload['sync']['rev']);
              final upload = await core.request('unseal', {
                'phrase': phrase,
                'box': raw['box'],
              });
              expect(upload, snapshot(expectedUpload));
            } finally {
              client.close(force: true);
            }
          }
          return data;
        } finally {
          await core.request('lock');
          core.stop();
        }
      }))!;

  // Revoke the fixture's device through the same admin API as the console.
  Future<void> revokeDevice() async {
    await tester.runAsync(() async {
      final wasOffline = network.offline;
      network.offline = false;
      final client = HttpClient();
      try {
        final api = Uri.parse('$url/api/v1/');
        final setup = await client.postUrl(api.resolve('setup'));
        setup.headers.set('X-Vkssh', '1');
        setup.headers.contentType = ContentType.json;
        setup.write(
          jsonEncode({
            'name': 'admin',
            'password': uid(),
            'code': File(
              '${dir.path}/cloud/setup.key',
            ).readAsStringSync().trim(),
          }),
        );
        final res = await setup.close();
        await res.drain<void>();
        expect(res.statusCode, 200);
        final devices = await client.getUrl(
          api.resolve('devices?account=demo'),
        );
        devices.cookies.addAll(res.cookies);
        final rows = jsonDecode(
          await (await devices.close()).transform(utf8.decoder).join(),
        );
        final revoke = await client.postUrl(
          api.resolve('devices/${rows.single['id']}/revoke?account=demo'),
        );
        revoke.cookies.addAll(res.cookies);
        revoke.headers.set('X-Vkssh', '1');
        final result = await revoke.close();
        await result.drain<void>();
        expect(result.statusCode, 200);
      } finally {
        client.close(force: true);
        network.offline = wasOffline;
      }
    });
  }

  Future<void> waitForIdle() async {
    for (var i = 0; i < 250; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 32));
      if (desk.failure != null) fail(desk.failure);
      if (desk.loaded && !cloud.busy && desk.core.requests.isEmpty) return;
    }
    fail('App did not settle: ${cloud.state} ${cloud.error}');
  }

  Future<void> open([String device = 'local']) async {
    await tester.pumpWidget(DeskApp(engine: engine(device)));
    await waitForIdle();
    await tester.pumpAndSettle();
  }

  Future<void> close({bool prepare = true}) async {
    if (prepare) {
      final result = desk.prepareExit() as Future<bool>;
      await waitForIdle();
      expect(await result, isTrue);
    }
    await tester.pumpWidget(const SizedBox());
  }

  Future<void> tap(Finder f) async {
    await tester.tap(f.first);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();
  }

  Future<void> accounts() async {
    await tap(find.byTooltip('菜单'));
    await tap(find.text('账户与同步'));
  }

  Future<void> login({
    String account = 'demo',
    String? key,
    String? pass,
    bool temporary = false,
  }) async {
    final fields = find.byType(TextFormField);
    for (final (index, value) in [
      url,
      account,
      key ?? token,
      pass ?? phrase,
    ].indexed) {
      await tester.enterText(fields.at(index), value);
    }
    await tap(find.text(temporary ? '临时登录' : '登录并同步'));
    await waitForIdle();
  }

  void checkCloud(int rev, {String account = 'demo', bool temporary = false}) {
    expect(cloud.online, isTrue, reason: cloud.error);
    expect(cloud.temporary, temporary);
    expect(current['sync']['rev'], rev);
    expect(current['sync']['dirty'], isFalse);
    expect(
      find.widgetWithText(TextButton, temporary ? '临时 · $account' : account),
      findsOneWidget,
    );
  }

  Future<void> waitUntil(
    bool Function() predicate, {
    String reason = 'condition not met',
    int maxTicks = 250,
  }) async {
    for (var i = 0; i < maxTicks; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 32));
      if (desk.failure != null) fail(desk.failure);
      if (predicate()) return;
    }
    fail('Timed out waiting for $reason: ${cloud.state} ${cloud.error}');
  }

  Future<void> hosts(String name, String absent) async {
    await tap(find.byKey(const ValueKey('open-hosts')));
    expect(find.text(name), findsOneWidget);
    expect(find.text(absent), findsNothing);
  }

  Future<void> checkLibrary(String visible, String hidden) async {
    await tap(find.text('代理'));
    expect(find.text('proxy-$visible'), findsOneWidget);
    expect(find.text('proxy-$hidden'), findsNothing);
    await tap(find.text('快捷指令'));
    expect(find.text('folder-$hidden'), findsNothing);
    await tap(find.text('folder-$visible'));
    expect(find.text('cmd-$visible'), findsOneWidget);
    expect(find.text('cmd-$hidden'), findsNothing);
  }

  Future<void> renameHost(String name) async {
    await hosts('host-B', 'host-A');
    final card = find.text('host-B');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    await tap(find.byTooltip('编辑主机'));
    await mouse.removePointer();
    await tester.enterText(find.widgetWithText(TextFormField, 'host-B'), name);
    await tap(find.text('保存'));
    await tester.pump(const Duration(milliseconds: 450));
    await waitForIdle();
  }
}

void main() {
  final path = Platform.environment['DESK_TEST_DLL'];
  final serviceDir = Platform.environment['VKSSH_SERVICE_DIR'];
  final entry = File('${serviceDir ?? '../vkssh-service'}/sync.cjs').absolute;
  final skip =
      !Platform.isWindows ||
      path == null ||
      (serviceDir == null && !entry.existsSync());

  void scenario(
    String name,
    Future<void> Function(SyncFixture) run, {
    bool empty = false,
  }) {
    testWidgets(name, (tester) async {
      final f = SyncFixture(tester);
      await f.start(entry, empty: empty);
      try {
        await f.open();
        await run(f);
      } finally {
        await tester.pumpWidget(const SizedBox());
      }
    }, skip: skip);
  }

  scenario('Local A, cloud B, auto push, restart, sign out and re-login', (
    f,
  ) async {
    await f.hosts('host-A', 'host-B');
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    expect(snapshot(f.current), snapshot(f.remote));
    expect(f.current['known'], isEmpty);
    await f.renameHost('renamed');
    f.checkCloud(2);
    expect(f.current['hosts'].first['name'], 'renamed');
    final host = f.current['hosts'].first;
    for (final k in ['secret', 'sudoPassword', 'os']) {
      expect(host[k], f.remote['hosts'].first[k]);
    }
    await f.close();

    final stored = await f.readDisk();
    final linked = stored['people'][stored['user']];
    expect(linked['sync']['token'], f.token);
    expect(linked['sync']['phrase'], f.phrase);
    for (final folder in ['local', 'cloud']) {
      final files = Directory(
        '${f.dir.path}/$folder',
      ).listSync().whereType<File>();
      expect(files, isNotEmpty);
      for (final file in files) {
        final bytes = latin1.decode(file.readAsBytesSync());
        for (final secret in [
          f.token,
          f.phrase,
          f.remote['hosts'].first['secret'],
          f.remote['hosts'].first['sudoPassword'],
          f.remote['proxies'].first['psecret'],
        ]) {
          expect(bytes.contains(secret), isFalse);
        }
      }
    }

    await f.open();
    f.checkCloud(2);
    await f.hosts('renamed', 'host-A');
    await f.checkLibrary('B', 'A');
    await f.tap(find.widgetWithText(TextButton, 'demo'));
    await f.tap(find.text('退出登录'));
    await f.waitForIdle();
    expect(f.cloud.online, isFalse);
    expect(f.cloud.token, isEmpty);
    expect(f.cloud.phrase, isEmpty);
    expect(find.widgetWithText(TextButton, 'A'), findsOneWidget);
    await f.hosts('host-A', 'renamed');
    await f.checkLibrary('A', 'B');
    // Do not let another save at shutdown mask a missing logout write.
    await f.close(prepare: false);
    expect(await f.readDisk(expectedUpload: linked), f.local);

    await f.open();
    expect(f.cloud.online, isFalse);
    await f.hosts('host-A', 'renamed');
    await f.accounts();
    await f.login();
    f.checkCloud(2);
    expect(snapshot(f.current), snapshot(linked));
    await f.close();
    await f.open('second-device');
    await f.accounts();
    await f.login();
    f.checkCloud(2);
    expect(snapshot(f.current), snapshot(linked));
  });

  scenario(
    'Empty vault cannot silently import local hosts, proxies or commands',
    (f) async {
      await f.accounts();
      await f.login();
      f.checkCloud(1);
      expect(f.current['hosts'], isEmpty);
      expect(f.current['proxies'], isEmpty);
      expect(jsonEncode(f.current['items']), isNot(contains('cmd-First')));
      await f.close();
      await f.open('second-device');
      await f.accounts();
      await f.login();
      f.checkCloud(1);
      expect(f.current['hosts'], isEmpty);
      expect(f.current['proxies'], isEmpty);
    },
    empty: true,
  );

  scenario('Rejected login never changes the selected local profile or disk', (
    f,
  ) async {
    await f.accounts();
    await f.login(key: uid());
    expect(f.cloud.online, isFalse);
    expect(find.text('账户或访问令牌无效'), findsOneWidget);
    expect(f.desk.data, f.local);
    await f.login(pass: uid());
    expect(f.cloud.online, isFalse);
    expect(find.text('口令错误或数据损坏'), findsOneWidget);
    expect(f.desk.data, f.local);
    await f.close();
    expect(await f.readDisk(), f.local);
  });

  scenario('Offline startup hides B but permits a later automatic login', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    await f.close();
    f.network.offline = true;
    await f.open();
    expect(f.cloud.online, isFalse);
    expect(find.widgetWithText(TextButton, '云端待重连'), findsOneWidget);
    await f.hosts('host-A', 'host-B');
    // Automatic background retry restores cloud login once network returns.
    f.network.offline = false;
    await f.tester.pump(const Duration(seconds: 6));
    await f.waitForIdle();
    f.checkCloud(1);
    await f.hosts('host-B', 'host-A');
  });

  scenario('Revoked device cannot auto-login or retain a synced copy', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    await f.close();
    await f.revokeDevice();
    await f.open();
    expect(f.cloud.online, isFalse);
    expect(f.cloud.error, '账户或访问令牌无效');
    await f.hosts('host-A', 'host-B');
    await f.close(prepare: false);
    expect(await f.readDisk(), f.local);
  });

  scenario('Offline logout discards pending changes only after confirmation', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    f.network.offline = true;
    await f.renameHost('unpublished');
    await f.close();
    await f.open();
    await f.hosts('host-A', 'unpublished');
    await f.accounts();
    await f.tap(find.text('退出登录'));
    await f.tap(find.text('确认'));
    await f.waitForIdle();
    await f.close(prepare: false);
    expect(await f.readDisk(), f.local);
    f.network.offline = false;
    await f.open();
    expect(f.cloud.online, isFalse);
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    await f.hosts('host-B', 'unpublished');
  });

  scenario('Revocation immediately signs out online device and purges disk', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    final dpapiFile = File('${f.dir.path}/local/vault.dpapi');
    final beforeDpapi = dpapiFile.readAsBytesSync();
    await f.waitUntil(() => f.cloud.watching, reason: 'SSE watch active');
    await f.revokeDevice();
    await f.waitUntil(
      () => !f.cloud.online && f.desk.core.requests.isEmpty,
      reason: 'live revocation logout',
    );
    expect(f.cloud.error, '账户或访问令牌无效');
    expect(f.cloud.token, isEmpty);
    expect(f.cloud.phrase, isEmpty);
    await f.hosts('host-A', 'host-B');
    expect(dpapiFile.readAsBytesSync(), isNot(beforeDpapi));
    await f.close(prepare: false);
    expect(await f.readDisk(), f.local);
  });

  scenario('Revocation during push discards pending edits and purges disk', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    f.network.offline = true;
    f.cloud.watchClient?.close(force: true);
    await f.renameHost('not-synced');
    expect(f.current['sync']['dirty'], isTrue);
    await f.revokeDevice();
    f.network.offline = false;
    await f.accounts();
    await f.tap(find.text('重试'));
    await f.waitUntil(
      () => !f.cloud.online && f.desk.core.requests.isEmpty,
      reason: 'revoked push purge',
    );
    expect(f.cloud.error, '账户或访问令牌无效');
    await f.hosts('host-A', 'not-synced');
    await f.close(prepare: false);
    final stored = await f.readDisk();
    expect(stored, f.local);
    expect(jsonEncode(stored), isNot(contains('not-synced')));
    expect(jsonEncode(stored), isNot(contains(f.token)));
    expect(jsonEncode(stored), isNot(contains(f.phrase)));
  });

  scenario('Normal logout rotates key, purges disk, and keeps transfer files', (
    f,
  ) async {
    final staging = Directory('${f.dir.path}/local/transfer')
      ..createSync(recursive: true);
    final kept = File('${staging.path}/keep-me.txt')..writeAsStringSync('keep');
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    final dpapiFile = File('${f.dir.path}/local/vault.dpapi');
    final beforeDpapi = dpapiFile.readAsBytesSync();
    await f.tap(find.text('退出登录'));
    await f.waitForIdle();
    expect(f.cloud.online, isFalse);
    expect(kept.existsSync(), isTrue);
    expect(dpapiFile.readAsBytesSync(), isNot(beforeDpapi));
    await f.close(prepare: false);
    expect(await f.readDisk(), f.local);
  });

  scenario(
    'Temporary login stays memory-only and clears transfer staging on logout',
    (f) async {
      final staging = Directory('${f.dir.path}/local/transfer')
        ..createSync(recursive: true);
      final tempFile = File('${staging.path}/secret.txt')
        ..writeAsStringSync('secret');
      final nested = Directory('${staging.path}/sub')..createSync();
      File('${nested.path}/nested.txt').writeAsStringSync('nested');

      await f.accounts();
      await f.login(temporary: true);
      f.checkCloud(1, temporary: true);
      await f.renameHost('temp-renamed');
      f.checkCloud(2, temporary: true);

      // Even while logged in, temporary mode never persists cloud data to disk.
      final diskDuring = await f.readDisk();
      expect(diskDuring, f.local);
      expect(jsonEncode(diskDuring), isNot(contains('temp-renamed')));
      expect(jsonEncode(diskDuring), isNot(contains(f.token)));
      expect(jsonEncode(diskDuring), isNot(contains(f.phrase)));

      await f.tap(find.widgetWithText(TextButton, '临时 · demo'));
      await f.tap(find.text('退出登录'));
      await f.waitForIdle();
      expect(f.cloud.online, isFalse);
      expect(f.cloud.temporary, isFalse);
      expect(tempFile.existsSync(), isFalse);
      expect(nested.existsSync(), isFalse);
      await f.hosts('host-A', 'temp-renamed');
      await f.close(prepare: false);
      expect(await f.readDisk(), f.local);
    },
  );

  scenario(
    'Temporary login auto-exits and clears transfer staging on live revocation',
    (f) async {
      final staging = Directory('${f.dir.path}/local/transfer')
        ..createSync(recursive: true);
      final tempFile = File('${staging.path}/download.bin')
        ..writeAsStringSync('payload');

      await f.accounts();
      await f.login(temporary: true);
      f.checkCloud(1, temporary: true);
      await f.waitUntil(() => f.cloud.watching, reason: 'SSE watch active');
      await f.revokeDevice();
      await f.waitUntil(
        () => !f.cloud.online && !tempFile.existsSync(),
        reason: 'temporary live revocation cleanup',
      );
      expect(f.cloud.error, '账户或访问令牌无效');
      expect(f.cloud.temporary, isFalse);
      expect(tempFile.existsSync(), isFalse);
      await f.hosts('host-A', 'host-B');
      await f.close(prepare: false);
      expect(await f.readDisk(), f.local);
    },
  );

  scenario(
    'Temporary login auto-exits and clears staging when offline timeout expires',
    (f) async {
      final staging = Directory('${f.dir.path}/local/transfer')
        ..createSync(recursive: true);
      final tempFile = File('${staging.path}/offline.txt')
        ..writeAsStringSync('offline');

      await f.accounts();
      f.cloud.tempOfflineTimeout = const Duration(milliseconds: 350);
      await f.login(temporary: true);
      f.checkCloud(1, temporary: true);
      await f.waitUntil(() => f.cloud.watching, reason: 'SSE watch active');

      f.network.offline = true;
      f.cloud.watchClient?.close(force: true);
      await f.waitUntil(
        () => !f.cloud.online && !tempFile.existsSync(),
        reason: 'temporary offline timeout logout',
      );
      expect(f.cloud.error, contains('临时会话已自动退出'));
      expect(tempFile.existsSync(), isFalse);
      await f.hosts('host-A', 'host-B');
      await f.close(prepare: false);
      expect(await f.readDisk(), f.local);
    },
  );

  scenario('Cancelled logout preserves offline edits for retry after restart', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    f.network.offline = true;
    await f.renameHost('offline-edit');
    expect(f.current['sync']['dirty'], isTrue);
    await f.accounts();
    await f.tap(find.text('退出登录'));
    await f.tap(find.text('取消'));
    expect(f.cloud.online, isTrue);
    expect(f.current['hosts'].first['name'], 'offline-edit');
    await f.close();
    await f.open();
    await f.hosts('host-A', 'offline-edit');
    await f.accounts();
    f.network.offline = false;
    await f.tap(find.text('重试'));
    await f.waitForIdle();
    f.checkCloud(2);
    await f.hosts('offline-edit', 'host-A');
    await f.close();
    await f.open('other-device');
    await f.accounts();
    await f.login();
    f.checkCloud(2);
    await f.hosts('offline-edit', 'host-A');
  });

  scenario('Two different accounts never inherit each other’s records', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    await f.tap(find.text('退出登录'));
    await f.waitForIdle();
    await f.login(account: 'other', key: f.secondToken, pass: uid());
    f.checkCloud(1, account: 'other');
    expect(f.current['hosts'], isEmpty);
    expect(f.current['proxies'], isEmpty);
    await f.close();
    final stored = jsonEncode(await f.readDisk());
    expect(stored, isNot(contains(f.token)));
    expect(stored, isNot(contains(f.phrase)));
    expect(stored, isNot(contains('host-B')));
    await f.open();
    f.checkCloud(1, account: 'other');
    await f.accounts();
    await f.tap(find.text('退出登录'));
    await f.waitForIdle();
    expect(f.desk.data, f.local);
    await f.login();
    f.checkCloud(1);
    expect(snapshot(f.current), snapshot(f.remote));
  });

  scenario('Concurrent offline and remote edits require conflict resolution', (
    f,
  ) async {
    await f.accounts();
    await f.login();
    f.network.offline = true;
    await f.renameHost('offline-edit');
    expect(f.current['sync']['dirty'], isTrue);
    await f.close();
    f.network.offline = false;
    await f.open('other-device');
    await f.accounts();
    await f.login();
    await f.renameHost('newer-version');
    f.checkCloud(2);
    await f.close();
    await f.open();
    expect(f.cloud.state, '版本冲突');
    await f.hosts('offline-edit', 'newer-version');
    await f.accounts();
    await f.tap(find.text('保留云端'));
    await f.tap(find.text('确认'));
    await f.waitForIdle();
    f.checkCloud(2);
    await f.hosts('newer-version', 'offline-edit');
    await f.accounts();
    await f.tap(find.text('退出登录'));
    await f.waitForIdle();
    await f.close(prepare: false);
    expect(await f.readDisk(), f.local);
  });

  scenario('Legacy synced-only database is hidden until authentication', (
    f,
  ) async {
    await f.close();
    await f.tester.runAsync(() async {
      final legacy = profile('Legacy');
      legacy['sync'] = {'url': f.url, 'account': 'demo', 'rev': 1};
      final core = f.engine();
      await core.open();
      await core.request('save', {
        'data': {
          'people': [legacy],
        },
      });
      await core.request('lock');
      core.stop();
    });
    await f.open();
    expect(f.cloud.online, isFalse);
    expect(find.text('host-Legacy'), findsNothing);
    await f.accounts();
    await f.login();
    f.checkCloud(1);
    await f.hosts('host-B', 'host-Legacy');
    await f.accounts();
    await f.tap(find.text('退出登录'));
    await f.waitForIdle();
    await f.close(prepare: false);
    final disk = await f.readDisk();
    expect(disk['people'].single['name'], '本地');
    expect(disk['people'].single['hosts'], isEmpty);
    expect(disk['people'].single['sync'], isEmpty);
  });
}
