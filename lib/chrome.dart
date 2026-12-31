part of 'main.dart';

extension _Chrome on _Desk {
  double get sideWidth {
    final w = MediaQuery.sizeOf(context).width;
    return w >= 1450
        ? 240
        : w > 1100
        ? 231
        : 216;
  }

  Color get paper =>
      tone('paper', dark ? const Color(0xff17191c) : const Color(0xfffcfdfd));
  Color get selectedFill => tone(
    'selected',
    dark ? const Color(0xff31373b) : const Color(0xfff8fbfc),
  );
  Color get hoverFill =>
      tone('hover', dark ? const Color(0xff282d32) : const Color(0xffe2eaee));
  Color get warn =>
      tone('warn', dark ? const Color(0xfff0b663) : const Color(0xffb47918));
  Border get ruleBelow => Border(bottom: BorderSide(color: line));
  Widget rule([double h = 15]) => Container(width: 1, height: h, color: line);
  Widget space(double n) => SizedBox(width: n, height: n);
  Widget tool(
    IconData icon,
    String name,
    VoidCallback? action, {
    double? width,
    double? h,
    Color? c,
    double sz = 16,
  }) => btn(
    icon,
    name,
    action,
    width: width ?? (compact ? 36 : 30),
    h: h ?? (compact ? 38 : 30),
    sz: sz,
    color: c ?? muted,
  );
  Widget addTab() => menu(
    SizedBox(
      width: compact ? 36 : 30,
      height: 38,
      child: Center(child: ico(L.plus, size: 19)),
    ),
    [
      for (final h in p['hosts'])
        (h['name'] as String, L.squareTerminal, () => start(h, false)),
      (
        '新建主机',
        L.plus,
        () {
          go(0);
          edit();
        },
      ),
    ],
    hint: '新建会话',
  );

  Widget topLink(bool ftp) {
    final selected = ftp ? active?.ftp == true : active == null && page < 3;
    final fg = selected ? ink : muted;
    return Material(
      color: selected ? selectedFill : ink.withValues(alpha: .05),
      borderRadius: radius,
      child: InkWell(
        key: ValueKey(ftp ? 'open-sftp' : 'open-hosts'),
        borderRadius: radius,
        onTap: () {
          if (ftp) {
            start(null, true);
          } else {
            go(0);
          }
        },
        child: SizedBox(
          height: compact ? 34 : 30,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ico(
                ftp ? L.folderOpen : L.server,
                c: ftp && transfer?.ready == true ? green : fg,
              ),
              space(7),
              txt(
                ftp ? 'SFTP' : '主机',
                c: fg,
                fs: compact ? 12 : 13,
                bold: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String tabTitle(Session s) {
    final base = s.title;
    final same = terminals.where((t) => t.title == base).toList();
    if (same.length <= 1) return base;
    final index = same.indexOf(s);
    return index < 0 ? base : '$base (${index + 1})';
  }

  Widget sessionTab(Session s, double width, bool fixed) {
    final current = active == s;
    final label = tabTitle(s);
    return Material(
      key: s.tabKey,
      color: current ? selectedFill : ink.withValues(alpha: .05),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: () => selectSession(s),
        child: Container(
          height: 30,
          constraints: BoxConstraints(
            minWidth: fixed ? width : math.min(width, wide ? 140.0 : 112.0),
            maxWidth: width,
          ),
          padding: EdgeInsets.only(left: wide ? 13 : 9, right: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                fit: fixed ? FlexFit.tight : FlexFit.loose,
                child: Padding(
                  padding: EdgeInsets.only(right: wide ? 15 : 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: s.ready
                              ? const Color(0xff20a57d)
                              : s.status == '正在连接'
                              ? warn
                              : red,
                        ),
                      ),
                      space(9),
                      Flexible(
                        child: Tooltip(
                          message: label,
                          child: txt(
                            label,
                            c: current ? ink : muted,
                            bold: current,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              tool(
                L.x,
                '关闭 $label',
                () => closeSession(s),
                width: 22,
                h: 22,
                sz: 13,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget windowFrame(Widget content, Color color) {
    if (!core.desktopWindow) return content;
    void maximize() => platform.invokeMethod<void>('toggleMaximize');
    Widget action(
      IconData icon,
      String name,
      VoidCallback press, {
      bool close = false,
    }) => Tooltip(
      message: name,
      child: SizedBox(
        width: 44,
        height: double.infinity,
        child: TextButton(
          style: ButtonStyle(
            shape: const WidgetStatePropertyAll(LinearBorder()),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            minimumSize: const WidgetStatePropertyAll(Size.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => close && states.contains(WidgetState.hovered)
                  ? Colors.white
                  : color,
            ),
            overlayColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.hovered) ||
                      states.contains(WidgetState.pressed) ||
                      states.contains(WidgetState.focused)
                  ? (close
                        ? const Color(0xffc42b36)
                        : color.withValues(alpha: .1))
                  : null,
            ),
          ),
          onPressed: press,
          child: Icon(icon, size: close ? 16 : 14),
        ),
      ),
    );
    return Row(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                key: const ValueKey('window-drag'),
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => platform.invokeMethod<void>('dragWindow'),
                onDoubleTap: maximize,
                excludeFromSemantics: true,
                child: const SizedBox.expand(),
              ),
              Padding(padding: const EdgeInsets.only(right: 1), child: content),
            ],
          ),
        ),
        Container(height: 17, width: 1, color: color.withValues(alpha: .16)),
        action(L.minus, '最小化', () => platform.invokeMethod<void>('minimize')),
        action(
          maximized ? L.copy : L.square,
          maximized ? '还原窗口' : '最大化窗口',
          maximize,
        ),
        action(L.x, '关闭窗口', () {
          if (loaded) {
            exitDesk();
          } else {
            exit(0);
          }
        }, close: true),
      ],
    );
  }

  // Flutter already handles horizontal wheel motion and horizontal trackpad
  // gestures. Resolve vertical wheel input only if no child has claimed it.
  Widget tabStrip() => LayoutBuilder(
    builder: (_, box) {
      const arrow = 27.0;
      final reserved = 30 + (core.desktopWindow ? 52 : 0);
      final available = math.max(1.0, box.maxWidth - reserved);
      final minSlot = wide ? 144.0 : 116.0;
      final tabsOverflow =
          terminals.length > 1 && terminals.length * minSlot > available;
      final viewport = available - (tabsOverflow ? 2 * arrow : 0);
      final count = math.max(1, terminals.length);
      final slots = tabsOverflow
          ? math.max(1, (viewport / minSlot).floor())
          : count;
      final stride = viewport / slots;
      final width = tabsOverflow
          ? stride - 4
          : math.min(stride - 4, wide ? 237.0 : 187.0);

      void scroll(double delta) {
        if (tabScroll.positions.length == 1 &&
            tabScroll.position.hasContentDimensions) {
          tabScroll.position.pointerScroll(delta);
        }
      }

      Widget step(bool right) => ListenableBuilder(
        listenable: tabScroll,
        builder: (_, _) {
          final pos =
              tabScroll.positions.length == 1 &&
                  tabScroll.position.hasContentDimensions
              ? tabScroll.position
              : null;
          final enabled =
              pos != null && (right ? pos.extentAfter : pos.extentBefore) > 0.5;
          return Opacity(
            opacity: enabled ? 1 : .36,
            child: tool(
              right ? L.chevronRight : L.chevronLeft,
              right ? '向右滚动标签' : '向左滚动标签',
              enabled
                  ? () {
                      final position = tabScroll.position;
                      final index = (position.pixels / stride).round();
                      final target =
                          (index + (right ? slots : -slots)) * stride;
                      tabScroll.animateTo(
                        target.clamp(0, position.maxScrollExtent),
                        duration: const Duration(milliseconds: 170),
                        curve: Curves.easeOut,
                      );
                    }
                  : null,
              width: arrow,
              sz: 16,
            ),
          );
        },
      );
      return Row(
        children: [
          if (tabsOverflow) step(false),
          Flexible(
            key: const ValueKey('ssh-viewport'),
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) {
                if (n.depth != 0 || n.metrics.axis != Axis.horizontal) {
                  return false;
                }
                // Refresh the end buttons after a resize or a change in tab count.
                if (mounted && tabsOverflow) refresh();
                return false;
              },
              child: Listener(
                key: const ValueKey('ssh-tabs'),
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent &&
                      event.scrollDelta.dy != 0 &&
                      event.scrollDelta.dx == 0 &&
                      tabsOverflow) {
                    GestureBinding.instance.pointerSignalResolver.register(
                      event,
                      (_) => scroll(event.scrollDelta.dy),
                    );
                  }
                },
                onPointerPanZoomUpdate: (event) {
                  if (event.panDelta.dy.abs() > event.panDelta.dx.abs()) {
                    scroll(-event.panDelta.dy);
                  }
                },
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    controller: tabScroll,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final t in terminals) ...[
                          sessionTab(t, width, tabsOverflow),
                          space(4),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (tabsOverflow) step(true),
          addTab(),
          if (core.desktopWindow) space(52),
        ],
      );
    },
  );

  Widget bar() {
    final s = active;
    final mainMenu = applicationMenu();
    return ColoredBox(
      color: topBg,
      child: SizedBox(
        height: compact ? 45 : 43,
        child: windowFrame(
          compact
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      mainMenu,
                      if (s == null || s.ftp) ...[
                        SizedBox(width: 64, child: topLink(false)),
                        space(5),
                        SizedBox(width: 67, child: topLink(true)),
                        const Spacer(),
                      ] else ...[
                        Expanded(
                          child: menu(
                            SizedBox(
                              height: 40,
                              child: Row(
                                children: [
                                  if (s.ready) ...[
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: green,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    gap,
                                  ],
                                  Flexible(
                                    child: txt(tabTitle(s), bold: true),
                                  ),
                                  space(5),
                                  ico(L.chevronDown, size: 14),
                                ],
                              ),
                            ),
                            sessionMenu(),
                            hint: '切换会话',
                          ),
                        ),
                        tool(
                          L.activity,
                          '监控',
                          () => showMetrics(s),
                          width: 32,
                          sz: 17,
                        ),
                        tool(
                          L.panelBottom,
                          '文件面板',
                          () => foldDock(s),
                          c: s.bottom ? ink : muted,
                          width: 32,
                          sz: 17,
                        ),
                        tool(
                          L.folderOpen,
                          '文件传输',
                          () => start(null, true),
                          width: 32,
                          sz: 17,
                        ),
                      ],
                      if (updates.available && !updates.dismissed) ...[
                        space(4),
                        updateNotice(),
                        space(4),
                      ],
                      menu(
                        SizedBox(
                          width: 44,
                          height: 40,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ico(L.panelsTopLeft),
                              space(3),
                              Flexible(
                                child: txt(terminals.length, bold: true),
                              ),
                            ],
                          ),
                        ),
                        sessionMenu(),
                        hint: '会话',
                      ),
                      addTab(),
                    ],
                  ),
                )
              : Row(
                  children: [
                    SizedBox(
                      width: sideWidth,
                      child: Row(
                        children: [
                          space(10),
                          mainMenu,
                          space(6),
                          Expanded(child: topLink(false)),
                          space(6),
                          Expanded(child: topLink(true)),
                          space(9),
                          Container(
                            key: const ValueKey('tab-divider'),
                            height: 21,
                            width: 1,
                            color: muted.withValues(alpha: dark ? .45 : .40),
                          ),
                        ],
                      ),
                    ),
                    space(9),
                    Expanded(child: tabStrip()),
                    if (s != null && !s.ftp) ...[
                      tool(
                        L.panelLeft,
                        s.monitor ? '收起监控' : '显示监控',
                        () => toggleMonitor(s),
                        c: s.monitor ? ink : muted,
                        sz: 17,
                      ),
                      space(2),
                      tool(
                        L.panelBottom,
                        s.bottom ? '收起下方面板' : '展开下方面板',
                        () => foldDock(s),
                        c: s.bottom ? ink : muted,
                        sz: 17,
                      ),
                      space(2),
                      tool(
                        s.beforeFocus != null ? L.minimize : L.maximize,
                        s.beforeFocus != null ? '退出专注模式' : '专注模式',
                        () {
                          if (s.beforeFocus != null) {
                            s.monitor = s.beforeFocus!.$1;
                            s.bottom = s.beforeFocus!.$2;
                            s.full = s.beforeFocus!.$3;
                            s.beforeFocus = null;
                          } else {
                            s.beforeFocus = (s.monitor, s.bottom, s.full);
                            s.monitor = false;
                            s.bottom = false;
                            s.full = false;
                          }
                          resumeInput(s);
                          refresh();
                        },
                      ),
                    ] else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 145),
                        child: btn(
                          L.userRound,
                          cloud.online && cloud.account.isNotEmpty
                              ? (cloud.temporary
                                    ? '临时 · ${cloud.account}'
                                    : cloud.account)
                              : canRestoreCloud
                              ? (cloud.busy ? '恢复登录中' : '云端待重连')
                              : p['name'],
                          () => go(4),
                          text: true,
                          color: muted,
                        ),
                      ),
                    if (updates.available && !updates.dismissed) ...[
                      space(4),
                      updateNotice(),
                      space(4),
                    ],
                    space(10),
                  ],
                ),
          ink,
        ),
      ),
    );
  }

  void toggleMonitor(Session s) {
    s.monitor = !s.monitor;
    s.beforeFocus = null;
    resumeInput(s);
    refresh();
  }

  void foldDock(Session s) {
    s.beforeFocus = null;
    s.full = false;
    s.bottom = !s.bottom;
    if (compact && s.bottom) {
      s.focus.unfocus();
    } else {
      resumeInput(s);
    }
    refresh();
  }

  Widget statusBar() {
    final s = active;
    Widget label(Object text) => txt(text, fs: 11.5, c: muted);
    final connected = s != null && s.host.isNotEmpty;
    final address = connected
        ? '${s.host['user']}@${s.host['ip']}${s.host['port'] == 22 ? "" : ":${s.host['port']}"}'
        : '';
    final disconnectedTerm =
        s != null && !s.ftp && !s.ready && s.everReady;
    return Container(
      key: const ValueKey('status-bar'),
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 17),
      decoration: BoxDecoration(
        color: surface,
        border: Border(top: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                ico(
                  connected ? L.shieldCheck : L.userRound,
                  size: 14,
                  c: connected && s.ready
                      ? green
                      : disconnectedTerm
                      ? red
                      : muted,
                ),
                space(13),
                Flexible(child: label(connected ? address : p['name'])),
                if (s == null &&
                    (cloud.state.isNotEmpty || canRestoreCloud)) ...[
                  space(14),
                  rule(11),
                  space(14),
                  InkWell(
                    onTap: () => go(4),
                    child: txt(
                      cloud.state.isNotEmpty ? cloud.state : '云端待重连',
                      fs: 11.5,
                      c: cloud.state.isNotEmpty ? green : warn,
                    ),
                  ),
                ],
                if (connected) ...[
                  space(13),
                  label(s.ftp ? 'SFTP' : 'SSH2'),
                  space(14),
                  rule(11),
                  space(14),
                  Flexible(
                    child: InkWell(
                      onTap: () => go(1),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ico(L.route, size: 14),
                          space(6),
                          Flexible(child: label(s.route)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          space(12),
          if (disconnectedTerm) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Container(
                key: const ValueKey('status-bar-disconnected'),
                height: 19,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                decoration: BoxDecoration(
                  color: red.withValues(alpha: dark ? .15 : .10),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: red,
                      ),
                    ),
                    space(6),
                    Flexible(
                      child: txt(
                        s.status.isEmpty ? '连接已关闭' : s.status,
                        fs: 11.5,
                        c: red,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            space(6),
            Material(
              color: green.withValues(alpha: dark ? .16 : .11),
              borderRadius: BorderRadius.circular(4),
              child: InkWell(
                key: const ValueKey('status-bar-reconnect'),
                borderRadius: BorderRadius.circular(4),
                onTap: () => reconnectSession(s),
                child: Container(
                  height: 19,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(L.refreshCw, size: 11, color: green),
                      space(4),
                      txt('重连', fs: 11.5, c: green, weight: FontWeight.w500),
                    ],
                  ),
                ),
              ),
            ),
          ] else
            label(
              s == null
                  ? '${terminals.length} 个 SSH 会话'
                  : s.ready
                  ? '已连接'
                  : s.status,
            ),
          if (s != null && !s.ftp) ...[
            space(14),
            rule(11),
            space(14),
            label('${s.term.viewWidth} × ${s.term.viewHeight}'),
            space(14),
            label('UTF-8'),
          ],
        ],
      ),
    );
  }
}
