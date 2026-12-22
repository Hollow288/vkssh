part of 'main.dart';

typedef _DraggedFiles = ({
  bool fromLeft,
  int sessionId,
  bool isLocal,
  String path,
  List<J> files,
});

extension _TransferPane on _Desk {
  Widget panePath(
    Session s,
    bool disk,
    String path,
    void Function(String) goTo, {
    Key? barKey,
    String? sideId,
  }) {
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
      key: barKey ?? (disk ? s.localBar : s.remoteBar),
      desk: this,
      session: s,
      local: disk,
      sideId: sideId,
      entries: entries,
      path: path,
      navigate: goTo,
    );
  }

  Widget filePane(Session s, bool isLeft) {
    final t = s.ft;
    final leftRemote = isLeft ? leftTransfer : null;
    final disk = isLeft && leftRemote == null;
    final paneSession = leftRemote ?? s;
    final path = disk ? s.local : paneSession.path;
    final staged = disk && (inStage(path) || path.isEmpty);
    final rows = disk ? s.disk : paneSession.remote;
    final showHidden = !t.hideHidden.contains(isLeft);
    final visible = rows.where((f) => showHidden || !t.hidden(f)).toList();
    final selected = paneSession.ft.selected(disk);
    final selectable = visible.where(paneSession.ft.allowed).toList();
    final chosen = selectable
        .where((f) => selected.contains(f['name']))
        .toList();
    final (actionIcon, actionLabel, _) = transferVerb(s, isLeft);
    final ready = canTransfer(s);
    final canDragOut = !compact && (Platform.isWindows || Platform.isMacOS);
    final remoteRoot = paneSession.home.isEmpty ? '/' : paneSession.home;
    final String user = paneSession.host['user'] ?? '';
    final paneTag = isLeft ? 'left' : 'right';
    final pathSideId = disk ? 'local' : (isLeft ? 'left-remote' : 'remote');

    void navigate(String dest) {
      if (!sessions.contains(paneSession) || dest.isEmpty) return;
      if (disk) {
        loadLocal(s, dest);
      } else if (paneSession.files) {
        ls(paneSession, dest);
      }
    }

    Future<void> newFolder() async {
      if (path.isEmpty) return;
      final n = await ask('新建目录', '文件夹名称');
      if (!sessions.contains(paneSession) || n == null) return;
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
          await rpc(paneSession, 'mkdir', {'path': dest});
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
        final viewSize = MediaQuery.sizeOf(context);
        Widget cell(J? f) {
          final head = f == null;
          final name = head ? '名称' : f['name'] as String;
          final folder = !head && f['folder'] == true;
          final targeted =
              !head && t.menuTarget == (paneSession.id, disk, path, name);
          final foreground = targeted ? onFileSelection : null;
          final faint = !head && t.hidden(f);
          final dim = tone(
            'weak',
            dark ? const Color(0xff939ba5) : const Color(0xff687581),
          );
          final checkable = head
              ? selectable.isNotEmpty
              : paneSession.ft.allowed(f);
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
            if (head ||
                !checkable ||
                (disk ? s.local : paneSession.path) != path) {
              return;
            }
            if (folder) {
              navigate(joinPath(path, name, disk));
            } else {
              openPreview(
                paneSession,
                disk,
                path,
                f,
                transferOwner: s,
                fromLeft: isLeft,
              );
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

          Widget wrappedRow = row;
          if (folder && checkable) {
            final subDir = joinPath(path, name, disk);
            wrappedRow = DragTarget<_DraggedFiles>(
              onWillAcceptWithDetails: (d) =>
                  ready &&
                  d.data.fromLeft != isLeft &&
                  d.data.path ==
                      (d.data.fromLeft
                          ? (leftTransfer?.path ?? s.local)
                          : s.path),
              onAcceptWithDetails: (d) => transferBetween(
                s,
                d.data.fromLeft,
                d.data.files,
                targetDir: subDir,
              ),
              builder: (_, items, _) => Container(
                foregroundDecoration: items.isEmpty
                    ? null
                    : BoxDecoration(
                        border: Border.all(color: green, width: 1.5),
                        color: activeBg,
                      ),
                child: row,
              ),
            );
          }

          if (!checkable || sftpBusy || (!ready && !canDragOut)) {
            return fileMenuRegion(
              paneSession,
              disk,
              path,
              f,
              wrappedRow,
              transferOwner: s,
              fromLeft: isLeft,
            );
          }

          final data = (
            fromLeft: isLeft,
            sessionId: paneSession.id,
            isLocal: disk,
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
                  child: wrappedRow,
                )
              : Listener(
                  onPointerDown: canDragOut
                      ? (e) {
                          dragOutOrigin = e.position;
                          dragOutPointer = e.position;
                          dragOutHandedOff = false;
                        }
                      : null,
                  onPointerMove: canDragOut
                      ? (e) {
                          dragOutPointer = e.position;
                        }
                      : null,
                  child: Draggable<_DraggedFiles>(
                    data: data,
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
                    onDragUpdate: canDragOut
                        ? (details) {
                            if (dragOutHandedOff || draggingOut) return;
                            final pos =
                                dragOutPointer ?? details.globalPosition;
                            final origin = dragOutOrigin ??= pos;
                            if ((pos - origin).distance < 12) return;
                            final nearEdge =
                                pos.dx <= 2 ||
                                pos.dy <= 2 ||
                                pos.dx >= viewSize.width - 2 ||
                                pos.dy >= viewSize.height - 2;
                            if (nearEdge) {
                              dragOutHandedOff = true;
                              unawaited(startExternalDragOut(data));
                            }
                          }
                        : null,
                    child: wrappedRow,
                  ),
                );
          return fileMenuRegion(
            paneSession,
            disk,
            path,
            f,
            draggable,
            transferOwner: s,
            fromLeft: isLeft,
          );
        }

        final pane = Column(
          children: [
            band(compact ? 37 : 44, rail, [
              disk
                  ? ico(L.monitor, size: 18)
                  : hostGlyph(paneSession.host, size: 18, fallbackColor: muted),
              space(9),
              Expanded(
                child: txt(
                  disk ? '本地' : paneSession.title,
                  weight: const FontWeight(560),
                ),
              ),
              if (disk) ...[
                if (!staged)
                  tool(L.archive, '本地暂存', () => navigate(core.staging)),
                if (core.supportsFolderPicker)
                  tool(
                    L.folderInput,
                    '打开本地文件夹',
                    () => pickLocal(s, true),
                    sz: 17,
                    c: ink,
                  ),
                space(2),
                tool(
                  L.unplug,
                  '断开本地',
                  sftpBusy ? null : disconnectLeftTransfer,
                  sz: 16,
                ),
              ] else ...[
                gap,
                ico(
                  paneSession.ft.sudo || user == 'root'
                      ? L.shieldCheck
                      : L.userRound,
                  size: 14,
                  c: green,
                ),
                space(5),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .38),
                  child: Tooltip(
                    message: paneSession.ft.sudo
                        ? 'SSH · $user    SFTP · sudo → root'
                        : user,
                    child: txt(
                      paneSession.ft.sudo ? '$user → root (sudo)' : user,
                      c: green,
                      fs: 12,
                    ),
                  ),
                ),
                space(4),
                tool(
                  L.unplug,
                  isLeft ? '断开左侧 SFTP' : '断开 SFTP',
                  sftpBusy
                      ? null
                      : () => isLeft
                            ? disconnectLeftTransfer()
                            : disconnectTransfer(s),
                  sz: 16,
                ),
              ],
            ], pad: compact ? 10 : 15),
            band(compact ? 36 : 39, paper, [
              tool(L.arrowUp, '上一级目录', () {
                if (path.isEmpty ||
                    path == '/' ||
                    (disk && path == core.staging)) {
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
              Expanded(
                child: panePath(
                  paneSession,
                  disk,
                  path,
                  navigate,
                  barKey: disk ? s.localBar : paneSession.remoteBar,
                  sideId: pathSideId,
                ),
              ),
              tool(
                showHidden ? L.eyeOff : L.eye,
                showHidden ? '不显示隐藏文件' : '显示隐藏文件',
                () {
                  if (showHidden) {
                    t.hideHidden.add(isLeft);
                    paneSession.ft.reconcile(disk, rows, hideHidden: true);
                  } else {
                    t.hideHidden.remove(isLeft);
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
              child: !disk && paneSession.loading && visible.isEmpty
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
                              !disk && paneSession.notice.isNotEmpty
                                  ? paneSession.notice
                                  : '空目录',
                              fs: 12.5,
                              c: muted,
                              lines: 2,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      primary: false,
                      key: ValueKey(('rows', paneSession.id, isLeft, disk, path)),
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
                  Tooltip(
                    message: ready
                        ? '$actionLabel到 ${transferTargetSummary(s, isLeft)}'
                        : actionLabel,
                    child: Opacity(
                      opacity: ready && chosen.isNotEmpty ? 1 : .4,
                      child: btn(
                        actionIcon,
                        actionLabel,
                        ready && chosen.isNotEmpty
                            ? () => transferBetween(s, isLeft, chosen)
                            : null,
                        primary: ready && chosen.isNotEmpty,
                        fill: hoverFill,
                        h: compact ? 34 : 30,
                        sz: 15,
                        text: true,
                        fs: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        final externalHover = externalDropTarget == paneTag;
        return DragTarget<_DraggedFiles>(
          onWillAcceptWithDetails: (d) =>
              ready &&
              d.data.fromLeft != isLeft &&
              d.data.path ==
                  (d.data.fromLeft
                      ? (leftTransfer?.path ?? s.local)
                      : s.path),
          onAcceptWithDetails: (d) =>
              transferBetween(s, d.data.fromLeft, d.data.files),
          builder: (_, items, _) => Container(
            key: isLeft ? leftPaneKey : rightPaneKey,
            foregroundDecoration: items.isEmpty && !externalHover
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
