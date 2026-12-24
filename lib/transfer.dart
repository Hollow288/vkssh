part of 'main.dart';

class EntryMenuItem extends PopupMenuItem<String> {
  const EntryMenuItem({
    super.key,
    required super.value,
    required super.enabled,
    required super.height,
    required super.padding,
    required super.child,
    required this.onSelect,
  });

  final ValueChanged<String?> onSelect;

  @override
  PopupMenuItemState<String, PopupMenuItem<String>> createState() =>
      _EntryMenuItemState();
}

class _EntryMenuItemState extends PopupMenuItemState<String, EntryMenuItem> {
  @override
  void handleTap() => widget.onSelect(widget.value);
}

enum TransferKind { upload, download, relay }

class TransferJob {
  TransferJob(
    this.kind,
    this.name,
    this.target,
    this.folder, {
    this.source = '',
    this.dragId,
  });
  final TransferKind kind;
  final bool folder;
  final String name, target, source;
  final int? dragId;
  bool get upload => kind == TransferKind.upload;
  String status = '等待中', detail = '';
  bool failed = false;
}

class TransferState {
  String query = '', leftQuery = '';
  final pickerKey = GlobalKey(), leftPickerKey = GlobalKey();
  int searchVersion = 0, leftSearchVersion = 0;
  bool expanded = true, leftPicking = true, sudo = false;
  final hideHidden = <bool>{};
  bool hidden(J f) =>
      f['hidden'] == true || (f['name'] as String).startsWith('.');
  final jobs = <TransferJob>[];
  final local = <String>{}, remote = <String>{};
  // The context menu acts on one row, independently of the batch checkboxes.
  (int, bool, String, String)? menuTarget;
  Set<String> selected(bool disk) => disk ? local : remote;
  bool allowed(J f) =>
      f['link'] != true &&
      (f['folder'] == true ||
          f['mode'] == null ||
          const {0, 0x8000}.contains((f['mode'] as int) & 0xf000));
  void reconcile(bool disk, List<J> rows, {bool? hideHidden}) {
    final hiding = hideHidden ?? this.hideHidden.contains(disk);
    selected(disk).retainAll(
      rows
          .where((f) => allowed(f) && (!hiding || !hidden(f)))
          .map((f) => f['name'] as String),
    );
  }
}

extension _Transfer on _Desk {
  bool get sftpBusy =>
      (transfer?.transferring ?? false) ||
      (leftTransfer?.transferring ?? false);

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
    if (!s.ft.allowed(f) || s.transferring || (s.ftp && sftpBusy)) return;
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
    if (!s.ft.allowed(f) || s.transferring || (s.ftp && sftpBusy)) return;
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

  Widget fileMenuRegion(
    Session s,
    bool disk,
    String path,
    J f,
    Widget child, {
    Session? transferOwner,
    bool? fromLeft,
  }) => Builder(
    builder: (rowContext) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (tap) => showEntryMenu(
        rowContext,
        s,
        disk,
        path,
        f,
        tap.globalPosition,
        transferOwner: transferOwner,
        fromLeft: fromLeft,
      ),
      child: child,
    ),
  );

  void dismissEntryMenu([String? value]) {
    final overlay = entryMenuOverlay;
    final completer = entryMenuCompleter;
    entryMenuOverlay = null;
    entryMenuCompleter = null;
    overlay?.remove();
    if (completer != null && !completer.isCompleted) {
      completer.complete(value);
    }
  }

  Future<void> showEntryMenu(
    BuildContext rowContext,
    Session s,
    bool disk,
    String path,
    J f,
    Offset position, {
    Session? transferOwner,
    bool? fromLeft,
  }) async {
    openMenu?.close();
    dismissEntryMenu();
    final owner = transferOwner ?? s;
    final isSftpPage = owner.ftp && owner == transfer;
    final leftSide = fromLeft ?? disk;
    final available =
        s.ft.allowed(f) &&
        (disk ? s.local == path : s.ready && s.files && s.path == path);
    final busy = isSftpPage ? sftpBusy : s.transferring;
    final writable = available && !busy;
    final canDownloadLocal = !disk && available && !busy && downloadDir.isNotEmpty;
    final canCrossTransfer = isSftpPage && available && canTransfer(owner);
    final (_, _, transferMenuLabel) = transferVerb(owner, leftSide);
    final height = compact ? 40.0 : 32.0;

    final completer = Completer<String?>();
    EntryMenuItem item(String value, String label, bool enabled) =>
        EntryMenuItem(
          value: value,
          enabled: enabled,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          onSelect: dismissEntryMenu,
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
      if (!disk) item('download', '下载', canDownloadLocal),
      if (disk || canCrossTransfer)
        item('transfer', transferMenuLabel, canCrossTransfer),
      item('rename', '重命名', writable),
      item('delete', '删除', writable),
    ];

    // Keep the filename visible, including in the short dock below the shell.
    final overlayState = Overlay.of(rowContext, rootOverlay: true);
    final overlay = overlayState.context.findRenderObject() as RenderBox;
    final row = rowContext.findRenderObject() as RenderBox;
    final top = row.localToGlobal(Offset.zero, ancestor: overlay).dy;
    final below = top + row.size.height + 2;
    final menuHeight = height * items.length + 8;
    final above = top - menuHeight - 2;
    final y = below + menuHeight + 8 > overlay.size.height && above >= 8
        ? above
        : below;
    final localPosition = overlay.globalToLocal(position);
    const menuWidth = 144.0;
    final menuX = (localPosition.dx + 4)
        .clamp(8.0, math.max(8.0, overlay.size.width - menuWidth - 8))
        .toDouble();
    final barBottom =
        MediaQuery.paddingOf(context).top + (compact ? 45.0 : 43.0);
    final menuTheme = Theme.of(rowContext);
    final target = (s.id, disk, path, f['name'] as String);
    owner.ft.menuTarget = target;
    refresh();

    final entry = OverlayEntry(
      builder: (_) => Theme(
        data: menuTheme,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Leave the window title bar unobstructed so the user can drag the
            // window freely while the right-click menu stays open.
            Positioned(
              top: barBottom,
              left: 0,
              right: 0,
              bottom: 0,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => dismissEntryMenu(),
                child: const SizedBox.expand(),
              ),
            ),
            Positioned(
              left: menuX,
              top: y,
              child: Semantics(
                role: SemanticsRole.menu,
                explicitChildNodes: true,
                child: Material(
                  key: const ValueKey('entry-context-menu'),
                  color: paper,
                  surfaceTintColor: Colors.transparent,
                  shadowColor: Colors.black.withValues(alpha: dark ? .55 : .25),
                  elevation: 7,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                    side: BorderSide(color: line.withValues(alpha: .7)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: menuWidth,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: items,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    entryMenuOverlay = entry;
    entryMenuCompleter = completer;
    overlayState.insert(entry);

    final String? value;
    try {
      value = await completer.future;
    } finally {
      if (owner.ft.menuTarget == target) {
        owner.ft.menuTarget = null;
      }
      refresh();
    }
    if (!mounted ||
        active != owner ||
        (disk ? s.local : s.path) != path) {
      return;
    }
    switch (value) {
      case 'view':
        await openPreview(
          s,
          disk,
          path,
          f,
          transferOwner: isSftpPage ? owner : null,
          fromLeft: isSftpPage ? leftSide : null,
        );
      case 'edit':
        await openEditor(s, disk, path, f);
      case 'download':
        await downloadToLocal(s, [f]);
      case 'transfer':
        if (isSftpPage) {
          await transferBetween(owner, leftSide, [f]);
        } else {
          await downloadToLocal(s, [f]);
        }
      case 'rename':
        await renameEntry(s, disk, path, f);
      case 'delete':
        await deleteEntry(s, disk, path, f);
    }
  }

  bool paneReady(Session right, bool isLeft) {
    if (isLeft) {
      final left = leftTransfer;
      if (left == null) {
        return right.local.isNotEmpty && !right.ft.leftPicking;
      }
      return left.ready &&
          left.files &&
          left.path.isNotEmpty &&
          !left.loading &&
          !right.ft.leftPicking;
    }
    return right.ready &&
        right.files &&
        right.path.isNotEmpty &&
        !right.loading;
  }

  bool canTransfer(Session s) {
    if (s.ftp && s == transfer) {
      return !sftpBusy && paneReady(s, true) && paneReady(s, false);
    }
    return s.files &&
        s.ready &&
        s.path.isNotEmpty &&
        s.local.isNotEmpty &&
        !s.transferring &&
        !s.loading;
  }

  (IconData, String, String) transferVerb(Session right, bool fromLeft) => (
    L.arrowRightLeft,
    '传输',
    fromLeft ? '传输到右侧' : '传输到左侧',
  );

  String sftpHostEndpoint(Session s) {
    final user = s.host['user'];
    final ip = s.host['ip'];
    final port = s.host['port'];
    final addr = port == null || port == 22 ? '$user@$ip' : '$user@$ip:$port';
    if (s.title.isEmpty || s.title == addr || s.title == '$ip') return addr;
    return '${s.title} ($addr)';
  }

  String transferTargetSummary(Session right, bool fromLeft) {
    if (fromLeft) return '${right.title} · ${right.path}';
    final left = leftTransfer;
    if (left != null) return '${left.title} · ${left.path}';
    return right.local;
  }

  bool _validTransferFilename(String n, {required bool involvesWindowsDisk}) {
    if (n.isEmpty ||
        n.contains(RegExp(r'[/\\\x00-\x1f]')) ||
        n == '..' ||
        n == '.') {
      return false;
    }
    if (involvesWindowsDisk &&
        Platform.isWindows &&
        (n.contains(':') || n.endsWith('.') || n.endsWith(' '))) {
      return false;
    }
    return true;
  }

  Future<void> transferBetween(
    Session right,
    bool fromLeft,
    List<J> files, {
    String? targetDir,
  }) async {
    if (!canTransfer(right) || files.isEmpty) return;
    final left = leftTransfer;
    if (left == null) {
      await _transferLocalRemote(
        right,
        fromLeft,
        files,
        targetDir: targetDir,
      );
      return;
    }
    final src = fromLeft ? left : right;
    final dst = fromLeft ? right : left;
    final srcDir = src.path;
    final dstDir = targetDir ?? dst.path;
    final jobs = <TransferJob>[];
    for (final f in files) {
      final n = f['name'] as String;
      if (!src.ft.allowed(f) ||
          !_validTransferFilename(n, involvesWindowsDisk: false)) {
        toast('不支持此文件名或链接');
        return;
      }
      jobs.add(
        TransferJob(
          TransferKind.relay,
          n,
          '${dst.title} · $dstDir',
          f['folder'] == true,
          source: src.title,
        ),
      );
    }
    right.transferring = true;
    left.transferring = true;
    right.ft.jobs.insertAll(0, jobs);
    right.ft.expanded = true;
    refresh();
    try {
      for (final job in jobs) {
        if (!sessions.contains(src) || !sessions.contains(dst)) return;
        final n = job.name;
        job.status = '传输中';
        refresh();
        try {
          if (!src.ready || !src.files || !dst.ready || !dst.files) {
            throw '连接已关闭';
          }
          final size = await rpc(src, 'relay', {
            'targetSid': dst.id,
            'path': joinPath(srcDir, n, false),
            'targetPath': joinPath(dstDir, n, false),
            'folder': job.folder,
          });
          final int skipped = job.folder ? size['skipped'] : 0;
          job.failed = skipped > 0;
          job.status = skipped > 0 ? '有跳过' : '已完成';
          job.detail = bytes(job.folder ? size['bytes'] : size);
          if (skipped > 0) job.detail += ' · 跳过 $skipped 个链接、特殊文件或不支持的名称';
          if (src.path == srcDir) {
            src.ft.remote.remove(n);
          }
        } catch (e) {
          job.status = '失败';
          job.failed = true;
          job.detail = '$e';
        }
        refresh();
      }
      if (sessions.contains(dst) && dst.files && dst.path == dstDir) {
        await ls(dst, dstDir);
      }
    } finally {
      right.transferring = false;
      left.transferring = false;
      refresh();
    }
  }

  Future<void> _transferLocalRemote(
    Session s,
    bool upload,
    List<J> files, {
    String? targetDir,
  }) async {
    final local = upload ? s.local : (targetDir ?? s.local);
    final remote = upload ? (targetDir ?? s.path) : s.path;
    final jobs = <TransferJob>[];
    for (final f in files) {
      final n = f['name'] as String;
      if (!s.ft.allowed(f) ||
          !_validTransferFilename(n, involvesWindowsDisk: true)) {
        toast('不支持此文件名或链接');
        return;
      }
      jobs.add(
        TransferJob(
          upload ? TransferKind.upload : TransferKind.download,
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

  Future<void> downloadToLocal(Session src, List<J> files) async {
    final isSftp = src.ftp && (src == transfer || src == leftTransfer);
    final busy = isSftp ? sftpBusy : src.transferring;
    final destDir = downloadDir;
    if (busy ||
        !src.ready ||
        !src.files ||
        src.path.isEmpty ||
        destDir.isEmpty ||
        files.isEmpty) {
      return;
    }
    final remote = src.path;
    final jobs = <TransferJob>[];
    for (final f in files) {
      final n = f['name'] as String;
      if (!src.ft.allowed(f) ||
          !_validTransferFilename(n, involvesWindowsDisk: true)) {
        toast('不支持此文件名或链接');
        return;
      }
      jobs.add(
        TransferJob(
          TransferKind.download,
          n,
          destDir,
          f['folder'] == true,
          source: isSftp && leftTransfer != null ? src.title : '',
        ),
      );
    }
    try {
      if (!Directory(destDir).existsSync()) {
        await Directory(destDir).create(recursive: true);
      }
    } catch (e) {
      toast('无法创建下载目录 · $e');
      return;
    }
    final queueOwner = isSftp ? (transfer ?? src) : src;
    src.transferring = true;
    if (isSftp) {
      transfer?.transferring = true;
      leftTransfer?.transferring = true;
    }
    queueOwner.ft.jobs.insertAll(0, jobs);
    queueOwner.ft.expanded = true;
    refresh();
    try {
      for (final job in jobs) {
        if (!sessions.contains(src)) return;
        final n = job.name;
        final diskPath = joinPath(destDir, n, true);
        job.status = '下载中';
        refresh();
        try {
          if (!src.ready || !src.files) throw '连接已关闭';
          final size = await rpc(src, 'download', {
            'path': joinPath(remote, n, false),
            'local': diskPath,
            'folder': job.folder,
          });
          final int skipped = job.folder ? size['skipped'] : 0;
          job.failed = skipped > 0;
          job.status = skipped > 0 ? '有跳过' : '已完成';
          job.detail = bytes(job.folder ? size['bytes'] : size);
          if (skipped > 0) job.detail += ' · 跳过 $skipped 个链接、特殊文件或不支持的名称';
          if (src.path == remote) {
            src.ft.remote.remove(n);
          }
          if (!job.folder &&
              Platform.isAndroid &&
              active == queueOwner &&
              jobs.length == 1) {
            try {
              await platform.invokeMethod('export', diskPath);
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
      if (!sessions.contains(src)) return;
      final sftp = transfer;
      if (sftp != null &&
          leftTransfer == null &&
          !sftp.ft.leftPicking &&
          sftp.local.isNotEmpty &&
          paths.equals(sftp.local, destDir)) {
        await loadLocal(sftp, destDir);
      }
      if (!isSftp) {
        final failed = jobs.where((j) => j.failed).length;
        if (failed == 0) {
          final label = jobs.length == 1 ? jobs.first.name : '${jobs.length} 项';
          toast('已下载 $label 到 $destDir');
        } else if (jobs.length == 1 && jobs.first.detail.isNotEmpty) {
          toast('下载失败 · ${jobs.first.detail}');
        } else {
          toast('下载完成，其中 $failed 项失败或有跳过');
        }
      }
    } finally {
      src.transferring = false;
      if (isSftp) {
        transfer?.transferring = false;
        leftTransfer?.transferring = false;
      }
      refresh();
    }
  }

  String? _hitTestExternalTarget(Offset logicalPos) {
    bool hit(GlobalKey key) {
      final ctx = key.currentContext;
      if (ctx == null) return false;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return false;
      final topLeft = box.localToGlobal(Offset.zero);
      return (topLeft & box.size).contains(logicalPos);
    }

    if (active == transfer && transfer != null) {
      if (hit(rightPaneKey) && paneReady(transfer!, false)) return 'right';
      if (hit(leftPaneKey) && paneReady(transfer!, true)) return 'left';
      return null;
    }
    if (active != null &&
        !active!.ftp &&
        active!.ready &&
        active!.files &&
        active!.mode == 0 &&
        active!.bottom &&
        hit(dockPaneKey)) {
      return 'dock';
    }
    return null;
  }

  void handleExternalDrag(J payload) {
    final phase = payload['phase'] as String?;
    if (phase == 'leave') {
      if (externalDropTarget != null) {
        externalDropTarget = null;
        refresh();
      }
      return;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final x = ((payload['x'] as num?)?.toDouble() ?? 0.0) / dpr;
    final y = ((payload['y'] as num?)?.toDouble() ?? 0.0) / dpr;
    final target = _hitTestExternalTarget(Offset(x, y));
    if (phase == 'over') {
      if (externalDropTarget != target) {
        externalDropTarget = target;
        refresh();
      }
      return;
    }
    if (phase == 'drop') {
      externalDropTarget = null;
      refresh();
      final rawPaths = (payload['paths'] as List?)?.cast<String>() ?? const [];
      if (target != null && rawPaths.isNotEmpty) {
        unawaited(dropExternalFiles(target, rawPaths));
      }
    }
  }

  Future<void> _copyLocalTree(
    String src,
    String dst, {
    int depth = 0,
  }) async {
    if (depth > 64) throw '目录超过 64 层，已停止复制';
    final type = await FileSystemEntity.type(src, followLinks: false);
    if (type == FileSystemEntityType.link || localAttributes(src) & 0x400 != 0) {
      throw '不跟随本地链接';
    }
    if (await FileSystemEntity.type(dst, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw '目标已存在同名文件或目录';
    }
    if (type == FileSystemEntityType.file) {
      await File(src).copy(dst);
      return;
    }
    if (type == FileSystemEntityType.directory) {
      final normSrc = paths.normalize(src);
      final normDst = paths.normalize(dst);
      if (normDst == normSrc ||
          normDst.startsWith('$normSrc${Platform.pathSeparator}')) {
        throw '不能将目录复制到自身子目录';
      }
      await Directory(dst).create();
      await for (final child in Directory(src).list(followLinks: false)) {
        final name = paths.basename(child.path);
        if (!validEntryName(name, true)) continue;
        await _copyLocalTree(
          child.path,
          joinPath(dst, name, true),
          depth: depth + 1,
        );
      }
    }
  }

  Future<void> dropExternalFiles(String target, List<String> rawPaths) async {
    if (rawPaths.isEmpty) return;
    if (target == 'left' && leftTransfer == null) {
      final s = transfer;
      if (s == null || s.local.isEmpty || sftpBusy) return;
      final destDir = s.local;
      var copied = 0;
      for (final raw in rawPaths) {
        final name = paths.basename(raw);
        if (!validEntryName(name, true)) {
          toast('不支持的文件名：$name');
          continue;
        }
        final dest = joinPath(destDir, name, true);
        if (paths.equals(raw, dest)) continue;
        try {
          await _copyLocalTree(raw, dest);
          copied++;
        } catch (e) {
          toast('$name · $e');
        }
      }
      if (copied > 0 && s.local == destDir) {
        await loadLocal(s, destDir);
      }
      return;
    }

    final Session? dstSession = switch (target) {
      'right' => transfer,
      'left' => leftTransfer,
      'dock' => active != null && !active!.ftp ? active : null,
      _ => null,
    };
    if (dstSession == null ||
        !dstSession.ready ||
        !dstSession.files ||
        dstSession.path.isEmpty ||
        dstSession.loading) {
      return;
    }
    final queueOwner = dstSession.ftp ? (transfer ?? dstSession) : dstSession;
    if (dstSession.ftp ? sftpBusy : dstSession.transferring) {
      toast('当前有传输任务正在进行');
      return;
    }

    final remoteDir = dstSession.path;
    final items = <(String, String, bool)>[];
    for (final raw in rawPaths) {
      final type = await FileSystemEntity.type(raw, followLinks: false);
      if (type == FileSystemEntityType.link ||
          (type != FileSystemEntityType.file &&
              type != FileSystemEntityType.directory) ||
          localAttributes(raw) & 0x400 != 0) {
        toast('已跳过不支持的链接或特殊文件');
        continue;
      }
      final name = paths.basename(raw);
      if (!_validTransferFilename(name, involvesWindowsDisk: true)) {
        toast('不支持的文件名：$name');
        continue;
      }
      items.add((raw, name, type == FileSystemEntityType.directory));
    }
    if (items.isEmpty) return;

    final jobs = [
      for (final item in items)
        TransferJob(
          TransferKind.upload,
          item.$2,
          '${dstSession.title} · $remoteDir',
          item.$3,
        ),
    ];
    dstSession.transferring = true;
    if (dstSession.ftp) {
      transfer?.transferring = true;
      leftTransfer?.transferring = true;
    }
    queueOwner.ft.jobs.insertAll(0, jobs);
    queueOwner.ft.expanded = true;
    refresh();
    try {
      for (var i = 0; i < jobs.length; i++) {
        if (!sessions.contains(dstSession)) return;
        final job = jobs[i];
        final (localPath, name, isFolder) = items[i];
        job.status = '上传中';
        refresh();
        try {
          if (!dstSession.ready || !dstSession.files) throw '连接已关闭';
          final size = await rpc(dstSession, 'upload', {
            'path': joinPath(remoteDir, name, false),
            'local': localPath,
            'folder': isFolder,
          });
          final int skipped = isFolder ? size['skipped'] : 0;
          job.failed = skipped > 0;
          job.status = skipped > 0 ? '有跳过' : '已完成';
          job.detail = bytes(isFolder ? size['bytes'] : size);
          if (skipped > 0) job.detail += ' · 跳过 $skipped 个链接、特殊文件或不支持的名称';
        } catch (e) {
          job.status = '失败';
          job.failed = true;
          job.detail = '$e';
        }
        refresh();
      }
      if (sessions.contains(dstSession) &&
          dstSession.files &&
          dstSession.path == remoteDir) {
        await ls(dstSession, remoteDir);
      }
      if (!dstSession.ftp) {
        final failed = jobs.where((j) => j.failed).length;
        toast(
          failed == 0
              ? '已上传 ${jobs.length} 项到 $remoteDir'
              : '上传完成，其中 $failed 项失败或有跳过',
        );
      }
    } finally {
      dstSession.transferring = false;
      if (dstSession.ftp) {
        transfer?.transferring = false;
        leftTransfer?.transferring = false;
      }
      refresh();
    }
  }

  void onDragOutEvent(J m) {
    final dragId = (m['dragId'] as num?)?.toInt();
    final name = (m['name'] as String?) ?? '';
    final state = (m['state'] as String?) ?? '';
    if (dragId == null || name.isEmpty) return;
    final run = dragOutRuns[dragId];
    final queueOwner = transfer ?? active;
    if (run == null || queueOwner == null) return;
    var job = run.jobs[name];
    if (job == null) {
      job = TransferJob(
        TransferKind.download,
        name,
        '拖出到系统',
        false,
        source: run.source,
        dragId: dragId,
      );
      run.jobs[name] = job;
      queueOwner.ft.jobs.insert(0, job);
      queueOwner.ft.expanded = true;
    }
    switch (state) {
      case 'start':
        job.status = '下载中';
      case 'done':
        job.status = '已完成';
        job.failed = false;
        job.detail = bytes((m['bytes'] as num?)?.toInt() ?? 0);
        if (active != transfer) {
          toast('已拖出下载 $name');
        }
      case 'error':
        job.status = '失败';
        job.failed = true;
        job.detail = '${m['error'] ?? '拖出失败'}';
        if (active != transfer) {
          toast('拖出下载失败 · ${job.detail}');
        }
    }
    refresh();
  }

  Future<void> startExternalDragOut(_DraggedFiles drag) async {
    if (draggingOut || !(Platform.isWindows || Platform.isMacOS)) return;
    draggingOut = true;
    try {
      if (drag.isLocal) {
        final fullPaths = [
          for (final f in drag.files) joinPath(drag.path, f['name'], true),
        ];
        final res = await platform.invokeMethod<String>('startDragOut', {
          'kind': 'local',
          'paths': fullPaths,
        });
        if (res != null && res.startsWith('error:')) {
          toast(res.substring(6));
        }
        return;
      }
      final src = sessions.where((x) => x.id == drag.sessionId).firstOrNull;
      if (src == null || !src.ready || !src.files) return;
      final hasFolder = drag.files.any((f) => f['folder'] == true);
      late final List<J> entries;
      if (!hasFolder) {
        entries = [
          for (final f in drag.files)
            <String, dynamic>{
              'relPath': f['name'] as String,
              'remotePath': joinPath(drag.path, f['name'] as String, false),
              'folder': false,
              'size': (f['size'] as num?)?.toInt() ?? 0,
              'time': (f['time'] as num?)?.toInt() ?? 0,
            },
        ];
      } else {
        final walked = await rpc(src, 'walk', {
          'path': drag.path,
          'items': [
            for (final f in drag.files)
              {
                'path': joinPath(drag.path, f['name'] as String, false),
                'name': f['name'] as String,
                'folder': f['folder'] == true,
              },
          ],
          'maxEntries': 2000,
          'maxDepth': 32,
        });
        entries = (walked['entries'] as List).cast<J>();
        if (entries.isEmpty) {
          toast('目录为空或无可拖出文件');
          return;
        }
      }
      final dragId = ++dragOutSerial;
      if (dragOutRuns.length >= 64) {
        dragOutRuns.remove(dragOutRuns.keys.first);
      }
      dragOutRuns[dragId] = (source: src.title, jobs: {});
      final res = await platform.invokeMethod<String>('startDragOut', {
        'kind': 'remote',
        'sid': src.id,
        'dragId': dragId,
        'entries': entries,
      });
      if (res == 'unsupported') {
        dragOutRuns.remove(dragId);
        toast('当前平台暂不支持拖出远程文件，请使用下载按钮');
      } else if (res != null && res.startsWith('error:')) {
        dragOutRuns.remove(dragId);
        toast(res.substring(6));
      } else if (res != 'copied') {
        dragOutRuns.remove(dragId);
      }
    } catch (e) {
      toast(e);
    } finally {
      draggingOut = false;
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
    final left = leftTransfer;
    final leftPicker = t.leftPicking || (left != null && !left.ready);
    final rightPicker = s.host.isEmpty || !s.ready;
    final leftLabel = left == null
        ? (t.leftPicking ? '选择远程/本地服务器' : '本地')
        : (left.ready
              ? sftpHostEndpoint(left)
              : '${sftpHostEndpoint(left)} · ${left.status}');
    final rightLabel = s.host.isEmpty
        ? '选择远程服务器'
        : (s.ready
              ? sftpHostEndpoint(s)
              : '${sftpHostEndpoint(s)} · ${s.status}');
    final noticeText = s.notice.isNotEmpty && s.ready
        ? s.notice
        : (left != null && left.notice.isNotEmpty && left.ready
              ? left.notice
              : '');
    return Material(
      color: paper,
      child: LayoutBuilder(
        builder: (_, box) {
          final stack =
              box.maxWidth < 680 && box.maxHeight > box.maxWidth * .8 ||
              box.maxWidth < 545;
          final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
          final writingLeft = left == null
              ? s.localBar.currentState?.editing == true
              : left.remoteBar.currentState?.editing == true;
          final writingRight = s.remoteBar.currentState?.editing == true;
          bool focusInside(GlobalKey key) {
            final root = key.currentContext;
            final focus = FocusManager.instance.primaryFocus?.context;
            if (root == null || focus == null) return false;
            var inside = false;
            focus.visitAncestorElements((el) {
              if (el == root) {
                inside = true;
                return false;
              }
              return true;
            });
            return inside;
          }

          final leftFocused = focusInside(t.leftPickerKey);
          final hideLeft =
              stack &&
              keyboard &&
              !writingLeft &&
              (writingRight || (rightPicker && (!leftPicker || !leftFocused)));
          final hideRight =
              stack &&
              keyboard &&
              (writingLeft || (leftPicker && (!rightPicker || leftFocused)));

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
                  child: Tooltip(
                    message: '$leftLabel  ⇄  $rightLabel',
                    child: txt('$leftLabel  ⇄  $rightLabel', fs: 12.5),
                  ),
                ),
                if (noticeText.isNotEmpty)
                  Flexible(
                    child: Tooltip(
                      message: noticeText,
                      child: txt(noticeText, c: red, fs: 12),
                    ),
                  ),
              ], pad: compact ? 10 : 18),
              Expanded(
                child: Flex(
                  direction: stack ? Axis.vertical : Axis.horizontal,
                  children: [
                    if (!hideLeft)
                      Expanded(
                        child: leftPicker
                            ? KeyedSubtree(
                                key: t.leftPickerKey,
                                child: serverPicker(s, left: true),
                              )
                            : filePane(s, true),
                      ),
                    if (!hideLeft && !hideRight)
                      Container(
                        color: line,
                        width: stack ? null : 1,
                        height: stack ? 2 : null,
                      ),
                    if (!hideRight)
                      Expanded(
                        child: rightPicker
                            ? KeyedSubtree(
                                key: t.pickerKey,
                                child: serverPicker(s, left: false),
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

  Widget serverPicker(Session s, {bool left = false}) {
    final t = s.ft;
    final target = left ? leftTransfer : s;
    final rawQuery = left ? t.leftQuery : t.query;
    final q = rawQuery.trim().toLowerCase();
    final hosts = (p['hosts'] as List)
        .cast<J>()
        .where(
          (h) => "${h['name']} ${h['user']}@${h['ip']}:${h['port'] ?? 22}"
              .toLowerCase()
              .contains(q),
        )
        .toList();
    final showLocalOption =
        left &&
        (q.isEmpty ||
            '本地'.contains(q) ||
            '本地文件'.contains(q) ||
            'local'.contains(q) ||
            s.local.toLowerCase().contains(q));
    final pending =
        target != null &&
        target.host.isNotEmpty &&
        !target.ready &&
        target.status == '正在连接';
    return Column(
      children: [
        band(compact ? 37 : 44, rail, [
          ico(L.server, size: 17),
          space(9),
          Expanded(
            child: txt(
              left ? '远程/本地服务器' : '远程服务器',
              weight: const FontWeight(560),
            ),
          ),
          if (pending)
            tool(
              L.unplug,
              left ? '取消左侧连接' : '取消连接',
              () => left ? disconnectLeftTransfer() : disconnectTransfer(s),
              sz: 16,
            ),
        ], pad: compact ? 10 : 15),
        band(compact ? 36 : 39, paper, [
          ico(L.search, size: 16),
          space(10),
          Expanded(
            child: TextFormField(
              key: ValueKey(
                'sftp-search-${left ? 'left' : 'right'}-${target?.id ?? 0}-${left ? t.leftSearchVersion : t.searchVersion}',
              ),
              initialValue: rawQuery,
              onChanged: (v) {
                if (left) {
                  t.leftQuery = v;
                } else {
                  t.query = v;
                }
                refresh();
              },
              style: style(fs: 13),
              cursorColor: green,
              decoration: InputDecoration(
                isCollapsed: true,
                hintText: left ? '搜索本地或主机' : '搜索主机或地址',
                hintStyle: style(c: muted),
                border: InputBorder.none,
              ),
            ),
          ),
          if (rawQuery.isNotEmpty)
            tool(L.x, '清除搜索', () {
              final field = FocusManager.instance.primaryFocus;
              if (field?.hasFocus == true) field?.unfocus();
              if (left) {
                t.leftQuery = '';
                t.leftSearchVersion++;
              } else {
                t.query = '';
                t.searchVersion++;
              }
              refresh();
            }),
        ], pad: 17),
        Expanded(
          child: Material(
            key: ValueKey('sftp-servers-clip-${left ? 'left' : 'right'}'),
            color: paper,
            clipBehavior: Clip.hardEdge,
            child: ListView(
              primary: false,
              key: ValueKey(
                'sftp-servers-${left ? 'left' : 'right'}-${target?.id ?? 0}',
              ),
              children: [
              if (target != null && target.host.isNotEmpty && !target.ready)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Flexible(
                        child: txt(
                          '${target.title} · ${target.status}',
                          c: pending ? muted : red,
                          lines: 3,
                        ),
                      ),
                      if (pending) ...[
                        space(8),
                        SizedBox.square(
                          key: ValueKey(
                            left
                                ? 'sftp-left-connecting-spinner'
                                : 'sftp-connecting-spinner',
                          ),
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
              if (showLocalOption)
                InkWell(
                  key: const ValueKey('sftp-left-pick-local'),
                  onTap: pending ? null : () => replaceLeftTransfer(null),
                  child: Container(
                    height: compact ? 54 : 60,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(border: ruleBelow),
                    child: Row(
                      children: [
                        ico(L.monitor, size: 19, c: green),
                        space(12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              txt('本地', weight: const FontWeight(550)),
                              space(3),
                              txt(
                                s.local.isEmpty ? core.staging : s.local,
                                fs: 11.5,
                                c: muted,
                              ),
                            ],
                          ),
                        ),
                        gap,
                        ico(L.chevronRight, size: 16, c: ink),
                      ],
                    ),
                  ),
                ),
              for (final h in hosts)
                InkWell(
                  onTap: pending ? null : () => start(h, true, left: left),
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
              if (hosts.isEmpty && !showLocalOption && q.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(19, 18, 19, 0),
                  child: txt('未找到匹配的主机', c: muted, fs: 12),
                ),
            ],
            ),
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
                  sftpBusy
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
          Material(
            key: const ValueKey('sftp-queue-clip'),
            color: paper,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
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
                      primary: false,
                      itemCount: t.jobs.length,
                    itemBuilder: (_, i) {
                      final job = t.jobs[i];
                      final icon = switch (job.kind) {
                        TransferKind.upload => L.upload,
                        TransferKind.download => L.download,
                        TransferKind.relay => L.arrowRightLeft,
                      };
                      final displayName = job.source.isNotEmpty
                          ? '${job.source} · ${job.name}'
                          : job.name;
                      return InkWell(
                        onTap: job.detail.isEmpty
                            ? null
                            : () => toast('$displayName · ${job.detail}'),
                        child: band(
                          compact ? 35 : 30,
                          Colors.transparent,
                          [
                            ico(icon, size: 15),
                            gap,
                            Expanded(
                              flex: 10,
                              child: Tooltip(
                                message: displayName,
                                child: txt(displayName, c: muted, fs: 12),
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
          ),
      ],
    );
  }
}
