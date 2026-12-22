import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/engine.dart';
import 'package:vkssh/main.dart';

class _DualSftpEngine extends Engine {
  int sid = 0;
  final connects = <(int, String)>[];
  final closed = <int>[];
  final rpcs = <(String, J)>[];
  final Map<int, List<J>> listingBySid = {};

  @override
  bool get desktopWindow => true;
  @override
  bool get supportsFolderPicker => true;
  @override
  Future<J> open() async => {};

  @override
  void send(String op, [J args = const {}]) {
    if (op == 'connect') {
      sid = args['sid'] as int;
      connects.add((sid, (args['host'] as J)['name'] as String));
    } else if (op == 'close') {
      closed.add(args['sid'] as int);
    }
  }

  @override
  Future<dynamic> request(String op, [J args = const {}]) async {
    rpcs.add((op, Map<String, dynamic>.from(args)));
    final id = args['sid'] as int?;
    if (op == 'list') {
      return listingBySid[id] ?? <J>[];
    }
    if (op == 'relay' || op == 'upload' || op == 'download') {
      return args['folder'] == true ? {'bytes': 2048, 'skipped': 0} : 512;
    }
    if (op == 'walk') {
      return {
        'entries': [
          {
            'relPath': 'logs',
            'remotePath': '/srv/b/logs',
            'folder': true,
            'size': 0,
            'time': 1700000000,
          },
          {
            'relPath': 'logs/app.log',
            'remotePath': '/srv/b/logs/app.log',
            'folder': false,
            'size': 128,
            'time': 1700000000,
          },
        ],
        'skipped': 0,
      };
    }
    return true;
  }

  @override
  void stop() {}
}

void main() {
  testWidgets(
    'SFTP removes pick-local-file, supports left remote server relay, adaptive buttons, and external drag in/out',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dir = Directory.systemTemp.createTempSync('vkssh-dual-sftp-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final droppedFile = File('${dir.path}${Platform.pathSeparator}drop.txt')
        ..writeAsStringSync('hello drop');

      final dragOutCalls = <J>[];
      final bus =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      bus.setMockMethodCallHandler(platform, (call) async {
        if (call.method == 'startDragOut') {
          dragOutCalls.add(Map<String, dynamic>.from(call.arguments as Map));
          return 'copied';
        }
        return null;
      });
      addTearDown(() => bus.setMockMethodCallHandler(platform, null));

      final engine = _DualSftpEngine()..staging = dir.path;
      final profile = blank('本地');
      profile['hosts'].addAll([
        <String, dynamic>{
          'name': 'Server-A',
          'id': 'srv-a',
          'ip': '192.0.2.10',
          'port': 22,
          'user': 'root',
          'auth': '密码',
          'secret': 'fixture',
          'proxy': 'direct',
        },
        <String, dynamic>{
          'name': 'Server-B',
          'id': 'srv-b',
          'ip': '192.0.2.20',
          'port': 22,
          'user': 'root',
          'auth': '密码',
          'secret': 'fixture',
          'proxy': 'direct',
        },
      ]);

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

      // Open SFTP page: Left shows '远程/本地服务器' picker directly, Right shows '远程服务器' picker.
      await tester.tap(find.byKey(const ValueKey('open-sftp')));
      await tester.pumpAndSettle();
      expect(find.text('远程/本地服务器'), findsOneWidget);
      expect(find.text('远程服务器'), findsOneWidget);
      expect(find.text('选择远程/本地服务器  ⇄  选择远程服务器'), findsOneWidget);
      expect(find.text('新建主机'), findsNothing);
      expect(find.byKey(const ValueKey('sftp-left-pick-local')), findsOneWidget);

      // Server pickers and transfer queue clip InkWell ink inside their own Material.
      for (final clipKey in const [
        ValueKey('sftp-servers-clip-left'),
        ValueKey('sftp-servers-clip-right'),
        ValueKey('sftp-queue-clip'),
      ]) {
        final mat = tester.widget<Material>(find.byKey(clipKey));
        expect(mat.clipBehavior, Clip.hardEdge);
      }

      // Pick '本地' on Left and Server-B on Right.
      await tester.tap(find.byKey(const ValueKey('sftp-left-pick-local')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('选择本地文件'), findsNothing);
      expect(find.byTooltip('打开本地文件夹'), findsOneWidget);
      expect(find.byTooltip('断开本地'), findsOneWidget);
      expect(find.text('连接服务器'), findsNothing);

      await tester.tap(find.text('Server-B'));
      await tester.pump();
      final rightSid = engine.sid;
      engine.listingBySid[rightSid] = [
        {'name': 'logs', 'folder': true, 'size': 0, 'time': 1700000000},
        {'name': 'right.bin', 'folder': false, 'size': 512, 'time': 1700000000},
      ];
      engine.event!({'event': 'files', 'home': '/srv/b', 'sid': rightSid});
      await tester.pumpAndSettle();

      // Local <-> Remote uses 上传 / 下载 buttons without arrows, and unified top header.
      expect(find.text('上传'), findsOneWidget);
      expect(find.text('下载'), findsOneWidget);
      expect(find.text('上传 →'), findsNothing);
      expect(find.text('← 下载'), findsNothing);
      expect(find.text('本地  ⇄  Server-B (root@192.0.2.20)'), findsOneWidget);

      // Simulate external OS drop onto Right pane -> uploads drop.txt directly.
      final rightBox = tester.getRect(find.text('right.bin'));
      await bus.handlePlatformMessage(
        platform.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('externalDrag', {
            'phase': 'over',
            'x': rightBox.center.dx,
            'y': rightBox.center.dy,
          }),
        ),
        (_) {},
      );
      await tester.pump();
      await bus.handlePlatformMessage(
        platform.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('externalDrag', {
            'phase': 'drop',
            'x': rightBox.center.dx,
            'y': rightBox.center.dy,
            'paths': [droppedFile.path],
          }),
        ),
        (_) {},
      );
      for (
        var i = 0;
        i < 25 && !engine.rpcs.any((r) => r.$1 == 'upload');
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(
        engine.rpcs.any(
          (r) =>
              r.$1 == 'upload' &&
              r.$2['sid'] == rightSid &&
              r.$2['path'] == '/srv/b/drop.txt' &&
              r.$2['local'] == droppedFile.path,
        ),
        isTrue,
      );

      // Disconnect Local on Left -> opens '远程/本地服务器' picker -> connect Left to Server-A.
      await tester.tap(find.byTooltip('断开本地'));
      await tester.pumpAndSettle();
      expect(find.text('远程/本地服务器'), findsOneWidget);
      expect(find.byKey(const ValueKey('sftp-left-pick-local')), findsOneWidget);
      await tester.tap(find.text('Server-A'));
      await tester.pump();
      final leftSid = engine.sid;
      expect(leftSid, isNot(rightSid));
      engine.listingBySid[leftSid] = [
        {'name': 'inbox', 'folder': true, 'size': 0, 'time': 1700000000},
        {'name': 'left.tar', 'folder': false, 'size': 1024, 'time': 1700000000},
      ];
      engine.event!({'event': 'files', 'home': '/srv/a', 'sid': leftSid});
      await tester.pumpAndSettle();

      // Server <-> Server shows unified top bar and '传输' buttons without directional arrows.
      expect(
        find.text(
          'Server-A (root@192.0.2.10)  ⇄  Server-B (root@192.0.2.20)',
        ),
        findsOneWidget,
      );
      expect(find.text('传输'), findsNWidgets(2));
      expect(find.text('传输 →'), findsNothing);
      expect(find.text('← 传输'), findsNothing);
      expect(find.text('上传'), findsNothing);
      expect(find.text('下载'), findsNothing);

      // Right-click menu on Left remote shows '传输到右侧'.
      await tester.tap(
        find.text('left.tar'),
        kind: ui.PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('传输到右侧'), findsOneWidget);
      await tester.tap(find.text('传输到右侧'));
      await tester.pumpAndSettle();
      expect(
        engine.rpcs.any(
          (r) =>
              r.$1 == 'relay' &&
              r.$2['sid'] == leftSid &&
              r.$2['targetSid'] == rightSid &&
              r.$2['path'] == '/srv/a/left.tar' &&
              r.$2['targetPath'] == '/srv/b/left.tar' &&
              r.$2['folder'] == false,
        ),
        isTrue,
      );
      expect(find.textContaining('Server-A · left.tar'), findsOneWidget);

      // Drag Right file onto Left subfolder 'inbox' -> relays directly into /srv/a/inbox/right.bin.
      engine.rpcs.clear();
      final fromPt = tester.getCenter(find.text('right.bin'));
      final toPt = tester.getCenter(find.text('inbox'));
      final drag = await tester.startGesture(fromPt);
      await drag.moveTo(toPt);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        engine.rpcs.any(
          (r) =>
              r.$1 == 'relay' &&
              r.$2['sid'] == rightSid &&
              r.$2['targetSid'] == leftSid &&
              r.$2['path'] == '/srv/b/right.bin' &&
              r.$2['targetPath'] == '/srv/a/inbox/right.bin',
        ),
        isTrue,
      );

      // Dragging a remote folder past the right edge of the window walks and invokes native startDragOut.
      if (Platform.isWindows || Platform.isMacOS) {
        engine.rpcs.clear();
        dragOutCalls.clear();
        final folderPt = tester.getCenter(find.text('logs'));
        final outDrag = await tester.startGesture(folderPt);
        await outDrag.moveTo(Offset(1279, folderPt.dy));
        await tester.pumpAndSettle();
        await outDrag.up();
        await tester.pumpAndSettle();
        expect(engine.rpcs.any((r) => r.$1 == 'walk'), isTrue);
        expect(dragOutCalls, hasLength(1));
        expect(dragOutCalls.single['kind'], 'remote');
        expect(dragOutCalls.single['sid'], rightSid);
        final dragId = dragOutCalls.single['dragId'];
        engine.event!({
          'event': 'dragOut',
          'sid': rightSid,
          'dragId': dragId,
          'name': 'logs/app.log',
          'state': 'start',
        });
        engine.event!({
          'event': 'dragOut',
          'sid': rightSid,
          'dragId': dragId,
          'name': 'logs/app.log',
          'state': 'done',
          'bytes': 128,
        });
        await tester.pumpAndSettle();
        expect(find.text('拖出到系统'), findsOneWidget);
      }

      // Disconnect Left remote -> closes leftSid and shows '远程/本地服务器' picker; picking Local restores 上传 / 下载.
      expect(find.text('切换主机'), findsNothing);
      await tester.tap(find.byTooltip('断开左侧 SFTP'));
      await tester.pumpAndSettle();
      expect(engine.closed, contains(leftSid));
      expect(find.text('远程/本地服务器'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sftp-left-pick-local')));
      await tester.pumpAndSettle();
      expect(find.text('上传'), findsOneWidget);
      expect(find.text('下载'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
