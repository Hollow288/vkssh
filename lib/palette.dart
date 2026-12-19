part of 'main.dart';

const colorsUi = [
  'ink',
  'muted',
  'weak',
  'line',
  'green',
  'paper',
  'terminal',
  'barbg',
  'sidebg',
  'surface',
  'input',
  'hover',
  'selected',
  'rail',
  'blue',
  'warn',
  'error',
  'onaccent',
];
const colorsAnsi = [
  'foreground',
  'cursor',
  'selectionBackground',
  'black',
  'white',
  'red',
  'green',
  'blue',
  'yellow',
  'magenta',
  'cyan',
  'brightBlack',
  'brightWhite',
  'brightRed',
  'brightGreen',
  'brightBlue',
  'brightYellow',
  'brightMagenta',
  'brightCyan',
];

J parsePalette(Object? raw) {
  if (raw is! J ||
      raw['version'] != 1 ||
      !['dark', 'light'].contains(raw['base']) ||
      raw['name'] is! String ||
      raw['name'].trim().isEmpty ||
      raw['name'].length > 28) {
    throw const FormatException('主题名称、版本或基础配色无效');
  }
  final result = <String, dynamic>{
    'version': 1,
    'name': raw['name'].trim(),
    'base': raw['base'],
  };
  for (final g in ['ui', 'ansi']) {
    final values = raw[g] ?? <String, dynamic>{};
    final allowed = g == 'ui' ? colorsUi : colorsAnsi;
    if (values is! J) throw const FormatException('配色格式错误');
    for (final e in values.entries) {
      if (!allowed.contains(e.key) ||
          e.value is! String ||
          !RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(e.value)) {
        throw const FormatException('主题只接受已知字段和六位十六进制颜色');
      }
    }
    result[g] = values;
  }
  return result;
}

extension _Palette on _Desk {
  Color tone(String name, Color fallback, [String section = 'ui']) {
    final hex = palette[section]?[name] as String?;
    return hex == null
        ? fallback
        : Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
  }

  Color ansiColor(String name, Color fallback) => tone(name, fallback, 'ansi');

  Future<String?> readDocument(String title, int limit) async {
    if (Platform.isAndroid) {
      return platform.invokeMethod<String>('readDocument', limit);
    }
    final path = Platform.isWindows || Platform.isMacOS
        ? await platform.invokeMethod<String>('openDocument')
        : await ask(title, '文件路径');
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (await file.length() > limit) throw '文件过大';
    return file.readAsString();
  }

  Future<void> saveDocument(String name, String content) async {
    final path = Platform.isAndroid
        ? '${core.home}/$name'
        : Platform.isWindows || Platform.isMacOS
        ? await platform.invokeMethod<String>('saveDocument', name)
        : await ask(
            '保存文件',
            '保存路径',
            initial: '${core.home}${Platform.pathSeparator}$name',
          );
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (!Platform.isWindows && !Platform.isMacOS) {
      await file.create(exclusive: true);
    }
    try {
      await file.writeAsString(content, flush: true);
      if (Platform.isAndroid) {
        if (await platform.invokeMethod<String>('export', path) == null) return;
      }
      toast('文件已保存');
    } finally {
      if (Platform.isAndroid) await file.delete();
    }
  }

  Future<void> importPalette() async {
    try {
      final doc = await readDocument('导入主题', 65536);
      if (doc == null) return;
      final custom = parsePalette(jsonDecode(doc));
      if (ui['custom'] != null &&
          !await confirm(
            '替换自定义主题',
            '用「${custom['name']}」替换「${ui['custom']['name']}」？',
          )) {
        return;
      }
      ui['custom'] = custom;
      ui['theme'] = 'custom';
      save();
    } catch (e) {
      toast(e);
    }
  }

  Future<void> exportPalette() async {
    try {
      String hex(Color c) =>
          '#${c.toARGB32().toRadixString(16).padLeft(8, "0").substring(2)}';
      final t = terminalTheme();
      final value = palette.isNotEmpty
          ? palette
          : {
              'version': 1,
              'name': dark ? '曜石黑' : '雾白',
              'base': dark ? 'dark' : 'light',
              'ui': {
                'ink': hex(ink),
                'muted': hex(muted),
                'green': hex(green),
                'blue': hex(blue),
                'barbg': hex(topBg),
                'paper': hex(bg),
                'terminal': hex(black),
                'sidebg': hex(rail),
                'surface': hex(surface),
                'line': hex(line),
                'error': hex(red),
              },
              'ansi': {
                'foreground': hex(t.foreground),
                'cursor': hex(t.cursor),
                'brightGreen': hex(t.brightGreen),
                'green': hex(t.green),
                'blue': hex(t.blue),
                'brightBlue': hex(t.brightBlue),
                'yellow': hex(t.yellow),
                'red': hex(t.red),
                'cyan': hex(t.cyan),
                'magenta': hex(t.magenta),
                'brightBlack': hex(t.brightBlack),
              },
            };
      await saveDocument(
        'theme-${DateTime.now().millisecondsSinceEpoch}.json',
        const JsonEncoder.withIndent('  ').convert(value),
      );
    } catch (e) {
      toast(e);
    }
  }
}
