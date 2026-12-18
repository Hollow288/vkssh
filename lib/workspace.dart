part of 'main.dart';

class Session {
  Session(this.id, this.host, this.ftp);
  final int id;
  final J host;
  final bool ftp;
  final ft = TransferState();
  String get title => host['name'] ?? '文件传输';
  final term = Terminal(maxLines: 5000);
  final controller = TerminalController();
  final focus = FocusNode();
  final terminalKey = GlobalKey<TerminalViewState>();
  final scroll = ScrollController();
  String snippetFolder = '';
  void insert(String text) {
    term.textInput(text);
    if (scroll.hasClients && scroll.position.extentAfter > 0) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
    }
  }

  // xterm delegates to this callback only outside of IME composition.
  // Leave navigation, control sequences, shortcuts and dead keys to xterm.
  KeyEventResult hardwareInput(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    final value = event.character;
    if (!Platform.isWindows ||
        !ready ||
        !node.hasPrimaryFocus ||
        event is KeyUpEvent ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed ||
        value == null ||
        value.isEmpty ||
        value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      return KeyEventResult.ignored;
    }
    insert(value);
    return KeyEventResult.handled;
  }

  late ByteConversionSink decoder;
  bool ready = false,
      files = false,
      monitor = true,
      bottom = true,
      hideDots = true,
      ctrl = false;
  bool sudoRequested = false;
  bool idle = false, dirty = false, transferring = false;
  int mode = 0, link = 2, version = 0, localVersion = 0;
  double? height;
  bool full = false;
  (bool, bool, bool)? beforeFocus;
  String route = '直连';
  final tabKey = GlobalKey();
  final localBar = GlobalKey<_PathBarState>();
  final remoteBar = GlobalKey<_PathBarState>();
  final metrics = ServerStats();
  final listing = Listing();
  bool loading = false;
  String path = '',
      home = '',
      local = '',
      status = '正在连接',
      notice = '',
      pendingPath = '',
      input = '',
      osLabel = '';
  List<String> history = [];
  List<J> remote = [], disk = [];
  Timer? timer;
  void close(Engine core) {
    timer?.cancel();
    if (host.isNotEmpty) core.send('close', {'sid': id});
    metrics.dispose();
    controller.dispose();
    scroll.dispose();
    focus.dispose();
  }
}

extension _Workspace on _Desk {
  Future<void> pasteTerminal(Session s) async {
    if (!s.ready) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted ||
        !sessions.contains(s) ||
        !s.ready ||
        text == null ||
        text.isEmpty) {
      return;
    }
    s.controller.clearSelection();
    s.term.paste(text.replaceAll('\r\n', '\r'));
    if (s.scroll.hasClients && s.scroll.position.extentAfter > 0) {
      s.scroll.jumpTo(s.scroll.position.maxScrollExtent);
    }
    s.terminalKey.currentState?.requestKeyboard();
  }

  void resumeInput(Session s, {bool explicit = false}) {
    if (s.ftp || (!explicit && !Platform.isWindows && compact)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          active != s ||
          s.full ||
          s.remoteBar.currentState?.editing == true ||
          draft != null ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (!explicit && s.mode == 0 && s.bottom && s.listing.search != null) {
        return;
      }
      s.terminalKey.currentState?.requestKeyboard();
    });
  }

  void selectSession(Session s) {
    active = s;
    editOrigin = null;
    draft = null;
    refresh();
    if (!compact && !s.ftp) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tab = s.tabKey.currentContext;
        if (active == s && tab != null) {
          for (final edge in [
            ScrollPositionAlignmentPolicy.keepVisibleAtStart,
            ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ]) {
            Scrollable.ensureVisible(tab, alignmentPolicy: edge);
          }
        }
      });
    }
    resumeInput(s);
  }

  void closeSession(Session s) {
    final index = terminals.indexOf(s);
    if (index < 0) return;
    terminals.removeAt(index);
    s.close(core);
    if (active == s) {
      if (terminals.isEmpty) {
        go(0);
      } else {
        selectSession(terminals[math.min(index, terminals.length - 1)]);
      }
    } else {
      refresh();
    }
  }

  // The pinned SFTP page owns its connection independently of the SSH tabs.
  // Change the session id before reconnecting so late replies cannot update it.
  Session replaceTransfer(J? host) {
    final previous = transfer;
    final s = Session(++sessionId, host ?? {}, true);
    if (previous != null) {
      s.local = previous.local;
      s.disk = previous.disk;
      s.ft.local.addAll(previous.ft.local);
      s.ft.jobs.addAll(previous.ft.jobs);
      s.ft.expanded = previous.ft.expanded;
      s.ft.hideHidden.addAll(previous.ft.hideHidden);
      previous.close(core);
    } else {
      s.ft.expanded = MediaQuery.sizeOf(context).height >= 650;
    }
    transfer = s;
    if (host == null) s.status = '选择主机';
    if (s.local.isEmpty) s.local = core.staging;
    if (s.local.isNotEmpty) loadLocal(s, s.local);
    selectSession(s);
    return s;
  }

  void disconnectTransfer(Session s) {
    if (transfer == s && !s.transferring) replaceTransfer(null);
  }

  void tx(Session s, String op, [J args = const {}]) =>
      core.send(op, {'sid': s.id, ...args});
  Future<dynamic> rpc(Session s, String op, [J args = const {}]) =>
      core.request(op, {'sid': s.id, ...args});
  Future<void> start(J? h, bool ftp) async {
    final previous = transfer;
    if (ftp && previous != null) {
      final pending = !previous.ready && previous.status == '正在连接';
      if (h == null ||
          previous.transferring ||
          pending ||
          (previous.ready &&
              !previous.ft.switching &&
              identical(previous.host, h))) {
        selectSession(previous);
        if (h != null && previous.transferring) toast('传输中，完成后可切换主机');
        return;
      }
    }
    if (h != null && h['auth'] == 'SSH Agent') {
      toast('请先改用密码或 SSH 密钥');
      return;
    }
    if (h != null && h['auth'] != 'SSH 密钥' && (h['secret'] ?? '').isEmpty) {
      final v = await ask('${h['user']}@${h['ip']}', 'SSH 密码', secret: true);
      if (!mounted || v == null || ftp && previous != transfer) return;
      h = {...h, 'secret': v};
    }
    J? proxy;
    if (h != null && h['proxy'] != null && h['proxy'] != 'direct') {
      proxy = h['proxy'] == 'custom'
          ? h['custom']
          : find('proxies', h['proxy']);
      if (proxy == null) {
        toast('代理不可用');
        return;
      }
    }
    final s = ftp ? replaceTransfer(h) : Session(++sessionId, h!, false);
    if (!ftp) {
      terminals.add(s);
      selectSession(s);
    }
    if (h == null) return;
    if (proxy != null) {
      s.route = [
        if ((proxy['name'] ?? '').isNotEmpty) proxy['name'],
        proxy['type'],
      ].join(' · ');
    }
    s.decoder = const Utf8Decoder(allowMalformed: true).startChunkedConversion(
      StringConversionSink.fromStringSink(TermSink(s.term)),
    );
    s.term.onResize = (cols, rows, _, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (active == s) refresh();
      });
      if (s.ready) tx(s, 'resize', {'cols': cols, 'rows': rows});
    };
    s.term.onOutput = (text) {
      if (!s.ready || text.isEmpty) return;
      if (s.ctrl) {
        final code = text.isEmpty ? 0 : text.codeUnitAt(0);
        if (code >= 64 && code <= 127) text = String.fromCharCode(code & 31);
        s.ctrl = false;
        refresh();
      }
      if (text == '\r' || text == '\n' || text == '\x03') {
        if (text != '\x03' &&
            s.idle &&
            s.input.isNotEmpty &&
            !s.input.startsWith(' ')) {
          s.history.insert(0, s.input);
          if (s.history.length > 150) s.history.removeLast();
        }
        s.idle = false;
        s.input = '';
      } else if (s.idle && s.input.length < 4096) {
        if (text == '\x7f' || text == '\b') {
          if (s.input.isNotEmpty) {
            s.input = s.input.characters.skipLast(1).toString();
          }
        } else if (text.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
          // A cursor move, completion or paste invalidates our local line.
          s.input = '';
          s.idle = false;
        } else {
          s.input += text;
        }
      }
      s.dirty = true;
      tx(s, 'write', {'text': text});
    };
    s.term.onPrivateOSC = (code, args) {
      if (code == '133') {
        s.idle = args.firstOrNull == 'B';
        s.dirty = !s.idle;
        s.input = '';
      }
      if (code == '777' && args.length >= 2 && args[0] == 'desk') {
        try {
          final path = utf8.decode(base64Decode(args[1]));
          if (path.startsWith('/') && !path.contains(RegExp(r'[\x00-\x1f]'))) {
            s.pendingPath = path;
            if (s.link > 0 && s.files && path != s.path) ls(s, path);
          }
        } catch (_) {}
      }
    };
    tx(s, 'connect', {
      'host': <String, dynamic>{...h, 'integrate': 'bash'}
        ..remove('sudoPassword'),
      'known': p['known'],
      'kind': ftp ? 'ftp' : 'ssh',
      'proxy': proxy,
    });
  }

  void onEvent(J m) async {
    final s = sessions.where((a) => a.id == m['sid']).firstOrNull;
    if (s == null) return;
    switch (m['event']) {
      case 'fingerprint':
        final ok = await confirm(
          '核验主机指纹',
          '${m['endpoint']}\n\n${m['fp']}',
          yes: '信任并连接',
        );
        if (!sessions.contains(s)) return;
        if (ok) {
          p['known'][m['endpoint']] = m['fp'];
          save();
        }
        tx(s, 'trust', {'ok': ok});
      case 'sudoPrompt':
        if (!s.ftp ||
            !wantsSudo(s.host) ||
            s.ready ||
            s.sudoRequested ||
            s.status != '正在连接') {
          return;
        }
        // The core emits this only after checking the server's sudo prompt.
        // Never substitute the SSH login password or retry automatically.
        s.sudoRequested = true;
        final saved = s.host['sudoPassword'] as String?;
        final answer = saved != null && saved.isNotEmpty
            ? saved
            : await ask(
                'sudo · ${s.host['user']}@${s.host['ip']}:${s.host['port'] ?? 22}',
                'sudo 密码（仅本次）',
                secret: true,
              );
        if (!mounted || !sessions.contains(s) || s.status != '正在连接') return;
        tx(s, 'sudoAnswer', {'value': answer});
      case 'data':
        s.decoder.add(base64Decode(m['bytes']));
        return;
      case 'os':
        final detected = normalizeOsId(m['os']);
        final label = m['label'] is String ? (m['label'] as String).trim() : '';
        if (label.isNotEmpty) s.osLabel = label;
        if (detected != null) {
          final id = s.host['id'];
          final record = id is String ? find('hosts', id) : null;
          final changed = record != null && record['os'] != detected;
          s.host['os'] = detected;
          if (changed) {
            record['os'] = detected;
            if (draft != null && draft!['id'] == id) {
              draft!['os'] = detected;
            }
            save(config: true);
            return;
          }
        }
      case 'ready':
        if (m['linked'] == false) s.link = 0;
        s.ready = true;
        resumeInput(s);
        s.status = '${s.host['user']}@${s.host['ip']}  ·  SSH2';
        tx(s, 'resize', {'cols': s.term.viewWidth, 'rows': s.term.viewHeight});
        sample(s);
        s.timer = Timer.periodic(const Duration(seconds: 3), (_) {
          if (active == s) sample(s);
        });
      case 'files':
        s.files = true;
        s.ft.sudo = s.ftp && m['sudo'] == true;
        s.home = m['home'];
        if (s.ftp) {
          s.ready = true;
          s.status = '${s.host['user']}@${s.host['ip']}  ·  SFTP';
        }
        ls(s, s.pendingPath.isNotEmpty ? s.pendingPath : s.home);
      case 'fileError':
        s.notice = m['reason'];
        if (s.ftp) s.status = s.notice;
      case 'closed':
        s.status = m['reason'];
        s.timer?.cancel();
        s.ready = false;
        s.files = false;
    }
    refresh();
  }

  String bytes(int n) => n < 1024
      ? '$n B'
      : n < 1048576
      ? '${(n / 1024).toStringAsFixed(1)} KB'
      : '${(n / 1048576).toStringAsFixed(1)} MB';
  Future<void> ls(Session s, String path, {bool navigate = false}) async {
    final v = ++s.version;
    s.loading = true;
    try {
      final raw = await rpc(s, 'list', {'path': path});
      if (v != s.version) return;
      s.remote = (raw as List).cast<J>()..sort(compare);
      if (s.ftp) {
        if (s.path != path) s.ft.remote.clear();
        s.ft.reconcile(false, s.remote);
      }
      if (s.path != path) s.listing.search = null;
      s.path = path;
      s.notice = '';
      if (navigate && s.link == 2) {
        if (!s.idle ||
            s.dirty ||
            s.term.isUsingAltBuffer ||
            path.contains(RegExp(r'[\x00-\x1f]'))) {
          s.notice = '终端未空闲，目录未联动';
        } else {
          s.term.textInput("cd -- '${path.replaceAll("'", "'\\''")}'");
          s.term.keyInput(TerminalKey.enter);
        }
      }
    } catch (e) {
      if (v == s.version) {
        if (s.ft.sudo && s.path.isEmpty && path == '/root') {
          await ls(s, '/');
          if (v + 1 == s.version && s.path == '/') {
            s.notice = '无法打开 /root · $e';
            if (active == s) refresh();
          }
          return;
        }
        s.notice = '$e';
      }
    }
    if (v == s.version) s.loading = false;
    if (active == s) refresh();
  }

  int compare(J a, J b) => a['folder'] == b['folder']
      ? a['name'].toLowerCase().compareTo(b['name'].toLowerCase())
      : a['folder']
      ? -1
      : 1;
  Widget workspace(Session s) {
    if (s.ftp) return transferView(s);
    final showSide = !compact && s.monitor;
    return Row(
      children: [
        if (showSide) SizedBox(width: sideWidth, child: metrics(s)),
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) {
              final h = box.maxHeight;
              final short = h < 340;
              final showSummary =
                  compact &&
                  !s.full &&
                  h >= 500 &&
                  MediaQuery.viewInsetsOf(context).bottom == 0;
              // Keep the address field mounted while the phone keyboard is up.
              final focusPath =
                  short && s.remoteBar.currentState?.editing == true;
              final showDock = !short || focusPath;
              final full = (s.full || focusPath) && showDock;
              final available = h - (compact ? 40 : 0) - (showSummary ? 33 : 0);
              final maxHeight = math.max(145.0, available - 100);
              final panelHeight = !showDock
                  ? 0.0
                  : full
                  ? h
                  : !s.bottom
                  ? 39.0
                  : (s.height ?? math.max(190.0, h * (compact ? .414 : .407)))
                        .clamp(145.0, maxHeight)
                        .roundToDouble();
              return Stack(
                children: [
                  Column(
                    children: [
                      if (showSummary) summary(s),
                      if (compact && !full && h > 86)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              if (!showSummary)
                                tool(L.activity, '监控', () => showMetrics(s)),
                              if (!short)
                                btn(L.panelBottom, '文件面板', () {
                                  foldDock(s);
                                }, chosen: s.bottom),
                              for (final k in [
                                ('Esc', TerminalKey.escape),
                                ('Tab', TerminalKey.tab),
                              ])
                                TextButton(
                                  onPressed: () {
                                    s.term.keyInput(k.$2);
                                    s.focus.requestFocus();
                                  },
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(40, 36),
                                    padding: EdgeInsets.zero,
                                  ),
                                  child: txt(k.$1),
                                ),
                              TextButton(
                                onPressed: () {
                                  s.ctrl = !s.ctrl;
                                  s.focus.requestFocus();
                                  refresh();
                                },
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 36),
                                  padding: EdgeInsets.zero,
                                ),
                                child: txt('Ctrl', c: s.ctrl ? green : ink),
                              ),
                              for (final k in [
                                (L.arrowLeft, TerminalKey.arrowLeft),
                                (L.arrowUp, TerminalKey.arrowUp),
                                (L.arrowDown, TerminalKey.arrowDown),
                                (L.arrowRight, TerminalKey.arrowRight),
                              ])
                                btn(k.$1, k.$2.name, () {
                                  s.term.keyInput(k.$2);
                                  s.focus.requestFocus();
                                }),
                            ],
                          ),
                        ),
                      if (!full)
                        Expanded(
                          child: ColoredBox(
                            color: black,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                TerminalView(
                                  s.term,
                                  key: s.terminalKey,
                                  controller: s.controller,
                                  focusNode: s.focus,
                                  scrollController: s.scroll,
                                  onKeyEvent: s.hardwareInput,
                                  onSecondaryTapUp: (_, _) => pasteTerminal(s),
                                  shortcuts: {
                                    ...defaultTerminalShortcuts,
                                    const SingleActivator(
                                      LogicalKeyboardKey.keyV,
                                      control: true,
                                      shift: true,
                                    ): const PasteTextIntent(
                                      SelectionChangedCause.keyboard,
                                    ),
                                  },
                                  keyboardType: TextInputType.text,
                                  keyboardAppearance: dark
                                      ? Brightness.dark
                                      : Brightness.light,
                                  autofocus: !compact,
                                  backgroundOpacity: 0,
                                  theme: terminalTheme(),
                                  padding: compact
                                      ? const EdgeInsets.fromLTRB(6, 3, 1, 2)
                                      : const EdgeInsets.fromLTRB(8, 4, 9, 2),
                                  textStyle: DeskTerminalStyle(
                                    fontSize: size,
                                    fontFamily: font,
                                    height: compact ? 1.15 : 1.28,
                                  ),
                                  deleteDetection: compact,
                                ),
                                if (!s.ready)
                                  ColoredBox(
                                    color: black,
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            txt(s.status, c: muted, lines: 3),
                                            if (s.status != '正在连接')
                                              btn(L.refreshCw, '重新连接', () {
                                                closeSession(s);
                                                start(s.host, false);
                                              }, text: true),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                      if (showDock)
                        SizedBox(
                          height: panelHeight,
                          child: focusPath && h < 150
                              ? SingleChildScrollView(
                                  child: SizedBox(
                                    height: 150,
                                    child: dock(s, box.maxWidth),
                                  ),
                                )
                              : dock(s, box.maxWidth),
                        ),
                    ],
                  ),
                  if (showDock && s.bottom && !full)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: panelHeight - 4,
                      height: 9,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: () {
                          s.height = null;
                          refresh();
                        },
                        onVerticalDragUpdate: (d) {
                          s.height = (panelHeight - d.delta.dy).clamp(
                            145,
                            maxHeight,
                          );
                          refresh();
                        },
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.resizeUpDown,
                          child: SizedBox.expand(),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class TermSink implements StringSink {
  TermSink(this.t);
  final Terminal t;
  @override
  void write(Object? data) => t.write('$data');
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));
  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));
  @override
  void writeln([Object? obj = '']) => write('$obj\n');
}

// Match the regular and bold variable-font axes of the 0.4 terminal.
class DeskTerminalStyle extends TerminalStyle {
  const DeskTerminalStyle({
    required super.fontFamily,
    required super.fontSize,
    required super.height,
  });
  @override
  TextStyle toTextStyle({
    Color? color,
    Color? backgroundColor,
    bool bold = false,
    bool italic = false,
    bool underline = false,
  }) => super
      .toTextStyle(
        color: color,
        backgroundColor: backgroundColor,
        bold: bold,
        italic: italic,
        underline: underline,
      )
      .copyWith(
        fontWeight: bold ? const FontWeight(650) : const FontWeight(450),
        letterSpacing: 0,
        fontVariations: [FontVariation.weight(bold ? 650 : 450)],
      );
}
