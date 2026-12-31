part of 'main.dart';

typedef _AppAction = ({
  String title,
  IconData icon,
  VoidCallback run,
  LogicalKeyboardKey? key,
  String shortcut,
});

extension _AppMenu on _Desk {
  void newRecord(int section) {
    go(section);
    edit();
  }

  List<List<_AppAction>> get mainActions {
    _AppAction action(
      String label,
      IconData icon,
      VoidCallback run, [
      LogicalKeyboardKey? key,
      String chord = '',
    ]) => (title: label, icon: icon, run: run, key: key, shortcut: chord);
    return [
      [
        action(
          '主机',
          L.server,
          () => go(0),
          LogicalKeyboardKey.digit1,
          shortcutLabel('nav.hosts'),
        ),
        action(
          'SFTP',
          L.folderOpen,
          () => start(null, true),
          LogicalKeyboardKey.digit2,
          shortcutLabel('nav.sftp'),
        ),
        action(
          '设置',
          L.settings,
          () => go(3),
          LogicalKeyboardKey.comma,
          shortcutLabel('nav.settings'),
        ),
      ],
      [
        action(
          '新建主机',
          L.serverCog,
          () => newRecord(0),
          LogicalKeyboardKey.keyN,
          shortcutLabel('nav.newHost'),
        ),
        action('新建代理', L.route, () => newRecord(1)),
        action('新建指令', L.squareTerminal, () => newRecord(2)),
      ],
      [
        action('账户与同步', L.userRound, () => go(4)),
        action('退出', L.logOut, exitDesk),
      ],
    ];
  }

  bool _runGlobalShortcut(String id) {
    switch (id) {
      case 'nav.hosts':
        go(0);
        return true;
      case 'nav.sftp':
        start(null, true);
        return true;
      case 'nav.settings':
        go(3);
        return true;
      case 'nav.newHost':
        newRecord(0);
        return true;
      default:
        return false;
    }
  }

  bool _runTerminalShortcut(String id, Session s) {
    switch (id) {
      case 'term.copy':
        if (!s.focus.hasPrimaryFocus) return false;
        s.copySelection();
        return true;
      case 'term.paste':
        if (!s.focus.hasPrimaryFocus) return false;
        unawaited(pasteTerminal(s));
        return true;
      case 'term.find':
        openTerminalSearch(s);
        return true;
      case 'term.zoomIn':
        zoomTerminalFont(1);
        return true;
      case 'term.zoomOut':
        zoomTerminalFont(-1);
        return true;
      case 'term.zoomReset':
        resetTerminalFont();
        return true;
      case 'term.closeTab':
        closeSession(s);
        return true;
      default:
        return false;
    }
  }

  KeyEventResult menuShortcut(KeyEvent event) {
    if (recordingShortcutId != null) {
      return handleShortcutRecorder(event);
    }
    if (entryMenuOverlay != null &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) dismissEntryMenu();
      return KeyEventResult.handled;
    }
    if (openMenu?.isOpen == true &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) openMenu!.close();
      return KeyEventResult.handled;
    }
    final activeTerm = active != null && !active!.ftp ? active! : null;
    if (activeTerm != null &&
        activeTerm.search.open &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        ModalRoute.of(context)?.isCurrent == true) {
      if (event is KeyDownEvent) closeTerminalSearch(activeTerm);
      return KeyEventResult.handled;
    }
    if (!mounted ||
        !loaded ||
        ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    if (activeTerm != null && draft == null) {
      final termId = matchShortcutId(event, scope: ShortcutScope.terminal);
      if (termId != null) {
        final requiresTermFocus =
            termId == 'term.copy' || termId == 'term.paste';
        if (!requiresTermFocus || activeTerm.focus.hasPrimaryFocus) {
          if (event is KeyDownEvent ||
              (event is KeyRepeatEvent &&
                  (termId == 'term.zoomIn' || termId == 'term.zoomOut'))) {
            _runTerminalShortcut(termId, activeTerm);
          }
          return KeyEventResult.handled;
        }
      }
    }
    if (compact) return KeyEventResult.ignored;
    final globalId = matchShortcutId(event, scope: ShortcutScope.global);
    if (globalId != null) {
      if (event is KeyDownEvent) {
        openMenu?.close();
        _runGlobalShortcut(globalId);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // Keep the title bar and the rest of the window in the hit-test path.
  Widget drop({
    required double width,
    required List<Widget> items,
    required Widget Function(VoidCallback toggle, bool open) trigger,
    bool form = false,
    bool main = false,
  }) {
    final actualWidth = math.min(width, MediaQuery.sizeOf(context).width - 16);
    return MenuAnchor(
      animated: false,
      crossAxisUnconstrained: false,
      consumeOutsideTap: false,
      alignmentOffset: const Offset(0, 4),
      clipBehavior: Clip.antiAlias,
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomStart,
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(actualWidth, 0)),
        maximumSize: WidgetStatePropertyAll(
          Size(actualWidth, form ? 340 : 480),
        ),
        backgroundColor: WidgetStatePropertyAll(form ? inputFill : paper),
        elevation: WidgetStatePropertyAll(main ? 5 : 3),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shadowColor: WidgetStatePropertyAll(
          Colors.black.withValues(alpha: dark ? .34 : .17),
        ),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: main ? 7 : 4),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: line)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: main ? BorderRadius.circular(8) : radius,
          ),
        ),
      ),
      onClose: () {
        openMenu = null;
      },
      builder: (context, controller, _) => trigger(() {
        dismissEntryMenu();
        if (controller.isOpen) {
          controller.close();
        } else {
          openMenu?.close();
          openMenu = controller;
          controller.open();
        }
      }, controller.isOpen),
      menuChildren: items,
    );
  }

  Widget option(
    Widget content,
    VoidCallback action,
    double height,
    double inset,
  ) => MenuItemButton(
    style: TextButton.styleFrom(
      minimumSize: Size(0, height),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.symmetric(horizontal: inset),
      shape: const RoundedRectangleBorder(),
      overlayColor: green,
      animationDuration: Duration.zero,
    ),
    onPressed: action,
    child: content,
  );

  Widget menuTrigger(
    String hint,
    Widget child,
    VoidCallback toggle,
    bool open,
  ) => Tooltip(
    message: hint,
    child: InkWell(
      borderRadius: radius,
      onTap: toggle,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: open ? hoverFill : Colors.transparent,
        ),
        child: child,
      ),
    ),
  );

  Widget menu(
    Widget child,
    List<(String, IconData, VoidCallback)> actions, {
    String? selected,
    String? hint,
  }) => drop(
    width: selected != null ? 174 : 232,
    trigger: (toggle, open) => menuTrigger(hint ?? '选择', child, toggle, open),
    items: [
      for (final a in actions)
        option(
          Row(
            children: [
              ico(a.$2, c: a.$1 == selected ? green : muted),
              gap,
              Expanded(child: txt(a.$1, c: a.$1 == selected ? green : ink)),
              if (a.$1 == selected) ico(L.check, c: green),
            ],
          ),
          a.$3,
          compact ? 43 : 37,
          13,
        ),
    ],
  );

  Widget applicationMenu() {
    final groups = mainActions;
    return drop(
      main: true,
      width: compact ? 244 : 242,
      trigger: (toggle, open) => menuTrigger(
        '菜单',
        SizedBox(
          width: compact ? 35 : 30,
          height: 38,
          child: Center(child: ico(L.menu, size: 19)),
        ),
        toggle,
        open,
      ),
      items: [
        for (final (index, group) in groups.indexed) ...[
          if (index > 0) Divider(height: 13, color: line),
          for (final a in group)
            option(
              Row(
                children: [
                  ico(a.icon, size: 16.5),
                  space(12),
                  Expanded(child: txt(a.title, fs: compact ? 14 : 13)),
                  if (!compact && a.key != null)
                    txt(a.shortcut, fs: 11.5, c: muted),
                ],
              ),
              a.run,
              compact ? 45 : 37,
              17,
            ),
        ],
      ],
    );
  }
}
