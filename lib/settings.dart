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
                  if (page == 6 || page == 7 || page == 8)
                    Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 880),
                        child: col([
                          txt(navNames[page], fs: 18, bold: true),
                          const SizedBox(height: 18),
                          Divider(height: 1, color: line),
                          if (page == 6)
                            experimental()
                          else if (page == 7)
                            general()
                          else
                            shortcutsPage(),
                        ]),
                      ),
                    )
                  else ...[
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
                    size <= minTerminalFontSize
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
                    size >= maxTerminalFontSize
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
    const SizedBox(height: 14),
    _settingRow(
      title: '默认光标样式',
      subtitle: '远端程序（如 Vim / Neovim）发出的光标样式指令会临时覆盖此默认样式',
      trailing: _settingSegmented(
        keyPrefix: 'cursor-shape',
        options: cursorShapeOptions,
        selected: cursorShapeId,
        onSelected: (v) {
          ui['cursorShape'] = v;
          save();
        },
        width: 192,
      ),
    ),
    Divider(height: 1, color: line),
    _settingRow(
      title: '光标闪烁',
      subtitle: '控制默认光标是否柔和闪烁（同样尊重远端 DECSCUSR 指令）',
      trailing: _settingSwitch(
        defaultCursorBlink,
        () {
          ui['cursorBlink'] = !defaultCursorBlink;
          save();
        },
        key: const ValueKey('appearance-cursor-blink'),
        label: '光标闪烁',
      ),
    ),
  ]);

  Widget _settingRow({
    required String title,
    required String subtitle,
    required Widget trailing,
    bool enabled = true,
  }) => AnimatedOpacity(
    opacity: enabled ? 1.0 : 0.42,
    duration: const Duration(milliseconds: 160),
    child: IgnorePointer(
      ignoring: !enabled,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 13 : 16),
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  txt(title, fs: 13.5, weight: FontWeight.w500),
                  const SizedBox(height: 3),
                  txt(subtitle, fs: 12, c: muted, lines: 2),
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerLeft, child: trailing),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        txt(title, fs: 13.5, weight: FontWeight.w500),
                        const SizedBox(height: 3),
                        txt(subtitle, fs: 12, c: muted, lines: 2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Flexible(
                    flex: 0,
                    child: trailing,
                  ),
                ],
              ),
      ),
    ),
  );

  Widget _settingActionButton(
    String label,
    VoidCallback? onTap, {
    Key? key,
    bool subtle = false,
    IconData? icon,
  }) => Material(
    color: subtle
        ? Colors.transparent
        : ink.withValues(alpha: dark ? .09 : .06),
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 32,
        padding: EdgeInsets.symmetric(horizontal: subtle ? 10 : 14),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            txt(
              label,
              fs: 12.5,
              c: subtle || onTap == null ? muted : ink,
              weight: subtle ? FontWeight.w400 : FontWeight.w500,
            ),
            if (icon != null) ...[
              space(6),
              Icon(icon, size: 13, color: subtle || onTap == null ? muted : ink),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _settingSwitch(
    bool value,
    VoidCallback? onTap, {
    required Key key,
    required String label,
  }) => Semantics(
    enabled: onTap != null,
    toggled: value,
    label: label,
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        width: 38,
        height: 21,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: value ? green : line,
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value
                  ? tone(
                      'onaccent',
                      dark ? const Color(0xff09281e) : Colors.white,
                    )
                  : paper,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _settingSegmented({
    required String keyPrefix,
    required Map<String, String> options,
    required String selected,
    required ValueChanged<String> onSelected,
    double? width,
  }) => Container(
    width: compact ? double.infinity : width,
    height: 32,
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: ink.withValues(alpha: dark ? .07 : .05),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        for (final entry in options.entries)
          Expanded(
            child: Material(
              color: entry.key == selected ? paper : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              elevation: entry.key == selected ? 0.5 : 0,
              shadowColor: Colors.black.withValues(alpha: dark ? .35 : .10),
              child: InkWell(
                key: ValueKey('$keyPrefix-${entry.key}'),
                borderRadius: BorderRadius.circular(6),
                onTap: () => onSelected(entry.key),
                child: Center(
                  child: txt(
                    entry.value,
                    fs: 12,
                    c: entry.key == selected ? ink : muted,
                    weight: entry.key == selected
                        ? FontWeight.w500
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget appearanceWinterControls() {
    final w = winter;
    final positionOpts = winterSnowPositionsFor(
      supportsOutside: supportsOutsideWinter,
    );
    final posEnabled = w.enabled && (w.snowdrift || w.snowfall);
    return col([
      _settingRow(
        title: '冰雪特效',
        subtitle: '开启冬季落雪、积雪层与边角霜花效果，全层透传交互不影响操作',
        trailing: _settingSwitch(
          w.enabled,
          () => updateWinter(w.copyWith(enabled: !w.enabled)),
          key: const ValueKey('winter-enabled'),
          label: '冰雪特效',
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '飘雪',
        subtitle: '在顶部区域渲染柔和飘落的雪花，不影响终端文字阅读',
        enabled: w.enabled,
        trailing: _settingSwitch(
          w.snowfall,
          () => updateWinter(w.copyWith(snowfall: !w.snowfall)),
          key: const ValueKey('winter-snowfall'),
          label: '飘雪',
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '顶部积雪',
        subtitle: '在窗口顶部生成自然起伏的积雪层，并随落雪轻微堆积',
        enabled: w.enabled,
        trailing: _settingSwitch(
          w.snowdrift,
          () => updateWinter(w.copyWith(snowdrift: !w.snowdrift)),
          key: const ValueKey('winter-snowdrift'),
          label: '顶部积雪',
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '边角冰冻',
        subtitle: '在右上、左下与右下窗口边角渲染透明羽状冰晶霜花',
        enabled: w.enabled,
        trailing: _settingSwitch(
          w.frost,
          () => updateWinter(w.copyWith(frost: !w.frost)),
          key: const ValueKey('winter-frost'),
          label: '边角冰冻',
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '效果强度',
        subtitle: '控制飘雪密度、积雪厚度与边角冰晶的覆盖范围',
        enabled: w.enabled,
        trailing: _settingSegmented(
          keyPrefix: 'winter-intensity',
          options: winterIntensityLabels,
          selected: w.intensity,
          onSelected: (v) => updateWinter(w.copyWith(intensity: v)),
          width: 192,
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '积雪位置',
        subtitle: supportsOutsideWinter
            ? '「窗口外顶」会在窗口上方浮空飘雪并堆雪，最大化时自动切回顶沿'
            : '选择积雪贴合窗口顶沿或顶栏下沿',
        enabled: posEnabled,
        trailing: _settingSegmented(
          keyPrefix: 'winter-position',
          options: positionOpts,
          selected: w.snowPosition,
          onSelected: (v) => updateWinter(w.copyWith(snowPosition: v)),
          width: supportsOutsideWinter ? 246 : 168,
        ),
      ),
      Divider(height: 1, color: line),
    ]);
  }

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
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Container(
                      key: const ValueKey('appearance-preview-cursor'),
                      width: cursorShapeId == 'bar' ? 2.2 : size * 0.56,
                      height: cursorShapeId == 'underline' ? 2.4 : size * 1.15,
                      margin: cursorShapeId == 'underline'
                          ? EdgeInsets.only(top: size * 0.9)
                          : EdgeInsets.zero,
                      decoration: BoxDecoration(
                        color: ansi.brightGreen,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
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

  Future<void> pickDownloadDir() async {
    try {
      final dest = core.supportsFolderPicker
          ? await platform.invokeMethod<String>('openFolder')
          : await ask('默认下载位置', '下载目录路径', initial: downloadDir);
      if (!mounted || dest == null || dest.trim().isEmpty) return;
      setDownloadDir(dest);
    } catch (e) {
      toast(e);
    }
  }

  Future<void> editDownloadDir() async {
    final dest = await ask('默认下载位置', '下载目录路径', initial: downloadDir);
    if (!mounted || dest == null) return;
    setDownloadDir(dest);
  }

  Future<void> updateLaunchAtLogin({bool? enabled}) async {
    if (launchAtLoginBusy) return;
    launchAtLoginBusy = true;
    refresh();
    try {
      launchAtLogin = await platform.invokeMethod<bool>(
        enabled == null ? 'getLaunchAtLogin' : 'setLaunchAtLogin',
        enabled,
      );
    } catch (e) {
      if (enabled == null) {
        launchAtLogin = null;
      } else {
        toast('设置开机自启失败 · $e');
      }
    } finally {
      launchAtLoginBusy = false;
      refresh();
    }
  }

  Widget general() {
    final currentDir = downloadDir;
    final hasCustom = customDownloadDir.isNotEmpty;
    final startupUnavailable = launchAtLogin == null && !launchAtLoginBusy;
    final updateBusy =
        updates.checking || updates.downloading || updates.installing;
    final androidUpdateAvailable =
        core.supportsAndroidUpdates && updates.packageUrl != null;
    final checkStatus = updates.checkStatus;
    return col([
      _settingRow(
        title: '默认下载位置',
        subtitle: '选择在 SFTP 页面与控制台底部文件窗口中右键下载的默认保存位置',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: compact ? 220 : 340,
              ),
              child: Tooltip(
                message: currentDir.isEmpty
                    ? '点击手动输入路径'
                    : '$currentDir（点击手动编辑）',
                child: InkWell(
                  key: const ValueKey('general-download-dir'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: editDownloadDir,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: txt(
                      currentDir.isEmpty ? '未配置' : currentDir,
                      face: font,
                      fs: 12.5,
                      c: muted,
                    ),
                  ),
                ),
              ),
            ),
            space(8),
            _settingActionButton(
              '更改',
              pickDownloadDir,
              key: const ValueKey('general-download-change'),
            ),
            if (hasCustom) ...[
              space(4),
              _settingActionButton(
                '恢复默认',
                () => setDownloadDir(null),
                key: const ValueKey('general-download-reset'),
                subtle: true,
              ),
            ],
          ],
        ),
      ),
      Divider(height: 1, color: line),
      if (supportsLaunchAtLogin) ...[
        _settingRow(
          title: '开机自启',
          subtitle: startupUnavailable
              ? '无法读取开机自启状态'
              : '登录 Windows 后自动打开 vkssh',
          trailing: startupUnavailable
              ? _settingActionButton('重试', () => updateLaunchAtLogin())
              : _settingSwitch(
                  launchAtLogin ?? false,
                  launchAtLoginBusy
                      ? null
                      : () =>
                            updateLaunchAtLogin(enabled: launchAtLogin != true),
                  key: const ValueKey('general-launch-at-login'),
                  label: '开机自启',
                ),
        ),
        Divider(height: 1, color: line),
      ],
      _settingRow(
        title: '终端回滚行数',
        subtitle: '控制新建 SSH 会话可向上翻看的历史输出行数',
        trailing: _settingSegmented(
          keyPrefix: 'general-scrollback',
          options: scrollbackOptions,
          selected: scrollbackOptions.containsKey('$scrollbackLines')
              ? '$scrollbackLines'
              : '10000',
          onSelected: (v) {
            ui['scrollback'] = int.parse(v);
            save();
          },
          width: 316,
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '多行粘贴确认',
        subtitle: '粘贴包含换行的文本前弹出预览确认，防止误粘贴多条命令直接执行',
        trailing: _settingSwitch(
          pasteConfirmEnabled,
          () {
            ui['pasteConfirm'] = !pasteConfirmEnabled;
            save();
          },
          key: const ValueKey('general-paste-confirm'),
          label: '多行粘贴确认',
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: '版本更新',
        subtitle:
            '当前版本 v$appVersion${checkStatus == null ? '' : ' · $checkStatus'}',
        trailing: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _settingActionButton(
              updates.checking ? '检查中…' : '检查更新',
              updateBusy ? null : () => checkForUpdates(manual: true),
              key: const ValueKey('general-check-update'),
            ),
            if (androidUpdateAvailable)
              _settingActionButton(
                updates.downloading ? '下载中…' : '下载并安装',
                updateBusy ? null : installUpdate,
              ),
          ],
        ),
      ),
      Divider(height: 1, color: line),
      _settingRow(
        title: 'GitHub 项目',
        subtitle: 'github.com/$releaseRepository',
        trailing: _settingActionButton(
          '打开项目',
          () => openUrlOrCopy(projectUrl, '项目地址'),
          key: const ValueKey('general-open-project'),
          icon: L.externalLink,
        ),
      ),
      Divider(height: 1, color: line),
    ]);
  }

  Widget experimental() => appearanceWinterControls();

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
                            padding: const EdgeInsets.only(right: 14),
                            child: themeHeader,
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              key: const ValueKey('appearance-theme-scroll'),
                              primary: false,
                              padding: EdgeInsets.only(
                                right: 14,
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
                        padding: EdgeInsets.only(right: 14, bottom: padY),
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
