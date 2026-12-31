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

class BuiltinTheme {
  const BuiltinTheme({
    required this.id,
    required this.name,
    required this.base,
    required this.terminal,
    required this.bar,
    required this.accent,
    required this.secondary,
    required this.warn,
    required this.prompt,
    required this.fg,
    this.palette = const {},
  });

  final String id;
  final String name;
  final String base;
  final Color terminal;
  final Color bar;
  final Color accent;
  final Color secondary;
  final Color warn;
  final Color prompt;
  final Color fg;
  final J palette;
}

const defaultThemeId = 'indigo';

const builtinThemes = <BuiltinTheme>[
  BuiltinTheme(
    id: 'dark',
    name: '曜石黑',
    base: 'dark',
    terminal: Color(0xff0b0c0e),
    bar: Color(0xff202226),
    accent: Color(0xff60d9b2),
    secondary: Color(0xff7eb0ff),
    warn: Color(0xfff0b663),
    prompt: Color(0xff60d9b2),
    fg: Color(0xffd9dce1),
  ),
  BuiltinTheme(
    id: 'light',
    name: '雾白',
    base: 'light',
    terminal: Color(0xffe7eef1),
    bar: Color(0xffd7e1e5),
    accent: Color(0xff007964),
    secondary: Color(0xff3979cb),
    warn: Color(0xffb47918),
    prompt: Color(0xff205cbe),
    fg: Color(0xff253748),
  ),
  BuiltinTheme(
    id: 'pine',
    name: '松石暗影',
    base: 'dark',
    terminal: Color(0xff0c1312),
    bar: Color(0xff1f2d2b),
    accent: Color(0xff5ce0c4),
    secondary: Color(0xff8ab6ff),
    warn: Color(0xffecc072),
    prompt: Color(0xff6de5c4),
    fg: Color(0xffe2ece9),
    palette: {
      'version': 1,
      'name': '松石暗影',
      'base': 'dark',
      'ui': {
        'paper': '#111918',
        'terminal': '#0c1312',
        'sidebg': '#141e1d',
        'surface': '#1a2624',
        'barbg': '#1f2d2b',
        'input': '#0e1615',
        'hover': '#243532',
        'selected': '#2b3f3b',
        'rail': '#293b38',
        'line': '#2d413d',
        'ink': '#e2ece9',
        'muted': '#95aca5',
        'weak': '#7c938c',
        'green': '#5ce0c4',
        'blue': '#8ab6ff',
        'warn': '#ecc072',
        'error': '#f88c84',
        'onaccent': '#07241d',
      },
      'ansi': {
        'foreground': '#e2ece9',
        'cursor': '#6be8ce',
        'selectionBackground': '#3e8a7c',
        'black': '#16201e',
        'white': '#d7e4e0',
        'red': '#f58b84',
        'green': '#7bd99c',
        'yellow': '#ecc878',
        'blue': '#82b6f7',
        'magenta': '#dc9bc2',
        'cyan': '#6ad7d2',
        'brightBlack': '#829b94',
        'brightRed': '#ffa29b',
        'brightGreen': '#6de5c4',
        'brightYellow': '#f5d68e',
        'brightBlue': '#9ac4ff',
        'brightMagenta': '#e9b0d2',
        'brightCyan': '#82e5e0',
        'brightWhite': '#f4faf8',
      },
    },
  ),
  BuiltinTheme(
    id: 'nord',
    name: '极夜蓝',
    base: 'dark',
    terminal: Color(0xff1b202a),
    bar: Color(0xff313a4b),
    accent: Color(0xff88c0d0),
    secondary: Color(0xff81a1c1),
    warn: Color(0xffebcb8b),
    prompt: Color(0xff88c0d0),
    fg: Color(0xffe5e9f0),
    palette: {
      'version': 1,
      'name': '极夜蓝',
      'base': 'dark',
      'ui': {
        'paper': '#222834',
        'terminal': '#1b202a',
        'sidebg': '#252c38',
        'surface': '#2b3342',
        'barbg': '#313a4b',
        'input': '#1e242f',
        'hover': '#364154',
        'selected': '#3e4b61',
        'rail': '#3a465b',
        'line': '#404c61',
        'ink': '#e5e9f0',
        'muted': '#a0adc2',
        'weak': '#8796ad',
        'green': '#88c0d0',
        'blue': '#81a1c1',
        'warn': '#ebcb8b',
        'error': '#df7b84',
        'onaccent': '#0f2029',
      },
      'ansi': {
        'foreground': '#e5e9f0',
        'cursor': '#88c0d0',
        'selectionBackground': '#4c6b8a',
        'black': '#2e3440',
        'white': '#e5e9f0',
        'red': '#d97882',
        'green': '#a3be8c',
        'yellow': '#ebcb8b',
        'blue': '#81a1c1',
        'magenta': '#b48ead',
        'cyan': '#88c0d0',
        'brightBlack': '#8896ae',
        'brightRed': '#e88c95',
        'brightGreen': '#b2ce9a',
        'brightYellow': '#f2d69e',
        'brightBlue': '#94b5d6',
        'brightMagenta': '#c7a3c0',
        'brightCyan': '#97d0df',
        'brightWhite': '#eceff4',
      },
    },
  ),
  BuiltinTheme(
    id: 'tokyo',
    name: '东京夜',
    base: 'dark',
    terminal: Color(0xff131520),
    bar: Color(0xff272d43),
    accent: Color(0xff7aa2f7),
    secondary: Color(0xff7dcfff),
    warn: Color(0xffe0af68),
    prompt: Color(0xff73daca),
    fg: Color(0xffd0d9f7),
    palette: {
      'version': 1,
      'name': '东京夜',
      'base': 'dark',
      'ui': {
        'paper': '#191c2a',
        'terminal': '#131520',
        'sidebg': '#1c2030',
        'surface': '#22273a',
        'barbg': '#272d43',
        'input': '#151824',
        'hover': '#2d344e',
        'selected': '#353e5c',
        'rail': '#313954',
        'line': '#363f5c',
        'ink': '#ced7f6',
        'muted': '#929ec6',
        'weak': '#7c88b0',
        'green': '#7aa2f7',
        'blue': '#7dcfff',
        'warn': '#e0af68',
        'error': '#f7768e',
        'onaccent': '#0c1428',
      },
      'ansi': {
        'foreground': '#d0d9f7',
        'cursor': '#7aa2f7',
        'selectionBackground': '#475c94',
        'black': '#1b1e2e',
        'white': '#c0caf5',
        'red': '#f7768e',
        'green': '#9ece6a',
        'yellow': '#e0af68',
        'blue': '#7aa2f7',
        'magenta': '#bb9af7',
        'cyan': '#7dcfff',
        'brightBlack': '#838fb8',
        'brightRed': '#ff8ca2',
        'brightGreen': '#73daca',
        'brightYellow': '#ecc07f',
        'brightBlue': '#8db3ff',
        'brightMagenta': '#ccaffe',
        'brightCyan': '#94dbff',
        'brightWhite': '#e6ecff',
      },
    },
  ),
  BuiltinTheme(
    id: 'amber',
    name: '琥珀暖炭',
    base: 'dark',
    terminal: Color(0xff171412),
    bar: Color(0xff322b25),
    accent: Color(0xffe8a85a),
    secondary: Color(0xff7daea3),
    warn: Color(0xffe6c067),
    prompt: Color(0xffe8a85a),
    fg: Color(0xffede0ce),
    palette: {
      'version': 1,
      'name': '琥珀暖炭',
      'base': 'dark',
      'ui': {
        'paper': '#1f1b18',
        'terminal': '#171412',
        'sidebg': '#231f1b',
        'surface': '#2b2520',
        'barbg': '#322b25',
        'input': '#1a1714',
        'hover': '#38302a',
        'selected': '#423830',
        'rail': '#3e352e',
        'line': '#453b33',
        'ink': '#ede0ce',
        'muted': '#ae9e89',
        'weak': '#968672',
        'green': '#e8a85a',
        'blue': '#7daea3',
        'warn': '#e6c067',
        'error': '#ea6962',
        'onaccent': '#231607',
      },
      'ansi': {
        'foreground': '#ede0ce',
        'cursor': '#e8a85a',
        'selectionBackground': '#735940',
        'black': '#28231f',
        'white': '#dfd0bc',
        'red': '#ea6962',
        'green': '#a9b665',
        'yellow': '#d8a657',
        'blue': '#7daea3',
        'magenta': '#d3869b',
        'cyan': '#89b482',
        'brightBlack': '#9e8f7c',
        'brightRed': '#f4837a',
        'brightGreen': '#b8c774',
        'brightYellow': '#e8b96b',
        'brightBlue': '#90c1b6',
        'brightMagenta': '#e29bb0',
        'brightCyan': '#9dc796',
        'brightWhite': '#f7ece0',
      },
    },
  ),
  BuiltinTheme(
    id: 'latte',
    name: '宣纸暖白',
    base: 'light',
    terminal: Color(0xfff4efe3),
    bar: Color(0xffe3dbcb),
    accent: Color(0xff2b7a5b),
    secondary: Color(0xff2c6b9e),
    warn: Color(0xffa86c14),
    prompt: Color(0xff2b7a5b),
    fg: Color(0xff332b23),
    palette: {
      'version': 1,
      'name': '宣纸暖白',
      'base': 'light',
      'ui': {
        'paper': '#faf7f0',
        'terminal': '#f4efe3',
        'sidebg': '#f3eee3',
        'surface': '#eee8da',
        'barbg': '#e3dbcb',
        'input': '#fffdf8',
        'hover': '#e6dec9',
        'selected': '#fdfbf6',
        'rail': '#dfd6c3',
        'line': '#d8cebc',
        'ink': '#322a22',
        'muted': '#695c4e',
        'weak': '#7c6f60',
        'green': '#2b7a5b',
        'blue': '#2c6b9e',
        'warn': '#a86c14',
        'error': '#b83b35',
        'onaccent': '#ffffff',
      },
      'ansi': {
        'foreground': '#332b23',
        'cursor': '#2b7a5b',
        'selectionBackground': '#4d8f74',
        'black': '#332b23',
        'white': '#ebe4d5',
        'red': '#b83b35',
        'green': '#2b7a5b',
        'yellow': '#9a6510',
        'blue': '#2c6b9e',
        'magenta': '#964772',
        'cyan': '#1c797e',
        'brightBlack': '#6e6152',
        'brightRed': '#c4463f',
        'brightGreen': '#237351',
        'brightYellow': '#8e5b0b',
        'brightBlue': '#245f92',
        'brightMagenta': '#8a3c67',
        'brightCyan': '#156f74',
        'brightWhite': '#fffdf8',
      },
    },
  ),
  BuiltinTheme(
    id: 'indigo',
    name: '晴岚靛白',
    base: 'light',
    terminal: Color(0xffedf0f8),
    bar: Color(0xffdce2f0),
    accent: Color(0xff5256db),
    secondary: Color(0xff2165d1),
    warn: Color(0xffaf6f11),
    prompt: Color(0xff5256db),
    fg: Color(0xff292f45),
    palette: {
      'version': 1,
      'name': '晴岚靛白',
      'base': 'light',
      'ui': {
        'paper': '#f7f8fc',
        'terminal': '#edf0f8',
        'sidebg': '#f1f3fa',
        'surface': '#eaeef7',
        'barbg': '#dce2f0',
        'input': '#ffffff',
        'hover': '#e0e6f4',
        'selected': '#fafbfd',
        'rail': '#d8dfee',
        'line': '#cfd7e8',
        'ink': '#292f45',
        'muted': '#5a637d',
        'weak': '#6e7791',
        'green': '#5256db',
        'blue': '#2165d1',
        'warn': '#af6f11',
        'error': '#c1344a',
        'onaccent': '#ffffff',
      },
      'ansi': {
        'foreground': '#292f45',
        'cursor': '#5256db',
        'selectionBackground': '#5c75d6',
        'black': '#292f45',
        'white': '#e6eaf5',
        'red': '#c1344a',
        'green': '#257c58',
        'yellow': '#9e630b',
        'blue': '#2165d1',
        'magenta': '#7c44b8',
        'cyan': '#13798f',
        'brightBlack': '#5e6782',
        'brightRed': '#ce3e55',
        'brightGreen': '#1f7450',
        'brightYellow': '#8f5707',
        'brightBlue': '#3b5ce0',
        'brightMagenta': '#6e39ad',
        'brightCyan': '#0e6f85',
        'brightWhite': '#ffffff',
      },
    },
  ),
];

BuiltinTheme? builtinThemeById(String? id) {
  for (final theme in builtinThemes) {
    if (theme.id == id) return theme;
  }
  return null;
}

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
      final value = themeId == 'custom'
          ? palette
          : {
              'version': 1,
              'name':
                  builtinThemeById(themeId)?.name ?? (dark ? '曜石黑' : '雾白'),
              'base': dark ? 'dark' : 'light',
              'ui': {
                'ink': hex(ink),
                'muted': hex(muted),
                'weak': hex(
                  tone(
                    'weak',
                    dark ? const Color(0xff939ba5) : const Color(0xff687581),
                  ),
                ),
                'green': hex(green),
                'onaccent': hex(
                  tone(
                    'onaccent',
                    dark ? const Color(0xff09281e) : Colors.white,
                  ),
                ),
                'blue': hex(blue),
                'warn': hex(warn),
                'error': hex(red),
                'barbg': hex(topBg),
                'paper': hex(bg),
                'terminal': hex(black),
                'sidebg': hex(rail),
                'surface': hex(surface),
                'input': hex(inputFill),
                'hover': hex(hoverFill),
                'selected': hex(selectedFill),
                'rail': hex(
                  tone(
                    'rail',
                    dark ? const Color(0xff2e3238) : const Color(0xffdfe8eb),
                  ),
                ),
                'line': hex(line),
              },
              'ansi': {
                'foreground': hex(t.foreground),
                'cursor': hex(t.cursor),
                'selectionBackground': hex(t.selection),
                'black': hex(t.black),
                'white': hex(t.white),
                'red': hex(t.red),
                'green': hex(t.green),
                'yellow': hex(t.yellow),
                'blue': hex(t.blue),
                'magenta': hex(t.magenta),
                'cyan': hex(t.cyan),
                'brightBlack': hex(t.brightBlack),
                'brightWhite': hex(t.brightWhite),
                'brightRed': hex(t.brightRed),
                'brightGreen': hex(t.brightGreen),
                'brightYellow': hex(t.brightYellow),
                'brightBlue': hex(t.brightBlue),
                'brightMagenta': hex(t.brightMagenta),
                'brightCyan': hex(t.brightCyan),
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
