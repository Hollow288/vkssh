import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vkssh/system_proxy.dart';

void main() {
  group('parseWindowsProxyString', () {
    final httpsUri = Uri.parse('https://github.com/Hollow288/vkssh/releases');
    final httpUri = Uri.parse('http://example.com/file');

    test('parses single host:port and scheme-prefixed global proxies', () {
      expect(
        parseWindowsProxyString(httpsUri, '127.0.0.1:7897'),
        'PROXY 127.0.0.1:7897',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'http://127.0.0.1:7890/'),
        'PROXY 127.0.0.1:7890',
      );
      expect(
        parseWindowsProxyString(httpUri, 'http://127.0.0.1:7890'),
        'PROXY 127.0.0.1:7890',
      );
      expect(
        parseWindowsProxyString(httpsUri, '[::1]:7890'),
        'PROXY [::1]:7890',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'http://user:pass@127.0.0.1:7890'),
        'PROXY user:pass@127.0.0.1:7890',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'proxy.corp.local'),
        'PROXY proxy.corp.local:80',
      );
    });

    test('parses per-protocol Windows proxy lists and skips SOCKS', () {
      const v2ray =
          'http=127.0.0.1:10809;https=127.0.0.1:10810;ftp=127.0.0.1:10811;socks=127.0.0.1:10808';
      expect(
        parseWindowsProxyString(httpUri, v2ray),
        'PROXY 127.0.0.1:10809',
      );
      expect(
        parseWindowsProxyString(httpsUri, v2ray),
        'PROXY 127.0.0.1:10810',
      );
      expect(
        parseWindowsProxyString(
          httpsUri,
          'HTTP=http://127.0.0.1:7890;HTTPS=http://127.0.0.1:7891',
        ),
        'PROXY 127.0.0.1:7891',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'socks=127.0.0.1:10808'),
        'DIRECT',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'socks5://127.0.0.1:10808'),
        'DIRECT',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'http=127.0.0.1:8080'),
        'DIRECT',
      );
    });

    test('parses multi-proxy and PAC directives and ignores malformed entries', () {
      expect(
        parseWindowsProxyString(httpsUri, '127.0.0.1:7890;127.0.0.1:7891'),
        'PROXY 127.0.0.1:7890; PROXY 127.0.0.1:7891',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'PROXY 127.0.0.1:7890; DIRECT'),
        'PROXY 127.0.0.1:7890; DIRECT',
      );
      expect(
        parseWindowsProxyString(httpsUri, 'SOCKS5 127.0.0.1:1080; DIRECT'),
        'DIRECT',
      );
      expect(parseWindowsProxyString(httpsUri, '127.0.0.1:99999'), 'DIRECT');
      expect(parseWindowsProxyString(httpsUri, '127.0.0.1:0'), 'DIRECT');
      expect(parseWindowsProxyString(httpsUri, ':7890'), 'DIRECT');
      expect(parseWindowsProxyString(httpsUri, 'user@127.0.0.1:7890'), 'DIRECT');
      expect(parseWindowsProxyString(httpsUri, ''), 'DIRECT');
    });
  });

  group('matchesWindowsProxyBypass', () {
    test('implicitly bypasses loopback unless <-loopback> is specified', () {
      expect(
        matchesWindowsProxyBypass(Uri.parse('http://127.0.0.1:8080/vault'), null),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('http://localhost:8080'), ''),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('http://[::1]:8080'), ''),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(
          Uri.parse('http://127.0.0.1:8080'),
          '<-loopback>',
        ),
        isFalse,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://github.com'), null),
        isFalse,
      );
    });

    test('matches <local>, wildcards, CIDR, scheme, port, and leading dot', () {
      const clashBypass =
          'localhost;127.*;192.168.*;10.0.0.0/8;172.16.0.0/12;*.local;.corp.net;http://plain.example;port.example:8443;<local>';
      expect(
        matchesWindowsProxyBypass(Uri.parse('http://myserver/api'), clashBypass),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://github.com'), clashBypass),
        isFalse,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://192.168.1.20'), clashBypass),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://10.20.30.40'), clashBypass),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://172.20.1.5'), clashBypass),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://172.32.1.5'), clashBypass),
        isFalse,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://nas.local'), clashBypass),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://a.corp.net'), clashBypass),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(Uri.parse('https://notcorp.net'), clashBypass),
        isFalse,
      );
      expect(
        matchesWindowsProxyBypass(
          Uri.parse('http://plain.example/x'),
          clashBypass,
        ),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(
          Uri.parse('https://plain.example/x'),
          clashBypass,
        ),
        isFalse,
      );
      expect(
        matchesWindowsProxyBypass(
          Uri.parse('https://port.example:8443/x'),
          clashBypass,
        ),
        isTrue,
      );
      expect(
        matchesWindowsProxyBypass(
          Uri.parse('https://port.example:9443/x'),
          clashBypass,
        ),
        isFalse,
      );
    });
  });

  group('resolveSystemProxy', () {
    final githubUri = Uri.parse('https://github.com/Hollow288/vkssh/releases');

    test('prioritizes environment variables and respects NO_PROXY boundaries', () {
      final env = {
        'https_proxy': 'http://127.0.0.1:8888',
        'NO_PROXY': 'example.com,10.0.0.0/8',
      };
      expect(
        resolveSystemProxy(
          githubUri,
          environment: env,
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(proxy: '127.0.0.1:7890'),
        ),
        'PROXY 127.0.0.1:8888',
      );
      expect(
        resolveSystemProxy(
          Uri.parse('https://sub.example.com/a'),
          environment: env,
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(proxy: '127.0.0.1:7890'),
        ),
        'DIRECT',
      );
      expect(
        resolveSystemProxy(
          Uri.parse('https://notexample.com/a'),
          environment: env,
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(proxy: '127.0.0.1:7890'),
        ),
        'PROXY 127.0.0.1:8888',
      );
    });

    test('uses Windows IE manual proxy, PAC, and default fallback', () {
      expect(
        resolveSystemProxy(
          githubUri,
          environment: const {},
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(
            proxy: '127.0.0.1:7897',
            proxyBypass: 'localhost;127.*;<local>',
          ),
        ),
        'PROXY 127.0.0.1:7897',
      );
      expect(
        resolveSystemProxy(
          Uri.parse('http://127.0.0.1:9000/vault'),
          environment: const {},
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(
            proxy: '127.0.0.1:7897',
            proxyBypass: 'localhost;127.*;<local>',
          ),
        ),
        'DIRECT',
      );

      var pacCalledWith = '';
      expect(
        resolveSystemProxy(
          githubUri,
          environment: const {},
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(
            autoConfigUrl: 'http://127.0.0.1:10811/pac',
          ),
          resolvePac: (uri, pacUrl) {
            pacCalledWith = pacUrl;
            return const WindowsProxyConfig(proxy: '127.0.0.1:10809');
          },
        ),
        'PROXY 127.0.0.1:10809',
      );
      expect(pacCalledWith, 'http://127.0.0.1:10811/pac');

      expect(
        resolveSystemProxy(
          githubUri,
          environment: const {},
          isWindows: true,
          readIeProxy: () => const WindowsProxyConfig(),
          readDefaultProxy: () =>
              const WindowsProxyConfig(proxy: '10.0.0.2:3128'),
        ),
        'PROXY 10.0.0.2:3128',
      );
    });

    test('reads Windows IE proxy configuration via WinHTTP without error', () {
      if (!Platform.isWindows) return;
      final config = readWindowsIeProxyConfig();
      expect(config, anyOf(isNull, isA<WindowsProxyConfig>()));
      final resolved = findSystemProxy(githubUri);
      expect(
        resolved == 'DIRECT' || resolved.startsWith('PROXY '),
        isTrue,
      );
    });
  });

  test('SystemProxyHttpOverrides routes HttpClient requests through proxy', () async {
    final proxyServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => proxyServer.close(force: true));

    Uri? seenUri;
    proxyServer.listen((request) async {
      seenUri = request.uri;
      request.response
        ..statusCode = HttpStatus.ok
        ..write('proxied-update-ok');
      await request.response.close();
    });

    final overrides = SystemProxyHttpOverrides(
      resolver: (uri) => resolveSystemProxy(
        uri,
        environment: const {},
        isWindows: true,
        readIeProxy: () => WindowsProxyConfig(
          proxy: '127.0.0.1:${proxyServer.port}',
          proxyBypass: 'localhost;127.*;<local>',
        ),
      ),
    );

    final body = await HttpOverrides.runZoned(() async {
      final client = HttpClient();
      try {
        final req = await client.getUrl(
          Uri.parse('http://updates.example.invalid/vkssh-0.6.1.msi'),
        );
        final res = await req.close();
        return await res.transform(utf8.decoder).join();
      } finally {
        client.close(force: true);
      }
    }, createHttpClient: overrides.createHttpClient);

    expect(body, 'proxied-update-ok');
    expect(seenUri?.toString(), 'http://updates.example.invalid/vkssh-0.6.1.msi');
  });

  test('SystemProxyHttpOverrides opens CONNECT tunnel for HTTPS URLs', () async {
    final proxySocket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(proxySocket.close);

    String? firstRequestLine;
    proxySocket.listen((socket) async {
      final buffer = StringBuffer();
      await for (final chunk in socket) {
        buffer.write(utf8.decode(chunk, allowMalformed: true));
        if (buffer.toString().contains('\r\n\r\n')) {
          firstRequestLine = buffer.toString().split('\r\n').first;
          socket.write('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n');
          await socket.flush();
          await socket.close();
          break;
        }
      }
    });

    final overrides = SystemProxyHttpOverrides(
      resolver: (uri) => resolveSystemProxy(
        uri,
        environment: const {},
        isWindows: true,
        readIeProxy: () => WindowsProxyConfig(
          proxy: '127.0.0.1:${proxySocket.port}',
          proxyBypass: 'localhost;127.*;<local>',
        ),
      ),
    );

    await HttpOverrides.runZoned(() async {
      final client = HttpClient();
      try {
        await expectLater(
          client.getUrl(
            Uri.parse(
              'https://github.com/Hollow288/vkssh/releases/download/v0.6.0/vkssh-Windows-x64-0.6.0.msi',
            ),
          ),
          throwsA(isA<HttpException>()),
        );
      } finally {
        client.close(force: true);
      }
    }, createHttpClient: overrides.createHttpClient);

    expect(firstRequestLine, 'CONNECT github.com:443 HTTP/1.1');
  });
}
