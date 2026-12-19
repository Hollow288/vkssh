import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

typedef J = Map<String, dynamic>;
const platform = MethodChannel('dev.vkssh/device');

// Read native Windows hidden and reparse flags in addition to dot names.
final _getAttributes = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Uint32 Function(Pointer<Utf16>),
      int Function(Pointer<Utf16>)
    >('GetFileAttributesW');

int localAttributes(String path) {
  if (!Platform.isWindows) return 0;
  final ptr = path.toNativeUtf16();
  try {
    final flags = _getAttributes(ptr);
    return flags == 0xffffffff ? 0x400 : flags;
  } finally {
    malloc.free(ptr);
  }
}

// Keep existing encrypted profiles and the transfer folder together.
String windowsProfileDirectory(String root) {
  final current = '$root\\vkssh';
  final legacy = '$root\\SSH Desk';
  if (!File('$current\\desk.sqlite').existsSync() &&
      File('$legacy\\desk.sqlite').existsSync()) {
    return legacy;
  }
  return current;
}

class Engine {
  Engine({this.libraryPath, this.storagePath});
  final String? libraryPath, storagePath;
  late final DynamicLibrary lib;
  late final void Function(Pointer<Utf8>) sendRaw, free;
  late final Pointer<Utf8> Function() poll;
  final Map<int, Completer<dynamic>> requests = {};
  int serial = 0;
  Timer? timer;
  void Function(J)? event;
  String home = '', staging = '';
  bool get desktopWindow => Platform.isWindows;
  bool get supportsFolderPicker => Platform.isWindows || Platform.isMacOS;
  Future<J> open() async {
    lib = Platform.isIOS
        ? DynamicLibrary.process()
        : DynamicLibrary.open(
            libraryPath ??
                (Platform.isWindows
                    ? 'deskcore.dll'
                    : Platform.isMacOS
                    ? 'libdeskcore.dylib'
                    : 'libdeskcore.so'),
          );
    sendRaw = lib
        .lookupFunction<
          Void Function(Pointer<Utf8>),
          void Function(Pointer<Utf8>)
        >('desk_send');
    free = lib
        .lookupFunction<
          Void Function(Pointer<Utf8>),
          void Function(Pointer<Utf8>)
        >('desk_free');
    poll = lib
        .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'desk_poll',
        );
    timer = Timer.periodic(const Duration(milliseconds: 16), (_) => drain());
    final device = Platform.isWindows
        ? <String, dynamic>{
            'dir':
                storagePath ??
                windowsProfileDirectory(Platform.environment['LOCALAPPDATA']!),
          }
        : await platform.invokeMapMethod<String, dynamic>('storage') ?? {};
    home =
        device['home'] ??
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    final stored = await request('open', device);
    if (Platform.isWindows) {
      staging = '${device['dir']}\\transfer';
    } else {
      staging = home;
    }
    return stored == null ? {} : J.from(stored);
  }

  void send(String op, [J args = const {}]) {
    final text = jsonEncode({...args, 'op': op}).toNativeUtf8();
    try {
      sendRaw(text);
    } finally {
      if (op == 'sudoAnswer') {
        text
            .cast<Uint8>()
            .asTypedList(text.length)
            .fillRange(0, text.length, 0);
      }
      malloc.free(text);
    }
  }

  Future<dynamic> request(String op, [J args = const {}]) {
    final id = ++serial;
    final c = Completer<dynamic>();
    requests[id] = c;
    send(op, {...args, 'id': id});
    return c.future
        .timeout(
          Duration(seconds: ['upload', 'download'].contains(op) ? 3600 : 40),
        )
        .whenComplete(() => requests.remove(id));
  }

  void drain() {
    for (int i = 0; i < 80; i++) {
      final ptr = poll();
      if (ptr == nullptr) break;
      late J msg;
      try {
        msg = jsonDecode(ptr.toDartString());
      } finally {
        free(ptr);
      }
      if (msg['id'] != null) {
        final c = requests.remove(msg['id']);
        if (c == null) continue;
        if (msg.containsKey('error')) {
          c.completeError(msg['error']);
        } else {
          c.complete(msg['data']);
        }
      } else {
        event?.call(msg);
      }
    }
  }

  void stop() {
    timer?.cancel();
    send('lock');
  }
}
