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

  Future<void> openPreview(Session s, bool disk, String path, J f) async {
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
    final action = disk ? '上传' : '下载';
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
                  if (canTransfer(s))
                    btn(
                      disk ? L.upload : L.download,
                      action,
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
        active == s &&
        (disk ? s.local : s.path) == path) {
      await sendFiles(s, disk, [f]);
    }
  }
}
