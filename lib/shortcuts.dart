part of 'main.dart';

enum ShortcutScope { global, terminal }

class ShortcutSpec {
  const ShortcutSpec({
    required this.key,
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  final String key;
  final bool ctrl;
  final bool shift;
  final bool alt;
  final bool meta;

  static final Map<LogicalKeyboardKey, String> _logicalToName = {
    LogicalKeyboardKey.keyA: 'KeyA',
    LogicalKeyboardKey.keyB: 'KeyB',
    LogicalKeyboardKey.keyC: 'KeyC',
    LogicalKeyboardKey.keyD: 'KeyD',
    LogicalKeyboardKey.keyE: 'KeyE',
    LogicalKeyboardKey.keyF: 'KeyF',
    LogicalKeyboardKey.keyG: 'KeyG',
    LogicalKeyboardKey.keyH: 'KeyH',
    LogicalKeyboardKey.keyI: 'KeyI',
    LogicalKeyboardKey.keyJ: 'KeyJ',
    LogicalKeyboardKey.keyK: 'KeyK',
    LogicalKeyboardKey.keyL: 'KeyL',
    LogicalKeyboardKey.keyM: 'KeyM',
    LogicalKeyboardKey.keyN: 'KeyN',
    LogicalKeyboardKey.keyO: 'KeyO',
    LogicalKeyboardKey.keyP: 'KeyP',
    LogicalKeyboardKey.keyQ: 'KeyQ',
    LogicalKeyboardKey.keyR: 'KeyR',
    LogicalKeyboardKey.keyS: 'KeyS',
    LogicalKeyboardKey.keyT: 'KeyT',
    LogicalKeyboardKey.keyU: 'KeyU',
    LogicalKeyboardKey.keyV: 'KeyV',
    LogicalKeyboardKey.keyW: 'KeyW',
    LogicalKeyboardKey.keyX: 'KeyX',
    LogicalKeyboardKey.keyY: 'KeyY',
    LogicalKeyboardKey.keyZ: 'KeyZ',
    LogicalKeyboardKey.digit0: 'Digit0',
    LogicalKeyboardKey.digit1: 'Digit1',
    LogicalKeyboardKey.digit2: 'Digit2',
    LogicalKeyboardKey.digit3: 'Digit3',
    LogicalKeyboardKey.digit4: 'Digit4',
    LogicalKeyboardKey.digit5: 'Digit5',
    LogicalKeyboardKey.digit6: 'Digit6',
    LogicalKeyboardKey.digit7: 'Digit7',
    LogicalKeyboardKey.digit8: 'Digit8',
    LogicalKeyboardKey.digit9: 'Digit9',
    LogicalKeyboardKey.numpad0: 'Digit0',
    LogicalKeyboardKey.numpad1: 'Digit1',
    LogicalKeyboardKey.numpad2: 'Digit2',
    LogicalKeyboardKey.numpad3: 'Digit3',
    LogicalKeyboardKey.numpad4: 'Digit4',
    LogicalKeyboardKey.numpad5: 'Digit5',
    LogicalKeyboardKey.numpad6: 'Digit6',
    LogicalKeyboardKey.numpad7: 'Digit7',
    LogicalKeyboardKey.numpad8: 'Digit8',
    LogicalKeyboardKey.numpad9: 'Digit9',
    LogicalKeyboardKey.f1: 'F1',
    LogicalKeyboardKey.f2: 'F2',
    LogicalKeyboardKey.f3: 'F3',
    LogicalKeyboardKey.f4: 'F4',
    LogicalKeyboardKey.f5: 'F5',
    LogicalKeyboardKey.f6: 'F6',
    LogicalKeyboardKey.f7: 'F7',
    LogicalKeyboardKey.f8: 'F8',
    LogicalKeyboardKey.f9: 'F9',
    LogicalKeyboardKey.f10: 'F10',
    LogicalKeyboardKey.f11: 'F11',
    LogicalKeyboardKey.f12: 'F12',
    LogicalKeyboardKey.comma: 'Comma',
    LogicalKeyboardKey.period: 'Period',
    LogicalKeyboardKey.slash: 'Slash',
    LogicalKeyboardKey.backslash: 'Backslash',
    LogicalKeyboardKey.semicolon: 'Semicolon',
    LogicalKeyboardKey.quote: 'Quote',
    LogicalKeyboardKey.backquote: 'Backquote',
    LogicalKeyboardKey.bracketLeft: 'BracketLeft',
    LogicalKeyboardKey.bracketRight: 'BracketRight',
    LogicalKeyboardKey.minus: 'Minus',
    LogicalKeyboardKey.numpadSubtract: 'Minus',
    LogicalKeyboardKey.equal: 'Equal',
    LogicalKeyboardKey.add: 'Equal',
    LogicalKeyboardKey.numpadAdd: 'Equal',
    LogicalKeyboardKey.space: 'Space',
    LogicalKeyboardKey.tab: 'Tab',
    LogicalKeyboardKey.enter: 'Enter',
    LogicalKeyboardKey.backspace: 'Backspace',
    LogicalKeyboardKey.delete: 'Delete',
    LogicalKeyboardKey.insert: 'Insert',
    LogicalKeyboardKey.home: 'Home',
    LogicalKeyboardKey.end: 'End',
    LogicalKeyboardKey.pageUp: 'PageUp',
    LogicalKeyboardKey.pageDown: 'PageDown',
    LogicalKeyboardKey.arrowUp: 'ArrowUp',
    LogicalKeyboardKey.arrowDown: 'ArrowDown',
    LogicalKeyboardKey.arrowLeft: 'ArrowLeft',
    LogicalKeyboardKey.arrowRight: 'ArrowRight',
  };

  static const Map<String, String> _nameToLabel = {
    'KeyA': 'A',
    'KeyB': 'B',
    'KeyC': 'C',
    'KeyD': 'D',
    'KeyE': 'E',
    'KeyF': 'F',
    'KeyG': 'G',
    'KeyH': 'H',
    'KeyI': 'I',
    'KeyJ': 'J',
    'KeyK': 'K',
    'KeyL': 'L',
    'KeyM': 'M',
    'KeyN': 'N',
    'KeyO': 'O',
    'KeyP': 'P',
    'KeyQ': 'Q',
    'KeyR': 'R',
    'KeyS': 'S',
    'KeyT': 'T',
    'KeyU': 'U',
    'KeyV': 'V',
    'KeyW': 'W',
    'KeyX': 'X',
    'KeyY': 'Y',
    'KeyZ': 'Z',
    'Digit0': '0',
    'Digit1': '1',
    'Digit2': '2',
    'Digit3': '3',
    'Digit4': '4',
    'Digit5': '5',
    'Digit6': '6',
    'Digit7': '7',
    'Digit8': '8',
    'Digit9': '9',
    'F1': 'F1',
    'F2': 'F2',
    'F3': 'F3',
    'F4': 'F4',
    'F5': 'F5',
    'F6': 'F6',
    'F7': 'F7',
    'F8': 'F8',
    'F9': 'F9',
    'F10': 'F10',
    'F11': 'F11',
    'F12': 'F12',
    'Comma': ',',
    'Period': '.',
    'Slash': '/',
    'Backslash': '\\',
    'Semicolon': ';',
    'Quote': "'",
    'Backquote': '`',
    'BracketLeft': '[',
    'BracketRight': ']',
    'Minus': '-',
    'Equal': '=',
    'Space': 'Space',
    'Tab': 'Tab',
    'Enter': 'Enter',
    'Backspace': 'Backspace',
    'Delete': 'Delete',
    'Insert': 'Insert',
    'Home': 'Home',
    'End': 'End',
    'PageUp': 'PgUp',
    'PageDown': 'PgDn',
    'ArrowUp': '↑',
    'ArrowDown': '↓',
    'ArrowLeft': '←',
    'ArrowRight': '→',
  };

  static final Map<String, String> _tokenToName = {
    for (final e in _nameToLabel.entries) e.key.toLowerCase(): e.key,
    for (final e in _nameToLabel.entries) e.value.toLowerCase(): e.key,
    'plus': 'Equal',
    '+': 'Equal',
  };

  static bool isModifierKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight ||
      key == LogicalKeyboardKey.control ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight ||
      key == LogicalKeyboardKey.shift ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight ||
      key == LogicalKeyboardKey.alt ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight ||
      key == LogicalKeyboardKey.meta ||
      key == LogicalKeyboardKey.capsLock ||
      key == LogicalKeyboardKey.numLock ||
      key == LogicalKeyboardKey.scrollLock;

  static bool isLetterKey(String key) =>
      key.length == 4 &&
      key.startsWith('Key') &&
      key.codeUnitAt(3) >= 65 &&
      key.codeUnitAt(3) <= 90;

  static ShortcutSpec? fromKeyEvent(
    KeyEvent event,
    HardwareKeyboard keyboard,
  ) {
    if (isModifierKey(event.logicalKey)) return null;
    final name = _logicalToName[event.logicalKey];
    if (name == null) return null;
    return ShortcutSpec(
      key: name,
      ctrl: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
      meta: keyboard.isMetaPressed,
    );
  }

  static ShortcutSpec? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    var ctrl = false;
    var shift = false;
    var alt = false;
    var meta = false;
    String? key;
    for (final part in raw.split('+')) {
      final token = part.trim();
      if (token.isEmpty) continue;
      switch (token.toLowerCase()) {
        case 'ctrl' || 'control':
          ctrl = true;
        case 'shift':
          shift = true;
        case 'alt' || 'option':
          alt = true;
        case 'cmd' || 'meta' || 'super' || '⌘':
          meta = true;
        default:
          final resolved = _tokenToName[token.toLowerCase()];
          if (resolved == null) return null;
          key = resolved;
      }
    }
    if (key == null) return null;
    return ShortcutSpec(
      key: key,
      ctrl: ctrl,
      shift: shift,
      alt: alt,
      meta: meta,
    );
  }

  String encode() => [
    if (ctrl) 'Ctrl',
    if (alt) 'Alt',
    if (shift) 'Shift',
    if (meta) 'Cmd',
    _nameToLabel[key] ?? key,
  ].join('+');

  String displayLabel({bool mac = false}) => [
    if (ctrl) 'Ctrl',
    if (alt) (mac ? '⌥' : 'Alt'),
    if (shift) (mac ? '⇧' : 'Shift'),
    if (meta) (mac ? '⌘' : 'Win'),
    _nameToLabel[key] ?? key,
  ].join('+');

  bool matches(KeyEvent event, HardwareKeyboard keyboard) {
    final name = _logicalToName[event.logicalKey];
    if (name != key) return false;
    return ctrl == keyboard.isControlPressed &&
        shift == keyboard.isShiftPressed &&
        alt == keyboard.isAltPressed &&
        meta == keyboard.isMetaPressed;
  }

  static String? validateCustom(ShortcutSpec spec) {
    if (!spec.ctrl && !spec.alt && !spec.meta) {
      return '请至少包含 Ctrl、Alt 或 Cmd 修饰键';
    }
    if (spec.ctrl &&
        !spec.shift &&
        !spec.alt &&
        !spec.meta &&
        isLetterKey(spec.key)) {
      return '单 Ctrl + 字母会与远端 Shell / Vim / Tmux 控制键冲突，请搭配 Shift 或 Alt';
    }
    if (spec.key == 'Insert' && (spec.ctrl || spec.shift) && !spec.alt && !spec.meta) {
      return 'Ctrl+Insert / Shift+Insert 为终端保留键，不可改绑';
    }
    if (spec.key == 'Space' && spec.ctrl && !spec.shift && !spec.alt && !spec.meta) {
      return 'Ctrl+Space 常用于输入法切换，不建议绑定';
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is ShortcutSpec &&
      other.key == key &&
      other.ctrl == ctrl &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, ctrl, shift, alt, meta);
}

class ShortcutDef {
  const ShortcutDef({
    required this.id,
    required this.scope,
    required this.title,
    required this.subtitle,
    required this.desktopDefault,
    this.macDefault,
  });

  final String id;
  final ShortcutScope scope;
  final String title;
  final String subtitle;
  final ShortcutSpec desktopDefault;
  final ShortcutSpec? macDefault;

  ShortcutSpec defaultFor({required bool mac}) =>
      mac ? (macDefault ?? desktopDefault) : desktopDefault;
}

class LockedShortcutDef {
  const LockedShortcutDef({
    required this.keys,
    required this.title,
    required this.reason,
  });

  final String keys;
  final String title;
  final String reason;
}

const editableShortcutDefs = <ShortcutDef>[
  ShortcutDef(
    id: 'nav.hosts',
    scope: ShortcutScope.global,
    title: '打开主机页',
    subtitle: '快速切换到主机列表',
    desktopDefault: ShortcutSpec(key: 'Digit1', ctrl: true),
  ),
  ShortcutDef(
    id: 'nav.sftp',
    scope: ShortcutScope.global,
    title: '打开 SFTP',
    subtitle: '快速切换到双栏 SFTP 文件传输页',
    desktopDefault: ShortcutSpec(key: 'Digit2', ctrl: true),
  ),
  ShortcutDef(
    id: 'nav.settings',
    scope: ShortcutScope.global,
    title: '打开设置',
    subtitle: '快速进入应用设置页',
    desktopDefault: ShortcutSpec(key: 'Comma', ctrl: true),
  ),
  ShortcutDef(
    id: 'nav.newHost',
    scope: ShortcutScope.global,
    title: '新建主机',
    subtitle: '直接打开新建主机编辑面板',
    desktopDefault: ShortcutSpec(key: 'KeyN', ctrl: true, shift: true),
  ),
  ShortcutDef(
    id: 'term.copy',
    scope: ShortcutScope.terminal,
    title: '复制选中内容',
    subtitle: '复制当前终端中选中的文本',
    desktopDefault: ShortcutSpec(key: 'KeyC', ctrl: true, shift: true),
    macDefault: ShortcutSpec(key: 'KeyC', meta: true),
  ),
  ShortcutDef(
    id: 'term.paste',
    scope: ShortcutScope.terminal,
    title: '粘贴到终端',
    subtitle: '将剪贴板内容粘贴到当前终端（多行文本会弹出确认）',
    desktopDefault: ShortcutSpec(key: 'KeyV', ctrl: true, shift: true),
    macDefault: ShortcutSpec(key: 'KeyV', meta: true),
  ),
  ShortcutDef(
    id: 'term.find',
    scope: ShortcutScope.terminal,
    title: '终端内搜索',
    subtitle: '在当前终端画面与回滚历史中搜索关键字或正则',
    desktopDefault: ShortcutSpec(key: 'KeyF', ctrl: true, shift: true),
    macDefault: ShortcutSpec(key: 'KeyF', meta: true),
  ),
  ShortcutDef(
    id: 'term.zoomIn',
    scope: ShortcutScope.terminal,
    title: '放大终端字号',
    subtitle: '增大当前终端字体大小',
    desktopDefault: ShortcutSpec(key: 'Equal', ctrl: true),
    macDefault: ShortcutSpec(key: 'Equal', meta: true),
  ),
  ShortcutDef(
    id: 'term.zoomOut',
    scope: ShortcutScope.terminal,
    title: '缩小终端字号',
    subtitle: '减小当前终端字体大小',
    desktopDefault: ShortcutSpec(key: 'Minus', ctrl: true),
    macDefault: ShortcutSpec(key: 'Minus', meta: true),
  ),
  ShortcutDef(
    id: 'term.zoomReset',
    scope: ShortcutScope.terminal,
    title: '重置终端字号',
    subtitle: '恢复默认终端字体大小',
    desktopDefault: ShortcutSpec(key: 'Digit0', ctrl: true),
    macDefault: ShortcutSpec(key: 'Digit0', meta: true),
  ),
  ShortcutDef(
    id: 'term.closeTab',
    scope: ShortcutScope.terminal,
    title: '关闭当前终端标签',
    subtitle: '关闭当前激活的 SSH 会话标签页',
    desktopDefault: ShortcutSpec(key: 'KeyW', ctrl: true, shift: true),
    macDefault: ShortcutSpec(key: 'KeyW', meta: true),
  ),
];

const lockedShortcutDefs = <LockedShortcutDef>[
  LockedShortcutDef(
    keys: 'Ctrl+C',
    title: '智能复制 / 发送中断 (SIGINT)',
    reason: '有选区时复制文本，无选区时发送 ^C 中断远端命令；属于终端核心信号键，禁止改绑',
  ),
  LockedShortcutDef(
    keys: 'Ctrl+A / D / V / W / Z / B',
    title: '单 Ctrl 控制键透传远端',
    reason: '归还给远端 Shell / Vim / Tmux（跳行首、退出、块选择、前缀键等），防止客户端抢占',
  ),
  LockedShortcutDef(
    keys: 'Ctrl+Insert / Shift+Insert',
    title: '经典终端复制 / 粘贴',
    reason: 'Windows / X11 通用终端兜底快捷键，固定保留',
  ),
  LockedShortcutDef(
    keys: 'Shift + 拖动 / 右键',
    title: '绕过远端鼠标模式',
    reason: '在 tmux / vim 开启鼠标上报时强制本地划选与粘贴，固定交互约定',
  ),
  LockedShortcutDef(
    keys: 'Ctrl + 滚轮',
    title: '快捷缩放终端字号',
    reason: '鼠标滚轮组合手势，固定保留',
  ),
  LockedShortcutDef(
    keys: 'Esc',
    title: '关闭搜索栏、菜单与弹窗',
    reason: '系统级取消快捷键，禁止改绑',
  ),
];

ShortcutDef? shortcutDefById(String id) {
  for (final d in editableShortcutDefs) {
    if (d.id == id) return d;
  }
  return null;
}

extension _Shortcuts on _Desk {
  bool get _isMacShortcuts => Platform.isMacOS;

  J get _shortcutOverrides {
    final raw = ui['shortcuts'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  ShortcutSpec shortcutSpec(String id) {
    final def = shortcutDefById(id)!;
    final raw = _shortcutOverrides[id];
    if (raw is String) {
      final parsed = ShortcutSpec.parse(raw);
      if (parsed != null && ShortcutSpec.validateCustom(parsed) == null) {
        return parsed;
      }
    }
    return def.defaultFor(mac: _isMacShortcuts);
  }

  String shortcutLabel(String id) =>
      shortcutSpec(id).displayLabel(mac: _isMacShortcuts);

  bool isShortcutCustomized(String id) {
    final def = shortcutDefById(id)!;
    return shortcutSpec(id) != def.defaultFor(mac: _isMacShortcuts);
  }

  bool get hasAnyCustomShortcut =>
      editableShortcutDefs.any((d) => isShortcutCustomized(d.id));

  String? setCustomShortcut(String id, ShortcutSpec spec) {
    final def = shortcutDefById(id);
    if (def == null) return '未知快捷键';
    final invalid = ShortcutSpec.validateCustom(spec);
    if (invalid != null) return invalid;
    for (final other in editableShortcutDefs) {
      if (other.id == id) continue;
      if (shortcutSpec(other.id) == spec) {
        return '与「${other.title}」快捷键冲突';
      }
    }
    final map = Map<String, dynamic>.from(_shortcutOverrides);
    if (spec == def.defaultFor(mac: _isMacShortcuts)) {
      map.remove(id);
    } else {
      map[id] = spec.encode();
    }
    if (map.isEmpty) {
      ui.remove('shortcuts');
    } else {
      ui['shortcuts'] = map;
    }
    save();
    return null;
  }

  void resetShortcut(String id) {
    final map = Map<String, dynamic>.from(_shortcutOverrides);
    if (!map.containsKey(id)) return;
    map.remove(id);
    if (map.isEmpty) {
      ui.remove('shortcuts');
    } else {
      ui['shortcuts'] = map;
    }
    if (recordingShortcutId == id) {
      recordingShortcutId = null;
      shortcutError = null;
    }
    save();
  }

  void resetAllShortcuts() {
    ui.remove('shortcuts');
    recordingShortcutId = null;
    shortcutError = null;
    save();
  }

  KeyEventResult handleShortcutRecorder(KeyEvent event) {
    final targetId = recordingShortcutId;
    if (targetId == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      recordingShortcutId = null;
      shortcutError = null;
      refresh();
      return KeyEventResult.handled;
    }
    if (ShortcutSpec.isModifierKey(event.logicalKey)) {
      return KeyEventResult.handled;
    }
    final spec = ShortcutSpec.fromKeyEvent(event, HardwareKeyboard.instance);
    if (spec == null) {
      shortcutError = '暂不支持绑定该按键';
      refresh();
      return KeyEventResult.handled;
    }
    final err = setCustomShortcut(targetId, spec);
    if (err != null) {
      shortcutError = err;
      refresh();
      return KeyEventResult.handled;
    }
    recordingShortcutId = null;
    shortcutError = null;
    refresh();
    return KeyEventResult.handled;
  }

  String? matchShortcutId(
    KeyEvent event, {
    required ShortcutScope scope,
  }) {
    final keyboard = HardwareKeyboard.instance;
    for (final def in editableShortcutDefs) {
      if (def.scope != scope) continue;
      if (shortcutSpec(def.id).matches(event, keyboard)) {
        return def.id;
      }
    }
    return null;
  }

  Widget _shortcutKeycap(
    String text, {
    bool active = false,
    bool locked = false,
    VoidCallback? onTap,
    Key? key,
  }) => Material(
    color: active
        ? green.withValues(alpha: dark ? .18 : .13)
        : locked
        ? ink.withValues(alpha: dark ? .04 : .03)
        : ink.withValues(alpha: dark ? .08 : .055),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: BorderSide(
        color: active ? green : line.withValues(alpha: locked ? .65 : 1),
      ),
    ),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(7),
      onTap: locked ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (locked) ...[
              Icon(L.lock, size: 12, color: muted),
              space(6),
            ],
            txt(
              text,
              face: font,
              fs: 12,
              c: active
                  ? green
                  : locked
                  ? muted
                  : ink,
              weight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ],
        ),
      ),
    ),
  );

  Widget shortcutsPage() {
    Widget sectionHeader(String label, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: txt(label, fs: 12.5, c: muted, weight: FontWeight.w600),
          ),
          ?trailing,
        ],
      ),
    );

    Widget editableRow(ShortcutDef def) {
      final recording = recordingShortcutId == def.id;
      final customized = isShortcutCustomized(def.id);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _settingRow(
            title: def.title,
            subtitle: recording ? '请按下新的组合键（按 Esc 取消）' : def.subtitle,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _shortcutKeycap(
                  recording ? '等待按键…' : shortcutLabel(def.id),
                  key: ValueKey('shortcut-bind-${def.id}'),
                  active: recording,
                  onTap: () {
                    recordingShortcutId = recording ? null : def.id;
                    shortcutError = null;
                    refresh();
                  },
                ),
                if (recording) ...[
                  space(6),
                  _settingActionButton(
                    '取消',
                    () {
                      recordingShortcutId = null;
                      shortcutError = null;
                      refresh();
                    },
                    key: ValueKey('shortcut-cancel-${def.id}'),
                    subtle: true,
                  ),
                ] else if (customized) ...[
                  space(4),
                  Tooltip(
                    message: '恢复默认',
                    child: btn(
                      L.rotateCcw,
                      '恢复默认',
                      () => resetShortcut(def.id),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (recording && shortcutError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: txt(
                shortcutError!,
                fs: 12,
                c: red,
                lines: 2,
              ),
            ),
          Divider(height: 1, color: line),
        ],
      );
    }

    final globalDefs = editableShortcutDefs
        .where((d) => d.scope == ShortcutScope.global)
        .toList();
    final terminalDefs = editableShortcutDefs
        .where((d) => d.scope == ShortcutScope.terminal)
        .toList();

    return col([
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: txt(
                '点击按键徽标即可录制自定义组合键；为避免与远端 Shell / Vim / Tmux 冲突，单 Ctrl+字母与系统核心保留键已锁定。',
                fs: 12.5,
                c: muted,
                lines: 3,
              ),
            ),
            if (hasAnyCustomShortcut) ...[
              space(16),
              _settingActionButton(
                '全部恢复默认',
                resetAllShortcuts,
                key: const ValueKey('shortcuts-reset-all'),
              ),
            ],
          ],
        ),
      ),
      Divider(height: 1, color: line),
      sectionHeader('全局导航'),
      for (final def in globalDefs) editableRow(def),
      sectionHeader('终端操作'),
      for (final def in terminalDefs) editableRow(def),
      sectionHeader('系统保留（不可自定义）'),
      for (final item in lockedShortcutDefs) ...[
        _settingRow(
          title: item.title,
          subtitle: item.reason,
          enabled: false,
          trailing: _shortcutKeycap(
            item.keys,
            locked: true,
          ),
        ),
        Divider(height: 1, color: line),
      ],
    ]);
  }
}
