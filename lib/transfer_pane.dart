part of 'main.dart';

typedef _DraggedFiles = ({int session, bool local, String path, List<J> files});

extension _TransferPane on _Desk {
  Widget panePath(
    Session s,
    bool disk,
    String path,
    void Function(String) goTo,
  ) {
    final entries = <(String, String)>[];
    if (!disk || inStage(path) || path.isEmpty) {
      var dest = disk ? core.staging : '/';
      entries.add(('/', dest));
      final relative = disk && path.isNotEmpty
          ? path.substring(core.staging.length)
          : path;
      for (final n
          in relative
              .split(disk ? Platform.pathSeparator : '/')
              .where((e) => e.isNotEmpty)) {
        dest = joinPath(dest, n, disk);
        entries.add((n, dest));
      }
    } else {
      var d = Directory(path);
      while (d.path != d.parent.path) {
        entries.insert(0, (d.path.split(Platform.pathSeparator).last, d.path));
        d = d.parent;
      }
      entries.insert(0, (d.path, d.path));
    }
    return _PathBar(
      key: disk ? s.localBar : s.remoteBar,
      desk: this,
      session: s,
      local: disk,
      entries: entries,
      path: path,
      navigate: goTo,
    );
  }

  Widget filePane(Session s, bool disk) {
    final t = s.ft;
    final path = disk ? s.local : s.path;
    final staged = disk && (inStage(path) || path.isEmpty);
    final rows = (disk ? s.disk : s.remote);
    final showHidden = !t.hideHidden.contains(disk);
    final visible = rows.where((f) => showHidden || !t.hidden(f)).toList();
    final selected = t.selected(disk);
    final selectable = visible.where(t.allowed).toList();
    final chosen = selectable
        .where((f) => selected.contains(f['name']))
        .toList();
    final action = disk ? '上传' : '下载';
    final ready = canTransfer(s);
    final remoteRoot = s.home.isEmpty ? '/' : s.home;
    final String user = s.host['user'] ?? '';
    void navigate(String dest) {
      if (!sessions.contains(s) || dest.isEmpty) return;
      if (disk) {
        loadLocal(s, dest);
      } else if (s.files) {
        ls(s, dest);
      }
    }

    Future<void> newFolder() async {
      if (path.isEmpty) return;
      final n = await ask('新建目录', '文件夹名称');
      if (!sessions.contains(s) || n == null) return;
      if (n.trim().isEmpty ||
          n == '.' ||
          n == '..' ||
          n.contains(RegExp(r'[/\\\x00-\x1f]')) ||
          (disk && Platform.isWindows && n.contains(':'))) {
        toast('文件夹名称无效');
        return;
      }
      final dest = joinPath(path, n, disk);
      try {
        if (disk) {
          await Directory(dest).create();
        } else {
          await rpc(s, 'mkdir', {'path': dest});
        }
        navigate(path);
      } catch (e) {
        toast(e);
      }
    }

    return LayoutBuilder(
      builder: (_, box) {
        final slim = box.maxWidth < 530;
        final pad = compact ? 8.0 : 12.0;
        final w = box.maxWidth - pad * 2;
        Widget cell(J? f) {
          final head = f == null;
          final name = head ? '名称' : f['name'] as String;
          final folder = !head && f['folder'] == true;
          final targeted = !head && t.menuTarget == (disk, path, name);
          final foreground = targeted ? onFileSelection : null;
          final faint = !head && t.hidden(f);
          final dim = tone(
            'weak',
            dark ? const Color(0xff939ba5) : const Color(0xff687581),
          );
          final checkable = head ? selectable.isNotEmpty : t.allowed(f);
          final checked = head
              ? chosen.isNotEmpty && chosen.length == selectable.length
              : selected.contains(name);
          final partial = head && !checked && chosen.isNotEmpty;
          void check() {
            if (!checkable) return;
            if (head) {
              if (checked) {
                selected.clear();
              } else {
                selected.addAll(selectable.map((x) => x['name'] as String));
              }
            } else if (!selected.remove(name)) {
              selected.add(name);
            }
            refresh();
          }

          void enter() {
            if (head || !checkable || (disk ? s.local : s.path) != path) return;
            if (folder) {
              navigate(joinPath(path, name, disk));
            } else {
              openPreview(s, disk, path, f);
            }
          }

          Widget label(String value) => txt(
            value,
            c: foreground ?? (faint ? dim : muted),
            fs: head ? 11.5 : 12,
          );
          final timestamp = f?['time'];
          final row = Material(
            color: head
                ? surface
                : targeted
                ? blue
                : checked
                ? activeBg
                : Colors.transparent,
            child: Container(
              height: head ? (compact ? 26 : 29) : (compact ? 40 : 36),
              padding: EdgeInsets.only(left: pad - 6, right: pad),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Tooltip(
                    message: head ? '全选' : '选择 $name',
                    child: Semantics(
                      checked: checked,
                      enabled: checkable,
                      child: InkWell(
                        onTap: checkable ? check : null,
                        child: SizedBox(
                          width: compact ? 38 : 30,
                          height: double.infinity,
                          child: Center(
                            child: Container(
                              width: compact ? 16 : 14,
                              height: compact ? 16 : 14,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(2),
                                color: checked || partial
                                    ? foreground ?? green
                                    : head && !checkable
                                    ? bg
                                    : null,
                                border: Border.all(
                                  color:
                                      foreground ??
                                      (checked || partial
                                          ? green
                                          : muted.withValues(
                                              alpha: checkable ? .65 : .27,
                                            )),
                                ),
                              ),
                              child: checked || partial
                                  ? ico(
                                      partial ? L.minus : L.check,
                                      size: 12,
                                      c: targeted
                                          ? blue
                                          : dark
                                          ? black
                                          : Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: !head && checkable ? check : null,
                      onDoubleTap: !head && checkable ? enter : null,
                      hoverColor: hoverFill,
                      child: Row(
                        children: [
                          space(2),
                          Expanded(
                            child: head
                                ? label(name)
                                : Row(
                                    children: [
                                      fileEntryIcon(
                                        f,
                                        color:
                                            foreground ?? (faint ? dim : null),
                                      ),
                                      gap,
                                      Expanded(
                                        child: Tooltip(
                                          message: name,
                                          child: txt(
                                            name,
                                            c:
                                                foreground ??
                                                (faint ? dim : ink),
                                            bold: targeted,
                                            fs: compact ? 12 : 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                          gap,
                          SizedBox(
                            width: slim ? math.max(61.0, w * .20) : w * .16,
                            child: label(
                              head
                                  ? '大小'
                                  : folder
                                  ? '—'
                                  : bytes(f['size'] ?? 0),
                            ),
                          ),
                          if (!slim) ...[
                            gap,
                            SizedBox(
                              width: w * .23,
                              child: label(
                                head
                                    ? '修改时间'
                                    : timestamp == null
                                    ? '—'
                                    : DateTime.fromMillisecondsSinceEpoch(
                                        timestamp * 1000,
                                      ).toString().substring(5, 16),
                              ),
                            ),
                          ],
                          gap,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          if (head) return row;
          if (!checkable || !ready) {
            return fileMenuRegion(s, disk, path, f, row);
          }
          final data = (
            session: s.id,
            local: disk,
            path: path,
            files: checked ? chosen : [f],
          );
          final feedback = Material(
            elevation: 2,
            color: rail,
            borderRadius: radius,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 235),
              padding: const EdgeInsets.all(9),
              child: txt(
                data.files.length > 1 ? '${data.files.length} 项' : name,
              ),
            ),
          );
          final draggable = compact
              ? LongPressDraggable<_DraggedFiles>(
                  data: data,
                  feedback: feedback,
                  child: row,
                )
              : Draggable<_DraggedFiles>(
                  data: data,
                  feedback: feedback,
                  child: row,
                );
          return fileMenuRegion(s, disk, path, f, draggable);
        }

        final title = disk ? (staged ? '本地暂存' : '本地文件') : s.title;
        final pane = Column(
          children: [
            band(compact ? 37 : 44, rail, [
              disk
                  ? ico(L.monitor, size: 18)
                  : hostGlyph(s.host, size: 18, fallbackColor: muted),
              space(9),
              Expanded(child: txt(title, weight: const FontWeight(560))),
              if (disk) ...[
                if (!staged)
                  tool(L.archive, '本地暂存', () => navigate(core.staging)),
                if (core.supportsFolderPicker) ...[
                  tool(
                    L.folderInput,
                    '打开本地文件夹',
                    () => pickLocal(s, true),
                    sz: 17,
                    c: ink,
                  ),
                  space(9),
                ],
                tool(
                  L.filePlus,
                  '选择本地文件',
                  () => pickLocal(s, false),
                  sz: 17,
                  c: ink,
                ),
              ] else ...[
                gap,
                ico(
                  s.ft.sudo || user == 'root' ? L.shieldCheck : L.userRound,
                  size: 14,
                  c: green,
                ),
                space(5),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .51),
                  child: Tooltip(
                    message: s.ft.sudo
                        ? 'SSH · $user    SFTP · sudo → root'
                        : user,
                    child: txt(
                      s.ft.sudo ? '$user → root (sudo)' : user,
                      c: green,
                      fs: 12,
                    ),
                  ),
                ),
                space(7),
              ],
            ], pad: compact ? 10 : 15),
            band(compact ? 36 : 39, paper, [
              tool(L.arrowUp, '上一级目录', () {
                if (path.isEmpty ||
                    path == '/' ||
                    disk && path == core.staging) {
                  return;
                }
                navigate(
                  disk
                      ? Directory(path).parent.path
                      : path.substring(0, math.max(1, path.lastIndexOf('/'))),
                );
              }),
              space(4),
              tool(
                L.house,
                '主目录',
                () => navigate(
                  disk ? (staged ? core.staging : core.home) : remoteRoot,
                ),
              ),
              space(compact ? 5 : 11),
              rule(),
              space(compact ? 4 : 10),
              Expanded(child: panePath(s, disk, path, navigate)),
              tool(
                showHidden ? L.eyeOff : L.eye,
                showHidden ? '不显示隐藏文件' : '显示隐藏文件',
                () {
                  if (showHidden) {
                    t.hideHidden.add(disk);
                    t.reconcile(disk, rows);
                  } else {
                    t.hideHidden.remove(disk);
                  }
                  refresh();
                },
              ),
              tool(
                L.refreshCw,
                '刷新',
                () => navigate(
                  path.isNotEmpty
                      ? path
                      : disk
                      ? core.staging
                      : remoteRoot,
                ),
              ),
              space(4),
              tool(L.folderPlus, '新建目录', newFolder),
            ], pad: compact ? 5 : 10),
            cell(null),
            Expanded(
              child: !disk && s.loading && visible.isEmpty
                  ? Center(
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          color: green,
                          strokeWidth: 2,
                        ),
                      ),
                    )
                  : visible.isEmpty
                  ? SingleChildScrollView(
                      child: Center(
                        child: Column(
                          children: [
                            space(compact ? 11 : 23),
                            ico(L.folderOpen, size: compact ? 23 : 28),
                            space(compact ? 4 : 10),
                            txt(
                              !disk && s.notice.isNotEmpty ? s.notice : '空目录',
                              fs: 12.5,
                              c: muted,
                              lines: 2,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: ValueKey(('rows', s.id, disk, path)),
                      itemCount: visible.length,
                      itemBuilder: (_, i) => cell(visible[i]),
                    ),
            ),
            Container(
              height: compact ? 38 : 42,
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: line)),
              ),
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 15),
              child: Row(
                children: [
                  Expanded(
                    child: txt(
                      '${visible.length} 项${chosen.isNotEmpty ? ' · 已选 ${chosen.length}' : ''}',
                      fs: 12,
                      c: muted,
                    ),
                  ),
                  if (disk &&
                      Platform.isAndroid &&
                      chosen.length == 1 &&
                      chosen.first['folder'] != true)
                    tool(L.fileDown, '保存到设备', () async {
                      try {
                        await platform.invokeMethod(
                          'export',
                          joinPath(path, chosen.first['name'], true),
                        );
                      } catch (e) {
                        toast(e);
                      }
                    }),
                  Opacity(
                    opacity: ready && chosen.isNotEmpty ? 1 : .4,
                    child: btn(
                      disk ? L.upload : L.download,
                      action,
                      ready && chosen.isNotEmpty
                          ? () => sendFiles(s, disk, chosen)
                          : null,
                      primary: ready && chosen.isNotEmpty,
                      fill: hoverFill,
                      h: compact ? 34 : 30,
                      sz: 15,
                      text: true,
                      fs: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        return DragTarget<_DraggedFiles>(
          onWillAcceptWithDetails: (d) =>
              ready &&
              d.data.session == s.id &&
              d.data.local != disk &&
              d.data.path == (disk ? s.path : s.local),
          onAcceptWithDetails: (d) => sendFiles(s, !disk, d.data.files),
          builder: (_, items, _) => Container(
            foregroundDecoration: items.isEmpty
                ? null
                : BoxDecoration(
                    border: Border.all(color: green, width: 2),
                    color: activeBg,
                  ),
            child: pane,
          ),
        );
      },
    );
  }
}
