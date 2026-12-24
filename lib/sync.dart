part of 'main.dart';

class SyncState {
  int generation = 0, seq = 0, restoreAttempts = 0, watchFailures = 0;
  bool busy = false,
      online = false,
      temporary = false,
      pollFallback = false,
      watching = false;
  String state = '',
      error = '',
      token = '',
      phrase = '',
      url = '',
      account = '';
  J? conflict, temporaryProfile;
  HttpClient? client, watchClient;
  Timer? timer, restoreTimer, watchTimer, watchTimeoutTimer, offlineTimer;
  Duration pollInterval = const Duration(seconds: 20);
  Duration tempOfflineTimeout = const Duration(minutes: 3);
  void reset() {
    generation++;
    client?.close(force: true);
    client = null;
    watchClient?.close(force: true);
    watchClient = null;
    timer?.cancel();
    timer = null;
    restoreTimer?.cancel();
    restoreTimer = null;
    watchTimer?.cancel();
    watchTimer = null;
    watchTimeoutTimer?.cancel();
    watchTimeoutTimer = null;
    offlineTimer?.cancel();
    offlineTimer = null;
    token = phrase = url = account = error = state = '';
    conflict = null;
    temporaryProfile = null;
    busy = online = temporary = pollFallback = watching = false;
    seq = 0;
    watchFailures = 0;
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
    final sync = <String, dynamic>{
      'url': cloud.url,
      'account': cloud.account,
      if (!cloud.temporary) 'token': cloud.token,
      if (!cloud.temporary) 'phrase': cloud.phrase,
      'rev': rev,
      'dirty': dirty,
      'at': DateTime.now().toLocal().toString().substring(0, 19),
    };
    p['sync'] = sync;
    cloud.state = dirty ? '待同步' : '已同步';
    cloud.error = '';
    cloud.conflict = null;
    if (cloud.temporary) {
      refresh();
    } else {
      save();
    }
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
    if (!identical(remote, cloud.conflict)) return;
    if (!local) p.addAll(remote['data']);
    mark(remote['rev'], local);
    if (local) await uploadCloud();
  }

  bool isCloudProfile(J profile) {
    if (profile['kind'] == 'cloud') return true;
    final sync = profile['sync'];
    return sync is J &&
        sync['url'] is String &&
        (sync['url'] as String).isNotEmpty &&
        sync['account'] is String &&
        (sync['account'] as String).isNotEmpty;
  }

  // A legacy profile can contain synced data without a separate local profile.
  // Never display it while authentication is pending.
  void ensureLocalProfile() {
    if (!isCloudProfile(selectedProfile)) {
      data.remove('localUser');
      return;
    }
    final index = data['localUser'];
    if (index is int &&
        index >= 0 &&
        index < people.length &&
        !isCloudProfile(people[index])) {
      return;
    }
    var local = people.indexWhere((profile) => !isCloudProfile(profile));
    if (local < 0) {
      local = people.length;
      people.add(blank('本地'));
    }
    data['localUser'] = local;
  }

  bool get hasCloudProfile => cloud.temporary || data['localUser'] != null;
  bool get hasPendingCloudChanges =>
      (cloud.temporary && cloud.temporaryProfile?['sync']?['dirty'] == true) ||
      people.any(
        (profile) => isCloudProfile(profile) && profile['sync']['dirty'] == true,
      );
  bool get canRestoreCloud {
    if (cloud.temporary || data['localUser'] == null) return false;
    final sync = selectedProfile['sync'];
    return [
      'url',
      'account',
      'token',
      'phrase',
    ].every((key) => sync[key] is String && sync[key].isNotEmpty);
  }

  Future<void> clearCloudSession({
    required bool purgeDisk,
    int? expectedEpoch,
    String? error,
    String? notice,
  }) async {
    if (expectedEpoch != null && expectedEpoch != cloud.generation) return;
    final wasTemporary = cloud.temporary;
    final hadStoredCloud = data['localUser'] != null ||
        people.any((profile) => isCloudProfile(profile));
    clearSessions();
    cloud.reset();
    final cleanupEpoch = cloud.generation;
    cloud.busy = true;
    if (!wasTemporary && hadStoredCloud) {
      final localIndex = data['localUser'];
      final local = (localIndex is int &&
              localIndex >= 0 &&
              localIndex < people.length &&
              !isCloudProfile(people[localIndex]))
          ? people[localIndex]
          : people.cast<J>().where((profile) => !isCloudProfile(profile)).firstOrNull ??
              blank('本地');
      final kept = <J>[
        for (final profile in people)
          if (!isCloudProfile(profile)) profile,
      ];
      if (!kept.contains(local)) kept.add(local);
      data['people'] = kept;
      data['user'] = kept.indexOf(local);
      data.remove('localUser');
    }
    go(4);
    if (error != null) cloud.error = error;
    refresh();
    try {
      if (wasTemporary) {
        await core.clearStaging();
      } else if (purgeDisk && hadStoredCloud && widget.seed == null) {
        try {
          await core.request('purge', {'data': data});
        } catch (e) {
          toast('安全清理本地配置失败 · $e');
        }
      }
      if (notice != null) toast(notice);
    } finally {
      if (cloud.generation == cleanupEpoch) {
        cloud.busy = false;
        refresh();
      }
    }
  }

  void startCloudWatch() {
    if (!cloud.online || widget.seed != null) return;
    final epoch = cloud.generation;
    cloud.watchTimer?.cancel();
    cloud.watchTimer = null;
    cloud.offlineTimer?.cancel();
    cloud.offlineTimer = null;
    cloud.pollFallback = false;
    cloud.watchFailures = 0;
    unawaited(watchCloudLoop(epoch));
  }

  void onWatchHealthy(int epoch) {
    if (epoch != cloud.generation || !cloud.online) return;
    cloud.watchFailures = 0;
    cloud.offlineTimer?.cancel();
    cloud.offlineTimer = null;
  }

  void onWatchOffline(int epoch) {
    if (epoch != cloud.generation || !cloud.online) return;
    cloud.watchFailures++;
    if (cloud.temporary && cloud.offlineTimer == null) {
      cloud.offlineTimer = Timer(cloud.tempOfflineTimeout, () {
        cloud.offlineTimer = null;
        if (!mounted || epoch != cloud.generation || !cloud.online || !cloud.temporary) {
          return;
        }
        unawaited(
          clearCloudSession(
            purgeDisk: false,
            expectedEpoch: epoch,
            error: '连接同步服务超时，临时会话已自动退出并清除',
            notice: '连接同步服务超时，临时会话已自动退出并清除',
          ),
        );
      });
    }
  }

  void scheduleCloudWatch(int epoch, {Duration? delay}) {
    if (!mounted || epoch != cloud.generation || !cloud.online) return;
    cloud.watchTimer?.cancel();
    final Duration wait;
    if (delay != null) {
      wait = delay;
    } else if (cloud.pollFallback) {
      wait = cloud.pollInterval;
    } else {
      const delays = [2, 5, 10, 15];
      final index = math.min(
        math.max(0, cloud.watchFailures - 1),
        delays.length - 1,
      );
      wait = Duration(seconds: delays[index]);
    }
    cloud.watchTimer = Timer(wait, () {
      cloud.watchTimer = null;
      if (!mounted || epoch != cloud.generation || !cloud.online) return;
      unawaited(watchCloudLoop(epoch));
    });
  }

  Future<void> handleCloudRevoked(int epoch) async {
    if (!mounted || epoch != cloud.generation) return;
    await clearCloudSession(
      purgeDisk: true,
      expectedEpoch: epoch,
      error: '账户或访问令牌无效',
      notice: '当前设备授权已撤销，已清除本机云端数据',
    );
  }

  void armWatchTimeout(HttpClient client, int epoch, Duration duration) {
    cloud.watchTimeoutTimer?.cancel();
    if (!mounted || epoch != cloud.generation || !cloud.online) {
      cloud.watchTimeoutTimer = null;
      return;
    }
    cloud.watchTimeoutTimer = Timer(duration, () {
      cloud.watchTimeoutTimer = null;
      if (epoch == cloud.generation) {
        client.close(force: true);
      }
    });
  }

  Future<void> watchCloudLoop(int epoch) async {
    if (!mounted || epoch != cloud.generation || !cloud.online || cloud.watching) {
      return;
    }
    cloud.watching = true;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      cloud.watchClient?.close(force: true);
      cloud.watchClient = client;

      if (cloud.pollFallback) {
        final ok = await probeCloudToken(client, epoch);
        if (epoch != cloud.generation || !cloud.online) return;
        if (ok) {
          onWatchHealthy(epoch);
        } else {
          onWatchOffline(epoch);
        }
        scheduleCloudWatch(epoch);
        return;
      }

      armWatchTimeout(client, epoch, const Duration(seconds: 15));
      final uri = Uri.parse('${cloud.url}/vault/${cloud.account}/events');
      final req = await client.getUrl(uri);
      if (epoch != cloud.generation || !cloud.online) return;
      req.followRedirects = false;
      req.headers.set('Authorization', 'Bearer ${cloud.token}');
      req.headers.set('Accept', 'text/event-stream');
      req.headers.set('Cache-Control', 'no-cache');
      req.headers.set('Accept-Encoding', 'identity');
      final res = await req.close();
      if (epoch != cloud.generation || !cloud.online) return;

      if (res.statusCode == 401) {
        await res.drain<void>();
        await handleCloudRevoked(epoch);
        return;
      }
      if (res.statusCode == 404 || res.statusCode == 405) {
        await res.drain<void>();
        cloud.pollFallback = true;
        onWatchHealthy(epoch);
        scheduleCloudWatch(epoch);
        return;
      }
      if (res.statusCode != 200) {
        await res.drain<void>();
        onWatchOffline(epoch);
        scheduleCloudWatch(epoch);
        return;
      }

      onWatchHealthy(epoch);
      armWatchTimeout(client, epoch, const Duration(seconds: 70));
      var currentEvent = '';
      final lines = res.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (epoch != cloud.generation || !cloud.online) return;
        armWatchTimeout(client, epoch, const Duration(seconds: 70));
        if (line.isEmpty) {
          if (currentEvent == 'revoked') {
            await handleCloudRevoked(epoch);
            return;
          }
          if (currentEvent == 'ready') {
            onWatchHealthy(epoch);
          }
          currentEvent = '';
        } else if (line.startsWith(':')) {
          onWatchHealthy(epoch);
        } else if (line.startsWith('event:')) {
          currentEvent = line.substring(6).trim();
        }
      }
      if (epoch != cloud.generation || !cloud.online) return;
      if (currentEvent == 'revoked') {
        await handleCloudRevoked(epoch);
        return;
      }
      onWatchOffline(epoch);
      scheduleCloudWatch(epoch);
    } catch (_) {
      if (epoch != cloud.generation || !cloud.online) return;
      onWatchOffline(epoch);
      scheduleCloudWatch(epoch);
    } finally {
      if (identical(cloud.watchClient, client)) {
        cloud.watchClient = null;
      }
      if (epoch == cloud.generation) {
        cloud.watchTimeoutTimer?.cancel();
        cloud.watchTimeoutTimer = null;
        cloud.watching = false;
      }
      client?.close(force: true);
    }
  }

  Future<bool> probeCloudToken(HttpClient client, int epoch) async {
    final uri = Uri.parse('${cloud.url}/vault/${cloud.account}');
    Future<HttpClientResponse> send(String method) async {
      armWatchTimeout(client, epoch, const Duration(seconds: 15));
      final req = await client.openUrl(method, uri);
      req.followRedirects = false;
      req.headers.set('Authorization', 'Bearer ${cloud.token}');
      return req.close();
    }

    var res = await send('HEAD');
    if (res.statusCode == 405) {
      await res.drain<void>();
      if (epoch != cloud.generation || !cloud.online) return false;
      res = await send('GET');
    }
    final status = res.statusCode;
    await res.drain<void>();
    if (epoch != cloud.generation || !cloud.online) return false;
    if (status == 401) {
      await handleCloudRevoked(epoch);
      return false;
    }
    return status == 204 || status == 200 || status == 404;
  }

  void scheduleCloudRestoreRetry() {
    if (!canRestoreCloud || cloud.online || cloud.busy) return;
    const delays = [5, 15, 30];
    final delay = delays[math.min(cloud.restoreAttempts, delays.length - 1)];
    if (cloud.restoreAttempts < delays.length) cloud.restoreAttempts++;
    cloud.restoreTimer?.cancel();
    cloud.restoreTimer = Timer(Duration(seconds: delay), () {
      cloud.restoreTimer = null;
      if (!mounted || !canRestoreCloud || cloud.online || cloud.busy) {
        return;
      }
      if (hasSessions || draft != null) {
        scheduleCloudRestoreRetry();
        return;
      }
      unawaited(restoreCloudLogin());
    });
  }

  Future<void> restoreCloudLogin() async {
    if (canRestoreCloud) {
      await loginCloud(selectedProfile['sync'], restoring: true);
    }
  }

  Future<void> loginCloud(
    J a, {
    bool restoring = false,
    bool temporary = false,
  }) async {
    if (cloud.busy || cloud.online) return;
    cloud.reset();
    final epoch = cloud.generation;
    cloud.busy = true;
    cloud.state = temporary ? '正在临时登录' : '正在登录';
    refresh();
    bool push = false;
    try {
      final u = Uri.parse(a['url'].toString().trim());
      if (!u.hasAuthority ||
          u.host.isEmpty ||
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
      // Only switch after authentication and decryption. A new account starts
      // with its own defaults, even when the local profile has pending edits.
      final rev = remote['rev'] as int;
      final target = temporary
          ? null
          : people.cast<J>().where((profile) {
              final sync = profile['sync'];
              return sync['url'] == cloud.url &&
                  sync['account'] == cloud.account;
            }).firstOrNull;
      final saved = target?['sync'] ?? const <String, dynamic>{};
      if (!temporary && (saved['rev'] ?? 0) > rev) {
        throw '云端版本回退，请核对服务';
      }
      if (hasSessions || draft != null) {
        if (!await confirm('切换到云端配置', '将断开当前会话并关闭编辑，继续吗？')) {
          if (epoch == cloud.generation) {
            cloud.reset();
            if (restoring) scheduleCloudRestoreRetry();
            refresh();
          }
          return;
        }
        if (epoch != cloud.generation) return;
      }

      clearSessions();
      if (temporary) {
        final profile = blank('临时 · ${cloud.account}')..['kind'] = 'cloud';
        cloud.temporary = true;
        cloud.temporaryProfile = profile;
        cloud.online = true;
        cloud.restoreAttempts = 0;
        go(page);
        if (rev == 0) {
          push = true;
          mark(0, true);
        } else {
          profile.addAll(remote['data']);
          mark(rev, false);
        }
      } else {
        data['localUser'] ??= data['user'] ?? 0;
        final profile =
            target ?? (blank('云端 · ${cloud.account}')..['kind'] = 'cloud');
        if (target == null) people.add(profile);
        data['user'] = people.indexOf(profile);
        cloud.online = true;
        cloud.restoreAttempts = 0;
        go(page);
        if (rev == 0 || saved['rev'] == rev && saved['dirty'] == true) {
          push = true;
          mark(rev, true);
        } else if (saved['dirty'] == true) {
          // Keep the original revision until the user resolves this conflict.
          saved['token'] = cloud.token;
          saved['phrase'] = cloud.phrase;
          paused(remote);
          save();
        } else {
          p.addAll(remote['data']);
          mark(rev, false);
        }
      }
      startCloudWatch();
    } catch (e) {
      if (epoch == cloud.generation) {
        if (restoring && invalidCredentials(e)) {
          await rejectCloudLogin(e, expectedEpoch: epoch);
        } else {
          cloud.reset();
          cloud.error = restoring ? '自动登录失败 · $e' : '$e';
          if (restoring) scheduleCloudRestoreRetry();
          refresh();
        }
      }
    } finally {
      if (epoch == cloud.generation) {
        cloud.busy = false;
        refresh();
      }
    }
    if (push && epoch == cloud.generation) await uploadCloud();
  }

  bool invalidCredentials(Object e) => e == '账户或访问令牌无效' || e == '口令错误或数据损坏';

  Future<void> rejectCloudLogin(Object error, {int? expectedEpoch}) async {
    await clearCloudSession(
      purgeDisk: true,
      expectedEpoch: expectedEpoch,
      error: '$error',
      notice: '当前设备授权已失效，已清除本机云端数据',
    );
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
      if (invalidCredentials(e)) {
        await rejectCloudLogin(e, expectedEpoch: epoch);
        return;
      }
      if (e == 'conflict') {
        try {
          final remote = await readVault();
          if (remote['data'] == null) throw '未找到云端配置';
          if (epoch == cloud.generation) paused(remote);
          return;
        } catch (ex) {
          if (epoch == cloud.generation) {
            if (invalidCredentials(ex)) {
              await rejectCloudLogin(ex, expectedEpoch: epoch);
              return;
            }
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
