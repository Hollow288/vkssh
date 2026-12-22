part of 'main.dart';

const _sftpIdentities = {
  '': '登录用户',
  '/usr/lib/openssh/sftp-server': 'sudo → root · Debian / Ubuntu',
  '/usr/libexec/openssh/sftp-server': 'sudo → root · RHEL / Fedora',
};

class _PasswordField extends StatefulWidget {
  const _PasswordField({required super.key, required this.builder});
  final Widget Function(bool, VoidCallback) builder;
  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool visible = false;
  @override
  Widget build(BuildContext context) =>
      widget.builder(visible, () => setState(() => visible = !visible));
}

class _HoverCard extends StatefulWidget {
  const _HoverCard({required super.key, required this.builder});
  final Widget Function(bool hovered) builder;
  @override
  State<_HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<_HoverCard> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) {
      if (!_hovered) setState(() => _hovered = true);
    },
    onExit: (_) {
      if (_hovered) setState(() => _hovered = false);
    },
    child: widget.builder(_hovered),
  );
}

extension _Library on _Desk {
  List get records => p[collections[page]];
  J? find(String key, String id) =>
      (p[key] as List).cast<J>().where((x) => x['id'] == id).firstOrNull;
  void editInSession(
    Session origin,
    int section, {
    String parent = '',
    bool dir = false,
  }) {
    go(section);
    folder = parent;
    edit(null, dir);
    editOrigin = origin;
  }

  void finishEdit({bool saved = false}) {
    final origin = editOrigin;
    final returning = origin != null && sessions.contains(origin);
    closeDraft(immediate: returning);
    editOrigin = null;
    if (returning) {
      if (page == 2 && saved) origin.snippetFolder = folder;
      selectSession(origin);
    } else {
      refresh();
    }
  }

  void edit([J? old, bool dir = false]) {
    editOrigin = null;
    draft = old != null
        ? jsonDecode(jsonEncode(old))
        : <String, dynamic>{
            'name': '',
            if (page == 0) ...{
              'ip': '',
              'group': group,
              'user': '',
              'port': 22,
              'proxy': 'direct',
              'auth': '密码',
              'integrate': 'bash',
              'elevate': '',
            },
            if (page == 1) ...{'port': 1080, 'type': 'SOCKS5'},
            if (page == 2) ...{'dir': dir, 'parent': folder},
          };
    draftNo++;
    advanced = false;
    if (compact) {
      editorAnim.value = 1;
    } else {
      editorAnim.forward();
    }
    refresh();
  }

  double get fieldHeight => compact ? 42 : 36;

  Widget field(
    J obj,
    String k,
    String label, {
    String hint = '',
    bool secret = false,
    ValueChanged<String>? submit,
    bool number = false,
    int rows = 1,
    ValueChanged<String>? change,
    bool revealable = false,
    Map<String, String>? suggestions,
  }) {
    final focus = OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: green),
        ),
        border = OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: line),
        );
    Widget input({
      bool visible = false,
      VoidCallback? toggle,
      Widget? suffix,
    }) => TextFormField(
      key: ValueKey('${identityHashCode(obj)}-$k'),
      initialValue: '${obj[k] ?? ''}',
      obscureText: secret && !visible,
      enableIMEPersonalizedLearning: !secret,
      textAlignVertical: rows == 1 ? TextAlignVertical.center : null,
      onFieldSubmitted: submit,
      autofocus: submit != null && !compact,
      enableSuggestions: false,
      autocorrect: false,
      keyboardType: number
          ? TextInputType.number
          : rows > 1
          ? TextInputType.multiline
          : TextInputType.text,
      maxLines: rows,
      style: style(fs: compact ? 14 : 13, face: rows > 1 ? font : null),
      cursorColor: green,
      onChanged: (v) {
        obj[k] = number ? int.tryParse(v) ?? 0 : v;
        change?.call(v);
      },
      decoration: InputDecoration(
        isDense: true,
        suffixIcon: toggle == null
            ? suffix
            : tool(
                visible ? L.eyeOff : L.eye,
                visible ? '隐藏$label' : '显示$label',
                toggle,
                c: visible ? green : muted,
                width: compact ? 42 : 36,
                h: fieldHeight,
              ),
        suffixIconConstraints: BoxConstraints(maxHeight: fieldHeight),
        constraints: rows == 1
            ? BoxConstraints.tightFor(height: fieldHeight)
            : null,
        hintText: hint,
        hintStyle: style(c: muted, fs: 12),
        filled: true,
        fillColor: inputFill,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: compact ? 14 : 13,
        ),
        enabledBorder: border,
        focusedBorder: focus,
        border: border,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != '') ...[
            txt(label, c: muted, fs: 12),
            const SizedBox(height: 6),
          ],
          if (suggestions != null && suggestions.isNotEmpty)
            choices(
              obj,
              k,
              suggestions,
              () => draftNo++,
              (toggle, open) => input(
                suffix: tool(
                  open ? L.chevronUp : L.chevronDown,
                  label,
                  toggle,
                  sz: 15,
                  width: 37,
                  h: fieldHeight,
                ),
              ),
            )
          else if (revealable && secret)
            _PasswordField(
              key: ValueKey((obj, k)),
              builder: (visible, toggle) =>
                  input(visible: visible, toggle: toggle),
            )
          else
            input(),
        ],
      ),
    );
  }

  Widget choices(
    J obj,
    String k,
    Map<String, String> opts,
    VoidCallback? changed,
    Widget Function(VoidCallback, bool) trigger,
  ) {
    final current = opts.containsKey(obj[k])
        ? obj[k]
        : k == 'group'
        ? null
        : opts.keys.first;
    return SizedBox(
      height: fieldHeight,
      child: LayoutBuilder(
        builder: (_, box) => drop(
          width: box.maxWidth,
          form: true,
          trigger: trigger,
          items: [
            for (final e in opts.entries)
              option(
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: e.value,
                        waitDuration: const Duration(milliseconds: 700),
                        child: txt(
                          e.value,
                          fs: compact ? 13 : 12.5,
                          c: e.key == current ? green : ink,
                          lines: 2,
                        ),
                      ),
                    ),
                    if (e.key == current) ...[
                      space(5),
                      ico(L.check, c: green, size: 15),
                    ],
                  ],
                ),
                () {
                  if (!mounted || obj[k] == e.key) return;
                  obj[k] = e.key;
                  changed?.call();
                  refresh();
                },
                fieldHeight,
                10,
              ),
          ],
        ),
      ),
    );
  }

  Widget select(
    J obj,
    String k,
    String label,
    Map<String, String> opts, {
    VoidCallback? changed,
  }) {
    final value = opts[obj[k]] ?? opts.values.first;
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty) ...[
            txt(label, c: muted, fs: 12),
            const SizedBox(height: 6),
          ],
          choices(
            obj,
            k,
            opts,
            changed,
            (toggle, open) => Material(
              key: ValueKey('choice-$k'),
              color: inputFill,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: line),
              ),
              child: InkWell(
                borderRadius: radius,
                onTap: toggle,
                child: Container(
                  height: fieldHeight,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  child: Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: value,
                          waitDuration: const Duration(milliseconds: 700),
                          child: txt(
                            value,
                            fs: compact ? 14 : 13,
                            face: k == 'font' ? font : null,
                          ),
                        ),
                      ),
                      space(4),
                      ico(open ? L.chevronUp : L.chevronDown, size: 15),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget pair(Widget a, Widget b, {int ratio = 14}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(flex: ratio, child: a),
      gap,
      Expanded(flex: 10, child: b),
    ],
  );
  List<Widget> proxyFields(J x) => [
    select(
      x,
      'type',
      '代理协议',
      {
        for (final type in ['SOCKS5', 'SOCKS4', 'HTTP CONNECT', 'SSH 跳板机'])
          type: type,
      },
      changed: () {
        x['port'] = switch (x['type']) {
          'HTTP CONNECT' => 8080,
          'SSH 跳板机' => 22,
          _ => 1080,
        };
      },
    ),
    KeyedSubtree(
      key: ValueKey(x['type']),
      child: pair(
        field(x, 'ip', '代理地址', hint: 'IP 或域名'),
        field(x, 'port', '端口', number: true),
        ratio: 19,
      ),
    ),
    field(x, 'user', '代理用户名'),
    field(x, 'psecret', '代理密码', secret: true),
  ];
  String folderName(String id) {
    final names = <String>[], seen = <String>{};
    while (id.isNotEmpty && seen.add(id)) {
      final dir = find('items', id);
      if (dir == null) break;
      names.insert(0, dir['name']);
      id = dir['parent'] ?? '';
    }
    return names.join(' / ');
  }

  bool childOf(String id, String? root) {
    final seen = <String>{};
    while (id.isNotEmpty && seen.add(id)) {
      if (id == root) return true;
      id = find('items', id)?['parent'] ?? '';
    }
    return false;
  }

  List<String> get groups => (p['hosts'] as List)
      .map<String>((h) => h['group'] ?? '')
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();
  void revealAdvanced() {
    if (advanced) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final section = advancedKey.currentContext;
        if (advanced && section != null) {
          Scrollable.ensureVisible(
            section,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Widget moreOptions() => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      key: const ValueKey('host-more'),
      onPressed: () {
        advanced = !advanced;
        refresh();
        revealAdvanced();
      },
      style: TextButton.styleFrom(
        minimumSize: Size(0, compact ? 38 : 29),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: muted,
        shape: const RoundedRectangleBorder(borderRadius: radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          txt(
            advanced ? '收起设置' : '更多设置',
            c: advanced ? green : muted,
            fs: 12.5,
          ),
          space(4),
          ico(
            advanced ? L.chevronUp : L.chevronDown,
            size: 15,
            c: advanced ? green : muted,
          ),
          space(4),
        ],
      ),
    ),
  );

  Widget editor() {
    final d = draft!, old = d['id'] != null;
    final title = page == 0
        ? '主机'
        : page == 1
        ? '代理'
        : d['dir'] == true
        ? '文件夹'
        : '指令';
    final fields = <Widget>[field(d, 'name', page == 1 ? '代理备注' : '$title名称')];
    if (page == 0) {
      fields.addAll([
        pair(
          field(d, 'ip', '主机地址', hint: 'IP 或域名'),
          field(d, 'port', '端口', number: true),
          ratio: 18,
        ),
        KeyedSubtree(
          key: ValueKey(draftNo),
          child: field(
            d,
            'group',
            '分组',
            hint: '未分组',
            suggestions: {for (final g in groups) g: g},
          ),
        ),
        pair(
          field(
            d,
            'user',
            '用户名',
            change: (_) {
              if (advanced) refresh();
            },
          ),
          select(d, 'auth', '认证方式', {
            '密码': '密码',
            'SSH 密钥': 'SSH 密钥',
            if (d['auth'] == 'SSH Agent') 'SSH Agent': 'SSH Agent · 暂不可用',
          }),
        ),
        if (d['auth'] == 'SSH 密钥') ...[
          Row(
            children: [
              Expanded(
                child: txt(
                  (d['privateKey'] ?? '').isEmpty
                      ? '私钥 · OpenSSH / PEM'
                      : '已选择私钥',
                  c: muted,
                  fs: 12,
                ),
              ),
              btn(L.fileKey, '导入私钥', () async {
                try {
                  final value = await readDocument('导入私钥', 256 * 1024);
                  if (value == null || d != draft) return;
                  if (!RegExp(
                    r'^-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----',
                  ).hasMatch(value.trim())) {
                    throw '请选择 PEM 或 OpenSSH 私钥';
                  }
                  d['privateKey'] = '${value.trim()}\n';
                  d.remove('passphrase');
                  draftNo++;
                  refresh();
                } catch (e) {
                  toast(e);
                }
              }, text: true),
            ],
          ),
          gap,
          KeyedSubtree(
            key: ValueKey('pass-$draftNo'),
            child: field(d, 'passphrase', '密钥口令', secret: true),
          ),
        ] else
          field(d, 'secret', '密码', secret: true, revealable: true),
        select(d, 'proxy', '连接代理', {
          'direct': '直连',
          for (final pr in p['proxies'])
            pr['id']: '${pr['name']} · ${pr['type']}',
          'custom': '手动填写',
        }),
        if (d['proxy'] == 'custom')
          ...proxyFields(
            d.putIfAbsent(
              'custom',
              () => <String, dynamic>{'port': 1080, 'type': 'SOCKS5'},
            ),
          ),
        moreOptions(),
        if (advanced)
          Column(
            key: advancedKey,
            mainAxisSize: MainAxisSize.min,
            children: [
              space(8),
              select(
                d,
                'elevate',
                '独立 SFTP 身份',
                _sftpIdentities,
                changed: () {
                  if (!wantsSudo(d)) d.remove('sudoPassword');
                  revealAdvanced();
                },
              ),
              if (wantsSudo(d))
                field(
                  d,
                  'sudoPassword',
                  'sudo 密码',
                  secret: true,
                  revealable: true,
                  hint: '留空则在需要时询问',
                ),
            ],
          ),
      ]);
    } else if (page == 1) {
      fields.addAll(proxyFields(d));
    } else {
      fields.add(
        select(d, 'parent', '所在文件夹', {
          '': '全部指令',
          for (final f in p['items'])
            if (f['dir'] == true && !childOf(f['id'], d['id']))
              f['id']: folderName(f['id']),
        }),
      );
      if (d['dir'] != true) fields.add(field(d, 'cmd', '指令内容', rows: 7));
    }
    return Container(
      decoration: BoxDecoration(
        color: rail,
        border: compact ? null : Border(left: BorderSide(color: line)),
      ),
      child: Column(
        children: [
          Container(
            height: 48,
            decoration: BoxDecoration(color: surface, border: ruleBelow),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: txt(old ? '$title详情' : '新建$title', bold: true)),
                if (old) btn(L.trash2, '删除', removeDraft, color: muted),
                btn(
                  compact ? L.x : L.panelRightClose,
                  '关闭详情',
                  finishEdit,
                  color: muted,
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey('$page-${d['id']}'),
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, children: fields),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: surface,
              border: Border(top: BorderSide(color: line)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  flex: 8,
                  child: btn(
                    L.check,
                    '保存',
                    () => commit(false),
                    text: true,
                    primary: page != 0,
                    fill: hoverFill,
                    h: 35,
                  ),
                ),
                if (page == 0) ...[
                  gap,
                  Expanded(
                    flex: 15,
                    child: btn(
                      L.squareTerminal,
                      '连接 SSH',
                      () => commit(true),
                      h: 35,
                      text: true,
                      primary: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> removeDraft() => removeRecord(draft!);

  Future<void> removeRecord(J record) async {
    final id = record['id'] as String;
    final owner = p, section = page;
    final collection = records;
    if (section == 1 && (p['hosts'] as List).any((h) => h['proxy'] == id)) {
      toast('仍有主机使用该代理');
      return;
    }
    final directory = section == 2 && record['dir'] == true;
    Set<String> targets() => {
      id,
      if (directory)
        for (final x in collection)
          if (childOf(x['parent'] ?? '', id)) x['id'] as String,
    };
    final ids = targets();
    final count = ids.length - 1;
    final msg = count == 0
        ? '确定删除「${record['name']}」？'
        : '将删除文件夹「${record['name']}」及其中的 $count 项内容。此操作无法撤销。';
    if (!await confirm(
      directory
          ? '删除文件夹'
          : section == 2
          ? '删除指令'
          : '删除',
      msg,
      yes: count == 0 ? '删除' : '删除全部',
    )) {
      return;
    }
    if (!mounted || page != section || p != owner || collection != records) {
      return;
    }
    final now = targets();
    if (now.length != ids.length || !now.containsAll(ids)) {
      toast('文件夹内容已变化，请重新确认');
      return;
    }
    collection.removeWhere((x) => ids.contains(x['id']));
    if (ids.contains(draft?['id'])) {
      closeDraft();
      editOrigin = null;
    } else if (section == 2 &&
        draft != null &&
        ids.contains(draft!['parent'])) {
      draft!['parent'] = '';
    }
    if (section == 2) {
      if (ids.contains(folder)) folder = '';
      for (final s in sessions) {
        if (ids.contains(s.snippetFolder)) s.snippetFolder = '';
      }
    }
    save(config: true);
  }

  Future<void> commit(bool connect) async {
    final d = draft!;
    bool missing(J h, String k) => (h[k] ?? '').toString().trim().isEmpty;
    bool bad(J x) =>
        missing(x, 'ip') || (x['port'] ?? 0) < 1 || x['port'] > 65535;
    if (missing(d, 'name')) return toast('请填写名称');
    d['name'] = d['name'].trim();
    if (records.any(
      (x) =>
          x['name'] == d['name'] &&
          x['parent'] == d['parent'] &&
          x['id'] != d['id'],
    )) {
      return toast('名称已存在');
    }
    if ((page < 2 && bad(d)) ||
        (page == 0 &&
            (missing(d, 'user') ||
                d['proxy'] == 'custom' && bad(d['custom'])))) {
      return toast('请检查连接地址、端口和用户名');
    }
    if (page == 0 && d['auth'] == 'SSH 密钥' && missing(d, 'privateKey')) {
      return toast('请导入私钥');
    }
    if (page == 2 && d['dir'] != true && missing(d, 'cmd')) {
      return toast('请填写指令内容');
    }
    bool reuse(J now, J? old, List<String> keys) =>
        old != null &&
        ['ip', 'port', 'user', 'type'].any((k) => now[k] != old[k]) &&
        keys.any((k) => !missing(now, k) && now[k] == old[k]);
    final old = d['id'] == null ? null : find(collections[page], d['id']);
    if (page == 0 && d['auth'] == 'SSH Agent') {
      return toast('请改用密码或 SSH 密钥');
    }
    if ((page == 0 &&
            reuse(d, old, [
              d['auth'] == 'SSH 密钥' ? 'privateKey' : 'secret',
              if (wantsSudo(d)) 'sudoPassword',
            ])) ||
        (page == 1 && reuse(d, old, ['psecret'])) ||
        (page == 0 &&
            d['proxy'] == 'custom' &&
            reuse(d['custom'], old?['custom'], ['psecret']))) {
      if (!await confirm(
            '确认沿用凭据',
            '连接地址、端口、用户名或协议已更改。继续将原凭据用于新目标吗？',
            yes: '沿用凭据',
          ) ||
          draft != d) {
        return;
      }
    }
    if (page == 0) {
      d.remove('monitor');
      d['integrate'] = 'bash';
      if (!wantsSudo(d) || d['sudoPassword'] == '') d.remove('sudoPassword');
      if (d['auth'] == '密码') {
        d.remove('privateKey');
        d.remove('passphrase');
      } else {
        d.remove('secret');
      }
      if (d['proxy'] != 'custom') d.remove('custom');
    }
    d['id'] ??= uid();
    final i = records.indexWhere((r) => r['id'] == d['id']);
    if (i < 0) {
      records.add(d);
    } else {
      records[i] = d;
    }
    closeDraft(immediate: connect || editOrigin != null);
    group = '';
    query = '';
    if (page == 2) folder = d['parent'];
    save(config: true);
    if (connect) {
      finishEdit(saved: true);
      start(d, false);
    } else if (editOrigin != null) {
      finishEdit(saved: true);
    } else {
      toast('已保存');
    }
  }

  Widget library() {
    final rows = records
        .where(
          (r) =>
              (page != 0 || group.isEmpty || r['group'] == group) &&
              [
                r['name'],
                r['ip'],
                r['user'],
                r['group'],
                r['cmd'],
              ].join(' ').toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    bool grid = !listing;
    return LayoutBuilder(
      builder: (ctx, b) {
        final narrow = b.maxWidth < 550;
        final search = SizedBox(
          height: compact ? 36 : 33,
          child: TextFormField(
            key: ValueKey('search-$page'),
            initialValue: query,
            onChanged: (s) {
              query = s;
              refresh();
            },
            style: style(),
            decoration: InputDecoration(
              hintText: '搜索${navNames[page]}',
              hintStyle: style(c: muted),
              prefixIcon: ico(L.search),
              prefixIconConstraints: const BoxConstraints(minWidth: 36),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: line),
                borderRadius: radius,
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: green),
                borderRadius: radius,
              ),
            ),
          ),
        );
        final pad = compact ? 13.0 : 24.0;
        // Size against the full library. Opening the editor may wrap cards
        // onto a new row, but must not stretch them to fill the gap.
        final available = b.maxWidth - 2 * pad;
        final base = available + currentEditorWidth;
        const spacing = 10.0;
        final initialCount = math.max(1, ((base + spacing) / 296).floor());
        final cardWidth = grid && !compact
            ? math.min(
                available,
                math.min(346.0, (base + spacing) / initialCount - spacing),
              )
            : available;
        final count = math.max(
          1,
          ((available + spacing + .001) / (cardWidth + spacing)).floor(),
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(pad, compact ? 14 : 20, pad, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: txt(navNames[page], fs: 17, bold: true)),
                  if (!narrow)
                    SizedBox(
                      width: math.min(380, b.maxWidth * .36),
                      child: search,
                    ),
                  if (!narrow) gap,
                  if (page == 2) ...[
                    btn(
                      L.folderPlus,
                      '新建文件夹',
                      () => edit(null, true),
                      text: b.maxWidth >= 700,
                      sz: 15,
                      fs: 12.5,
                    ),
                    space(5),
                    btn(
                      L.plus,
                      '新建指令',
                      () => edit(),
                      text: true,
                      sz: 15,
                      fs: 12.5,
                      primary: true,
                    ),
                  ] else ...[
                    tool(listing ? L.layoutGrid : L.list, '切换布局', () {
                      listing = !listing;
                      refresh();
                    }),
                    gap,
                    btn(
                      L.plus,
                      '新建${navNames[page]}',
                      () => edit(),
                      text: true,
                      primary: true,
                    ),
                  ],
                ],
              ),
              if (narrow) ...[gap, search],
              space(
                compact
                    ? 14
                    : page == 2
                    ? 16
                    : 24,
              ),
              if (page == 2)
                Expanded(child: commands())
              else
                Expanded(
                  child: ListView(
                    children: [
                      if (page == 0 && groups.isNotEmpty) ...[
                        txt('分组', bold: true, fs: 12.5),
                        space(10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final g in groups)
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 200,
                                ),
                                child: Material(
                                  color: surface,
                                  shape: RoundedRectangleBorder(
                                    side: BorderSide(
                                      color: g == group ? green : line,
                                    ),
                                    borderRadius: radius,
                                  ),
                                  child: InkWell(
                                    onTap: () {
                                      group = group == g ? '' : g;
                                      refresh();
                                    },
                                    borderRadius: radius,
                                    child: Container(
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ico(L.folder, c: blue),
                                          space(9),
                                          Flexible(child: txt(g, bold: true)),
                                          space(9),
                                          txt(
                                            records
                                                .where((r) => r['group'] == g)
                                                .length,
                                            fs: 11,
                                            c: muted,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        space(compact ? 18 : 24),
                      ],
                      txt(
                        '${group.isNotEmpty
                            ? group
                            : page == 0
                            ? '全部主机'
                            : '代理配置'}    ${rows.length}',
                        fs: 12.5,
                        bold: true,
                      ),
                      gap,
                      if (rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(34),
                          child: Column(
                            children: [
                              ico(navIcons[page], size: 25),
                              gap,
                              txt(
                                query.isEmpty ? '暂无${navNames[page]}' : '无匹配项',
                                c: muted,
                              ),
                            ],
                          ),
                        )
                      else
                        Align(
                          alignment: Alignment.topLeft,
                          child: SizedBox(
                            width: (cardWidth + spacing) * count - spacing,
                            child: GridView.builder(
                              physics: const NeverScrollableScrollPhysics(),
                              primary: false,
                              shrinkWrap: true,
                              itemCount: rows.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: count,
                                    mainAxisExtent: 64,
                                    mainAxisSpacing: spacing,
                                    crossAxisSpacing: spacing,
                                  ),
                              itemBuilder: (_, i) => record(rows[i]),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget record(J x) {
    final host = page == 0;
    Widget card(bool hovered) {
      final showEdit = host && (hovered || compact);
      return Material(
        key: host ? null : ValueKey('record-${x['id']}'),
        color: surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: draft?['id'] == x['id'] ? green : line,
            width: draft?['id'] == x['id'] ? 1.5 : 1,
          ),
          borderRadius: radius,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: InkWell(
                borderRadius: radius,
                onTap: host ? null : () => edit(x),
                onDoubleTap: host ? () => start(x, false) : null,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    showEdit ? (compact ? 52 : 46) : 12,
                    0,
                  ),
                  child: Row(
                    children: [
                      host
                          ? hostBadge(x)
                          : Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: activeBg,
                                borderRadius: radius,
                              ),
                              child: ico(navIcons[page], c: green, size: 19),
                            ),
                      gap,
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            txt(x['name'], bold: true),
                            space(3),
                            txt(
                              '${host ? '${x['user']}@' : '${x['type']} · '}${x['ip']}:${x['port']}',
                              fs: 11.5,
                              c: muted,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (showEdit)
              Positioned(
                right: 12,
                top: 0,
                bottom: 0,
                child: Center(
                  child: tool(L.pencil, '编辑主机', () => edit(x), sz: 15),
                ),
              ),
          ],
        ),
      );
    }

    if (!host) return card(false);
    return _HoverCard(key: ValueKey('record-${x['id']}'), builder: card);
  }
}
