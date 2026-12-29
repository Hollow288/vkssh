import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

typedef J = Map<String, dynamic>;
const platform = MethodChannel('dev.vkssh/device');

final class _StartupInfoW extends Struct {
  @Uint32()
  external int cb;
  external Pointer<Utf16> lpReserved;
  external Pointer<Utf16> lpDesktop;
  external Pointer<Utf16> lpTitle;
  @Uint32()
  external int dwX;
  @Uint32()
  external int dwY;
  @Uint32()
  external int dwXSize;
  @Uint32()
  external int dwYSize;
  @Uint32()
  external int dwXCountChars;
  @Uint32()
  external int dwYCountChars;
  @Uint32()
  external int dwFillAttribute;
  @Uint32()
  external int dwFlags;
  @Uint16()
  external int wShowWindow;
  @Uint16()
  external int cbReserved2;
  external Pointer<Uint8> lpReserved2;
  @IntPtr()
  external int hStdInput;
  @IntPtr()
  external int hStdOutput;
  @IntPtr()
  external int hStdError;
}

final class _ProcessInformation extends Struct {
  @IntPtr()
  external int hProcess;
  @IntPtr()
  external int hThread;
  @Uint32()
  external int dwProcessId;
  @Uint32()
  external int dwThreadId;
}

// Read native Windows hidden and reparse flags in addition to dot names.
final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _getAttributes = _kernel32
    .lookupFunction<
      Uint32 Function(Pointer<Utf16>),
      int Function(Pointer<Utf16>)
    >('GetFileAttributesW');
final _createProcessW = _kernel32
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<Void>,
        Int32,
        Uint32,
        Pointer<Void>,
        Pointer<Utf16>,
        Pointer<_StartupInfoW>,
        Pointer<_ProcessInformation>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<Void>,
        int,
        int,
        Pointer<Void>,
        Pointer<Utf16>,
        Pointer<_StartupInfoW>,
        Pointer<_ProcessInformation>,
      )
    >('CreateProcessW');
final _closeHandle = _kernel32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
final _getLastError = _kernel32
    .lookupFunction<Uint32 Function(), int Function()>('GetLastError');
final _shell32 = DynamicLibrary.open('shell32.dll');
final _ole32 = DynamicLibrary.open('ole32.dll');
final _shellExecuteW = _shell32
    .lookupFunction<
      IntPtr Function(
        IntPtr,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Int32,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
      )
    >('ShellExecuteW');
final _shGetKnownFolderPath = _shell32
    .lookupFunction<
      Int32 Function(
        Pointer<Uint8>,
        Uint32,
        IntPtr,
        Pointer<Pointer<Utf16>>,
      ),
      int Function(
        Pointer<Uint8>,
        int,
        int,
        Pointer<Pointer<Utf16>>,
      )
    >('SHGetKnownFolderPath');
final _coTaskMemFree = _ole32
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CoTaskMemFree',
    );

final _regGetValue = DynamicLibrary.open('advapi32.dll')
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
        Pointer<Uint32>,
        Pointer<Void>,
        Pointer<Uint32>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
        Pointer<Uint32>,
        Pointer<Void>,
        Pointer<Uint32>,
      )
    >('RegGetValueW');

String? windowsMsiInstallDirectory() {
  if (!Platform.isWindows) return null;
  const maxPath = 32768;
  const stringValueIn64BitView = 0x00010002;
  final key = r'Software\vkssh\Installer'.toNativeUtf16(allocator: calloc);
  final name = 'InstallDir'.toNativeUtf16(allocator: calloc);
  final value = calloc<Uint16>(maxPath);
  final bytes = calloc<Uint32>()..value = maxPath * sizeOf<Uint16>();
  try {
    final status = _regGetValue(
      0x80000002.toSigned(32), // HKEY_LOCAL_MACHINE
      key,
      name,
      stringValueIn64BitView,
      nullptr,
      value.cast(),
      bytes,
    );
    if (status == 2 || status == 3) return null; // No MSI registration.
    if (status != 0) throw OSError('无法读取 vkssh 安装目录', status);
    final directory = Directory(value.cast<Utf16>().toDartString());
    return directory.existsSync() ? directory.resolveSymbolicLinksSync() : null;
  } finally {
    calloc.free(key);
    calloc.free(name);
    calloc.free(value);
    calloc.free(bytes);
  }
}

// Resolve the user's true Windows Desktop path via SHGetKnownFolderPath
// (handles redirected / OneDrive Desktop folders cleanly).
String? windowsDesktopDirectory() {
  if (!Platform.isWindows) return null;
  // FOLDERID_Desktop = {B4BFCC3A-DB2C-424C-B029-7FE99A87C641}
  const guidBytes = <int>[
    0x3A, 0xCC, 0xBF, 0xB4,
    0x2C, 0xDB,
    0x4C, 0x42,
    0xB0, 0x29,
    0x7F, 0xE9, 0x9A, 0x87, 0xC6, 0x41,
  ];
  final guidPtr = calloc<Uint8>(16);
  final outPtr = calloc<Pointer<Utf16>>();
  try {
    guidPtr.asTypedList(16).setAll(0, guidBytes);
    final hr = _shGetKnownFolderPath(guidPtr, 0, 0, outPtr);
    if (hr == 0 && outPtr.value != nullptr) {
      final path = outPtr.value.toDartString();
      if (path.isNotEmpty) return path;
    }
  } catch (_) {
    // Fall back to USERPROFILE\Desktop below.
  } finally {
    if (outPtr.value != nullptr) {
      _coTaskMemFree(outPtr.value.cast<Void>());
    }
    calloc.free(outPtr);
    calloc.free(guidPtr);
  }
  final profile = Platform.environment['USERPROFILE'] ?? '';
  return profile.isNotEmpty ? '$profile\\Desktop' : null;
}

String? parseExternalHttpUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.length > 4096) return null;
  if (RegExp(r'[\x00-\x20\x7f]').hasMatch(trimmed)) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || !uri.hasAuthority) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (uri.host.isEmpty || uri.host.replaceAll('.', '').isEmpty) return null;
  return uri.toString();
}

Future<bool> openExternalUrl(String rawUrl) async {
  final url = parseExternalHttpUrl(rawUrl);
  if (url == null) return false;
  try {
    if (Platform.isWindows) {
      const swShowNormal = 1;
      final opPtr = 'open'.toNativeUtf16(allocator: calloc);
      final urlPtr = url.toNativeUtf16(allocator: calloc);
      try {
        final result = _shellExecuteW(
          0,
          opPtr,
          urlPtr,
          nullptr,
          nullptr,
          swShowNormal,
        );
        if (result > 32) return true;
      } finally {
        calloc.free(opPtr);
        calloc.free(urlPtr);
      }
      await Process.start('explorer.exe', [
        url,
      ], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [url], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isLinux) {
      await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isAndroid) {
      return await platform.invokeMethod<bool>('openUrl', url) == true;
    }
    return false;
  } catch (_) {
    return false;
  }
}

String quoteWindowsArgument(String value) {
  if (value.isNotEmpty && !RegExp(r'[\s"]').hasMatch(value)) {
    return value;
  }
  final out = StringBuffer('"');
  var backslashes = 0;
  for (var i = 0; i < value.length; i++) {
    final ch = value[i];
    if (ch == r'\') {
      backslashes++;
    } else if (ch == '"') {
      out.write(r'\' * (backslashes * 2 + 1));
      out.write('"');
      backslashes = 0;
    } else {
      if (backslashes > 0) {
        out.write(r'\' * backslashes);
        backslashes = 0;
      }
      out.write(ch);
    }
  }
  if (backslashes > 0) {
    out.write(r'\' * (backslashes * 2));
  }
  out.write('"');
  return out.toString();
}

// Launch a background Windows process with a hidden console (CREATE_NO_WINDOW)
// instead of DETACHED_PROCESS. Dart's ProcessStartMode.detached sets
// DETACHED_PROCESS, which causes Windows PowerShell 5.1 ConsoleHost to exit
// immediately with status 0 without running the script.
int launchWindowsHiddenProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) {
  if (!Platform.isWindows) {
    throw UnsupportedError('launchWindowsHiddenProcess is Windows-only');
  }
  const startfUseShowWindow = 0x00000001;
  const swHide = 0;
  const createNewProcessGroup = 0x00000200;
  const createNoWindow = 0x08000000;

  final command = [
    quoteWindowsArgument(executable),
    for (final arg in arguments) quoteWindowsArgument(arg),
  ].join(' ');
  final hasSeparator = executable.contains(r'\') || executable.contains('/');
  final appPtr = hasSeparator
      ? executable.toNativeUtf16(allocator: calloc)
      : nullptr;
  final cmdPtr = command.toNativeUtf16(allocator: calloc);
  final dirPtr = workingDirectory == null
      ? nullptr
      : workingDirectory.toNativeUtf16(allocator: calloc);
  final si = calloc<_StartupInfoW>();
  final pi = calloc<_ProcessInformation>();
  try {
    si.ref.cb = sizeOf<_StartupInfoW>();
    si.ref.dwFlags = startfUseShowWindow;
    si.ref.wShowWindow = swHide;
    final ok = _createProcessW(
      appPtr,
      cmdPtr,
      nullptr,
      nullptr,
      0,
      createNoWindow | createNewProcessGroup,
      nullptr,
      dirPtr,
      si,
      pi,
    );
    if (ok == 0) {
      final err = _getLastError();
      throw ProcessException(
        executable,
        arguments,
        'CreateProcessW failed',
        err,
      );
    }
    final childPid = pi.ref.dwProcessId;
    if (pi.ref.hThread != 0) _closeHandle(pi.ref.hThread);
    if (pi.ref.hProcess != 0) _closeHandle(pi.ref.hProcess);
    return childPid;
  } finally {
    if (appPtr != nullptr) calloc.free(appPtr);
    calloc.free(cmdPtr);
    if (dirPtr != nullptr) calloc.free(dirPtr);
    calloc.free(si);
    calloc.free(pi);
  }
}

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
  String? downloadDir;
  bool ownsStaging = false;
  bool get desktopWindow => Platform.isWindows;
  bool get supportsFolderPicker => Platform.isWindows || Platform.isMacOS;
  bool get supportsAndroidUpdates => Platform.isAndroid;
  String defaultDownloadDirectory() {
    final override = downloadDir?.trim() ?? '';
    if (override.isNotEmpty) return override;
    if (Platform.isWindows) {
      final desktop = windowsDesktopDirectory();
      if (desktop != null && desktop.isNotEmpty) return desktop;
      if (home.isNotEmpty) return '$home\\Desktop';
      return staging;
    }
    if (Platform.isMacOS || Platform.isLinux) {
      final base = home.isNotEmpty ? home : (Platform.environment['HOME'] ?? '');
      if (base.isNotEmpty) return '$base/Desktop';
    }
    return staging;
  }
  Future<bool> openUrl(String url) => openExternalUrl(url);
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
      ownsStaging = true;
    } else {
      staging = home;
      ownsStaging = Platform.isAndroid && staging.isNotEmpty;
    }
    return stored == null ? {} : J.from(stored);
  }

  Future<void> clearStaging() async {
    if (!ownsStaging || staging.isEmpty) return;
    final dir = Directory(staging);
    if (!await dir.exists()) return;
    Future<void> removeEntry(FileSystemEntity entity) async {
      try {
        final type = await FileSystemEntity.type(
          entity.path,
          followLinks: false,
        );
        if (type == FileSystemEntityType.link ||
            localAttributes(entity.path) & 0x400 != 0) {
          await entity.delete();
          return;
        }
        if (type == FileSystemEntityType.directory) {
          await for (final child in Directory(
            entity.path,
          ).list(followLinks: false)) {
            await removeEntry(child);
          }
          await Directory(entity.path).delete();
        } else if (type != FileSystemEntityType.notFound) {
          await File(entity.path).delete();
        }
      } catch (_) {}
    }

    await for (final entity in dir.list(followLinks: false)) {
      await removeEntry(entity);
    }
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
