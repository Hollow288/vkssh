part of 'main.dart';

extension _Settings on _Desk {
  Future<String?> ask(
    String title,
    String label, {
    String initial = '',
    bool secret = false,
  }) async {
    final v = <String, dynamic>{'value': initial};
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(borderRadius: radius),
        insetPadding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 40,
          vertical: 16,
        ),
        scrollable: true,
        title: txt(title, fs: 16, bold: true, lines: 3),
        content: SizedBox(
          width: 360,
          child: field(
            v,
            'value',
            label,
            secret: secret,
            submit: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          btn(L.x, '取消', () => Navigator.pop(ctx), text: true),
          btn(
            L.check,
            '确认',
            () => Navigator.pop(ctx, v['value']),
            text: true,
            primary: true,
          ),
        ],
      ),
    );
  }

  TerminalTheme terminalTheme() => TerminalTheme(
    // xterm paints cursor and selection on top of glyph cells, so both need
    // translucency to keep text beneath them legible in dark and light themes.
    cursor: ansiColor(
      'cursor',
      dark ? const Color(0xffaadccc) : const Color(0xff324957),
    ).withValues(alpha: dark ? .52 : .45),
    selection: ansiColor(
      'selectionBackground',
      dark ? const Color(0xff5b8fc7) : const Color(0xff2f7ec8),
    ).withValues(alpha: dark ? .42 : .30),
    foreground: ansiColor(
      'foreground',
      dark ? const Color(0xffd9dce1) : const Color(0xff253748),
    ),
    background: black,
    black: ansiColor('black', const Color(0xff17191c)),
    white: ansiColor('white', const Color(0xffe1e5e9)),
    red: ansiColor(
      'red',
      dark ? const Color(0xffff8981) : const Color(0xffb13245),
    ),
    green: ansiColor(
      'green',
      dark ? const Color(0xff68d4a0) : const Color(0xff087659),
    ),
    yellow: ansiColor(
      'yellow',
      dark ? const Color(0xfff1c778) : const Color(0xff97620d),
    ),
    blue: ansiColor(
      'blue',
      dark ? const Color(0xff7dadff) : const Color(0xff205cbe),
    ),
    magenta: ansiColor(
      'magenta',
      dark ? const Color(0xffe399bc) : const Color(0xffa04677),
    ),
    cyan: ansiColor(
      'cyan',
      dark ? const Color(0xff71d1e4) : const Color(0xff087986),
    ),
    brightBlack: ansiColor(
      'brightBlack',
      dark ? const Color(0xff9ca7b4) : const Color(0xff5b7080),
    ),
    brightRed: ansiColor('brightRed', red),
    brightGreen: ansiColor(
      'brightGreen',
      dark ? const Color(0xff6ddfb6) : const Color(0xff087451),
    ),
    brightYellow: ansiColor(
      'brightYellow',
      dark ? const Color(0xfff1c778) : const Color(0xff8c5808),
    ),
    brightBlue: ansiColor(
      'brightBlue',
      dark ? const Color(0xff82b3ff) : const Color(0xff2556ac),
    ),
    brightMagenta: ansiColor(
      'brightMagenta',
      dark ? const Color(0xffe399bc) : const Color(0xff9b3c70),
    ),
    brightCyan: ansiColor(
      'brightCyan',
      dark ? const Color(0xff71d1e4) : const Color(0xff067685),
    ),
    brightWhite: ansiColor('brightWhite', Colors.white),
    searchHitBackground: blue,
    searchHitBackgroundCurrent: green,
    searchHitForeground: black,
  );
  Widget head(IconData i, String title, [List<Widget> tools = const []]) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 13),
        child: Row(
          children: [
            ico(i, c: green),
            gap,
            Expanded(child: txt(title, fs: 14, bold: true)),
            ...tools,
          ],
        ),
      );
  Widget col(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );
  Widget settings() {
    final padX = compact
        ? 15.0
        : wide
        ? 38.0
        : 24.0;
    final padY = compact ? 15.0 : 30.0;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1330),
        child: page == 3
            ? appearancePage(padX: padX, padY: padY)
            : ListView(
                key: ValueKey(page),
                padding: EdgeInsets.symmetric(vertical: padY, horizontal: padX),
                children: [
                  txt(navNames[page], fs: 18, bold: true),
                  Divider(height: 46, color: line),
                  if (page == 4)
                    accounts()
                  else if (p['known'].isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(28),
                      child: Center(child: txt('暂无已信任的主机', c: muted)),
                    )
                  else
                    for (final entry in (p['known'] as Map).entries)
                      ListTile(
                        leading: ico(L.shieldCheck, c: green),
                        title: txt(entry.key),
                        subtitle: SelectableText(
                          entry.value,
                          style: style(c: muted, face: font, fs: 12),
                        ),
                        trailing: btn(L.trash2, '移除指纹', () async {
                          if (await confirm('移除指纹', '下次连接必须重新核验该主机。')) {
                            p['known'].remove(entry.key);
                            save(profileOnly: true);
                          }
                        }),
                      ),
                ],
              ),
      ),
    );
  }

  Widget appearanceThemes() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < builtinThemes.length; i += 2) ...[
        if (i > 0) space(10),
        Row(
          children: [
            for (var j = 0; j < 2; j++) ...[
              if (j > 0) space(10),
              Expanded(
                child: i + j < builtinThemes.length
                    ? () {
                        final t = builtinThemes[i + j];
                        final selected = themeId == t.id;
                        return InkWell(
                          borderRadius: radius,
                          onTap: () {
                            ui['theme'] = t.id;
                            save();
                          },
                          child: Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: selected ? green : line,
                              ),
                              borderRadius: radius,
                              color: surface,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  height: 12,
                                  color: t.bar,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      for (final dot in [
                                        t.accent,
                                        t.secondary,
                                        t.warn,
                                      ])
                                        Container(
                                          width: 5,
                                          height: 5,
                                          margin: const EdgeInsets.only(
                                            left: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: dot,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Container(
                                  height: compact ? 42 : 48,
                                  alignment: Alignment.center,
                                  color: t.terminal,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text.rich(
                                    TextSpan(
                                      style: style(
                                        face: font,
                                        fs: compact ? 11.5 : 12.5,
                                        c: t.fg,
                                      ),
                                      children: [
                                        TextSpan(
                                          text: '~ ❯ ',
                                          style: TextStyle(color: t.prompt),
                                        ),
                                        const TextSpan(text: 'ls -a'),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Container(
                                  color: selected ? activeBg : surface,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: txt(
                                          t.name,
                                          fs: 12,
                                          c: selected ? green : ink,
                                        ),
                                      ),
                                      if (selected)
                                        ico(L.check, c: green, size: 15),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }()
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ],
      if (ui['custom'] != null) ...[
        gap,
        Row(
          children: [
            Expanded(
              child: btn(
                ui['theme'] == 'custom' ? L.check : L.palette,
                ui['custom']['name'],
                () {
                  ui['theme'] = 'custom';
                  save();
                },
                chosen: ui['theme'] == 'custom',
                text: true,
                width: double.infinity,
              ),
            ),
            btn(L.trash2, '移除主题', () async {
              if (!await confirm('移除主题', '删除本地自定义主题？')) return;
              if (ui['theme'] == 'custom') ui['theme'] = ui['custom']['base'];
              ui.remove('custom');
              save();
            }),
          ],
        ),
      ],
    ],
  );

  Widget appearanceFontControls() => col([
    head(L.type, '终端字体'),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: select(ui, 'font', '字体系列', {
            mono: mono,
            'Fira Code': 'Fira Code',
            'monospace': '系统等宽',
          }, changed: () => save()),
        ),
        gap,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            txt('字号', fs: 12, c: muted),
            gap,
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: line),
                borderRadius: radius,
              ),
              child: Row(
                children: [
                  btn(
                    L.minus,
                    '缩小字号',
                    size <= 11
                        ? null
                        : () {
                            ui['size'] = size - 1;
                            save();
                          },
                  ),
                  txt(' ${size.toInt()} '),
                  btn(
                    L.plus,
                    '放大字号',
                    size >= 22
                        ? null
                        : () {
                            ui['size'] = size + 1;
                            save();
                          },
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  ]);

  Widget appearancePreview() {
    final ansi = terminalTheme();
    return col([
      head(L.squareTerminal, '终端预览', [
        txt('$font · ${size.toInt()} px', fs: 12, c: muted),
      ]),
      Container(
        padding: EdgeInsets.symmetric(
          horizontal: 18,
          vertical: compact ? 16 : 22,
        ),
        decoration: BoxDecoration(
          color: black,
          borderRadius: radius,
          border: Border.all(color: line),
        ),
        child: Text.rich(
          TextSpan(
            style: style(
              fs: size,
              face: font,
              c: ansi.foreground,
            ).copyWith(height: 1.55, fontWeight: const FontWeight(450)),
            children: [
              for (final cmd in ['pwd', 'ls -F', 'git status -sb', '']) ...[
                TextSpan(
                  text: 'hollow@web',
                  style: TextStyle(color: ansi.brightGreen),
                ),
                TextSpan(
                  text: ':~/src',
                  style: TextStyle(color: ansi.brightBlue),
                ),
                TextSpan(text: '\$ $cmd'),
                if (cmd == 'pwd') const TextSpan(text: '\n/home/hollow/src\n'),
                if (cmd == 'ls -F')
                  TextSpan(
                    text: '\nbin/   config/   README.md\n',
                    style: TextStyle(color: ansi.brightBlue),
                  ),
                if (cmd.startsWith('git'))
                  TextSpan(
                    text: '\n## main...origin/main\n M config/app.yml\n',
                    style: TextStyle(color: ansi.cyan),
                  ),
                if (cmd == '')
                  TextSpan(
                    text: '▉',
                    style: TextStyle(color: ansi.brightGreen),
                  ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 17),
      Row(
        children: [
          txt('ANSI', face: font, c: muted, fs: 12),
          for (final color in [
            ansi.red,
            ansi.yellow,
            ansi.green,
            ansi.cyan,
            ansi.blue,
            ansi.magenta,
            ansi.brightBlack,
            ansi.foreground,
          ])
            Expanded(
              child: Container(
                height: 16,
                margin: const EdgeInsets.only(left: 7),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget appearancePage({required double padX, required double padY}) {
    return LayoutBuilder(
      builder: (_, box) {
        final contentWidth = box.maxWidth - padX * 2;
        final twoColumns = contentWidth >= 660 && box.maxHeight >= 360;
        final themeHeader = head(L.palette, '配色主题', [
          btn(L.upload, '导入主题', importPalette),
          btn(L.download, '导出主题', exportPalette),
        ]);
        if (!twoColumns) {
          return ListView(
            key: const ValueKey(3),
            padding: EdgeInsets.symmetric(vertical: padY, horizontal: padX),
            children: [
              txt(navNames[3], fs: 18, bold: true),
              Divider(height: 46, color: line),
              themeHeader,
              appearanceThemes(),
              Divider(height: 40, color: line),
              appearanceFontControls(),
              Divider(height: 40, color: line),
              appearancePreview(),
            ],
          );
        }
        return Padding(
          key: const ValueKey(3),
          padding: EdgeInsets.fromLTRB(padX, padY, padX, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeyedSubtree(
                key: const ValueKey('settings-title'),
                child: txt(navNames[3], fs: 18, bold: true),
              ),
              Divider(height: 32, color: line),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: themeHeader,
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              key: const ValueKey('appearance-theme-scroll'),
                              primary: false,
                              padding: EdgeInsets.only(
                                right: 10,
                                bottom: padY,
                              ),
                              child: appearanceThemes(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(bottom: padY),
                      child: VerticalDivider(
                        width: contentWidth * .07,
                        color: line,
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: const ValueKey('appearance-preview-scroll'),
                        primary: false,
                        padding: EdgeInsets.only(bottom: padY),
                        child: col([
                          const SizedBox(height: 6),
                          appearancePreview(),
                          Divider(height: 32, color: line),
                          appearanceFontControls(),
                        ]),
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

  Future<void> leaveCloud() async {
    final epoch = cloud.generation;
    final owner = selectedProfile;
    final temp = cloud.temporary;
    if (hasPendingCloudChanges &&
        !await confirm(
          '退出登录',
          temp ? '未同步的云端修改将直接丢弃，继续吗？' : '未同步的云端修改将从这台设备删除，继续吗？',
        )) {
      return;
    }
    if (!mounted) return;
    if (temp) {
      if (cloud.temporary && cloud.generation == epoch) {
        await clearCloudSession(purgeDisk: false);
      }
      return;
    }
    if (identical(selectedProfile, owner) && hasCloudProfile) {
      await clearCloudSession(purgeDisk: true);
    }
  }

  Widget accounts() {
    final linked = cloud.online;
    final a = creds;
    a.putIfAbsent('url', () => selectedProfile['sync']['url'] ?? '');
    a.putIfAbsent('account', () => selectedProfile['sync']['account'] ?? '');
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: col([
          head(L.cloud, '云端同步', [
            txt(
              cloud.state.isNotEmpty
                  ? cloud.state
                  : canRestoreCloud
                  ? '待重连'
                  : '未登录',
              c: linked ? green : muted,
              fs: 12,
            ),
          ]),
          if (!linked && canRestoreCloud) ...[
            if (!cloud.busy)
              btn(L.refreshCw, '重试', restoreCloudLogin, text: true),
          ] else if (!linked) ...[
            field(a, 'url', '服务地址', hint: 'https://sync.example.com'),
            field(a, 'account', '账户'),
            field(a, 'token', '访问令牌', secret: true),
            field(a, 'phrase', '加密口令', hint: '至少 12 个字符', secret: true),
            pair(
              btn(
                L.logIn,
                '登录并同步',
                cloud.busy ? null : () => loginCloud(a),
                text: true,
                primary: true,
                h: 39,
              ),
              btn(
                L.shield,
                '临时登录',
                cloud.busy ? null : () => loginCloud(a, temporary: true),
                text: true,
                fill: surface,
                h: 39,
              ),
              ratio: 10,
            ),
            const SizedBox(height: 10),
            txt(
              '临时登录仅在内存中保存数据，关闭软件、退出登录或令牌被撤销时自动清空，并清理本机暂存文件。',
              c: muted,
              fs: 12,
              lines: 3,
            ),
          ] else ...[
            for (final pair in [
              ('服务地址', cloud.url),
              ('账户', cloud.account),
              if (cloud.temporary) ('登录模式', '临时会话（不保存本机）'),
              ('云端版本', '${p['sync']['rev'] ?? 0}'),
              ('加密方式', 'AES-256-GCM'),
              ('上次同步', p['sync']['at'] ?? '—'),
            ]) ...[
              Row(
                children: [
                  txt(pair.$1, c: muted),
                  gap,
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: txt(pair.$2, lines: 2),
                    ),
                  ),
                ],
              ),
              Divider(height: 28, color: line),
            ],
            if (cloud.conflict != null)
              pair(
                btn(L.cloud, '保留云端', () => resolve(false), text: true),
                btn(L.hardDrive, '保留本地', () => resolve(true), text: true),
                ratio: 10,
              ),
            if (p['sync']['dirty'] == true &&
                !cloud.busy &&
                cloud.conflict == null)
              btn(L.refreshCw, '重试', uploadCloud, text: true),
          ],
          if (hasCloudProfile)
            btn(L.logOut, '退出登录', () => leaveCloud(), text: true),
          if (cloud.error.isNotEmpty) ...[
            gap,
            txt(cloud.error, c: red, lines: 4),
          ],
        ]),
      ),
    );
  }
}
