part of 'main.dart';

const _previewLimit = 65536;
const _imageLimit = 4 * 1024 * 1024;

Future<ui_image.Image> _decodePreview(Uint8List data) async {
  if (data.length > _imageLimit) throw '图片超过 4 MB';
  final buffer = await ui_image.ImmutableBuffer.fromUint8List(data);
  try {
    final descriptor = await ui_image.ImageDescriptor.encoded(buffer);
    try {
      final width = descriptor.width, height = descriptor.height;
      if (width <= 0 ||
          height <= 0 ||
          width * height > 16000000 ||
          math.max(width, height) > 16384) {
        throw '图片尺寸过大';
      }
      final scale = math.min(1.0, 1536 / math.max(width, height));
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

extension _FilePreview on _Desk {
  Future<String> editableContent(Session s, bool disk, String file) async {
    late final Uint8List data;
    if (disk) {
      if (localAttributes(file) & 0x400 != 0 ||
          await FileSystemEntity.type(file, followLinks: false) !=
              FileSystemEntityType.file) {
        throw '仅支持编辑普通文件';
      }
      final handle = await File(file).open();
      try {
        data = await handle.read(_previewLimit + 1);
      } finally {
        await handle.close();
      }
    } else {
      if (!s.ready || !s.files) throw '连接已关闭';
      final encoded = await rpc(s, 'preview', {'path': file, 'picture': false});
      data = base64Decode(encoded);
    }
    if (data.length > _previewLimit) throw '文件超过 64 KB';
    try {
      final text = utf8.decode(data);
      if (text.contains('\x00')) throw '二进制文件不可编辑';
      return text;
    } on FormatException {
      throw '文件不是 UTF-8 文本';
    }
  }

  Future<void> openEditor(Session s, bool disk, String path, J f) async {
    if (f['folder'] == true || !s.ft.allowed(f) || s.transferring || sftpBusy) {
      return;
    }
    final name = f['name'] as String;
    final file = joinPath(path, name, disk);
    final content = editableContent(s, disk, file);
    String? draftText;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(borderRadius: radius),
        insetPadding: EdgeInsets.all(compact ? 12 : 32),
        title: Row(
          children: [
            ico(L.pencil, c: green),
            gap,
            Expanded(
              child: Tooltip(message: file, child: txt(name, bold: true)),
            ),
          ],
        ),
        content: SizedBox(
          width: 760,
          height: math.min(560, MediaQuery.sizeOf(context).height * .72),
          child: FutureBuilder<String>(
            future: content,
            builder: (_, snapshot) {
              if (snapshot.hasError) {
                return Center(child: txt(snapshot.error, c: red, lines: 4));
              }
              if (!snapshot.hasData) {
                return Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      color: green,
                      strokeWidth: 2,
                    ),
                  ),
                );
              }
              draftText ??= snapshot.data;
              return TextFormField(
                initialValue: draftText,
                onChanged: (value) => draftText = value,
                autofocus: true,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: style(face: font, fs: compact ? 12 : 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: black.withValues(alpha: dark ? .35 : .04),
                  border: OutlineInputBorder(
                    borderSide: BorderSide(color: line),
                    borderRadius: radius,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: line),
                    borderRadius: radius,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: green),
                    borderRadius: radius,
                  ),
                  contentPadding: const EdgeInsets.all(12),
                ),
              );
            },
          ),
        ),
        actions: [
          btn(L.x, '取消', () => Navigator.pop(ctx), text: true),
          btn(
            L.check,
            '保存',
            () {
              if (draftText != null) Navigator.pop(ctx, draftText);
            },
            text: true,
            primary: true,
          ),
        ],
      ),
    );
    if (text == null || !mounted || !sessions.contains(s)) {
      return;
    }
    final data = Uint8List.fromList(utf8.encode(text));
    if (data.length > _previewLimit) {
      toast('文件超过 64 KB');
      return;
    }
    try {
      if (disk) {
        await File(file).writeAsBytes(data, flush: true);
        await loadLocal(s, path);
      } else {
        if (!s.ready || !s.files || s.path != path) return;
        await rpc(s, 'writeFile', {'path': file, 'data': base64Encode(data)});
        await ls(s, path);
      }
    } catch (e) {
      toast(e);
    }
  }

  Future<Object> previewContent(Session s, bool disk, String file) async {
    final picture = RegExp(
      r'\.(png|jpe?g|webp|gif)$',
      caseSensitive: false,
    ).hasMatch(file);
    late final Uint8List data;
    if (!disk) {
      final encoded = await rpc(s, 'preview', {
        'path': file,
        'picture': picture,
      });
      data = base64Decode(encoded);
    } else {
      if (localAttributes(file) & 0x400 != 0 ||
          await FileSystemEntity.type(file, followLinks: false) !=
              FileSystemEntityType.file) {
        throw '仅支持预览普通文件';
      }
      final handle = await File(file).open();
      try {
        data = await handle.read((picture ? _imageLimit : _previewLimit) + 1);
      } finally {
        await handle.close();
      }
    }
    if (!picture || data.isEmpty) return data;
    try {
      return await _decodePreview(data);
    } catch (e) {
      throw e is String ? e : '无法解码图片';
    }
  }

  Future<void> openPreview(
    Session s,
    bool disk,
    String path,
    J f, {
    Session? transferOwner,
    bool? fromLeft,
  }) async {
    final name = f['name'] as String;
    final file = joinPath(path, name, disk);
    ui_image.Image? picture;
    var closed = false;
    late final content = previewContent(s, disk, file).then((value) {
      if (value is ui_image.Image) {
        if (closed) {
          value.dispose();
        } else {
          picture = value;
        }
      }
      return value;
    });
    final size = MediaQuery.sizeOf(context);
    final owner = transferOwner ?? s;
    final leftSide = fromLeft ?? disk;
    final isSftp = owner.ftp && owner == this.transfer;
    final canCrossTransfer = isSftp && canTransfer(owner);
    final canDirectDownload =
        !disk &&
        s.ready &&
        s.files &&
        s.path == path &&
        !(isSftp ? sftpBusy : s.transferring) &&
        downloadDir.isNotEmpty;
    final canSend = canCrossTransfer || canDirectDownload;
    final (actionIcon, actionLabel, _) = canCrossTransfer
        ? transferVerb(owner, leftSide)
        : (disk ? L.upload : L.download, disk ? '上传' : '下载', '');
    final route = DialogRoute<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: paper,
        shape: const RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        insetPadding: EdgeInsets.all(compact ? 12 : 32),
        child: SizedBox(
          width: 760,
          height: math.min(580, size.height * .8),
          child: Column(
            children: [
              band(44, rail, [
                ico(L.fileText),
                gap,
                Expanded(
                  child: Tooltip(message: file, child: txt(name, bold: true)),
                ),
                tool(L.x, '关闭预览', () => Navigator.pop(ctx)),
              ], pad: 12),
              Expanded(
                child: FutureBuilder<Object>(
                  future: content,
                  builder: (_, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: txt(snapshot.error, c: red, lines: 4),
                        ),
                      );
                    }
                    final content = snapshot.data;
                    if (content is ui_image.Image) {
                      return InteractiveViewer(
                        maxScale: 6,
                        child: Center(
                          child: RawImage(image: content, fit: BoxFit.contain),
                        ),
                      );
                    }
                    final raw = content as Uint8List?;
                    if (raw == null) {
                      return Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            color: green,
                            strokeWidth: 2,
                          ),
                        ),
                      );
                    }
                    if (raw.isEmpty) return Center(child: txt('空文件', c: muted));
                    final clipped = raw.length > _previewLimit;
                    final data = clipped
                        ? Uint8List.sublistView(raw, 0, _previewLimit)
                        : raw;
                    final text = utf8.decode(data, allowMalformed: true);
                    if (text.contains('\x00') ||
                        text.contains('\uFFFD') &&
                            !(clipped &&
                                text.indexOf('\uFFFD') == text.length - 1)) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ico(L.file, c: muted, size: 28),
                            gap,
                            txt('二进制文件或非 UTF-8 文本', c: muted),
                          ],
                        ),
                      );
                    }
                    return Column(
                      children: [
                        if (clipped)
                          band(28, surface, [
                            txt('仅预览前 64 KB', fs: 12, c: muted),
                          ]),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: SizedBox(
                              width: double.infinity,
                              child: SelectableText(
                                text,
                                style: style(face: font, fs: compact ? 12 : 13),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              band(
                44,
                rail,
                [
                  ico(disk ? L.monitor : L.server, size: 15),
                  gap,
                  Expanded(
                    child: txt(
                      '只读 · ${bytes(f['size'] ?? 0)}',
                      c: muted,
                      fs: 12,
                    ),
                  ),
                  if (canSend)
                    btn(
                      actionIcon,
                      actionLabel,
                      () => Navigator.pop(ctx, true),
                      text: true,
                      primary: true,
                      h: 30,
                      fs: 12,
                    ),
                ],
                pad: 12,
                border: false,
              ),
            ],
          ),
        ),
      ),
    );
    final transfer = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    route.completed.then((_) {
      closed = true;
      picture?.dispose();
    });
    if (transfer == true &&
        mounted &&
        active == owner &&
        (disk ? s.local : s.path) == path) {
      if (canCrossTransfer) {
        await transferBetween(owner, leftSide, [f]);
      } else if (!disk) {
        await downloadToLocal(s, [f]);
      }
    }
  }
}
