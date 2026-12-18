part of 'main.dart';

class SyncState {
  int generation = 0, seq = 0;
  bool busy = false, online = false;
  String state = '',
      error = '',
      token = '',
      phrase = '',
      url = '',
      account = '';
  J? conflict;
  HttpClient? client;
  Timer? timer;
  void reset() {
    generation++;
    client?.close(force: true);
    client = null;
    timer?.cancel();
    token = phrase = url = account = error = state = '';
    conflict = null;
    busy = online = false;
    seq = 0;
  }
}

extension _Cloud on _Desk {
  J snapshot() => {for (final k in collections) k: p[k]};
  J validate(dynamic raw) {
    if (raw is! J) throw '配置格式无效';
    void endpoint(J x, {bool proxy = false}) {
      final port = x['port'];
      if (x['ip'] is! String ||
          port is! int ||
          port < 1 ||
          port > 65535 ||
          (proxy &&
              ![
                'SOCKS4',
                'SOCKS5',
                'HTTP CONNECT',
                'SSH 跳板机',
              ].contains(x['type']))) {
        throw '连接地址或协议无效';
      }
      for (final k in [
        'user',
        'psecret',
        'secret',
        'sudoPassword',
        'elevate',
        'privateKey',
        'passphrase',
        'group',
        'proxy',
        'os',
      ]) {
        if (x[k] != null && x[k] is! String) throw '连接字段无效';
      }
    }

    for (final k in collections) {
      final rows = raw[k];
      if (rows is! List) throw '缺少配置列表';
      final ids = <String>{};
      for (final x in rows) {
        if (x is! J ||
            x['name'] is! String ||
            x['id'] is! String ||
            !RegExp(r'^[a-zA-Z0-9]+$').hasMatch(x['id']) ||
            !ids.add(x['id'])) {
          throw '配置记录无效';
        }
        if (k != 'items') {
          endpoint(x, proxy: k == 'proxies');
          if (k == 'hosts') {
            if (!_sftpIdentities.containsKey(x['elevate'] ?? '')) {
              throw '独立 SFTP 身份无效';
            }
            if (!wantsSudo(x)) x.remove('sudoPassword');
          }
          if (k == 'hosts' && x['proxy'] == 'custom') {
            if (x['custom'] is! J) throw '缺少代理配置';
            endpoint(x['custom'], proxy: true);
          }
        }
        if (k == 'items' &&
            (x['parent'] is! String ||
                (x['dir'] != true && x['cmd'] is! String))) {
          throw '指令格式无效';
        }
      }
    }
    return {for (final k in collections) k: raw[k]};
  }

  Future<J> fetchVault([J? body]) async {
    final token = cloud.token;
    final req = await cloud.client!.openUrl(
      body == null ? 'GET' : 'PUT',
      Uri.parse('${cloud.url}/vault/${cloud.account}'),
    );
    req.followRedirects = false;
    req.headers.set('Authorization', 'Bearer $token');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close().timeout(const Duration(seconds: 18));
    final bytes = BytesBuilder();
    await for (final b in res.timeout(const Duration(seconds: 18))) {
      bytes.add(b);
      if (bytes.length > 8000000) throw '云端数据过大';
    }
    if (res.statusCode == 404 &&
        body == null &&
        utf8.decode(bytes.takeBytes()).trim() == '{}') {
      return {'rev': 0};
    }
    if (res.statusCode == 409) throw 'conflict';
    if (res.statusCode == 401) throw '账户或访问令牌无效';
    if (res.statusCode != 200) throw '同步服务错误 · ${res.statusCode}';
    final value = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (value['rev'] is! int || value['rev'] < 1) throw '无效云端版本';
    return J.from(value);
  }

  Future<J> readVault() async {
    final phrase = cloud.phrase;
    final res = await fetchVault();
    if (res['rev'] == 0) return res;
    return {
      'rev': res['rev'],
      'data': validate(
        await core.request('unseal', {'phrase': phrase, 'box': res['box']}),
      ),
    };
  }

  void mark(int rev, bool dirty) {
    p['sync'] = <String, dynamic>{
      'url': cloud.url,
      'account': cloud.account,
      'rev': rev,
      'dirty': dirty,
      'at': DateTime.now().toLocal().toString().substring(0, 19),
    };
    cloud.state = dirty ? '待同步' : '已同步';
    cloud.error = '';
    cloud.conflict = null;
    save();
  }

  void paused(J remote) {
    cloud.conflict = remote;
    cloud.state = '版本冲突';
    cloud.error = '两端配置不同，自动写入已暂停。';
    toast('同步冲突，请在账户与同步中核对版本');
    refresh();
  }

  Future<void> resolve(bool local) async {
    final remote = cloud.conflict;
    if (remote == null) return;
    if (!await confirm('选择保留的版本', local ? '将覆盖云端整份配置。' : '将覆盖本地整份配置。')) return;
    if (!local) p.addAll(remote['data']);
    mark(remote['rev'], local);
    if (local) await uploadCloud();
  }

  Future<void> loginCloud(J a) async {
    if (cloud.busy) return;
    cloud.reset();
    final epoch = cloud.generation;
    cloud.busy = true;
    cloud.state = '正在登录';
    refresh();
    bool push = false;
    try {
      final u = Uri.parse(a['url'].toString().trim());
      if (!u.hasAuthority ||
          u.userInfo.isNotEmpty ||
          u.hasQuery ||
          u.hasFragment ||
          !(u.scheme == 'https' ||
              u.scheme == 'http' &&
                  ['localhost', '127.0.0.1'].contains(u.host))) {
        throw '请填写 HTTPS 地址或本机服务地址';
      }
      cloud.url = u.toString().replaceFirst(RegExp(r'/+$'), '');
      cloud.account = (a['account'] ?? '').trim();
      cloud.token = (a['token'] ?? '').trim();
      cloud.phrase = a['phrase'] ?? '';
      if (!RegExp(r'^[a-zA-Z0-9_-]{1,48}$').hasMatch(cloud.account) ||
          cloud.token.isEmpty ||
          cloud.phrase.length < 12 ||
          cloud.token == cloud.phrase) {
        throw '请检查账户、令牌及独立加密口令';
      }
      cloud.client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      final remote = await readVault();
      if (epoch != cloud.generation) return;
      final saved = p['sync'],
          same = cloud.url == saved['url'] && cloud.account == saved['account'];
      final rev = remote['rev'] as int;
      if (same && (saved['rev'] ?? 0) > rev) throw '云端版本回退，请核对服务';
      if (rev == 0 &&
          !same &&
          saved['account'] != null &&
          !await confirm('首次同步', '将当前配置加密上传到新账户？')) {
        cloud.reset();
        refresh();
        return;
      }
      if (epoch != cloud.generation) return;
      cloud.online = true;
      creds = {};
      if (rev == 0 || same && saved['rev'] == rev && saved['dirty'] == true) {
        push = true;
        mark(rev, true);
      } else if (saved['dirty'] == true || !same && saved['account'] != null) {
        paused(remote);
      } else {
        p.addAll(remote['data']);
        draft = null;
        folder = '';
        mark(rev, false);
      }
    } catch (e) {
      if (epoch == cloud.generation) {
        cloud.reset();
        cloud.error = '$e';
        refresh();
      }
    } finally {
      if (epoch == cloud.generation) {
        cloud.busy = false;
        refresh();
      }
    }
    if (push && epoch == cloud.generation) await uploadCloud();
  }

  void queueSync([int delay = 400]) {
    cloud.seq++;
    if (!cloud.online || cloud.conflict != null || cloud.busy) return;
    cloud.timer?.cancel();
    cloud.state = '待同步';
    cloud.timer = Timer(Duration(milliseconds: delay), uploadCloud);
  }

  Future<void> uploadCloud() async {
    if (!cloud.online || cloud.busy || cloud.conflict != null) return;
    final epoch = cloud.generation, seq = cloud.seq;
    cloud.timer?.cancel();
    cloud.busy = true;
    cloud.state = '同步中';
    refresh();
    var retry = 0;
    try {
      final rev = p['sync']['rev'];
      final box = await core.request('seal', {
        'data': snapshot(),
        'phrase': cloud.phrase,
        'legacy': true,
      });
      if (epoch != cloud.generation) return;
      final res = await fetchVault({'box': box, 'rev': rev});
      if (epoch != cloud.generation) return;
      if (res['rev'] != rev + 1) throw '服务器返回了无效版本';
      mark(res['rev'], seq != cloud.seq);
      if (seq != cloud.seq) retry = 300;
    } catch (e) {
      if (epoch != cloud.generation) return;
      if (e == 'conflict') {
        try {
          final remote = await readVault();
          if (remote['data'] == null) throw '未找到云端配置';
          if (epoch == cloud.generation) paused(remote);
          return;
        } catch (ex) {
          if (epoch == cloud.generation) {
            cloud.error = '$ex';
            cloud.state = '同步失败';
          }
        }
      } else {
        cloud.error = '$e';
        cloud.state = '同步失败';
        if (e is IOException || e is TimeoutException) retry = 12000;
      }
    } finally {
      if (epoch == cloud.generation) {
        cloud.busy = false;
        if (retry > 0) queueSync(retry);
        refresh();
      }
    }
  }
}
