part of 'main.dart';

class Listing {
  String? search;
  String key = 'name';
  bool ascending = true;
  void sortBy(String name) {
    ascending = key != name || !ascending;
    key = name;
  }

  List<J> entries(Session s) {
    final query = search?.trim().toLowerCase() ?? '';
    final rows = s.remote.where((f) {
      final name = f['name'] as String;
      return (!s.hideDots || !name.startsWith('.')) &&
          name.toLowerCase().contains(query);
    }).toList();
    rows.sort((a, b) {
      if (a['folder'] != b['folder']) return a['folder'] ? -1 : 1;
      final order = key == 'name'
          ? 0
          : ((a[key] ?? 0) as num).compareTo(b[key] ?? 0);
      final v = order != 0
          ? order
          : a['name'].toLowerCase().compareTo(b['name'].toLowerCase()) as int;
      return ascending ? v : -v;
    });
    return rows;
  }
}

String permissions(J f) {
  if (f['mode'] == null) return '—';
  final value = f['mode'] as int;
  final out = StringBuffer(
    f['link'] == true
        ? 'l'
        : f['folder'] == true
        ? 'd'
        : '-',
  );
  for (int i = 0; i < 9; i++) {
    final flag = (value & (1 << (8 - i))) != 0;
    final group = i ~/ 3;
    if (i % 3 == 2 && (value & (1 << (11 - group))) != 0) {
      final code = group == 2 ? 't' : 's';
      out.write(flag ? code : code.toUpperCase());
    } else {
      out.write(flag ? 'rwx'[i % 3] : '-');
    }
  }
  return out.toString();
}

extension _Dock on _Desk {
  Widget linkMenu(Session s, bool labels) {
    const names = ['独立浏览', '跟随终端', '双向联动'];
    const icons = [L.unlink, L.link2, L.arrowLeftRight];
    final c = s.link == 0 ? muted : green;
    return menu(
      Container(
        alignment: Alignment.center,
        height: 36,
        padding: EdgeInsets.symmetric(horizontal: labels ? 8 : 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ico(icons[s.link], c: c),
            if (labels) ...[space(6), txt(names[s.link], fs: 12, c: c)],
          ],
        ),
      ),
      [
        for (final (i, n) in names.indexed)
          (
            n,
            icons[i],
            () {
              s.link = i;
              if (i > 0 && s.pendingPath.isNotEmpty) ls(s, s.pendingPath);
              refresh();
            },
          ),
      ],
      selected: names[s.link],
      hint: '目录联动',
    );
  }

  Widget dockBar(Session s, double width) {
    final slim = width < 555, small = width < 370;
    Widget tab(int i, IconData icon, String name) {
      final current = s.mode == i && s.bottom;
      final c = current ? green : muted;
      final text = !small || i == s.mode;
      final item = InkWell(
        onTap: () {
          s.mode = i;
          resumeInput(s);
          s.bottom = true;
          s.beforeFocus = null;
          refresh();
        },
        child: Container(
          height: 39,
          padding: EdgeInsets.symmetric(horizontal: small ? 7 : 5),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 2,
                color: current ? green : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ico(icon, c: c),
              if (text) ...[
                space(slim ? 4 : 7),
                txt(name, c: c, bold: current, fs: slim ? 12 : 13),
              ],
            ],
          ),
        ),
      );
      return text ? item : Tooltip(message: name, child: item);
    }

    return Container(
      height: 39,
      padding: EdgeInsets.only(left: slim ? 5 : 17, right: slim ? 3 : 12),
      decoration: BoxDecoration(
        color: surface,
        border: Border(
          top: BorderSide(color: line),
          bottom: BorderSide(color: line),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  tab(0, L.folderOpen, '文件'),
                  space(slim ? 5 : 16),
                  tab(1, L.squareTerminal, '快捷指令'),
                  space(slim ? 5 : 16),
                  tab(2, L.history, '历史记录'),
                ],
              ),
            ),
          ),
          if (s.mode == 0) linkMenu(s, !slim),
          if (s.mode == 2 && s.bottom) ...[
            tool(
              s.historySearch != null ? L.x : L.search,
              s.historySearch != null ? '关闭搜索' : '搜索历史',
              () {
                s.historySearch = s.historySearch == null ? '' : null;
                if (s.historySearch == null) resumeInput(s);
                refresh();
              },
              width: slim ? 31 : 30,
              c: s.historySearch != null ? green : muted,
            ),
            if (!slim) space(4),
            tool(
              L.refreshCw,
              '刷新历史',
              s.ready && !s.historyLoading ? () => refreshHistory(s) : null,
              width: slim ? 31 : 30,
            ),
          ],
          if (!slim) space(9),
          tool(
            s.full ? L.minimize2 : L.maximize2,
            s.full ? '还原面板' : '最大化面板',
            () {
              s.beforeFocus = null;
              s.full = !s.full;
              s.bottom = true;
              if (s.full) {
                s.focus.unfocus();
              } else {
                resumeInput(s);
              }
              refresh();
            },
            width: slim ? 31 : 30,
          ),
        ],
      ),
    );
  }

  Widget dock(Session s, double width) => ColoredBox(
    key: const ValueKey('dock-panel'),
    color: paper,
    child: Column(
      children: [
        dockBar(s, width),
        if (s.bottom)
          Expanded(child: s.mode == 0 ? fileBrowser(s, width) : commands(s)),
      ],
    ),
  );

  void copyText(String value, String message) {
    Clipboard.setData(ClipboardData(text: value));
    toast(message);
  }

  Widget pathPiece(String name, String dest, bool last, VoidCallback onTap) {
    final showIcon = name != '/';
    return Tooltip(
      message: last ? '编辑路径' : dest,
      waitDuration: const Duration(milliseconds: 650),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: radius,
          hoverColor: blue.withValues(alpha: dark ? .25 : .16),
          focusColor: blue.withValues(alpha: .21),
          splashColor: blue.withValues(alpha: .25),
          child: Container(
            alignment: Alignment.center,
            height: compact ? 30 : 26,
            constraints: const BoxConstraints(minWidth: 23),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showIcon) ...[ico(L.folder, size: 15, c: blue), space(5)],
                txt(
                  name,
                  face: font,
                  fs: 12.5,
                  c: last ? ink : muted,
                  bold: last,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget crumbs(Session s) {
    final parts = s.path.split('/').where((e) => e.isNotEmpty).toList();
    return Row(
      children: [
        space(11),
        rule(),
        space(7),
        Expanded(
          child: _PathBar(
            key: s.remoteBar,
            desk: this,
            session: s,
            local: false,
            path: s.path,
            entries: [
              ('/', '/'),
              for (final (i, name) in parts.indexed)
                (name, '/${parts.take(i + 1).join("/")}'),
            ],
            navigate: (dest) {
              if (s.files && sessions.contains(s)) ls(s, dest, navigate: true);
            },
          ),
        ),
      ],
    );
  }

  Widget fileTools(Session s, double width) {
    final state = s.listing;
    final searching = state.search != null;
    final slim = width < 580;
    final w = slim ? 32.0 : 30.0;
    final dense = !compact && MediaQuery.sizeOf(context).height <= 795;
    void search() {
      state.search = searching ? null : '';
      if (searching) resumeInput(s);
      refresh();
    }

    return Container(
      height: dense ? 36 : 40,
      padding: EdgeInsets.symmetric(horizontal: slim ? 4 : 13),
      decoration: BoxDecoration(color: paper, border: ruleBelow),
      child: Row(
        children: [
          if (searching) ...[
            gap,
            ico(L.search, size: 15),
            gap,
            Expanded(
              child: TextFormField(
                key: ValueKey('file-search-${s.id}'),
                initialValue: state.search,
                autofocus: true,
                onChanged: (v) {
                  state.search = v;
                  refresh();
                },
                cursorColor: green,
                style: style(),
                decoration: InputDecoration(
                  isCollapsed: true,
                  hintText: '搜索当前目录',
                  hintStyle: style(c: muted),
                  border: InputBorder.none,
                ),
              ),
            ),
          ] else ...[
            tool(L.arrowUp, '上一级目录', () {
              if (s.path.isEmpty || s.path == '/') return;
              ls(
                s,
                s.path.substring(0, math.max(1, s.path.lastIndexOf('/'))),
                navigate: true,
              );
            }, width: w),
            if (!slim) space(4),
            tool(
              L.house,
              '主目录',
              s.files ? () => ls(s, s.home, navigate: true) : null,
              width: w,
            ),
            Expanded(child: crumbs(s)),
          ],
          tool(
            searching ? L.x : L.search,
            searching ? '关闭搜索' : '搜索文件',
            search,
            width: w,
          ),
          if (!slim) space(4),
          tool(
            s.hideDots ? L.eye : L.eyeOff,
            s.hideDots ? '显示点文件' : '隐藏点文件',
            () {
              s.hideDots = !s.hideDots;
              refresh();
            },
            width: w,
            c: s.hideDots ? muted : green,
          ),
          if (!slim) space(4),
          tool(
            L.refreshCw,
            '刷新',
            s.files ? () => ls(s, s.path.isEmpty ? s.home : s.path) : null,
            width: w,
          ),
          if (!slim) space(4),
          tool(
            L.copy,
            '复制当前路径',
            s.path.isEmpty ? null : () => copyText(s.path, '已复制当前路径'),
            width: w,
          ),
        ],
      ),
    );
  }

  Widget fileEntryIcon(J f, {Color? color}) {
    if (f['folder'] == true) return ico(L.folder, c: color ?? blue, size: 18);
    if (f['link'] == true) return ico(L.link, size: 16, c: color);
    final ext = (f['name'] as String).split('.').last.toLowerCase();
    final icon = switch (ext) {
      'json' => L.fileJson,
      'sh' || 'bash' || 'ps1' => L.squareTerminal,
      'conf' || 'toml' || 'ini' => L.fileCog,
      'html' || 'dart' || 'js' || 'py' || 'rs' => L.fileCode2,
      _ => L.fileText,
    };
    return ico(icon, c: color ?? (icon == L.fileText ? muted : warn));
  }

  Widget directoryRow(Session s, J? f, double width) {
    final header = f == null;
    final path = s.path;
    final targeted = !header && s.ft.menuTarget == (s.id, false, path, f['name']);
    final foreground = targeted ? onFileSelection : null;
    final dense = !compact && MediaQuery.sizeOf(context).height <= 795;
    final slim = width < 560;
    final state = s.listing;
    final showMode = width >= 680, showOwner = width >= 875;
    final gapX = slim
        ? 12.0
        : width < 850
        ? 15.0
        : 21.0;
    final tableWidth = width - gapX * 2 - 10;
    Widget cell(
      String key,
      String label,
      String value, {
      double? extent,
      bool right = false,
      Widget? custom,
    }) {
      final sorted = state.key == key;
      final fg = sorted ? ink : muted;
      final child = header
          ? Tooltip(
              message: '按$label排序',
              child: InkWell(
                onTap: () {
                  state.sortBy(key);
                  refresh();
                },
                child: Align(
                  alignment: right
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      txt(label, fs: 12, c: fg),
                      if (sorted) ...[
                        space(7),
                        ico(
                          state.ascending ? L.chevronUp : L.chevronDown,
                          size: 12,
                          c: warn,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            )
          : Align(
              alignment: right ? Alignment.centerRight : Alignment.centerLeft,
              child:
                  custom ??
                  txt(
                    value,
                    c: foreground ?? muted,
                    fs: 12,
                    face: key == 'mode' ? font : null,
                  ),
            );
      return extent == null
          ? Expanded(child: child)
          : SizedBox(width: extent, child: child);
    }

    final row = Container(
      height: header
          ? (dense ? 26 : 28)
          : (compact
                ? 38
                : dense
                ? 28
                : 32),
      padding: EdgeInsets.only(left: gapX, right: gapX + 10),
      decoration: header
          ? BoxDecoration(color: surface, border: ruleBelow)
          : null,
      child: Row(
        children: [
          cell(
            'name',
            '名称',
            '',
            custom: header
                ? null
                : Row(
                    children: [
                      fileEntryIcon(f, color: foreground),
                      space(10),
                      Expanded(
                        child: Tooltip(
                          message: f['name'],
                          child: txt(
                            f['name'],
                            fs: 12.5,
                            c: foreground,
                            bold: targeted,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          cell(
            'size',
            '大小',
            header || f['folder'] == true ? '—' : bytes(f['size'] ?? 0),
            right: true,
            extent: slim ? 74 : tableWidth * .13,
          ),
          if (!slim) ...[
            space((tableWidth * .049).clamp(18, 70)),
            cell(
              'time',
              '修改时间',
              f?['time'] == null
                  ? '—'
                  : DateTime.fromMillisecondsSinceEpoch(
                      f!['time'] * 1000,
                    ).toString().substring(0, 16),
              extent: tableWidth * (showOwner ? .22 : .28),
            ),
            if (showMode)
              cell(
                'mode',
                '权限',
                header ? '' : permissions(f),
                extent: tableWidth * (showOwner ? .16 : .20),
              ),
            if (showOwner)
              cell(
                'owner',
                '所有者',
                f?['owner']?.toString() ?? '—',
                extent: tableWidth * .11,
              ),
          ],
        ],
      ),
    );
    if (header) return row;
    final dest = joinPath(path, f['name'], false);
    final canDragOut =
        !compact &&
        (Platform.isWindows || Platform.isMacOS) &&
        s.ft.allowed(f) &&
        s.ready &&
        s.files &&
        !s.transferring;
    final Widget interactiveRow = Material(
      color: targeted ? blue : Colors.transparent,
      child: InkWell(
        hoverColor: hoverFill,
        onTap: () {
          if (f['folder'] == true) {
            ls(s, dest, navigate: true);
          } else {
            copyText(dest, '已复制文件路径');
          }
        },
        onDoubleTap:
            f['folder'] != true && s.ft.allowed(f) && s.ready && s.files
            ? () => openPreview(s, false, path, f)
            : null,
        child: row,
      ),
    );
    if (!canDragOut) {
      return fileMenuRegion(s, false, path, f, interactiveRow);
    }
    final dragData = (
      fromLeft: false,
      sessionId: s.id,
      isLocal: false,
      path: path,
      files: [f],
    );
    final feedback = Material(
      elevation: 2,
      color: rail,
      borderRadius: radius,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 235),
        padding: const EdgeInsets.all(9),
        child: txt(f['name']),
      ),
    );
    return fileMenuRegion(
      s,
      false,
      path,
      f,
      Listener(
        onPointerDown: (e) {
          dragOutOrigin = e.position;
          dragOutPointer = e.position;
          dragOutHandedOff = false;
        },
        onPointerMove: (e) {
          dragOutPointer = e.position;
        },
        child: Draggable<_DraggedFiles>(
          data: dragData,
          feedback: feedback,
          onDragStarted: () {
            dragOutHandedOff = false;
          },
          onDragEnd: (_) {
            dragOutOrigin = null;
            dragOutPointer = null;
            dragOutHandedOff = false;
          },
          onDraggableCanceled: (_, _) {
            dragOutOrigin = null;
            dragOutPointer = null;
            dragOutHandedOff = false;
          },
          onDragUpdate: (details) {
            if (dragOutHandedOff || draggingOut) return;
            final pos = dragOutPointer ?? details.globalPosition;
            final origin = dragOutOrigin ??= pos;
            if ((pos - origin).distance >= 14) {
              dragOutHandedOff = true;
              unawaited(startExternalDragOut(dragData));
            }
          },
          child: interactiveRow,
        ),
      ),
    );
  }

  Widget fileBrowser(Session s, double width) {
    final list = s.listing.entries(s);
    final message = s.notice.isNotEmpty && list.isEmpty
        ? s.notice
        : !s.ready
        ? s.status
        : s.loading || !s.files
        ? '正在读取目录…'
        : (s.listing.search ?? '').isEmpty
        ? '空目录'
        : '未找到匹配的文件';
    final dropping = externalDropTarget == 'dock';
    return Container(
      key: dockPaneKey,
      foregroundDecoration: dropping
          ? BoxDecoration(
              border: Border.all(color: green, width: 2),
              color: activeBg,
            )
          : null,
      child: Material(
        color: paper,
        child: Column(
          children: [
            fileTools(s, width),
            directoryRow(s, null, width),
            if (list.isNotEmpty && s.notice.isNotEmpty)
              txt(s.notice, c: warn, fs: 12),
            Expanded(
              child: list.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 24, bottom: 12),
                        child: Column(
                          children: [
                            ico(
                              s.notice.isNotEmpty
                                  ? L.circleAlert
                                  : L.folderOpen,
                              size: 28,
                            ),
                            space(9),
                            txt(message, c: muted, lines: 2),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: ValueKey('list-${s.id}-${s.path}'),
                      primary: false,
                      itemCount: list.length,
                      itemBuilder: (_, i) => directoryRow(s, list[i], width),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
