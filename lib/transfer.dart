part of 'main.dart';

class TransferJob {
  TransferJob(this.upload, this.name, this.target, this.folder);
  final bool folder;
  final bool upload;
  final String name, target;
  String status = '等待中', detail = '';
  bool failed = false;
}

class TransferState {
  String query = '';
  final pickerKey = GlobalKey();
  int searchVersion = 0;
  bool expanded = true, switching = false, sudo = false;
  final hideHidden = <bool>{};
  bool hidden(J f) =>
      f['hidden'] == true || (f['name'] as String).startsWith('.');
  final jobs = <TransferJob>[];
  final local = <String>{}, remote = <String>{};
  // The context menu acts on one row, independently of the batch checkboxes.
  (bool, String, String)? menuTarget;
  Set<String> selected(bool disk) => disk ? local : remote;
  bool allowed(J f) =>
      f['link'] != true &&
      (f['folder'] == true ||
          f['mode'] == null ||
          const {0, 0x8000}.contains((f['mode'] as int) & 0xf000));
  void reconcile(bool disk, List<J> rows) {
    selected(disk).retainAll(
      rows
          .where(
            (f) => allowed(f) && (!hideHidden.contains(disk) || !hidden(f)),
          )
          .map((f) => f['name'] as String),
    );
  }
}

extension _Transfer on _Desk {
  String joinPath(String path, String name, bool disk) {
    final sep = disk ? Platform.pathSeparator : '/';
    return path.endsWith(sep) ? '$path$name' : '$path$sep$name';
  }

  bool inStage(String path) =>
      core.staging.isNotEmpty &&
      (path == core.staging ||
          path.startsWith('${core.staging}${Platform.pathSeparator}'));

  Future<void> loadLocal(Session s, String path, {String? selected}) async {
    if (path.isEmpty) return;
    final seq = ++s.localVersion;
    try {
      if (path == core.staging) await Directory(path).create(recursive: true);
      if (Platform.isAndroid) {
        final root = await Directory(core.staging).resolveSymbolicLinks();
        final resolved = await Directory(path).resolveSymbolicLinks();
        if (resolved != root && !resolved.startsWith('$root/')) {
          throw '仅可浏览本地传输目录';
        }
        path = resolved;
      }
      final list = <J>[];
      await for (final item in Directory(path).list(followLinks: false)) {
        if (seq != s.localVersion || !sessions.contains(s)) return;
        if (item is Link) continue;
        final flags = localAttributes(item.path);
        if (flags & 0x400 != 0) continue;
        final a = await item.stat();
        if (a.type != FileSystemEntityType.file &&
            a.type != FileSystemEntityType.directory) {
          continue;
        }
        list.add({
          'name': item.path.split(Platform.pathSeparator).last,
          'folder': item is Directory,
          'hidden': flags & 2 != 0,
          'size': a.size,
          'time': a.modified.millisecondsSinceEpoch ~/ 1000,
        });
      }
      if (seq != s.localVersion || !sessions.contains(s)) return;
      if (s.local != path || selected != null) s.ft.local.clear();
      s.local = path;
      s.disk = list..sort(compare);
      if (selected != null) {
        if (list.any((f) => f['name'] == selected && s.ft.hidden(f))) {
          s.ft.hideHidden.remove(true);
        }
        s.ft.local.add(selected);
      }
      s.ft.reconcile(true, list);
      refresh();
    } catch (e) {
      if (active == s && seq == s.localVersion) toast(e);
    }
  }

  Future<void> pickLocal(Session s, bool folder) async {
    try {
      final dest = await platform.invokeMethod<String>(
        folder
            ? 'openFolder'
            : Platform.isAndroid
            ? 'import'
            : 'openDocument',
      );
      if (!sessions.contains(s) || dest == null || dest.isEmpty) return;
      if (folder) {
        await loadLocal(s, dest);
      } else {
        await loadLocal(
          s,
          File(dest).parent.path,
          selected: dest.split(Platform.pathSeparator).last,
        );
      }
    } catch (e) {
      toast(e);
    }
  }

  bool validEntryName(String name, bool disk) {
    if (name.isEmpty || name == '.' || name == '..') return false;
    if (name.contains(RegExp(r'[/\\\x00-\x1f]'))) return false;
    if (disk && Platform.isWindows) {
      if (name.contains(':') || name.endsWith('.') || name.endsWith(' ')) {
        return false;
      }
    }
    return true;
  }

  Future<void> renameEntry(Session s, bool disk, String path, J f) async {
    if (!s.ft.allowed(f) || s.transferring) return;
    final oldName = f['name'] as String;
    final value = await ask('重命名', '文件名', initial: oldName);
    if (!mounted || !sessions.contains(s) || value == null) return;
    final newName = value.trim();
    if (newName == oldName) return;
    if (!validEntryName(newName, disk)) {
      toast('文件名无效');
      return;
    }
    final oldPath = joinPath(path, oldName, disk);
    final newPath = joinPath(path, newName, disk);
    try {
      if (disk) {
        if (await FileSystemEntity.type(newPath, followLinks: false) !=
                FileSystemEntityType.notFound &&
            !await FileSystemEntity.identical(oldPath, newPath)) {
          toast('已存在同名文件或目录');
          return;
        }
        if (f['folder'] == true) {
          await Directory(oldPath).rename(newPath);
        } else {
          await File(oldPath).rename(newPath);
        }
        await loadLocal(s, path);
      } else {
        if (!s.ready || !s.files || s.path != path) return;
        await rpc(s, 'rename', {'path': oldPath, 'newPath': newPath});
        await ls(s, path);
      }
    } catch (e) {
      toast(e);
    }
  }

  Future<void> deleteEntry(Session s, bool disk, String path, J f) async {
    if (!s.ft.allowed(f) || s.transferring) return;
    final name = f['name'] as String;
    final folder = f['folder'] == true;
    final ok = await confirm(
      folder ? '删除目录' : '删除文件',
      folder ? '确定删除目录“$name”及其全部内容吗？' : '确定删除文件“$name”吗？',
      yes: '删除',
    );
    if (!ok || !mounted || !sessions.contains(s)) return;
    final file = joinPath(path, name, disk);
    try {
      if (disk) {
        if (folder) {
          await Directory(file).delete(recursive: true);
        } else {
          await File(file).delete();
        }
        await loadLocal(s, path);
      } else {
        if (!s.ready || !s.files || s.path != path) return;
        await rpc(s, 'remove', {'path': file, 'folder': folder});
        await ls(s, path);
      }
    } catch (e) {
      toast(e);
    }
  }

  Color get onFileSelection =>
      ThemeData.estimateBrightnessForColor(blue) == Brightness.dark
      ? Colors.white
      : Colors.black87;

  Widget fileMenuRegion(Session s, bool disk, String path, J f, Widget child) =>
      Builder(
        builder: (rowContext) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (tap) =>
              showEntryMenu(rowContext, s, disk, path, f, tap.globalPosition),
          child: child,
        ),
      );

  Future<void> showEntryMenu(
    BuildContext rowContext,
    Session s,
    bool disk,
    String path,
    J f,
    Offset position,
  ) async {
    if (s.ft.menuTarget != null) return;
    final available =
        s.ft.allowed(f) &&
        (disk ? s.local == path : s.ready && s.files && s.path == path);
    final writable = available && !s.transferring;
    final height = compact ? 40.0 : 32.0;
    PopupMenuItem<String> item(String value, String label, bool enabled) =>
        PopupMenuItem<String>(
          value: value,
          enabled: enabled,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: txt(
            label,
            c: !enabled
                ? muted.withValues(alpha: .55)
                : value == 'delete'
                ? red
                : ink,
            weight: FontWeight.w500,
          ),
        );
    final items = [
      if (f['folder'] != true) ...[
        item('view', '查看', available),
        item('edit', '编辑', writable),
      ],
      item('transfer', disk ? '上传' : '下载', available && canTransfer(s)),
      item('rename', '重命名', writable),
      item('delete', '删除', writable),
    ];

    // Keep the filename visible, including in the short dock below the shell.
    final overlay =
        Navigator.of(rowContext).overlay!.context.findRenderObject()
            as RenderBox;
    final row = rowContext.findRenderObject() as RenderBox;
    final top = row.localToGlobal(Offset.zero, ancestor: overlay).dy;
    final below = top + row.size.height + 2;
    final menuHeight = height * items.length + 8;
    final above = top - menuHeight - 2;
    final y = below + menuHeight + 8 > overlay.size.height && above >= 8
        ? above
        : below;
    final localPosition = overlay.globalToLocal(position);
    // showMenu normally chooses the side with more free space. For a file row
    // in the right pane that puts the menu to the left of the pointer, which
    // feels backwards for a context menu. Give it a tiny rectangle whose left
    // side is at the pointer so it always grows to the right. Flutter still
    // keeps it inside the overlay when the pointer is close to the edge.
    const menuWidth = 136.0;
    final menuX = (localPosition.dx + 4)
        .clamp(8.0, math.max(8.0, overlay.size.width - menuWidth - 8))
        .toDouble();
    final anchor = RelativeRect.fromLTRB(
      menuX,
      y,
      menuX + 1,
      math.max(0.0, overlay.size.height - y),
    );
    s.ft.menuTarget = (disk, path, f['name'] as String);
    refresh();
    final String? value;
    try {
      // Capture the file pane's theme so InkWell uses its light/dark hover color.
      value = await showMenu<String>(
        context: rowContext,
        position: anchor,
        constraints: const BoxConstraints.tightFor(width: menuWidth),
        menuPadding: const EdgeInsets.all(4),
        color: paper,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: dark ? .55 : .25),
        elevation: 7,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(color: line.withValues(alpha: .7)),
        ),
        clipBehavior: Clip.antiAlias,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        items: items,
      );
    } finally {
      s.ft.menuTarget = null;
      refresh();
    }
    if (!mounted || active != s || (disk ? s.local : s.path) != path) {
      return;
    }
    switch (value) {
      case 'view':
        await openPreview(s, disk, path, f);
      case 'edit':
        await openEditor(s, disk, path, f);
      case 'transfer':
        await sendFiles(s, disk, [f]);
      case 'rename':
        await renameEntry(s, disk, path, f);
      case 'delete':
        await deleteEntry(s, disk, path, f);
    }
  }

  bool canTransfer(Session s) =>
      s.files &&
      s.ready &&
      s.path.isNotEmpty &&
      s.local.isNotEmpty &&
      !s.transferring &&
      !s.ft.switching &&
      !s.loading;

  Future<void> sendFiles(Session s, bool upload, List<J> files) async {
    if (!canTransfer(s) || files.isEmpty) return;
    final local = s.local, remote = s.path;
    final jobs = <TransferJob>[];
    for (final f in files) {
      final n = f['name'] as String;
      if (!s.ft.allowed(f) ||
          n.isEmpty ||
          n.contains(RegExp(r'[/\\\x00-\x1f]')) ||
          n == '..' ||
          n == '.' ||
          (Platform.isWindows &&
              (n.contains(':') || n.endsWith('.') || n.endsWith(' ')))) {
        toast('不支持此文件名或链接');
        return;
      }
      jobs.add(
        TransferJob(
          upload,
          n,
          upload ? '${s.title} · $remote' : local,
          f['folder'] == true,
        ),
      );
    }
    s.transferring = true;
    s.ft.jobs.insertAll(0, jobs);
    s.ft.expanded = true;
    refresh();
    try {
      for (final job in jobs) {
        if (!sessions.contains(s)) return;
        final n = job.name;
        final disk = joinPath(local, n, true);
        job.status = upload ? '上传中' : '下载中';
        refresh();
        try {
          if (!s.ready || !s.files) throw '连接已关闭';
          final size = await rpc(s, upload ? 'upload' : 'download', {
            'path': joinPath(remote, n, false),
            'local': disk,
            'folder': job.folder,
          });
          final int skipped = job.folder ? size['skipped'] : 0;
          job.failed = skipped > 0;
          job.status = skipped > 0 ? '有跳过' : '已完成';
          job.detail = bytes(job.folder ? size['bytes'] : size);
          if (skipped > 0) job.detail += ' · 跳过 $skipped 个链接、特殊文件或不支持的名称';
          if ((upload ? s.local : s.path) == (upload ? local : remote)) {
            s.ft.selected(upload).remove(n);
          }
          if (!upload &&
              !job.folder &&
              Platform.isAndroid &&
              active == s &&
              jobs.length == 1) {
            try {
              await platform.invokeMethod('export', disk);
            } catch (e) {
              toast(e);
            }
          }
        } catch (e) {
          job.status = '失败';
          job.failed = true;
          job.detail = '$e';
        }
        refresh();
      }
      if (!sessions.contains(s)) return;
      if (upload && s.files && s.path == remote) {
        await ls(s, remote);
      }
      if (!upload && s.local == local) {
        await loadLocal(s, local);
      }
    } finally {
      s.transferring = false;
      refresh();
    }
  }

  Widget band(
    double height,
    Color color,
    List<Widget> children, {
    double pad = 15,
    bool border = true,
  }) => Container(
    height: height,
    padding: EdgeInsets.symmetric(horizontal: pad),
    decoration: BoxDecoration(color: color, border: border ? ruleBelow : null),
    child: Row(children: children),
  );

  Widget transferView(Session s) {
    final t = s.ft;
    final picker = s.host.isEmpty || !s.ready || t.switching;
    return Material(
      color: paper,
      child: LayoutBuilder(
        builder: (_, box) {
          final stack =
              box.maxWidth < 680 && box.maxHeight > box.maxWidth * .8 ||
              box.maxWidth < 545;
          final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
          final writingLocal = s.localBar.currentState?.editing == true;
          final hideLeft =
              stack &&
              keyboard &&
              !writingLocal &&
              (picker || s.remoteBar.currentState?.editing == true);
          final hideRight = stack && keyboard && writingLocal;

          final queueH = compact
              ? 72.0
              : (MediaQuery.sizeOf(context).height * .17).clamp(74.0, 155.0);
          final minH =
              (stack && !hideLeft && !hideRight ? 414.0 : 210.0) +
              (compact ? 38 : 44) +
              (keyboard
                  ? 0
                  : compact
                  ? 34
                  : 38) +
              (t.expanded && !keyboard ? queueH : 0);
          final content = Column(
            children: [
              band(compact ? 38 : 44, surface, [
                ico(L.arrowRightLeft, c: green, size: 17),
                space(compact ? 7 : 12),
                txt('SFTP', c: green, bold: true, fs: 12.5),
                space(12),
                rule(17),
                space(12),
                Expanded(
                  child: txt(
                    s.ready
                        ? '${s.host['user']}@${s.host['ip']}:${s.host['port'] ?? 22}'
                        : '新建连接',
                    fs: 12.5,
                  ),
                ),
                if (s.notice.isNotEmpty && s.ready)
                  Flexible(
                    child: Tooltip(
                      message: s.notice,
                      child: txt(s.notice, c: red, fs: 12),
                    ),
                  ),
                if (s.ready && !t.switching)
                  btn(
                    L.server,
                    '切换主机',
                    s.transferring
                        ? null
                        : () {
                            t.switching = true;
                            t.query = '';
                            refresh();
                          },
                    text: !compact,
                    fs: 12.5,
                  ),
                if (s.host.isNotEmpty && (s.ready || s.status == '正在连接')) ...[
                  space(4),
                  tool(
                    L.unplug,
                    s.ready ? '断开 SFTP' : '取消连接',
                    s.transferring ? null : () => disconnectTransfer(s),
                    sz: 16,
                  ),
                ],
              ], pad: compact ? 10 : 18),
              Expanded(
                child: Flex(
                  direction: stack ? Axis.vertical : Axis.horizontal,
                  children: [
                    if (!hideLeft) Expanded(child: filePane(s, true)),
                    if (!hideLeft && !hideRight)
                      Container(
                        color: line,
                        width: stack ? null : 1,
                        height: stack ? 2 : null,
                      ),
                    if (!hideRight)
                      Expanded(
                        child: picker
                            ? KeyedSubtree(
                                key: t.pickerKey,
                                child: serverPicker(s),
                              )
                            : filePane(s, false),
                      ),
                  ],
                ),
              ),
              if (!keyboard) transferQueue(s, queueH),
            ],
          );
          if (box.maxHeight < minH) {
            return SingleChildScrollView(
              child: SizedBox(height: minH, child: content),
            );
          }
          return content;
        },
      ),
    );
  }

  bool wantsSudo(J h) =>
      h['user'] != 'root' &&
      _sftpIdentities.containsKey(h['elevate']) &&
      h['elevate'] != '';

  Widget serverPicker(Session s) {
    final t = s.ft;
    final q = t.query.trim().toLowerCase();
    final hosts = (p['hosts'] as List)
        .cast<J>()
        .where(
          (h) => "${h['name']} ${h['user']}@${h['ip']}:${h['port'] ?? 22}"
              .toLowerCase()
              .contains(q),
        )
        .toList();
    final pending = s.host.isNotEmpty && !s.ready && s.status == '正在连接';
    return Column(
      children: [
        band(compact ? 37 : 44, rail, [
          ico(L.server, size: 17),
          space(9),
          Expanded(child: txt('远程服务器', weight: const FontWeight(560))),
          if (t.switching && s.ready)
            tool(L.x, '取消切换', () {
              t.switching = false;
              refresh();
            }),
        ]),
        band(compact ? 36 : 39, paper, [
          ico(L.search, size: 16),
          space(10),
          Expanded(
            child: TextFormField(
              key: ValueKey('sftp-search-${s.id}-${t.searchVersion}'),
              initialValue: t.query,
              onChanged: (v) {
                t.query = v;
                refresh();
              },
              style: style(fs: 13),
              cursorColor: green,
              decoration: InputDecoration(
                isCollapsed: true,
                hintText: '搜索主机或地址',
                hintStyle: style(c: muted),
                border: InputBorder.none,
              ),
            ),
          ),
          if (t.query.isNotEmpty)
            tool(L.x, '清除搜索', () {
              final field = FocusManager.instance.primaryFocus;
              if (field?.hasFocus == true) field?.unfocus();
              t.query = '';
              s.ft.searchVersion++;
              refresh();
            }),
        ], pad: 17),
        Expanded(
          child: ListView(
            key: ValueKey('sftp-servers-${s.id}'),
            children: [
              if (s.host.isNotEmpty && !s.ready)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Flexible(
                        child: txt(
                          '${s.title} · ${s.status}',
                          c: pending ? muted : red,
                          lines: 3,
                        ),
                      ),
                      if (pending) ...[
                        space(8),
                        SizedBox.square(
                          key: const ValueKey('sftp-connecting-spinner'),
                          dimension: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: green,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              for (final h in hosts)
                InkWell(
                  onTap: pending ? null : () => start(h, true),
                  child: Container(
                    height: compact ? 54 : 60,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(border: ruleBelow),
                    child: Row(
                      children: [
                        hostGlyph(h, size: 19, fallbackColor: ink),
                        space(12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              txt(h['name'], weight: const FontWeight(550)),
                              space(3),
                              txt(
                                "${h['user']}@${h['ip']}:${h['port'] ?? 22}",
                                fs: 11.5,
                                c: muted,
                              ),
                            ],
                          ),
                        ),
                        if (wantsSudo(h)) ...[
                          gap,
                          ico(L.shield, size: 14, c: green),
                          space(4),
                          txt('sudo → root', c: green, fs: 11.5),
                        ],
                        gap,
                        ico(L.chevronRight, size: 16, c: ink),
                      ],
                    ),
                  ),
                ),
              if (hosts.isEmpty && q.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(19, 18, 19, 0),
                  child: txt('未找到匹配的主机', c: muted, fs: 12),
                ),
              Padding(
                padding: EdgeInsets.only(left: 16, top: compact ? 6 : 14),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: btn(
                    L.plus,
                    '新建主机',
                    () => editInSession(s, 0),
                    text: true,
                    color: green,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget transferQueue(Session s, double extent) {
    final t = s.ft;
    void toggle() {
      t.expanded = !t.expanded;
      refresh();
    }

    return Column(
      children: [
        Container(height: 1, color: line),
        Material(
          color: rail,
          child: InkWell(
            onTap: toggle,
            child: band(compact ? 33 : 37, Colors.transparent, [
              ico(L.history),
              space(9),
              txt('传输记录', weight: const FontWeight(560)),
              space(9),
              txt(t.jobs.length, c: muted),
              const Spacer(),
              if (t.jobs.isNotEmpty)
                tool(
                  L.trash2,
                  '清空记录',
                  s.transferring
                      ? null
                      : () {
                          t.jobs.clear();
                          refresh();
                        },
                ),
              tool(
                t.expanded ? L.chevronDown : L.chevronUp,
                t.expanded ? '收起传输记录' : '展开传输记录',
                toggle,
              ),
            ], border: false),
          ),
        ),
        if (t.expanded)
          SizedBox(
            height: extent,
            child: t.jobs.isEmpty
                ? Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: compact ? 15 : 25),
                      child: txt('暂无传输记录', fs: 12.5, c: muted),
                    ),
                  )
                : ListView.builder(
                    itemCount: t.jobs.length,
                    itemBuilder: (_, i) {
                      final job = t.jobs[i];
                      return InkWell(
                        onTap: job.detail.isEmpty
                            ? null
                            : () => toast('${job.name} · ${job.detail}'),
                        child: band(
                          compact ? 35 : 30,
                          Colors.transparent,
                          [
                            ico(job.upload ? L.upload : L.download, size: 15),
                            gap,
                            Expanded(
                              flex: 10,
                              child: Tooltip(
                                message: job.name,
                                child: txt(job.name, c: muted, fs: 12),
                              ),
                            ),
                            gap,
                            ico(L.arrowRight, size: 13),
                            gap,
                            Expanded(
                              flex: compact ? 11 : 18,
                              child: Tooltip(
                                message: job.target,
                                child: txt(job.target, c: muted, fs: 12),
                              ),
                            ),
                            gap,
                            SizedBox(
                              width: compact ? 49 : 68,
                              child: Tooltip(
                                message: job.detail,
                                child: txt(
                                  job.status,
                                  c: job.failed ? red : green,
                                  bold: true,
                                  fs: 12,
                                ),
                              ),
                            ),
                          ],
                          pad: compact ? 8 : 15,
                          border: false,
                        ),
                      );
                    },
                  ),
          ),
      ],
    );
  }
}
