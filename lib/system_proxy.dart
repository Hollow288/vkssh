import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

const _winHttpAccessTypeNoProxy = 1;
const _winHttpAccessTypeNamedProxy = 3;
const _winHttpAutoProxyConfigUrl = 0x00000002;
const _pacTimeoutMs = 1500;

final class _WinHttpCurrentUserIeProxyConfig extends Struct {
  @Int32()
  external int fAutoDetect;
  external Pointer<Utf16> lpszAutoConfigUrl;
  external Pointer<Utf16> lpszProxy;
  external Pointer<Utf16> lpszProxyBypass;
}

final class _WinHttpAutoProxyOptions extends Struct {
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int dwAutoDetectFlags;
  external Pointer<Utf16> lpszAutoConfigUrl;
  external Pointer<Void> lpvReserved;
  @Uint32()
  external int dwReserved;
  @Int32()
  external int fAutoLogonIfChallenged;
}

final class _WinHttpProxyInfo extends Struct {
  @Uint32()
  external int dwAccessType;
  external Pointer<Utf16> lpszProxy;
  external Pointer<Utf16> lpszProxyBypass;
}

final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _globalFree = _kernel32
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)
    >('GlobalFree');

final _winhttp = DynamicLibrary.open('winhttp.dll');
final _winHttpGetIEProxyConfigForCurrentUser = _winhttp
    .lookupFunction<
      Int32 Function(Pointer<_WinHttpCurrentUserIeProxyConfig>),
      int Function(Pointer<_WinHttpCurrentUserIeProxyConfig>)
    >('WinHttpGetIEProxyConfigForCurrentUser');
final _winHttpGetDefaultProxyConfiguration = _winhttp
    .lookupFunction<
      Int32 Function(Pointer<_WinHttpProxyInfo>),
      int Function(Pointer<_WinHttpProxyInfo>)
    >('WinHttpGetDefaultProxyConfiguration');
final _winHttpOpen = _winhttp
    .lookupFunction<
      IntPtr Function(
        Pointer<Utf16>,
        Uint32,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
      ),
      int Function(
        Pointer<Utf16>,
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
      )
    >('WinHttpOpen');
final _winHttpSetTimeouts = _winhttp
    .lookupFunction<
      Int32 Function(IntPtr, Int32, Int32, Int32, Int32),
      int Function(int, int, int, int, int)
    >('WinHttpSetTimeouts');
final _winHttpGetProxyForUrl = _winhttp
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Utf16>,
        Pointer<_WinHttpAutoProxyOptions>,
        Pointer<_WinHttpProxyInfo>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<_WinHttpAutoProxyOptions>,
        Pointer<_WinHttpProxyInfo>,
      )
    >('WinHttpGetProxyForUrl');
final _winHttpCloseHandle = _winhttp
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'WinHttpCloseHandle',
    );

class WindowsProxyConfig {
  const WindowsProxyConfig({
    this.autoDetect = false,
    this.autoConfigUrl,
    this.proxy,
    this.proxyBypass,
  });

  final bool autoDetect;
  final String? autoConfigUrl;
  final String? proxy;
  final String? proxyBypass;
}

typedef WindowsProxyConfigReader = WindowsProxyConfig? Function();
typedef WindowsPacResolver = WindowsProxyConfig? Function(
  Uri uri,
  String autoConfigUrl,
);

void _freeWinHttpString(Pointer<Utf16> ptr) {
  if (ptr != nullptr) {
    _globalFree(ptr.cast<Void>());
  }
}

String? _readWinHttpString(Pointer<Utf16> ptr) {
  if (ptr == nullptr) return null;
  final value = ptr.toDartString().trim();
  return value.isEmpty ? null : value;
}

WindowsProxyConfig? readWindowsIeProxyConfig() {
  if (!Platform.isWindows) return null;
  final config = calloc<_WinHttpCurrentUserIeProxyConfig>();
  try {
    if (_winHttpGetIEProxyConfigForCurrentUser(config) == 0) {
      return null;
    }
    return WindowsProxyConfig(
      autoDetect: config.ref.fAutoDetect != 0,
      autoConfigUrl: _readWinHttpString(config.ref.lpszAutoConfigUrl),
      proxy: _readWinHttpString(config.ref.lpszProxy),
      proxyBypass: _readWinHttpString(config.ref.lpszProxyBypass),
    );
  } catch (_) {
    return null;
  } finally {
    _freeWinHttpString(config.ref.lpszAutoConfigUrl);
    _freeWinHttpString(config.ref.lpszProxy);
    _freeWinHttpString(config.ref.lpszProxyBypass);
    calloc.free(config);
  }
}

WindowsProxyConfig? readWindowsDefaultProxyConfig() {
  if (!Platform.isWindows) return null;
  final info = calloc<_WinHttpProxyInfo>();
  try {
    if (_winHttpGetDefaultProxyConfiguration(info) == 0) {
      return null;
    }
    if (info.ref.dwAccessType != _winHttpAccessTypeNamedProxy) {
      return null;
    }
    final proxy = _readWinHttpString(info.ref.lpszProxy);
    if (proxy == null) return null;
    return WindowsProxyConfig(
      proxy: proxy,
      proxyBypass: _readWinHttpString(info.ref.lpszProxyBypass),
    );
  } catch (_) {
    return null;
  } finally {
    _freeWinHttpString(info.ref.lpszProxy);
    _freeWinHttpString(info.ref.lpszProxyBypass);
    calloc.free(info);
  }
}

// Strip path, query, fragment, and credentials before passing an HTTPS URL to a
// PAC script so sensitive request details are never exposed to PAC code.
String _pacTargetUrl(Uri uri) {
  if (uri.scheme.toLowerCase() == 'https') {
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: '/',
    ).toString();
  }
  return uri.replace(userInfo: '', fragment: null).toString();
}

WindowsProxyConfig? resolveWindowsPacProxy(Uri uri, String autoConfigUrl) {
  if (!Platform.isWindows) return null;
  final agentPtr = 'vkssh'.toNativeUtf16(allocator: calloc);
  final urlPtr = _pacTargetUrl(uri).toNativeUtf16(allocator: calloc);
  final pacPtr = autoConfigUrl.toNativeUtf16(allocator: calloc);
  final options = calloc<_WinHttpAutoProxyOptions>();
  final info = calloc<_WinHttpProxyInfo>();
  var session = 0;
  try {
    session = _winHttpOpen(
      agentPtr,
      _winHttpAccessTypeNoProxy,
      nullptr,
      nullptr,
      0,
    );
    if (session == 0) return null;
    _winHttpSetTimeouts(
      session,
      _pacTimeoutMs,
      _pacTimeoutMs,
      _pacTimeoutMs,
      _pacTimeoutMs,
    );
    options.ref.dwFlags = _winHttpAutoProxyConfigUrl;
    options.ref.dwAutoDetectFlags = 0;
    options.ref.lpszAutoConfigUrl = pacPtr;
    options.ref.lpvReserved = nullptr;
    options.ref.dwReserved = 0;
    options.ref.fAutoLogonIfChallenged = 1;
    if (_winHttpGetProxyForUrl(session, urlPtr, options, info) == 0) {
      return null;
    }
    if (info.ref.dwAccessType != _winHttpAccessTypeNamedProxy) {
      return const WindowsProxyConfig();
    }
    return WindowsProxyConfig(
      proxy: _readWinHttpString(info.ref.lpszProxy),
      proxyBypass: _readWinHttpString(info.ref.lpszProxyBypass),
    );
  } catch (_) {
    return null;
  } finally {
    _freeWinHttpString(info.ref.lpszProxy);
    _freeWinHttpString(info.ref.lpszProxyBypass);
    if (session != 0) _winHttpCloseHandle(session);
    calloc.free(info);
    calloc.free(options);
    calloc.free(pacPtr);
    calloc.free(urlPtr);
    calloc.free(agentPtr);
  }
}

String? _envLookup(Map<String, String> env, String key) {
  final exact = env[key];
  if (exact != null && exact.trim().isNotEmpty) return exact.trim();
  final lower = key.toLowerCase();
  for (final entry in env.entries) {
    if (entry.key.toLowerCase() == lower && entry.value.trim().isNotEmpty) {
      return entry.value.trim();
    }
  }
  return null;
}

String _stripBrackets(String host) {
  if (host.startsWith('[') && host.endsWith(']') && host.length >= 2) {
    return host.substring(1, host.length - 1);
  }
  return host;
}

int? _parseIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  var value = 0;
  for (final part in parts) {
    if (part.isEmpty || part.length > 3) return null;
    final octet = int.tryParse(part);
    if (octet == null || octet < 0 || octet > 255) return null;
    value = (value << 8) | octet;
  }
  return value;
}

bool _matchesIpv4Cidr(String host, String rule) {
  final slash = rule.indexOf('/');
  if (slash <= 0 || slash == rule.length - 1) return false;
  final hostIp = _parseIpv4(host);
  final netIp = _parseIpv4(rule.substring(0, slash));
  final prefix = int.tryParse(rule.substring(slash + 1));
  if (hostIp == null || netIp == null || prefix == null) return false;
  if (prefix < 0 || prefix > 32) return false;
  if (prefix == 0) return true;
  final mask = (0xffffffff << (32 - prefix)) & 0xffffffff;
  return (hostIp & mask) == (netIp & mask);
}

bool _isLoopbackHost(String host) {
  final clean = _stripBrackets(host).toLowerCase();
  if (clean == 'localhost' || clean.endsWith('.localhost') || clean == '::1') {
    return true;
  }
  final ipv4 = _parseIpv4(clean);
  if (ipv4 != null && ((ipv4 >> 24) & 0xff) == 127) {
    return true;
  }
  return false;
}

({String hostPattern, int? port})? _splitRuleHostPort(String rule) {
  if (rule.startsWith('[')) {
    final end = rule.indexOf(']');
    if (end <= 1) return null;
    final host = rule.substring(1, end);
    final rest = rule.substring(end + 1);
    if (rest.isEmpty) return (hostPattern: host, port: null);
    if (!rest.startsWith(':')) return null;
    final port = int.tryParse(rest.substring(1));
    if (port == null || port <= 0 || port > 65535) return null;
    return (hostPattern: host, port: port);
  }
  final firstColon = rule.indexOf(':');
  final lastColon = rule.lastIndexOf(':');
  if (firstColon != -1 && firstColon == lastColon) {
    final port = int.tryParse(rule.substring(lastColon + 1));
    if (port != null && port > 0 && port <= 65535) {
      return (hostPattern: rule.substring(0, lastColon), port: port);
    }
  }
  return (hostPattern: rule, port: null);
}

bool _matchesWildcard(String value, String pattern) {
  final buffer = StringBuffer('^');
  for (var i = 0; i < pattern.length; i++) {
    final ch = pattern[i];
    if (ch == '*') {
      buffer.write('.*');
    } else if (ch == '?') {
      buffer.write('.');
    } else {
      buffer.write(RegExp.escape(ch));
    }
  }
  buffer.write(r'$');
  return RegExp(buffer.toString(), caseSensitive: false).hasMatch(value);
}

bool matchesEnvironmentNoProxy(Uri uri, String? noProxy) {
  if (noProxy == null || noProxy.trim().isEmpty) return false;
  final host = _stripBrackets(uri.host).toLowerCase();
  if (host.isEmpty) return false;
  for (final raw in noProxy.split(RegExp(r'[\s,;]+'))) {
    final token = raw.trim().toLowerCase();
    if (token.isEmpty) continue;
    if (token == '*') return true;
    if (_matchesIpv4Cidr(host, token)) return true;
    final split = _splitRuleHostPort(token);
    if (split == null) continue;
    if (split.port != null && split.port != uri.port) continue;
    final pattern = _stripBrackets(split.hostPattern);
    if (pattern.isEmpty) continue;
    if (pattern.contains('*') || pattern.contains('?')) {
      if (_matchesWildcard(host, pattern)) return true;
      continue;
    }
    final clean = pattern.startsWith('.') ? pattern.substring(1) : pattern;
    if (clean.isEmpty) continue;
    if (host == clean || host.endsWith('.$clean')) return true;
  }
  return false;
}

bool matchesWindowsProxyBypass(Uri uri, String? bypassList) {
  final host = _stripBrackets(uri.host).toLowerCase();
  if (host.isEmpty) return false;
  final scheme = uri.scheme.toLowerCase();
  final tokens = (bypassList ?? '')
      .split(RegExp(r'[\s;,]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  var bypassLoopback = true;
  for (final token in tokens) {
    if (token.toLowerCase() == '<-loopback>') {
      bypassLoopback = false;
      break;
    }
  }
  if (bypassLoopback && _isLoopbackHost(host)) {
    return true;
  }

  for (final raw in tokens) {
    final lower = raw.toLowerCase();
    if (lower == '<-loopback>') continue;
    if (lower == '<local>') {
      if (!host.contains('.') && !host.contains(':')) return true;
      continue;
    }
    var rule = lower;
    final schemeSep = rule.indexOf('://');
    if (schemeSep != -1) {
      final ruleScheme = rule.substring(0, schemeSep);
      if (ruleScheme != scheme) continue;
      rule = rule.substring(schemeSep + 3);
    }
    if (_matchesIpv4Cidr(host, rule)) return true;
    final slash = rule.indexOf('/');
    if (slash != -1) {
      if (_parseIpv4(rule.substring(0, slash)) != null) continue;
      rule = rule.substring(0, slash);
    }
    if (rule.isEmpty) continue;

    final split = _splitRuleHostPort(rule);
    if (split == null) continue;
    if (split.port != null && split.port != uri.port) continue;
    final pattern = _stripBrackets(split.hostPattern);
    if (pattern.isEmpty) continue;
    if (pattern.contains('*') || pattern.contains('?')) {
      if (_matchesWildcard(host, pattern)) return true;
      continue;
    }
    if (pattern.startsWith('.')) {
      final bare = pattern.substring(1);
      if (bare.isNotEmpty && (host == bare || host.endsWith(pattern))) {
        return true;
      }
      continue;
    }
    if (host == pattern) return true;
  }
  return false;
}

String? _normalizeProxyEndpoint(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return null;

  var defaultPort = 80;
  final schemeSep = value.indexOf('://');
  if (schemeSep != -1) {
    final scheme = value.substring(0, schemeSep).toLowerCase();
    if (scheme == 'http') {
      defaultPort = 80;
    } else if (scheme == 'https') {
      defaultPort = 443;
    } else {
      // Dart HttpClient.findProxy only supports HTTP proxy directives.
      return null;
    }
    value = value.substring(schemeSep + 3);
  }

  final cut = value.indexOf(RegExp(r'[/?#]'));
  if (cut != -1) value = value.substring(0, cut);
  value = value.trim();
  if (value.isEmpty || RegExp(r'[\s;]').hasMatch(value)) return null;

  String? userInfo;
  final at = value.lastIndexOf('@');
  if (at != -1) {
    userInfo = value.substring(0, at).trim();
    value = value.substring(at + 1).trim();
    final colon = userInfo.indexOf(':');
    if (colon <= 0 || colon == userInfo.length - 1) return null;
  }

  String host;
  int port;
  if (value.startsWith('[')) {
    final close = value.indexOf(']');
    if (close <= 1) return null;
    host = value.substring(0, close + 1);
    final rest = value.substring(close + 1);
    if (rest.isEmpty) {
      port = defaultPort;
    } else if (rest.startsWith(':')) {
      final parsed = int.tryParse(rest.substring(1));
      if (parsed == null || parsed <= 0 || parsed > 65535) return null;
      port = parsed;
    } else {
      return null;
    }
  } else {
    final firstColon = value.indexOf(':');
    final lastColon = value.lastIndexOf(':');
    if (firstColon == -1) {
      host = value;
      port = defaultPort;
    } else if (firstColon == lastColon) {
      host = value.substring(0, lastColon).trim();
      final parsed = int.tryParse(value.substring(lastColon + 1).trim());
      if (host.isEmpty || parsed == null || parsed <= 0 || parsed > 65535) {
        return null;
      }
      port = parsed;
    } else {
      // Unbracketed IPv6 literal without a valid host:port split.
      return null;
    }
  }
  if (host.isEmpty) return null;
  return userInfo == null ? '$host:$port' : '$userInfo@$host:$port';
}

String parseWindowsProxyString(Uri uri, String? proxyString) {
  if (proxyString == null || proxyString.trim().isEmpty) return 'DIRECT';
  final targetScheme = uri.scheme.toLowerCase();
  if (targetScheme != 'http' && targetScheme != 'https') return 'DIRECT';

  final schemeDirectives = <String>[];
  final defaultDirectives = <String>[];

  void addDirective(List<String> list, String directive) {
    if (!list.contains(directive)) list.add(directive);
  }

  for (final rawEntry in proxyString.split(';')) {
    final entry = rawEntry.trim();
    if (entry.isEmpty) continue;

    final upper = entry.toUpperCase();
    if (upper == 'DIRECT') {
      addDirective(defaultDirectives, 'DIRECT');
      continue;
    }
    if (upper.startsWith('PROXY ')) {
      final endpoint = _normalizeProxyEndpoint(entry.substring(6));
      if (endpoint != null) {
        addDirective(defaultDirectives, 'PROXY $endpoint');
      }
      continue;
    }
    if (RegExp(r'^(SOCKS4A?|SOCKS5H?|SOCKS|HTTPS)\s+', caseSensitive: false)
        .hasMatch(entry)) {
      continue;
    }

    // WinHTTP can return whitespace-delimited entries (e.g. "a:1 b:2").
    for (final token in entry.split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      final tokenUpper = token.toUpperCase();
      if (tokenUpper == 'DIRECT') {
        addDirective(defaultDirectives, 'DIRECT');
        continue;
      }
      final schemeSep = token.indexOf('://');
      final eq = token.indexOf('=');
      if (eq > 0 && (schemeSep == -1 || eq < schemeSep)) {
        final key = token.substring(0, eq).trim().toLowerCase();
        if (RegExp(r'^[a-z][a-z0-9+.-]*$').hasMatch(key)) {
          if (key == targetScheme) {
            final endpoint = _normalizeProxyEndpoint(token.substring(eq + 1));
            if (endpoint != null) {
              addDirective(schemeDirectives, 'PROXY $endpoint');
            }
          }
          continue;
        }
      }
      final endpoint = _normalizeProxyEndpoint(token);
      if (endpoint != null) {
        addDirective(defaultDirectives, 'PROXY $endpoint');
      }
    }
  }

  if (schemeDirectives.isNotEmpty) return schemeDirectives.join('; ');
  if (defaultDirectives.isNotEmpty) return defaultDirectives.join('; ');
  return 'DIRECT';
}

String? resolveEnvironmentProxy(Uri uri, Map<String, String> environment) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (matchesEnvironmentNoProxy(uri, _envLookup(environment, 'NO_PROXY'))) {
    return 'DIRECT';
  }
  final envKey = scheme == 'https' ? 'HTTPS_PROXY' : 'HTTP_PROXY';
  final raw = _envLookup(environment, envKey);
  if (raw == null) return null;
  final endpoint = _normalizeProxyEndpoint(raw);
  return endpoint == null ? null : 'PROXY $endpoint';
}

String resolveSystemProxy(
  Uri uri, {
  Map<String, String>? environment,
  bool? isWindows,
  WindowsProxyConfigReader? readIeProxy,
  WindowsPacResolver? resolvePac,
  WindowsProxyConfigReader? readDefaultProxy,
}) {
  final env = environment ?? Platform.environment;
  final envResult = resolveEnvironmentProxy(uri, env);
  if (envResult != null) return envResult;

  final windows = isWindows ?? Platform.isWindows;
  if (!windows) return 'DIRECT';

  final ie = (readIeProxy ?? readWindowsIeProxyConfig)();
  if (ie != null) {
    if (ie.proxy != null && ie.proxy!.isNotEmpty) {
      if (matchesWindowsProxyBypass(uri, ie.proxyBypass)) {
        return 'DIRECT';
      }
      final manual = parseWindowsProxyString(uri, ie.proxy);
      if (manual != 'DIRECT') return manual;
    }
    if (ie.autoConfigUrl != null && ie.autoConfigUrl!.isNotEmpty) {
      final pac = (resolvePac ?? resolveWindowsPacProxy)(
        uri,
        ie.autoConfigUrl!,
      );
      if (pac != null) {
        if (pac.proxy == null || pac.proxy!.isEmpty) return 'DIRECT';
        if (matchesWindowsProxyBypass(uri, pac.proxyBypass)) {
          return 'DIRECT';
        }
        return parseWindowsProxyString(uri, pac.proxy);
      }
    }
  }

  final machine = (readDefaultProxy ?? readWindowsDefaultProxyConfig)();
  if (machine != null && machine.proxy != null && machine.proxy!.isNotEmpty) {
    if (matchesWindowsProxyBypass(uri, machine.proxyBypass)) {
      return 'DIRECT';
    }
    return parseWindowsProxyString(uri, machine.proxy);
  }
  return 'DIRECT';
}

String findSystemProxy(Uri uri) => resolveSystemProxy(uri);

class SystemProxyHttpOverrides extends HttpOverrides {
  SystemProxyHttpOverrides({this.resolver});

  final String Function(Uri uri)? resolver;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = resolver ?? findSystemProxy;
    return client;
  }
}
