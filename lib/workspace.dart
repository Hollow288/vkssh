part of 'main.dart';

enum ModifierMode { off, once, locked }

class ModifierState {
  ModifierMode mode = ModifierMode.off;
  bool held = false;
  bool usedWhileHeld = false;
  bool _longLockFired = false;
  bool _doubleTapReady = false;
  int? pointer;
  Offset? downPosition;
  Timer? _lockTimer;
  Timer? _tapTimer;

  bool get active => held || mode != ModifierMode.off;
  bool get locked => mode == ModifierMode.locked || (_longLockFired && held);

  void pointerDown(int id, Offset position, {VoidCallback? onLock}) {
    if (pointer != null) return;
    pointer = id;
    downPosition = position;
    held = true;
    usedWhileHeld = false;
    _longLockFired = false;
    _lockTimer?.cancel();
    _lockTimer = Timer(const Duration(milliseconds: 420), () {
      if (!held || usedWhileHeld) return;
      _longLockFired = true;
      onLock?.call();
    });
  }

  bool pointerMove(int id, Offset position) {
    if (pointer != id || downPosition == null) return false;
    if ((position - downPosition!).distance > 12) {
      _cancelHold();
      return true;
    }
    return false;
  }

  void pointerUp(int id) {
    if (pointer != id) return;
    final used = usedWhileHeld;
    final longLocked = _longLockFired;
    _cancelHold();
    if (used) {
      _clearDoubleTap();
      mode = ModifierMode.off;
      return;
    }
    if (longLocked) {
      _clearDoubleTap();
      mode = mode == ModifierMode.locked
          ? ModifierMode.off
          : ModifierMode.locked;
      return;
    }
    if (mode == ModifierMode.off) {
      mode = ModifierMode.once;
      _armDoubleTap();
    } else if (mode == ModifierMode.once && _doubleTapReady) {
      _clearDoubleTap();
      mode = ModifierMode.locked;
    } else {
      _clearDoubleTap();
      mode = ModifierMode.off;
    }
  }

  void pointerCancel(int id) {
    if (pointer != id) return;
    _cancelHold();
  }

  bool consume() {
    if (held) {
      final wasVisualLocked = _longLockFired;
      usedWhileHeld = true;
      _longLockFired = false;
      _lockTimer?.cancel();
      _lockTimer = null;
      return wasVisualLocked;
    }
    if (mode == ModifierMode.once) {
      _clearDoubleTap();
      mode = ModifierMode.off;
      return true;
    }
    return false;
  }

  void _armDoubleTap() {
    _tapTimer?.cancel();
    _doubleTapReady = true;
    _tapTimer = Timer(const Duration(milliseconds: 350), () {
      _doubleTapReady = false;
      _tapTimer = null;
    });
  }

  void _clearDoubleTap() {
    _tapTimer?.cancel();
    _tapTimer = null;
    _doubleTapReady = false;
  }

  void _cancelHold() {
    _lockTimer?.cancel();
    _lockTimer = null;
    pointer = null;
    downPosition = null;
    held = false;
    usedWhileHeld = false;
    _longLockFired = false;
  }

  void reset() {
    _cancelHold();
    _clearDoubleTap();
    mode = ModifierMode.off;
  }
}

const _usShiftMap = <String, String>{
  '`': '~',
  '1': '!',
  '2': '@',
  '3': '#',
  '4': '\$',
  '5': '%',
  '6': '^',
  '7': '&',
  '8': '*',
  '9': '(',
  '0': ')',
  '-': '_',
  '=': '+',
  '[': '{',
  ']': '}',
  '\\': '|',
  ';': ':',
  "'": '"',
  ',': '<',
  '.': '>',
  '/': '?',
};

String? applyVirtualModifiers(
  String text, {
  required bool ctrl,
  required bool alt,
  bool shift = false,
}) {
  if ((!ctrl && !alt && !shift) || text.length != 1) return null;
  if (text == '\r' || text == '\n') {
    if (shift) {
      final mod = 1 + 1 + (alt ? 2 : 0) + (ctrl ? 4 : 0);
      return '\x1b[13;${mod}u';
    }
    if (alt && !ctrl) return '\x1b\r';
    return null;
  }
  if (text == '\t' && shift) {
    return alt ? '\x1b\x1b[Z' : '\x1b[Z';
  }
  final code = text.codeUnitAt(0);
  var out = text;
  if (shift && !ctrl) {
    if (code >= 97 && code <= 122) {
      out = String.fromCharCode(code - 32);
    } else {
      out = _usShiftMap[text] ?? text;
    }
  }
  if (ctrl) {
    if ((code >= 65 && code <= 90) || (code >= 97 && code <= 122)) {
      out = String.fromCharCode(code & 31);
    } else {
      final mapped = switch (code) {
        32 || 50 || 64 => '\x00',
        51 || 91 => '\x1b',
        52 || 92 => '\x1c',
        53 || 93 => '\x1d',
        54 || 94 => '\x1e',
        47 || 55 || 95 => '\x1f',
        56 || 63 => '\x7f',
        _ => null,
      };
      if (mapped == null) {
        if (!alt) return null;
      } else {
        out = mapped;
      }
    }
  }
  return alt ? '\x1b$out' : out;
}

class DeskInputHandler implements TerminalInputHandler {
  DeskInputHandler(this.session);
  final Session session;
  VoidCallback? onChanged;
  bool _lastKeyHandled = false;

  bool takeKeyHandled() {
    final v = _lastKeyHandled;
    _lastKeyHandled = false;
    return v;
  }

  static String _csiMod(bool shift, bool alt, bool ctrl) =>
      '${1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0)}';

  @override
  String? call(TerminalKeyboardEvent event) {
    final vCtrl = session.ctrlMod.active;
    final vAlt = session.altMod.active;
    final vShift = session.shiftMod.active;
    if (!vCtrl && !vAlt && !vShift) return defaultInputHandler.call(event);

    final ctrl = event.ctrl || vCtrl;
    final alt = event.alt || vAlt;
    final shift = event.shift || vShift;
    final effective = event.copyWith(ctrl: ctrl, alt: alt, shift: shift);
    final mod = _csiMod(shift, alt, ctrl);
    String? out;
    if (shift) {
      out = switch (event.key) {
        TerminalKey.tab => alt ? '\x1b\x1b[Z' : '\x1b[Z',
        TerminalKey.enter || TerminalKey.returnKey => '\x1b[13;${mod}u',
        TerminalKey.arrowUp => '\x1b[1;${mod}A',
        TerminalKey.arrowDown => '\x1b[1;${mod}B',
        TerminalKey.arrowRight => '\x1b[1;${mod}C',
        TerminalKey.arrowLeft => '\x1b[1;${mod}D',
        TerminalKey.home => '\x1b[1;${mod}H',
        TerminalKey.end => '\x1b[1;${mod}F',
        TerminalKey.pageUp => '\x1b[5;$mod~',
        TerminalKey.pageDown => '\x1b[6;$mod~',
        _ => null,
      };
    } else if (alt &&
        !ctrl &&
        (event.key == TerminalKey.enter ||
            event.key == TerminalKey.returnKey)) {
      out = '\x1b\r';
    }
    out ??= const KeytabInputHandler().call(effective);
    if (out == null) {
      final key = event.key;
      if (key.index >= TerminalKey.keyA.index &&
          key.index <= TerminalKey.keyZ.index) {
        final idx = key.index - TerminalKey.keyA.index;
        final ch = ctrl
            ? String.fromCharCode(idx + 1)
            : String.fromCharCode((shift ? 65 : 97) + idx);
        out = alt ? '\x1b$ch' : ch;
      } else if (ctrl) {
        final mapped = switch (key) {
          TerminalKey.space || TerminalKey.digit2 => '\x00',
          TerminalKey.bracketLeft || TerminalKey.digit3 => '\x1b',
          TerminalKey.backslash || TerminalKey.digit4 => '\x1c',
          TerminalKey.bracketRight || TerminalKey.digit5 => '\x1d',
          TerminalKey.digit6 => '\x1e',
          TerminalKey.slash || TerminalKey.minus || TerminalKey.digit7 => '\x1f',
          TerminalKey.digit8 => '\x7f',
          _ => null,
        };
        if (mapped != null) out = alt ? '\x1b$mapped' : mapped;
      }
    }
    if (out != null) {
      _lastKeyHandled = true;
      var changed = false;
      if (vCtrl) changed |= session.ctrlMod.consume();
      if (vAlt) changed |= session.altMod.consume();
      if (vShift) changed |= session.shiftMod.consume();
      if (changed) onChanged?.call();
    }
    return out;
  }
}

// xterm 4.0 encodes wheelUp/wheelDown as 68/69 (64+4/64+5), which sets the
// Shift modifier bit and breaks tmux/vim mouse wheel handling. Report standard
// XTerm button IDs (64/65/66/67) and accurate 1-based rows in all modes.
// Suppress terminal mouse reporting whenever Shift (or a link click) bypasses it.
class DeskMouseHandler implements TerminalMouseHandler {
  const DeskMouseHandler({this.shouldBypass});

  final bool Function()? shouldBypass;

  static int _buttonCode(TerminalMouseButton button) => switch (button) {
    TerminalMouseButton.left => 0,
    TerminalMouseButton.middle => 1,
    TerminalMouseButton.right => 2,
    TerminalMouseButton.wheelUp => 64,
    TerminalMouseButton.wheelDown => 65,
    TerminalMouseButton.wheelLeft => 66,
    TerminalMouseButton.wheelRight => 67,
  };

  @override
  String? call(TerminalMouseEvent event) {
    if (shouldBypass?.call() == true) return null;
    final mode = event.state.mouseMode;
    if (mode == MouseMode.none) return null;
    if (mode == MouseMode.clickOnly) {
      if (event.buttonState != TerminalMouseButtonState.down ||
          event.button.isWheel) {
        return null;
      }
    } else if (event.button.isWheel &&
        event.buttonState == TerminalMouseButtonState.up) {
      return null;
    }
    final code = _buttonCode(event.button);
    final x = event.position.x + 1;
    final y = event.position.y + 1;
    switch (event.state.mouseReportMode) {
      case MouseReportMode.sgr:
        final suffix = event.buttonState == TerminalMouseButtonState.down
            ? 'M'
            : 'm';
        return '\x1b[<$code;$x;$y$suffix';
      case MouseReportMode.urxvt:
        final id =
            32 + (event.buttonState == TerminalMouseButtonState.up ? 3 : code);
        return '\x1b[$id;$x;${y}M';
      case MouseReportMode.normal:
      case MouseReportMode.utf:
        final id = event.buttonState == TerminalMouseButtonState.up ? 3 : code;
        final btn = String.fromCharCode(32 + id);
        final limit = event.state.mouseReportMode == MouseReportMode.normal
            ? 223
            : 2015;
        final col = x > limit ? '\x00' : String.fromCharCode(32 + x);
        final row = y > limit ? '\x00' : String.fromCharCode(32 + y);
        return '\x1b[M$btn$col$row';
    }
  }
}

class _ItalicSignal extends ChangeNotifier {
  void ping() => notifyListeners();
}

bool shouldConfirmTerminalPaste(String text, {required bool bracketedPaste}) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (!normalized.contains('\n')) return false;
  final trimmedEnd = normalized.replaceFirst(RegExp(r'\n+$'), '');
  if (trimmedEnd.contains('\n')) return true;
  return !bracketedPaste;
}

class TerminalSearchMatch {
  const TerminalSearchMatch(this.segments);

  final List<TerminalLinkSegment> segments;

  int get firstRow => segments.first.row;
  int get firstCol => segments.first.startCol;
}

({List<TerminalSearchMatch> matches, String? error}) searchTerminalBuffer(
  Terminal term,
  String query, {
  bool caseSensitive = false,
  bool useRegex = false,
  int maxMatches = 2000,
}) {
  if (query.isEmpty) return (matches: const [], error: null);
  RegExp pattern;
  try {
    pattern = RegExp(
      useRegex ? query : RegExp.escape(query),
      caseSensitive: caseSensitive,
    );
  } on FormatException catch (e) {
    return (matches: const [], error: e.message);
  }

  final lines = term.buffer.lines;
  final total = lines.length;
  final viewWidth = term.viewWidth;
  if (total == 0 || viewWidth <= 0) return (matches: const [], error: null);

  final results = <TerminalSearchMatch>[];
  var row = 0;
  while (row < total && results.length < maxMatches) {
    var endRow = row;
    while (endRow + 1 < total && lines[endRow + 1].isWrapped) {
      endRow++;
    }
    final text = StringBuffer();
    final cellMap = <({int row, int col, int width})>[];
    for (var r = row; r <= endRow; r++) {
      final line = lines[r];
      final limit = math.min(line.length, viewWidth);
      final trimmed = math.min(line.getTrimmedLength(limit), limit);
      for (var col = 0; col < trimmed;) {
        final cp = line.getCodePoint(col);
        final w = line.getWidth(col);
        final step = w == 2 ? 2 : 1;
        final ch = cp == 0 ? ' ' : String.fromCharCode(cp);
        text.write(ch);
        for (var u = 0; u < ch.length; u++) {
          cellMap.add((row: r, col: col, width: step));
        }
        col += step;
      }
    }
    final joined = text.toString();
    if (joined.isNotEmpty) {
      for (final m in pattern.allMatches(joined)) {
        if (m.end <= m.start) continue;
        final segments = <TerminalLinkSegment>[];
        var segRow = -1;
        var segStart = -1;
        var segEnd = -1;
        for (var i = m.start; i < m.end; i++) {
          final info = cellMap[i];
          final cellEnd = math.min(viewWidth, info.col + info.width);
          if (info.row == segRow && info.col <= segEnd) {
            if (cellEnd > segEnd) segEnd = cellEnd;
          } else {
            if (segRow >= 0 && segEnd > segStart) {
              segments.add(
                TerminalLinkSegment(
                  row: segRow,
                  startCol: segStart,
                  endCol: segEnd,
                ),
              );
            }
            segRow = info.row;
            segStart = info.col;
            segEnd = cellEnd;
          }
        }
        if (segRow >= 0 && segEnd > segStart) {
          segments.add(
            TerminalLinkSegment(
              row: segRow,
              startCol: segStart,
              endCol: segEnd,
            ),
          );
        }
        if (segments.isNotEmpty) {
          results.add(TerminalSearchMatch(segments));
          if (results.length >= maxMatches) break;
        }
      }
    }
    row = endRow + 1;
  }
  return (matches: results, error: null);
}

class TerminalSearchState {
  bool open = false;
  String query = '';
  bool caseSensitive = false;
  bool useRegex = false;
  String? error;
  List<TerminalSearchMatch> matches = const [];
  int currentIndex = -1;
  final focus = FocusNode();
  final controller = TextEditingController();
  Timer? _refreshTimer;

  void scheduleRefresh(VoidCallback run) {
    if (!open || query.isEmpty) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 160), run);
  }

  void cancelRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  void dispose() {
    cancelRefresh();
    focus.dispose();
    controller.dispose();
  }
}

class Session {
  Session(this.id, this.host, this.ftp, {int maxLines = 10000}) {
    inputHandler = DeskInputHandler(this);
    term = DeskTerminal(
      maxLines: maxLines,
      inputHandler: inputHandler,
      mouseHandler: DeskMouseHandler(shouldBypass: () => isMouseBypassed),
    );
    term.addListener(_onTerminalMutated);
    scroll.addListener(_onTerminalMutated);
    controller.addListener(italicRepaint.ping);
    focus.addListener(_onFocusChanged);
    hoveredLink.addListener(italicRepaint.ping);
  }
  final int id;
  final J host;
  final bool ftp;
  final ft = TransferState();
  String get title => host['name'] ?? '文件传输';
  late final DeskInputHandler inputHandler;
  late final Terminal term;
  final controller = TerminalController();
  final focus = FocusNode();
  final terminalKey = GlobalKey<TerminalViewState>();
  final scroll = ScrollController();
  final italicCache = TerminalItalicCache();
  final italicRepaint = _ItalicSignal();
  final linkTracker = TerminalLinkTracker();
  final hoveredLink = ValueNotifier<TerminalLinkMatch?>(null);
  final cursorBlinkVisible = ValueNotifier<bool>(true);
  final search = TerminalSearchState();
  TermSink? termSink;
  Timer? _blinkTimer;
  VoidCallback? onFocusChanged;
  VoidCallback? onSearchNeedsRefresh;
  final Set<int> shiftBypassPointers = {};
  final Set<int> linkClickPointers = {};
  bool get isMouseBypassed =>
      shiftBypassPointers.isNotEmpty ||
      linkClickPointers.isNotEmpty ||
      HardwareKeyboard.instance.isShiftPressed;

  void _onFocusChanged() {
    italicRepaint.ping();
    onFocusChanged?.call();
  }

  void updateCursorBlink({required bool shouldBlink}) {
    if (_closed || !shouldBlink) {
      _blinkTimer?.cancel();
      _blinkTimer = null;
      if (!cursorBlinkVisible.value) cursorBlinkVisible.value = true;
      return;
    }
    if (_blinkTimer != null) return;
    cursorBlinkVisible.value = true;
    _blinkTimer = Timer.periodic(const Duration(milliseconds: 530), (_) {
      if (_closed) return;
      cursorBlinkVisible.value = !cursorBlinkVisible.value;
    });
  }

  void resetCursorBlink({required bool shouldBlink}) {
    if (_closed) return;
    if (!cursorBlinkVisible.value) cursorBlinkVisible.value = true;
    if (!shouldBlink) return;
    _blinkTimer?.cancel();
    _blinkTimer = Timer.periodic(const Duration(milliseconds: 530), (_) {
      if (_closed) return;
      cursorBlinkVisible.value = !cursorBlinkVisible.value;
    });
  }

  int? primaryPointer;
  Offset? primaryDownGlobal;
  CellOffset? primaryDownCell;
  bool primaryDownShift = false;
  bool primaryDragged = false;
  bool primaryHadSelection = false;
  bool primaryIsDoubleClick = false;
  CellOffset? shiftExtendFrom;
  TerminalLinkMatch? primaryDownLink;
  Duration? lastPrimaryUpStamp;
  Offset? lastPrimaryUpGlobal;

  int? touchLinkPointer;
  Offset? touchDownGlobal;
  Duration? touchDownStamp;
  TerminalLinkMatch? touchDownLink;
  bool touchHadSelection = false;

  Offset? lastHoverGlobal;
  bool _hoverRefreshScheduled = false;
  bool _closed = false;
  CellAnchor? _selectionOrigin;

  VoidCallback? onPaste;
  bool _swallowCopyRepeat = false;

  final ctrlMod = ModifierState();
  final altMod = ModifierState();
  final shiftMod = ModifierState();
  bool get ctrl => ctrlMod.active;
  String snippetFolder = '';

  void _onTerminalMutated() {
    italicRepaint.ping();
    if (search.open && search.query.isNotEmpty && !_closed) {
      search.scheduleRefresh(() {
        if (!_closed) onSearchNeedsRefresh?.call();
      });
    }
    if (hoveredLink.value != null && !_hoverRefreshScheduled && !_closed) {
      _hoverRefreshScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _hoverRefreshScheduled = false;
        if (_closed) return;
        refreshHover();
      });
    }
  }

  void setSelectionOrigin(CellOffset cell) {
    _selectionOrigin?.dispose();
    if (cell.y >= 0 && cell.y < term.buffer.lines.length) {
      _selectionOrigin = term.buffer.createAnchor(
        cell.x.clamp(0, math.max(0, term.viewWidth - 1)),
        cell.y,
      );
    } else {
      _selectionOrigin = null;
    }
  }

  CellOffset? get selectionOriginOffset =>
      _selectionOrigin?.attached == true ? _selectionOrigin!.offset : null;

  void clearSelectionOrigin() {
    _selectionOrigin?.dispose();
    _selectionOrigin = null;
  }

  void refreshHover([Offset? globalPosition]) {
    if (globalPosition != null) lastHoverGlobal = globalPosition;
    final pos = lastHoverGlobal;
    if (_closed ||
        (!ready && !everReady) ||
        pos == null ||
        primaryPointer != null ||
        shiftBypassPointers.isNotEmpty ||
        HardwareKeyboard.instance.isShiftPressed) {
      if (hoveredLink.value != null) hoveredLink.value = null;
      return;
    }
    final state = terminalKey.currentState;
    if (state == null || !state.renderTerminal.hasSize) {
      if (hoveredLink.value != null) hoveredLink.value = null;
      return;
    }
    final local = state.renderTerminal.globalToLocal(pos);
    final cell = hitTestTerminalCell(state, term, local);
    final next = cell == null ? null : linkTracker.hitTest(term, cell);
    if (hoveredLink.value != next) hoveredLink.value = next;
  }

  void clearHover() {
    lastHoverGlobal = null;
    if (hoveredLink.value != null) hoveredLink.value = null;
  }

  bool copySelection() {
    final selection = controller.selection;
    if (selection == null || selection.begin == selection.end) return false;
    final text = term.buffer.getText(selection);
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    controller.clearSelection();
    clearSelectionOrigin();
    return true;
  }

  void insert(String text) {
    term.textInput(text);
    if (scroll.hasClients && scroll.position.extentAfter > 0) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
    }
  }

  double wheelCarry = 0;

  // xterm delegates to this callback only outside of IME composition.
  // Handle copy/paste shortcuts before xterm so Ctrl+C copies active selections
  // instead of sending SIGINT, and Shift+Insert pastes reliably.
  KeyEventResult hardwareInput(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if ((!ready && !everReady) || !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }

    final logical = event.logicalKey;
    final isMac = Platform.isMacOS;
    final ctrl = keys.isControlPressed;
    final shift = keys.isShiftPressed;
    final alt = keys.isAltPressed;
    final meta = keys.isMetaPressed;

    if (event is KeyUpEvent) {
      if (logical == LogicalKeyboardKey.keyC ||
          logical == LogicalKeyboardKey.insert) {
        _swallowCopyRepeat = false;
      }
      return KeyEventResult.ignored;
    }

    // Reserve bare Ctrl+C (smart copy when selection active, SIGINT otherwise)
    // and classic Ctrl+Insert copy. Customizable Ctrl+Shift+C / Cmd+C is handled
    // by the shortcut registry in app_menu.dart.
    final isBareCtrlC =
        !isMac && ctrl && !shift && !alt && !meta && logical == LogicalKeyboardKey.keyC;
    final isCtrlInsert =
        ctrl && !shift && !alt && !meta && logical == LogicalKeyboardKey.insert;
    if (isBareCtrlC || isCtrlInsert) {
      if (event is KeyRepeatEvent && _swallowCopyRepeat) {
        return KeyEventResult.handled;
      }
      if (hasNonEmptyTerminalSelection(controller)) {
        copySelection();
        _swallowCopyRepeat = true;
        return KeyEventResult.handled;
      }
      if (isCtrlInsert) {
        _swallowCopyRepeat = true;
        return KeyEventResult.handled;
      }
      _swallowCopyRepeat = false;
      return ready ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    _swallowCopyRepeat = false;

    if (!ready) return KeyEventResult.handled;

    if (!ctrl &&
        !alt &&
        !meta &&
        shift &&
        logical == LogicalKeyboardKey.insert) {
      if (event is KeyDownEvent) onPaste?.call();
      return KeyEventResult.handled;
    }

    final value = event.character;
    if (!Platform.isWindows ||
        logical == LogicalKeyboardKey.process ||
        ctrlMod.active ||
        altMod.active ||
        shiftMod.active ||
        ctrl ||
        alt ||
        meta ||
        value == null ||
        value.isEmpty ||
        value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      return KeyEventResult.ignored;
    }
    insert(value);
    return KeyEventResult.handled;
  }

  late ByteConversionSink decoder;
  bool ready = false,
      everReady = false,
      disconnectDismissed = false,
      files = false,
      monitor = true,
      bottom = true,
      hideDots = true;
  bool sudoRequested = false;
  bool idle = false,
      dirty = false,
      transferring = false,
      reportColorScheme = false,
      reportFocus = false,
      _lastReportedFocus = false;
  TerminalCursorType? cursorShapeOverride;
  bool? cursorBlinkOverride;
  int mode = 0, link = 2, version = 0, localVersion = 0;
  double? height;
  bool full = false;
  (bool, bool, bool)? beforeFocus;
  String route = '直连';
  final tabKey = GlobalKey();
  final localBar = GlobalKey<_PathBarState>();
  final remoteBar = GlobalKey<_PathBarState>();
  final metrics = ServerStats();
  final listing = Listing();
  bool loading = false;
  String path = '',
      home = '',
      local = '',
      status = '正在连接',
      notice = '',
      pendingPath = '',
      input = '',
      osLabel = '';
  static const int maxHistory = 300;
  final List<String> _sessionHistory = [];
  List<String> _remoteHistory = [];
  List<String> history = [];
  String? historySearch;
  bool historyLoading = false;
  bool historyLoaded = false;
  String? suppressedLocalCmd;
  String? suppressedOscCmd;

  static String? normalizeHistoryEntry(String raw) {
    final cmd = raw.replaceFirst(RegExp(r'[\r\n]+$'), '');
    if (cmd.isEmpty || cmd.startsWith(' ') || cmd.length > 4096) return null;
    if (cmd.contains(RegExp(r'[\x00-\x08\x0b-\x1f\x7f-\x9f\u2028\u2029]'))) {
      return null;
    }
    return cmd;
  }

  void _rebuildHistory() {
    final seen = <String>{};
    final merged = <String>[];
    for (final cmd in _sessionHistory) {
      if (seen.add(cmd)) {
        merged.add(cmd);
        if (merged.length >= maxHistory) break;
      }
    }
    if (merged.length < maxHistory) {
      for (final cmd in _remoteHistory) {
        if (seen.add(cmd)) {
          merged.add(cmd);
          if (merged.length >= maxHistory) break;
        }
      }
    }
    history = merged;
  }

  bool recordHistory(String raw) {
    final cmd = normalizeHistoryEntry(raw);
    if (cmd == null) return false;
    final unchanged =
        history.isNotEmpty &&
        history.first == cmd &&
        _sessionHistory.isNotEmpty &&
        _sessionHistory.first == cmd;
    _sessionHistory.remove(cmd);
    _sessionHistory.insert(0, cmd);
    if (_sessionHistory.length > maxHistory) {
      _sessionHistory.removeRange(maxHistory, _sessionHistory.length);
    }
    _rebuildHistory();
    return !unchanged;
  }

  void mergeRemoteHistory(Iterable<String> remote) {
    final seen = <String>{};
    final cleaned = <String>[];
    for (final raw in remote) {
      final cmd = normalizeHistoryEntry(raw);
      if (cmd != null && seen.add(cmd)) {
        cleaned.add(cmd);
        if (cleaned.length >= maxHistory) break;
      }
    }
    _remoteHistory = cleaned;
    _rebuildHistory();
  }
  List<J> remote = [], disk = [];
  Timer? timer;
  void close(Engine core) {
    _closed = true;
    timer?.cancel();
    _blinkTimer?.cancel();
    _blinkTimer = null;
    termSink?.dispose();
    termSink = null;
    ctrlMod.reset();
    altMod.reset();
    shiftMod.reset();
    shiftBypassPointers.clear();
    linkClickPointers.clear();
    clearSelectionOrigin();
    if (host.isNotEmpty) core.send('close', {'sid': id});
    term.removeListener(_onTerminalMutated);
    scroll.removeListener(_onTerminalMutated);
    controller.removeListener(italicRepaint.ping);
    focus.removeListener(_onFocusChanged);
    hoveredLink.removeListener(italicRepaint.ping);
    hoveredLink.dispose();
    cursorBlinkVisible.dispose();
    search.dispose();
    linkTracker.clear();
    italicRepaint.dispose();
    metrics.dispose();
    italicCache.clear();
    controller.dispose();
    scroll.dispose();
    focus.dispose();
  }
}

extension _Workspace on _Desk {
  TerminalCursorType effectiveCursorShape(Session s) =>
      s.cursorShapeOverride ?? defaultCursorShape;

  bool effectiveCursorBlink(Session s) =>
      s.cursorBlinkOverride ?? defaultCursorBlink;

  bool _shouldBlinkSession(Session s) =>
      !s.ftp &&
      s.ready &&
      active == s &&
      windowFocused &&
      s.focus.hasFocus &&
      effectiveCursorBlink(s);

  void syncTerminalCursorBlinks() {
    for (final s in terminals) {
      s.updateCursorBlink(shouldBlink: _shouldBlinkSession(s));
    }
  }

  void syncTerminalFocusReports() {
    for (final s in terminals) {
      final focused =
          s.ready && active == s && windowFocused && s.focus.hasFocus;
      if (s.reportFocus && focused != s._lastReportedFocus) {
        s._lastReportedFocus = focused;
        writeProtocolReply(s, focused ? '\x1b[I' : '\x1b[O');
      }
      s.updateCursorBlink(shouldBlink: _shouldBlinkSession(s));
    }
  }

  void showFontZoomHud(String label) {
    fontZoomHud = label;
    fontZoomHudTimer?.cancel();
    fontZoomHudTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      fontZoomHud = null;
      refresh();
    });
    refresh();
  }

  void zoomTerminalFont(double delta) {
    final next = (size + delta).clamp(
      minTerminalFontSize,
      maxTerminalFontSize,
    );
    if (next == size) {
      showFontZoomHud('${next.toInt()} px');
      return;
    }
    ui['size'] = next;
    save();
    showFontZoomHud('${next.toInt()} px');
  }

  void resetTerminalFont() {
    ui.remove('size');
    save();
    showFontZoomHud('${defaultFontSize.toInt()} px · 默认');
  }

  Future<bool> confirmMultilinePaste(Session s, String text) async {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final lineCount = lines.length > 1 && lines.last.isEmpty
        ? lines.length - 1
        : lines.length;
    final bracketed = s.term.bracketedPasteMode;
    final preview = normalized.length > 4000
        ? '${normalized.substring(0, 4000)}\n…（共 ${normalized.length} 字符）'
        : normalized;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(borderRadius: radius),
        title: txt('确认粘贴多行内容', fs: 16, bold: true),
        content: SizedBox(
          width: compact ? 300 : 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt(
                bracketed
                    ? '剪贴板包含 $lineCount 行内容，确认要粘贴到当前终端吗？'
                    : '剪贴板包含 $lineCount 行内容，且当前终端未启用括号粘贴模式，换行会被直接当成回车执行。',
                c: bracketed ? muted : warn,
                fs: 12.5,
                lines: 3,
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: black,
                    borderRadius: radius,
                    border: Border.all(color: line),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      preview,
                      style: style(
                        face: font,
                        fs: 12,
                        c: terminalTheme().foreground,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          KeyedSubtree(
            key: const ValueKey('paste-guard-cancel'),
            child: btn(L.x, '取消', () => Navigator.pop(ctx, false), text: true),
          ),
          KeyedSubtree(
            key: const ValueKey('paste-guard-confirm'),
            child: btn(
              L.check,
              '确认粘贴',
              () => Navigator.pop(ctx, true),
              primary: true,
              text: true,
            ),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> pasteTerminal(Session s) async {
    if (!s.ready) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted ||
        !sessions.contains(s) ||
        !s.ready ||
        text == null ||
        text.isEmpty) {
      return;
    }
    if (pasteConfirmEnabled &&
        shouldConfirmTerminalPaste(
          text,
          bracketedPaste: s.term.bracketedPasteMode,
        )) {
      final confirmed = await confirmMultilinePaste(s, text);
      if (!confirmed || !mounted || !sessions.contains(s) || !s.ready) return;
    }
    s.controller.clearSelection();
    s.term.paste(text.replaceAll('\r\n', '\r'));
    if (s.scroll.hasClients && s.scroll.position.extentAfter > 0) {
      s.scroll.jumpTo(s.scroll.position.maxScrollExtent);
    }
    s.terminalKey.currentState?.requestKeyboard();
  }

  void openTerminalSearch(Session s) {
    final sel = s.controller.selection;
    if (sel != null && sel.begin != sel.end) {
      final selected = s.term.buffer.getText(sel);
      if (selected.isNotEmpty &&
          !selected.contains('\n') &&
          !selected.contains('\r') &&
          selected.length <= 120) {
        s.search.query = selected;
        s.search.controller.value = TextEditingValue(
          text: selected,
          selection: TextSelection(baseOffset: 0, extentOffset: selected.length),
        );
      }
    }
    s.search.open = true;
    runTerminalSearch(s, jumpToBest: true);
    refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !sessions.contains(s) || !s.search.open) return;
      s.search.focus.requestFocus();
      final text = s.search.controller.text;
      if (text.isNotEmpty) {
        s.search.controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: text.length,
        );
      }
    });
  }

  void closeTerminalSearch(Session s) {
    s.search.cancelRefresh();
    s.search.open = false;
    s.search.matches = const [];
    s.search.currentIndex = -1;
    s.search.error = null;
    s.italicRepaint.ping();
    refresh();
    resumeInput(s, explicit: true);
  }

  void scrollToSearchMatch(Session s, TerminalSearchMatch match) {
    final state = s.terminalKey.currentState;
    if (state == null || !state.renderTerminal.hasSize || !s.scroll.hasClients) {
      return;
    }
    final cellHeight = state.renderTerminal.cellSize.height;
    if (cellHeight <= 0) return;
    final pos = s.scroll.position;
    final target = (match.firstRow * cellHeight - pos.viewportDimension * 0.35)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    s.scroll.jumpTo(target);
  }

  void runTerminalSearch(Session s, {bool jumpToBest = false}) {
    final prevMatch =
        s.search.currentIndex >= 0 &&
            s.search.currentIndex < s.search.matches.length
        ? s.search.matches[s.search.currentIndex]
        : null;
    final res = searchTerminalBuffer(
      s.term,
      s.search.query,
      caseSensitive: s.search.caseSensitive,
      useRegex: s.search.useRegex,
    );
    s.search.matches = res.matches;
    s.search.error = res.error;
    if (res.matches.isEmpty) {
      s.search.currentIndex = -1;
    } else if (prevMatch != null && !jumpToBest) {
      final keep = res.matches.indexWhere(
        (m) => m.firstRow == prevMatch.firstRow && m.firstCol == prevMatch.firstCol,
      );
      s.search.currentIndex = keep >= 0 ? keep : res.matches.length - 1;
    } else {
      // Jump to the latest match near the bottom first (most relevant in logs).
      s.search.currentIndex = res.matches.length - 1;
      scrollToSearchMatch(s, res.matches[s.search.currentIndex]);
    }
    s.italicRepaint.ping();
  }

  void stepTerminalSearch(Session s, int delta) {
    final total = s.search.matches.length;
    if (total == 0) return;
    final next = s.search.currentIndex < 0
        ? (delta > 0 ? 0 : total - 1)
        : (s.search.currentIndex + delta) % total;
    s.search.currentIndex = next < 0 ? next + total : next;
    scrollToSearchMatch(s, s.search.matches[s.search.currentIndex]);
    s.italicRepaint.ping();
    refresh();
  }

  void reconnectSession(Session s) {
    final index = terminals.indexOf(s);
    if (index < 0) return;
    final host = Map<String, dynamic>.from(s.host);
    final keepMonitor = s.monitor;
    final keepBottom = s.bottom;
    terminals.removeAt(index);
    s.close(core);
    unawaited(
      start(
        host,
        false,
        insertAt: index,
        monitor: keepMonitor,
        bottom: keepBottom,
      ),
    );
  }

  void resumeInput(Session s, {bool explicit = false}) {
    if (s.ftp || (!explicit && !Platform.isWindows && compact)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          active != s ||
          s.full ||
          s.search.open ||
          s.remoteBar.currentState?.editing == true ||
          draft != null ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (!explicit &&
          s.bottom &&
          ((s.mode == 0 && s.listing.search != null) ||
              (s.mode == 2 && s.historySearch != null))) {
        return;
      }
      s.terminalKey.currentState?.requestKeyboard();
    });
  }

  void selectSession(Session s) {
    dismissEntryMenu();
    recordingShortcutId = null;
    shortcutError = null;
    active = s;
    editOrigin = null;
    closeDraft(immediate: true);
    syncTerminalFocusReports();
    refresh();
    if (!compact && !s.ftp) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tab = s.tabKey.currentContext;
        if (active == s && tab != null) {
          for (final edge in [
            ScrollPositionAlignmentPolicy.keepVisibleAtStart,
            ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ]) {
            Scrollable.ensureVisible(tab, alignmentPolicy: edge);
          }
        }
      });
    }
    resumeInput(s);
  }

  void closeSession(Session s) {
    dismissEntryMenu();
    final index = terminals.indexOf(s);
    if (index < 0) return;
    terminals.removeAt(index);
    s.close(core);
    if (active == s) {
      if (terminals.isEmpty) {
        go(0);
      } else {
        selectSession(terminals[math.min(index, terminals.length - 1)]);
      }
    } else {
      syncTerminalFocusReports();
      refresh();
    }
  }

  // The pinned SFTP page owns its connection independently of the SSH tabs.
  // Change the session id before reconnecting so late replies cannot update it.
  Session replaceTransfer(J? host) {
    final previous = transfer;
    final s = Session(++sessionId, host ?? {}, true);
    if (previous != null) {
      s.local = previous.local;
      s.disk = previous.disk;
      s.ft.local.addAll(previous.ft.local);
      s.ft.jobs.addAll(previous.ft.jobs);
      s.ft.expanded = previous.ft.expanded;
      s.ft.hideHidden.addAll(previous.ft.hideHidden);
      s.ft.leftPicking = previous.ft.leftPicking;
      s.ft.leftQuery = previous.ft.leftQuery;
      previous.close(core);
    } else {
      s.ft.expanded = MediaQuery.sizeOf(context).height >= 650;
    }
    transfer = s;
    if (host == null) s.status = '选择主机';
    if (s.local.isEmpty) s.local = core.staging;
    if (s.local.isNotEmpty) loadLocal(s, s.local);
    selectSession(s);
    return s;
  }

  Session? replaceLeftTransfer(J? host) {
    final previous = leftTransfer;
    if (previous != null) {
      previous.close(core);
    }
    if (host == null) {
      leftTransfer = null;
      transfer?.ft.leftPicking = false;
      refresh();
      return null;
    }
    final s = Session(++sessionId, host, true);
    leftTransfer = s;
    transfer?.ft.leftPicking = false;
    refresh();
    return s;
  }

  void disconnectTransfer(Session s) {
    dismissEntryMenu();
    if (transfer == s && !sftpBusy) replaceTransfer(null);
  }

  void disconnectLeftTransfer() {
    dismissEntryMenu();
    if (sftpBusy) return;
    if (leftTransfer != null) {
      leftTransfer!.close(core);
      leftTransfer = null;
    }
    transfer?.ft.leftPicking = true;
    transfer?.ft.leftQuery = '';
    refresh();
  }

  void tx(Session s, String op, [J args = const {}]) =>
      core.send(op, {'sid': s.id, ...args});
  void writeProtocolReply(Session s, String reply) {
    if (!s.ready || reply.isEmpty) return;
    tx(s, 'write', {'text': reply});
  }

  void syncTerminalColorScheme() {
    if (!loaded) return;
    final current = terminalIsDark(terminalTheme());
    if (_lastTerminalDark == null) {
      _lastTerminalDark = current;
      return;
    }
    if (_lastTerminalDark == current) return;
    _lastTerminalDark = current;
    final report = formatColorSchemeReport(current);
    for (final s in terminals) {
      if (s.ready && s.reportColorScheme) {
        writeProtocolReply(s, report);
      }
    }
  }

  Future<dynamic> rpc(Session s, String op, [J args = const {}]) =>
      core.request(op, {'sid': s.id, ...args});
  Future<void> start(
    J? h,
    bool ftp, {
    bool left = false,
    int? insertAt,
    bool? monitor,
    bool? bottom,
  }) async {
    final previous = left ? leftTransfer : transfer;
    if (ftp && left) {
      final pending =
          previous != null && !previous.ready && previous.status == '正在连接';
      if (sftpBusy || pending) {
        if (sftpBusy) toast('传输中，完成后可切换主机');
        return;
      }
      if (h == null) {
        replaceLeftTransfer(null);
        return;
      }
      if (previous != null &&
          previous.ready &&
          !(transfer?.ft.leftPicking ?? false) &&
          identical(previous.host, h)) {
        return;
      }
    } else if (ftp && previous != null) {
      final pending = !previous.ready && previous.status == '正在连接';
      if (h == null ||
          sftpBusy ||
          pending ||
          (previous.ready && identical(previous.host, h))) {
        selectSession(previous);
        if (h != null && sftpBusy) toast('传输中，完成后可切换主机');
        return;
      }
    }
    if (h != null && h['auth'] == 'SSH Agent') {
      toast('请先改用密码或 SSH 密钥');
      return;
    }
    if (h != null && h['auth'] != 'SSH 密钥' && (h['secret'] ?? '').isEmpty) {
      final v = await ask('${h['user']}@${h['ip']}', 'SSH 密码', secret: true);
      if (!mounted ||
          v == null ||
          (ftp && previous != (left ? leftTransfer : transfer))) {
        return;
      }
      h = {...h, 'secret': v};
    }
    J? proxy;
    if (h != null && h['proxy'] != null && h['proxy'] != 'direct') {
      proxy = h['proxy'] == 'custom'
          ? h['custom']
          : find('proxies', h['proxy']);
      if (proxy == null) {
        toast('代理不可用');
        return;
      }
    }
    final s = ftp
        ? (left ? replaceLeftTransfer(h)! : replaceTransfer(h))
        : Session(++sessionId, h!, false, maxLines: scrollbackLines);
    if (!ftp) {
      if (monitor != null) s.monitor = monitor;
      if (bottom != null) {
        s.bottom = bottom;
      } else if (compact) {
        s.bottom = false;
      }
      if (core.staging.isNotEmpty) {
        s.local = core.staging;
        unawaited(Directory(core.staging).create(recursive: true));
      }
      if (insertAt != null && insertAt >= 0 && insertAt <= terminals.length) {
        terminals.insert(insertAt, s);
      } else {
        terminals.add(s);
      }
      selectSession(s);
    }
    if (h == null) return;
    if (proxy != null) {
      s.route = [
        if ((proxy['name'] ?? '').isNotEmpty) proxy['name'],
        proxy['type'],
      ].join(' · ');
    }
    late final TermSink sink;
    final queryScanner = TerminalQueryScanner(
      onOscColorQuery: (code, terminator) {
        final theme = terminalTheme();
        final color = switch (code) {
          10 => theme.foreground,
          11 => theme.background,
          12 => theme.cursor,
          _ => null,
        };
        if (color != null) {
          writeProtocolReply(
            s,
            '\x1b]$code;${formatOscRgb(color)}$terminator',
          );
        }
      },
      onOscPaletteQuery: (index, terminator) {
        final color = resolveAnsiPaletteColor(terminalTheme(), index);
        writeProtocolReply(
          s,
          '\x1b]4;$index;${formatOscRgb(color)}$terminator',
        );
      },
      onColorSchemeQuery: () {
        writeProtocolReply(
          s,
          formatColorSchemeReport(terminalIsDark(terminalTheme())),
        );
      },
      onColorSchemeMode: (enabled) {
        s.reportColorScheme = enabled;
      },
      onFocusReportingMode: (enabled) {
        s.reportFocus = enabled;
        s._lastReportedFocus =
            s.ready && active == s && windowFocused && s.focus.hasFocus;
      },
      onCursorStyle: (styleCode) {
        switch (styleCode) {
          case 0:
            s.cursorShapeOverride = null;
            s.cursorBlinkOverride = null;
          case 1:
            s.cursorShapeOverride = TerminalCursorType.block;
            s.cursorBlinkOverride = true;
          case 2:
            s.cursorShapeOverride = TerminalCursorType.block;
            s.cursorBlinkOverride = false;
          case 3:
            s.cursorShapeOverride = TerminalCursorType.underline;
            s.cursorBlinkOverride = true;
          case 4:
            s.cursorShapeOverride = TerminalCursorType.underline;
            s.cursorBlinkOverride = false;
          case 5:
            s.cursorShapeOverride = TerminalCursorType.verticalBar;
            s.cursorBlinkOverride = true;
          case 6:
            s.cursorShapeOverride = TerminalCursorType.verticalBar;
            s.cursorBlinkOverride = false;
        }
        s.updateCursorBlink(shouldBlink: _shouldBlinkSession(s));
        if (active == s) refresh();
      },
      onDecrqmQuery: (mode) {
        final status = switch (mode) {
          2026 => sink.syncActive ? 1 : 2,
          2031 => s.reportColorScheme ? 1 : 2,
          1004 => s.reportFocus ? 1 : 2,
          _ => null,
        };
        if (status != null) {
          writeProtocolReply(s, '\x1b[?$mode;$status\$y');
        }
      },
    );
    sink = TermSink(s.term, scanner: queryScanner);
    s.termSink = sink;
    s.onFocusChanged = syncTerminalFocusReports;
    s.onSearchNeedsRefresh = () {
      if (!mounted || !sessions.contains(s) || !s.search.open) return;
      runTerminalSearch(s);
      if (active == s) refresh();
    };
    s.decoder = const Utf8Decoder(allowMalformed: true).startChunkedConversion(
      StringConversionSink.fromStringSink(sink),
    );
    s.term.onResize = (cols, rows, _, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (active == s) refresh();
      });
      if (s.ready) tx(s, 'resize', {'cols': cols, 'rows': rows});
    };
    s.inputHandler.onChanged = refresh;
    s.term.onOutput = (text) {
      final fromKeyInput = s.inputHandler.takeKeyHandled();
      if (!s.ready || text.isEmpty) return;
      if (!fromKeyInput &&
          (s.ctrlMod.active || s.altMod.active || s.shiftMod.active)) {
        final modified = applyVirtualModifiers(
          text,
          ctrl: s.ctrlMod.active,
          alt: s.altMod.active,
          shift: s.shiftMod.active,
        );
        if (modified != null) {
          text = modified;
          var changed = false;
          if (s.ctrlMod.active) changed |= s.ctrlMod.consume();
          if (s.altMod.active) changed |= s.altMod.consume();
          if (s.shiftMod.active) changed |= s.shiftMod.consume();
          if (changed) refresh();
        }
      }
      if (text == '\r' || text == '\n' || text == '\x03') {
        if (text != '\x03' && s.idle && s.input.isNotEmpty) {
          if (s.suppressedLocalCmd == s.input) {
            s.suppressedLocalCmd = null;
          } else if (s.recordHistory(s.input) && active == s) {
            refresh();
          }
        } else {
          s.suppressedLocalCmd = null;
        }
        s.idle = false;
        s.input = '';
      } else if (s.idle && s.input.length < 4096) {
        if (text == '\x7f' || text == '\b') {
          if (s.input.isNotEmpty) {
            s.input = s.input.characters.skipLast(1).toString();
          }
        } else if (text.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
          // A cursor move, completion or paste invalidates our local line.
          s.input = '';
          s.idle = false;
        } else {
          s.input += text;
        }
      }
      s.dirty = true;
      s.resetCursorBlink(shouldBlink: _shouldBlinkSession(s));
      tx(s, 'write', {'text': text});
    };
    s.onPaste = () => pasteTerminal(s);
    s.term.onPrivateOSC = (code, args) {
      if (code == '8') {
        s.linkTracker.handleOsc8(s.term, args);
      } else if (code == '52') {
        final decoded = decodeOsc52Payload(args);
        if (decoded != null) {
          unawaited(Clipboard.setData(ClipboardData(text: decoded)));
        }
      } else if (code == '133') {
        s.idle = args.firstOrNull == 'B';
        s.dirty = !s.idle;
        s.input = '';
      } else if (code == '777' && args.length >= 2 && args[0] == 'desk') {
        try {
          final path = utf8.decode(base64Decode(args[1]));
          if (path.startsWith('/') && !path.contains(RegExp(r'[\x00-\x1f]'))) {
            s.pendingPath = path;
            if (s.link > 0 && s.files && path != s.path) ls(s, path);
          }
        } catch (_) {}
      } else if (code == '777' && args.length >= 2 && args[0] == 'hist') {
        try {
          final cmd = utf8.decode(base64Decode(args[1]), allowMalformed: true);
          if (s.suppressedOscCmd == cmd) {
            s.suppressedOscCmd = null;
          } else {
            s.suppressedOscCmd = null;
            if (s.recordHistory(cmd) && active == s) refresh();
          }
        } catch (_) {}
      }
    };
    tx(s, 'connect', {
      'host': <String, dynamic>{...h, 'integrate': 'bash'}
        ..remove('sudoPassword'),
      'known': p['known'],
      'kind': ftp ? 'ftp' : 'ssh',
      'dark': terminalIsDark(terminalTheme()),
      'proxy': proxy,
    });
  }

  void onEvent(J m) async {
    if (m['event'] == 'dragOut') {
      onDragOutEvent(m);
      return;
    }
    final s = sessions.where((a) => a.id == m['sid']).firstOrNull;
    if (s == null) return;
    switch (m['event']) {
      case 'fingerprint':
        final ok = await confirm(
          '核验主机指纹',
          '${m['endpoint']}\n\n${m['fp']}',
          yes: '信任并连接',
        );
        if (!sessions.contains(s)) return;
        if (ok) {
          p['known'][m['endpoint']] = m['fp'];
          save(profileOnly: true);
        }
        tx(s, 'trust', {'ok': ok});
      case 'sudoPrompt':
        if (!s.ftp ||
            !wantsSudo(s.host) ||
            s.ready ||
            s.sudoRequested ||
            s.status != '正在连接') {
          return;
        }
        // The core emits this only after checking the server's sudo prompt.
        // Never substitute the SSH login password or retry automatically.
        s.sudoRequested = true;
        final saved = s.host['sudoPassword'] as String?;
        final answer = saved != null && saved.isNotEmpty
            ? saved
            : await ask(
                'sudo · ${s.host['user']}@${s.host['ip']}:${s.host['port'] ?? 22}',
                'sudo 密码（仅本次）',
                secret: true,
              );
        if (!mounted || !sessions.contains(s) || s.status != '正在连接') return;
        tx(s, 'sudoAnswer', {'value': answer});
      case 'data':
        s.decoder.add(base64Decode(m['bytes']));
        return;
      case 'os':
        final detected = normalizeOsId(m['os']);
        final label = m['label'] is String ? (m['label'] as String).trim() : '';
        if (label.isNotEmpty) s.osLabel = label;
        if (detected != null) {
          final id = s.host['id'];
          final record = id is String ? find('hosts', id) : null;
          final changed = record != null && record['os'] != detected;
          s.host['os'] = detected;
          if (changed) {
            record['os'] = detected;
            if (draft != null && draft!['id'] == id) {
              draft!['os'] = detected;
            }
            save(config: true);
            return;
          }
        }
      case 'history':
        final items = m['items'];
        if (items is List) {
          s.mergeRemoteHistory(items.whereType<String>());
        }
        s.historyLoading = false;
        s.historyLoaded = true;
      case 'ready':
        if (m['linked'] == false) s.link = 0;
        s.ready = true;
        s.everReady = true;
        resumeInput(s);
        syncTerminalFocusReports();
        s.status = '${s.host['user']}@${s.host['ip']}  ·  SSH2';
        tx(s, 'resize', {'cols': s.term.viewWidth, 'rows': s.term.viewHeight});
        sample(s);
        s.timer = Timer.periodic(const Duration(seconds: 3), (_) {
          if (active == s) sample(s);
        });
      case 'files':
        s.files = true;
        s.ft.sudo = s.ftp && m['sudo'] == true;
        s.home = m['home'];
        if (s.ftp) {
          s.ready = true;
          s.status = '${s.host['user']}@${s.host['ip']}  ·  SFTP';
        }
        ls(s, s.pendingPath.isNotEmpty ? s.pendingPath : s.home);
      case 'fileError':
        s.notice = m['reason'];
        if (s.ftp) s.status = s.notice;
      case 'closed':
        s.termSink?.flush();
        s.status = m['reason'];
        s.timer?.cancel();
        s.ready = false;
        s.files = false;
        s.historyLoading = false;
        s.reportColorScheme = false;
        s.reportFocus = false;
        s._lastReportedFocus = false;
        s.updateCursorBlink(shouldBlink: false);
        s.ctrlMod.reset();
        s.altMod.reset();
        s.shiftMod.reset();
    }
    refresh();
  }

  Future<void> refreshHistory(Session s) async {
    if (!s.ready || s.historyLoading) return;
    s.historyLoading = true;
    refresh();
    try {
      final raw = await rpc(s, 'history');
      if (!sessions.contains(s)) return;
      if (raw is List) {
        s.mergeRemoteHistory(raw.whereType<String>());
      }
      s.historyLoaded = true;
    } catch (_) {
      if (mounted && sessions.contains(s)) toast('无法读取服务器历史记录');
    } finally {
      s.historyLoading = false;
      if (mounted && active == s) refresh();
    }
  }

  String bytes(int n) => n < 1024
      ? '$n B'
      : n < 1048576
      ? '${(n / 1024).toStringAsFixed(1)} KB'
      : '${(n / 1048576).toStringAsFixed(1)} MB';
  Future<void> ls(Session s, String path, {bool navigate = false}) async {
    final v = ++s.version;
    s.loading = true;
    try {
      final raw = await rpc(s, 'list', {'path': path});
      if (v != s.version) return;
      s.remote = (raw as List).cast<J>()..sort(compare);
      if (s.ftp) {
        if (s.path != path) s.ft.remote.clear();
        s.ft.reconcile(false, s.remote);
      }
      if (s.path != path) s.listing.search = null;
      s.path = path;
      s.notice = '';
      if (navigate && s.link == 2) {
        if (!s.idle ||
            s.dirty ||
            s.term.isUsingAltBuffer ||
            path.contains(RegExp(r'[\x00-\x1f]'))) {
          s.notice = '终端未空闲，目录未联动';
        } else {
          final cmd = "cd -- '${path.replaceAll("'", "'\\''")}'";
          s.suppressedLocalCmd = cmd;
          s.suppressedOscCmd = cmd;
          s.term.textInput(cmd);
          s.term.keyInput(TerminalKey.enter);
        }
      }
    } catch (e) {
      if (v == s.version) {
        if (s.ft.sudo && s.path.isEmpty && path == '/root') {
          await ls(s, '/');
          if (v + 1 == s.version && s.path == '/') {
            s.notice = '无法打开 /root · $e';
            if (active == s) refresh();
          }
          return;
        }
        s.notice = '$e';
      }
    }
    if (v == s.version) s.loading = false;
    if (active == s || (s == leftTransfer && active == transfer)) refresh();
  }

  int compare(J a, J b) => a['folder'] == b['folder']
      ? a['name'].toLowerCase().compareTo(b['name'].toLowerCase())
      : a['folder']
      ? -1
      : 1;
  Widget mobileKeyBar(Session s) {
    void keepKeyboard() {
      final state = s.terminalKey.currentState;
      if (state != null) {
        state.requestKeyboard();
      } else {
        s.focus.requestFocus();
      }
    }

    Widget keyLabel(String text, TerminalKey key, {double width = 38}) =>
        InkWell(
          canRequestFocus: false,
          borderRadius: radius,
          onTap: () {
            s.term.keyInput(key);
            keepKeyboard();
          },
          child: SizedBox(
            width: width,
            height: 36,
            child: Center(child: txt(text, fs: 12.5)),
          ),
        );

    Widget keyIcon(IconData icon, String tip, VoidCallback onTap) => Tooltip(
      message: tip,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: radius,
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 36,
          child: Center(child: ico(icon, size: 16, c: ink)),
        ),
      ),
    );

    Widget modifierKey(String label, ModifierState mod, ValueKey<String> key) {
      final on = mod.active;
      final locked = mod.locked;
      final fg = locked ? (dark ? black : Colors.white) : (on ? green : ink);
      final bg = locked
          ? green
          : on
          ? activeBg
          : Colors.transparent;
      return Semantics(
        button: true,
        label: '$label（按住组合键 / 轻点单次 / 长按或双击锁定）',
        child: Listener(
          key: key,
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            mod.pointerDown(
              e.pointer,
              e.position,
              onLock: () {
                HapticFeedback.selectionClick();
                if (mounted) refresh();
              },
            );
            keepKeyboard();
            refresh();
          },
          onPointerMove: (e) {
            if (mod.pointerMove(e.pointer, e.position)) refresh();
          },
          onPointerUp: (e) {
            mod.pointerUp(e.pointer);
            keepKeyboard();
            refresh();
          },
          onPointerCancel: (e) {
            mod.pointerCancel(e.pointer);
            refresh();
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 38, minHeight: 30),
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: on && !locked
                  ? Border.all(color: green.withValues(alpha: .45))
                  : null,
            ),
            child: txt(label, c: fg, fs: 12.5, bold: on),
          ),
        ),
      );
    }

    // Keep Ctrl/Alt/Shift pinned outside SingleChildScrollView so holding a modifier
    // never activates Scrollable's IgnorePointer and blocks multi-touch key taps.
    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            space(4),
            modifierKey('Ctrl', s.ctrlMod, const ValueKey('mobile-key-ctrl')),
            modifierKey('Alt', s.altMod, const ValueKey('mobile-key-alt')),
            modifierKey('Shift', s.shiftMod, const ValueKey('mobile-key-shift')),
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              color: line,
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 4),
                child: Row(
                  children: [
                    keyLabel('Esc', TerminalKey.escape),
                    keyLabel('Tab', TerminalKey.tab),
                    for (final k in [
                      (L.arrowLeft, TerminalKey.arrowLeft),
                      (L.arrowUp, TerminalKey.arrowUp),
                      (L.arrowDown, TerminalKey.arrowDown),
                      (L.arrowRight, TerminalKey.arrowRight),
                    ])
                      keyIcon(k.$1, k.$2.name, () {
                        s.term.keyInput(k.$2);
                        keepKeyboard();
                      }),
                    keyIcon(L.clipboardPaste, '粘贴', () => pasteTerminal(s)),
                    keyLabel('Home', TerminalKey.home, width: 46),
                    keyLabel('End', TerminalKey.end, width: 38),
                    keyLabel('PgUp', TerminalKey.pageUp, width: 44),
                    keyLabel('PgDn', TerminalKey.pageDown, width: 44),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool terminalModifierChanged(KeyEvent event) {
    final s = active;
    if (s != null && !s.ftp && s.ready) {
      final k = event.logicalKey;
      if (k == LogicalKeyboardKey.shiftLeft ||
          k == LogicalKeyboardKey.shiftRight ||
          k == LogicalKeyboardKey.shift) {
        s.refreshHover();
      }
    }
    return false;
  }

  Future<void> openTerminalLink(String rawUrl) async {
    final url = parseExternalHttpUrl(rawUrl);
    if (url == null) return;
    if (await core.openUrl(url)) return;
    await Clipboard.setData(ClipboardData(text: url));
    toast('无法打开浏览器，链接已复制到剪贴板');
  }

  TerminalLinkMatch? hitTestTerminalLinkAt(Session s, Offset globalPosition) {
    final state = s.terminalKey.currentState;
    if (state == null || !state.renderTerminal.hasSize) return null;
    final local = state.renderTerminal.globalToLocal(globalPosition);
    final cell = hitTestTerminalCell(state, s.term, local);
    if (cell == null) return null;
    return s.linkTracker.hitTest(s.term, cell);
  }

  void handleTerminalPointerDown(Session s, PointerDownEvent event) {
    if (!s.ready && !s.everReady) return;
    final state = s.terminalKey.currentState;
    if (state == null || !state.renderTerminal.hasSize) return;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (shift) {
      s.shiftBypassPointers.add(event.pointer);
      if (s.hoveredLink.value != null) s.hoveredLink.value = null;
    }

    if (event.kind == PointerDeviceKind.touch) {
      final link = hitTestTerminalLinkAt(s, event.position);
      if (link != null) {
        s.touchLinkPointer = event.pointer;
        s.touchDownGlobal = event.position;
        s.touchDownStamp = event.timeStamp;
        s.touchDownLink = link;
        s.touchHadSelection = hasNonEmptyTerminalSelection(s.controller);
      } else {
        s.touchLinkPointer = null;
        s.touchDownLink = null;
      }
      return;
    }

    if (event.kind != PointerDeviceKind.mouse ||
        (event.buttons & kPrimaryButton) == 0) {
      return;
    }

    final render = state.renderTerminal;
    final local = render.globalToLocal(event.position);
    final cell = render.getCellOffset(local);
    final isDoubleClick =
        s.lastPrimaryUpStamp != null &&
        s.lastPrimaryUpGlobal != null &&
        (event.timeStamp - s.lastPrimaryUpStamp!) <= kDoubleTapTimeout &&
        (event.position - s.lastPrimaryUpGlobal!).distance <= 12.0;

    final hadSelection = hasNonEmptyTerminalSelection(s.controller);
    s.primaryPointer = event.pointer;
    s.primaryDownGlobal = event.position;
    s.primaryDownCell = cell;
    s.primaryDownShift = shift;
    s.primaryDragged = false;
    s.primaryHadSelection = hadSelection;
    s.primaryIsDoubleClick = isDoubleClick;
    s.shiftExtendFrom = shift && !isDoubleClick && hadSelection
        ? (s.selectionOriginOffset ?? s.controller.selection?.begin)
        : null;

    final keys = HardwareKeyboard.instance;
    final modifierClick = Platform.isMacOS
        ? keys.isMetaPressed
        : keys.isControlPressed;
    if (!shift && (!isDoubleClick || modifierClick)) {
      final hit = hitTestTerminalLinkAt(s, event.position);
      s.primaryDownLink = hit;
      if (hit != null) {
        s.linkClickPointers.add(event.pointer);
      }
    } else {
      s.primaryDownLink = null;
    }
    if (s.hoveredLink.value != null) s.hoveredLink.value = null;
  }

  void handleTerminalPointerMove(Session s, PointerMoveEvent event) {
    if (s.touchLinkPointer == event.pointer && s.touchDownGlobal != null) {
      if ((event.position - s.touchDownGlobal!).distance > 10.0) {
        s.touchLinkPointer = null;
        s.touchDownLink = null;
      }
      return;
    }
    if (s.primaryPointer != event.pointer ||
        s.primaryDownGlobal == null ||
        s.primaryDownCell == null) {
      return;
    }
    final state = s.terminalKey.currentState;
    if (state == null || !state.renderTerminal.hasSize) return;
    final render = state.renderTerminal;
    final local = render.globalToLocal(event.position);
    final currentCell = render.getCellOffset(local);
    if (!s.primaryDragged) {
      if ((event.position - s.primaryDownGlobal!).distance <= 3.0 &&
          currentCell == s.primaryDownCell) {
        return;
      }
      s.primaryDragged = true;
      s.primaryDownLink = null;
      s.shiftExtendFrom = null;
      s.setSelectionOrigin(s.primaryDownCell!);
    }
    selectTerminalCellRange(s.term, s.controller, s.primaryDownCell!, currentCell);
  }

  void handleTerminalPointerUp(Session s, PointerUpEvent event) {
    if (s.touchLinkPointer == event.pointer) {
      final link = s.touchDownLink;
      final downStamp = s.touchDownStamp;
      final hadSel = s.touchHadSelection;
      s.touchLinkPointer = null;
      s.touchDownGlobal = null;
      s.touchDownStamp = null;
      s.touchDownLink = null;
      if (link != null &&
          !hadSel &&
          downStamp != null &&
          (event.timeStamp - downStamp) <= const Duration(milliseconds: 400)) {
        final upLink = hitTestTerminalLinkAt(s, event.position);
        if (upLink?.url == link.url) {
          unawaited(openTerminalLink(link.url));
        }
      }
    }

    if (s.primaryPointer == event.pointer) {
      final downCell = s.primaryDownCell;
      final dragged = s.primaryDragged;
      final downShift = s.primaryDownShift;
      final extendFrom = s.shiftExtendFrom;
      final downLink = s.primaryDownLink;
      final hadSelection = s.primaryHadSelection;
      final isDoubleClick = s.primaryIsDoubleClick;

      s.primaryPointer = null;
      s.primaryDownGlobal = null;
      s.primaryDownCell = null;
      s.primaryDownShift = false;
      s.primaryDragged = false;
      s.primaryHadSelection = false;
      s.primaryIsDoubleClick = false;
      s.shiftExtendFrom = null;
      s.primaryDownLink = null;

      final state = s.terminalKey.currentState;
      if (state != null && state.renderTerminal.hasSize) {
        final render = state.renderTerminal;
        final local = render.globalToLocal(event.position);
        final upCell = render.getCellOffset(local);
        if (dragged && downCell != null) {
          selectTerminalCellRange(s.term, s.controller, downCell, upCell);
          state.requestKeyboard();
          scheduleMicrotask(() {
            if (!mounted || !sessions.contains(s) || s.primaryPointer != null) {
              return;
            }
            if (!hasNonEmptyTerminalSelection(s.controller)) {
              selectTerminalCellRange(s.term, s.controller, downCell, upCell);
            }
          });
        } else if (downShift && extendFrom != null && !isDoubleClick) {
          // Run after GestureArena.sweep so TerminalView._onTapDown cannot
          // wipe the newly extended selection on quick Shift+Clicks.
          scheduleMicrotask(() {
            if (!mounted || !sessions.contains(s) || s.primaryPointer != null) {
              return;
            }
            s.setSelectionOrigin(extendFrom);
            selectTerminalCellRange(s.term, s.controller, extendFrom, upCell);
            s.terminalKey.currentState?.requestKeyboard();
          });
        } else if (!downShift && downLink != null) {
          final keys = HardwareKeyboard.instance;
          final modifierClick = Platform.isMacOS
              ? keys.isMetaPressed
              : keys.isControlPressed;
          if (modifierClick || (!isDoubleClick && !hadSelection)) {
            final upLink = hitTestTerminalLinkAt(s, event.position);
            if (upLink?.url == downLink.url) {
              unawaited(openTerminalLink(downLink.url));
            }
          }
        }
      }

      if (!dragged) {
        s.lastPrimaryUpStamp = event.timeStamp;
        s.lastPrimaryUpGlobal = event.position;
      } else {
        s.lastPrimaryUpStamp = null;
        s.lastPrimaryUpGlobal = null;
      }
    }

    // Clear pointer bypass flags after GestureArena.sweep completes so fast
    // tap-up callbacks still see the active Shift/link bypass.
    final pointerId = event.pointer;
    final hoverPos = event.kind == PointerDeviceKind.mouse
        ? event.position
        : null;
    scheduleMicrotask(() {
      s.shiftBypassPointers.remove(pointerId);
      s.linkClickPointers.remove(pointerId);
      if (hoverPos != null && mounted && sessions.contains(s)) {
        s.refreshHover(hoverPos);
      }
    });
  }

  void handleTerminalPointerCancel(Session s, PointerCancelEvent event) {
    if (s.touchLinkPointer == event.pointer) {
      s.touchLinkPointer = null;
      s.touchDownGlobal = null;
      s.touchDownStamp = null;
      s.touchDownLink = null;
    }
    if (s.primaryPointer == event.pointer) {
      s.primaryPointer = null;
      s.primaryDownGlobal = null;
      s.primaryDownCell = null;
      s.primaryDownShift = false;
      s.primaryDragged = false;
      s.primaryHadSelection = false;
      s.primaryIsDoubleClick = false;
      s.shiftExtendFrom = null;
      s.primaryDownLink = null;
    }
    s.shiftBypassPointers.remove(event.pointer);
    s.linkClickPointers.remove(event.pointer);
  }

  Widget terminalLinkPreview(Session s, TerminalLinkMatch link) {
    var alignRight = false;
    final viewRows = s.term.viewHeight;
    final totalRows = s.term.buffer.lines.length;
    final bottomStart = math.max(0, totalRows - 2);
    if (viewRows > 0 && link.segments.isNotEmpty) {
      final last = link.segments.last;
      if (last.row >= bottomStart && last.startCol < s.term.viewWidth ~/ 2) {
        alignRight = true;
      }
    }
    return Align(
      alignment: alignRight ? Alignment.bottomRight : Alignment.bottomLeft,
      child: Container(
        key: const ValueKey('terminal-link-preview'),
        margin: const EdgeInsets.all(6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: surface.withValues(alpha: 0.96),
          borderRadius: const BorderRadius.all(Radius.circular(5)),
          border: Border.all(color: line),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .35 : .14),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ico(L.externalLink, size: 12, c: blue),
            space(6),
            Flexible(child: txt(link.url, face: font, fs: 11.5, c: ink)),
            space(8),
            txt('点击打开', fs: 11, c: muted),
          ],
        ),
      ),
    );
  }

  void handleTerminalWheel(Session s, PointerScrollEvent event) {
    final dy = event.scrollDelta.dy;
    if (!s.ready || dy == 0) return;
    final state = s.terminalKey.currentState;
    if (state == null) return;
    final render = state.renderTerminal;
    final lineHeight = math.max(12.0, render.lineHeight);
    final mouseReporting = s.term.mouseMode != MouseMode.none;
    // Standard mouse reporting expects one wheel event per physical wheel
    // detent (60-120 logical px on Windows), while alt-buffer arrow fallback
    // scrolls roughly 3 lines per detent.
    final step = mouseReporting ? 100.0 : math.max(24.0, lineHeight * 1.6);
    if ((s.wheelCarry > 0) != (dy > 0)) s.wheelCarry = 0;
    int ticks;
    if (dy.abs() >= 40) {
      s.wheelCarry = 0;
      final count = (dy.abs() / step).round().clamp(1, 6);
      ticks = dy < 0 ? -count : count;
    } else {
      s.wheelCarry += dy;
      ticks = (s.wheelCarry / step).truncate();
      if (ticks == 0) return;
      s.wheelCarry -= ticks * step;
    }
    final local = render.globalToLocal(event.position);
    final cellSize = render.cellSize;
    final col = cellSize.width > 0
        ? (local.dx ~/ cellSize.width)
              .clamp(0, math.max(0, s.term.viewWidth - 1))
              .toInt()
        : 0;
    final row = cellSize.height > 0
        ? (local.dy ~/ cellSize.height)
              .clamp(0, math.max(0, s.term.viewHeight - 1))
              .toInt()
        : 0;
    final cell = CellOffset(col, row);
    final up = ticks < 0;
    final button = up
        ? TerminalMouseButton.wheelUp
        : TerminalMouseButton.wheelDown;
    final key = up ? TerminalKey.arrowUp : TerminalKey.arrowDown;
    for (var i = 0; i < ticks.abs(); i++) {
      final sent = s.term.mouseInput(
        button,
        TerminalMouseButtonState.down,
        cell,
      );
      if (!sent && s.term.isUsingAltBuffer) {
        s.term.keyInput(key);
      }
    }
  }

  Widget terminalSearchBar(Session s) {
    final search = s.search;
    final total = search.matches.length;
    final counter = search.error != null
        ? '正则无效'
        : search.query.isEmpty
        ? ''
        : total == 0
        ? '0/0'
        : '${search.currentIndex + 1}/$total';

    Widget toggleBtn({
      required Key key,
      required IconData icon,
      required String tooltip,
      required bool active,
      required VoidCallback onTap,
    }) => Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            color: active ? green.withValues(alpha: .16) : Colors.transparent,
          ),
          child: Icon(icon, size: 15, color: active ? green : muted),
        ),
      ),
    );

    return Positioned(
      top: 8,
      right: 12,
      child: Material(
        key: const ValueKey('terminal-search-bar'),
        color: paper,
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: dark ? .45 : .14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: line),
        ),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(L.search, size: 15, color: muted),
              space(8),
              SizedBox(
                width: compact ? 136 : 196,
                child: Focus(
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.enter) {
                      final shift = HardwareKeyboard.instance.isShiftPressed;
                      stepTerminalSearch(s, shift ? -1 : 1);
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    key: const ValueKey('terminal-search-input'),
                    controller: search.controller,
                    focusNode: search.focus,
                    cursorColor: green,
                    maxLines: 1,
                    textAlignVertical: TextAlignVertical.center,
                    style: style(fs: 13, c: ink),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: '搜索终端内容',
                      hintStyle: style(fs: 13, c: muted),
                    ),
                    onChanged: (v) {
                      search.query = v;
                      runTerminalSearch(s, jumpToBest: true);
                      refresh();
                    },
                  ),
                ),
              ),
              if (counter.isNotEmpty) ...[
                space(8),
                txt(
                  counter,
                  key: const ValueKey('terminal-search-count'),
                  fs: 12,
                  face: font,
                  c: search.error != null ? red : muted,
                ),
              ],
              space(6),
              toggleBtn(
                key: const ValueKey('terminal-search-case'),
                icon: L.caseSensitive,
                tooltip: '区分大小写',
                active: search.caseSensitive,
                onTap: () {
                  search.caseSensitive = !search.caseSensitive;
                  runTerminalSearch(s, jumpToBest: true);
                  refresh();
                },
              ),
              space(2),
              toggleBtn(
                key: const ValueKey('terminal-search-regex'),
                icon: L.regex,
                tooltip: '使用正则表达式',
                active: search.useRegex,
                onTap: () {
                  search.useRegex = !search.useRegex;
                  runTerminalSearch(s, jumpToBest: true);
                  refresh();
                },
              ),
              space(4),
              Container(width: 1, height: 14, color: line),
              space(4),
              toggleBtn(
                key: const ValueKey('terminal-search-prev'),
                icon: L.chevronUp,
                tooltip: '上一个匹配 (Shift+Enter)',
                active: false,
                onTap: () => stepTerminalSearch(s, -1),
              ),
              toggleBtn(
                key: const ValueKey('terminal-search-next'),
                icon: L.chevronDown,
                tooltip: '下一个匹配 (Enter)',
                active: false,
                onTap: () => stepTerminalSearch(s, 1),
              ),
              toggleBtn(
                key: const ValueKey('terminal-search-close'),
                icon: L.x,
                tooltip: '关闭搜索 (Esc)',
                active: false,
                onTap: () => closeTerminalSearch(s),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget compactDisconnectStrip(Session s) => Container(
    key: const ValueKey('compact-disconnect-strip'),
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: surface,
      border: Border(top: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(shape: BoxShape.circle, color: red),
        ),
        space(7),
        Expanded(
          child: txt(
            s.status.isEmpty ? '连接已关闭' : s.status,
            fs: 12,
            c: red,
          ),
        ),
        Material(
          color: green.withValues(alpha: dark ? .16 : .11),
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            key: const ValueKey('status-bar-reconnect'),
            borderRadius: BorderRadius.circular(4),
            onTap: () => reconnectSession(s),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(L.refreshCw, size: 12, color: green),
                  space(4),
                  txt('重连', fs: 12, c: green, weight: FontWeight.w500),
                ],
              ),
            ),
          ),
        ),
        space(4),
        InkWell(
          key: const ValueKey('compact-disconnect-dismiss'),
          borderRadius: BorderRadius.circular(4),
          onTap: () {
            s.disconnectDismissed = true;
            refresh();
          },
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(L.x, size: 14, color: muted),
          ),
        ),
      ],
    ),
  );

  Widget workspace(Session s) {
    if (s.ftp) return transferView(s);
    // Let Android's text input deliver a newline to the terminal on Enter.
    final keyboardType = defaultTargetPlatform == TargetPlatform.android
        ? TextInputType.multiline
        : TextInputType.text;
    final showSide = !compact && s.monitor;
    return Row(
      children: [
        if (showSide) SizedBox(width: sideWidth, child: metrics(s)),
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) {
              final h = box.maxHeight;
              final short = h < 340;
              // Keep the address field mounted while the phone keyboard is up.
              final focusPath =
                  short && s.remoteBar.currentState?.editing == true;
              final showDock = (!short && s.bottom) || focusPath;
              final full = (s.full || focusPath) && showDock;
              final available = h - (compact ? 40 : 0);
              final maxHeight = math.max(145.0, available - 100);
              final panelHeight = !showDock
                  ? 0.0
                  : full
                  ? h
                  : (s.height ?? math.max(190.0, h * (compact ? .414 : .407)))
                        .clamp(145.0, maxHeight)
                        .roundToDouble();
              return Stack(
                children: [
                  Column(
                    children: [
                      if (compact && !full && h > 86) mobileKeyBar(s),
                      if (!full)
                        Expanded(
                          child: ColoredBox(
                            color: black,
                            child: LayoutBuilder(
                              builder: (context, termBox) {
                                final baseTheme = terminalTheme();
                                final cursorType = effectiveCursorShape(s);
                                final textScaler = MediaQuery.textScalerOf(
                                  context,
                                );
                                final termStyle = DeskTerminalStyle(
                                  fontSize: size,
                                  fontFamily: font,
                                  height: compact ? 1.15 : 1.28,
                                );
                                final basePadding = compact
                                    ? const EdgeInsets.fromLTRB(6, 3, 1, 2)
                                    : const EdgeInsets.fromLTRB(8, 4, 9, 2);
                                final termPadding = balancedTerminalPadding(
                                  viewportHeight: termBox.maxHeight,
                                  cellHeight: s.italicCache.cellHeight(
                                    termStyle,
                                    textScaler,
                                  ),
                                  base: basePadding,
                                  mediaVertical: MediaQuery.paddingOf(
                                    context,
                                  ).vertical,
                                );
                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Positioned.fill(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {
                                          if (s.ready) {
                                            s.terminalKey.currentState
                                                ?.requestKeyboard();
                                          } else {
                                            s.focus.requestFocus();
                                          }
                                        },
                                      ),
                                    ),
                                    Padding(
                                      key: const ValueKey('terminal-padding'),
                                      padding: termPadding,
                                      child: ClipRect(
                                        key: const ValueKey('terminal-clip'),
                                        child: ValueListenableBuilder<bool>(
                                          valueListenable: s.cursorBlinkVisible,
                                          builder: (_, blinkOn, _) {
                                            // xterm 4.0 omits offset.dy when
                                            // drawing verticalBar/underline
                                            // cursors, misplacing them at row 0.
                                            // Hide xterm's built-in cursor for
                                            // non-block shapes and draw them in
                                            // TerminalItalicOverlayPainter.
                                            final hideBaseCursor =
                                                !blinkOn ||
                                                cursorType !=
                                                    TerminalCursorType.block;
                                            final hiddenCursorTheme =
                                                TerminalTheme(
                                                  cursor: Colors.transparent,
                                                  selection:
                                                      baseTheme.selection,
                                                  foreground:
                                                      baseTheme.foreground,
                                                  background:
                                                      baseTheme.background,
                                                  black: baseTheme.black,
                                                  white: baseTheme.white,
                                                  red: baseTheme.red,
                                                  green: baseTheme.green,
                                                  yellow: baseTheme.yellow,
                                                  blue: baseTheme.blue,
                                                  magenta: baseTheme.magenta,
                                                  cyan: baseTheme.cyan,
                                                  brightBlack:
                                                      baseTheme.brightBlack,
                                                  brightRed:
                                                      baseTheme.brightRed,
                                                  brightGreen:
                                                      baseTheme.brightGreen,
                                                  brightYellow:
                                                      baseTheme.brightYellow,
                                                  brightBlue:
                                                      baseTheme.brightBlue,
                                                  brightMagenta:
                                                      baseTheme.brightMagenta,
                                                  brightCyan:
                                                      baseTheme.brightCyan,
                                                  brightWhite:
                                                      baseTheme.brightWhite,
                                                  searchHitBackground: baseTheme
                                                      .searchHitBackground,
                                                  searchHitBackgroundCurrent:
                                                      baseTheme
                                                          .searchHitBackgroundCurrent,
                                                  searchHitForeground: baseTheme
                                                      .searchHitForeground,
                                                );
                                            final viewTheme = hideBaseCursor
                                                ? hiddenCursorTheme
                                                : baseTheme;
                                            final overlayTheme = blinkOn
                                                ? baseTheme
                                                : hiddenCursorTheme;
                                            return Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                Listener(
                                                  key: const ValueKey(
                                                    'terminal-pointer',
                                                  ),
                                                  behavior: HitTestBehavior
                                                      .translucent,
                                                  onPointerDown: (e) =>
                                                      handleTerminalPointerDown(
                                                        s,
                                                        e,
                                                      ),
                                                  onPointerMove: (e) =>
                                                      handleTerminalPointerMove(
                                                        s,
                                                        e,
                                                      ),
                                                  onPointerUp: (e) =>
                                                      handleTerminalPointerUp(
                                                        s,
                                                        e,
                                                      ),
                                                  onPointerCancel: (e) =>
                                                      handleTerminalPointerCancel(
                                                        s,
                                                        e,
                                                      ),
                                                  child: TerminalView(
                                                    s.term,
                                                    key: s.terminalKey,
                                                    controller: s.controller,
                                                    focusNode: s.focus,
                                                    scrollController: s.scroll,
                                                    onKeyEvent: s.hardwareInput,
                                                    onSecondaryTapUp: (_, _) =>
                                                        pasteTerminal(s),
                                                    shortcuts: const {},
                                                    readOnly: !s.ready,
                                                    autoResize:
                                                        s.ready || !s.everReady,
                                                    cursorType: cursorType,
                                                    keyboardType: keyboardType,
                                                    keyboardAppearance: dark
                                                        ? Brightness.dark
                                                        : Brightness.light,
                                                    autofocus: !compact,
                                                    backgroundOpacity: 0,
                                                    theme: viewTheme,
                                                    padding: EdgeInsets.zero,
                                                    textStyle: termStyle,
                                                    deleteDetection: compact,
                                                  ),
                                                ),
                                                Positioned.fill(
                                                  child: IgnorePointer(
                                                    child: CustomPaint(
                                                      key: const ValueKey(
                                                        'terminal-italic-overlay',
                                                      ),
                                                      painter:
                                                          TerminalItalicOverlayPainter(
                                                            terminal: s.term,
                                                            terminalKey:
                                                                s.terminalKey,
                                                            theme: overlayTheme,
                                                            style: termStyle,
                                                            textScaler:
                                                                textScaler,
                                                            cache:
                                                                s.italicCache,
                                                            repaint:
                                                                s.italicRepaint,
                                                            controller:
                                                                s.controller,
                                                            focusNode: s.focus,
                                                            hoveredLink:
                                                                s.hoveredLink,
                                                            cursorType:
                                                                cursorType,
                                                            searchMatches:
                                                                s.search.open
                                                                ? s
                                                                      .search
                                                                      .matches
                                                                : const [],
                                                            activeSearchIndex:
                                                                s
                                                                    .search
                                                                    .currentIndex,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                                Positioned.fill(
                                                  child:
                                                      ValueListenableBuilder<
                                                        TerminalLinkMatch?
                                                      >(
                                                        valueListenable:
                                                            s.hoveredLink,
                                                        builder: (_, link, _) =>
                                                            MouseRegion(
                                                              key:
                                                                  const ValueKey(
                                                                    'terminal-link-hover',
                                                                  ),
                                                              opaque: false,
                                                              cursor:
                                                                  link != null
                                                                  ? SystemMouseCursors
                                                                        .click
                                                                  : MouseCursor
                                                                        .defer,
                                                              onHover: (e) =>
                                                                  s.refreshHover(
                                                                    e.position,
                                                                  ),
                                                              onExit: (_) => s
                                                                  .clearHover(),
                                                            ),
                                                      ),
                                                ),
                                                Positioned.fill(
                                                  child: IgnorePointer(
                                                    child:
                                                        ValueListenableBuilder<
                                                          TerminalLinkMatch?
                                                        >(
                                                          valueListenable:
                                                              s.hoveredLink,
                                                          builder:
                                                              (_, link, _) =>
                                                                  link == null
                                                                  ? const SizedBox.shrink()
                                                                  : terminalLinkPreview(
                                                                      s,
                                                                      link,
                                                                    ),
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: Listener(
                                        key: const ValueKey('terminal-wheel'),
                                        behavior: HitTestBehavior.translucent,
                                        onPointerSignal: (event) {
                                          if (event is! PointerScrollEvent ||
                                              event.scrollDelta.dy == 0) {
                                            return;
                                          }
                                          final keys =
                                              HardwareKeyboard.instance;
                                          final zoomMod = Platform.isMacOS
                                              ? keys.isMetaPressed &&
                                                    !keys.isControlPressed
                                              : keys.isControlPressed &&
                                                    !keys.isMetaPressed;
                                          if (zoomMod &&
                                              !keys.isAltPressed &&
                                              !keys.isShiftPressed) {
                                            GestureBinding
                                                .instance
                                                .pointerSignalResolver
                                                .register(
                                                  event,
                                                  (_) => zoomTerminalFont(
                                                    event.scrollDelta.dy < 0
                                                        ? 1
                                                        : -1,
                                                  ),
                                                );
                                            return;
                                          }
                                          if (s.ready &&
                                              (s.term.mouseMode !=
                                                      MouseMode.none ||
                                                  s.term.isUsingAltBuffer)) {
                                            final shift = keys.isShiftPressed;
                                            if (shift &&
                                                !s.term.isUsingAltBuffer) {
                                              return;
                                            }
                                            GestureBinding
                                                .instance
                                                .pointerSignalResolver
                                                .register(
                                                  event,
                                                  (_) {
                                                    if (!shift) {
                                                      handleTerminalWheel(
                                                        s,
                                                        event,
                                                      );
                                                    }
                                                  },
                                                );
                                          }
                                        },
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                    if (s.search.open) terminalSearchBar(s),
                                    if (fontZoomHud != null)
                                      Positioned(
                                        right: 12,
                                        bottom: 10,
                                        child: IgnorePointer(
                                          child: Material(
                                            key: const ValueKey(
                                              'terminal-zoom-hud',
                                            ),
                                            color: paper.withValues(
                                              alpha: 0.94,
                                            ),
                                            elevation: 2,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              side: BorderSide(color: line),
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 5,
                                                  ),
                                              child: txt(
                                                fontZoomHud!,
                                                face: font,
                                                fs: 12,
                                                weight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (!s.ready && !s.everReady)
                                      ColoredBox(
                                        color: black,
                                        child: Center(
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                txt(
                                                  s.status,
                                                  c: muted,
                                                  lines: 3,
                                                ),
                                                if (s.status != '正在连接')
                                                  btn(
                                                    L.refreshCw,
                                                    '重新连接',
                                                    () => reconnectSession(s),
                                                    text: true,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      if (compact &&
                          !full &&
                          !s.ready &&
                          s.everReady &&
                          !s.disconnectDismissed)
                        compactDisconnectStrip(s),

                      if (showDock)
                        SizedBox(
                          height: panelHeight,
                          child: focusPath && h < 150
                              ? SingleChildScrollView(
                                  child: SizedBox(
                                    height: 150,
                                    child: dock(s, box.maxWidth),
                                  ),
                                )
                              : dock(s, box.maxWidth),
                        ),
                    ],
                  ),
                  if (showDock && s.bottom && !full)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: panelHeight - 4,
                      height: 9,
                      child: GestureDetector(
                        key: const ValueKey('dock-resize-handle'),
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: () {
                          s.height = null;
                          refresh();
                        },
                        onVerticalDragUpdate: (d) {
                          s.height = (panelHeight - d.delta.dy).clamp(
                            145,
                            maxHeight,
                          );
                          refresh();
                        },
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.resizeUpDown,
                          child: SizedBox.expand(),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

const _ansiColorCube = [0, 95, 135, 175, 215, 255];

String formatOscRgb(Color color) {
  final argb = color.toARGB32();
  String channel(int shift) =>
      ((argb >> shift) & 0xff).toRadixString(16).padLeft(2, '0');
  final r = channel(16);
  final g = channel(8);
  final b = channel(0);
  return 'rgb:$r$r/$g$g/$b$b';
}

String formatColorSchemeReport(bool dark) =>
    dark ? '\x1b[?997;1n' : '\x1b[?997;2n';

double _linearizeSrgb(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double terminalRelativeLuminance(Color color) =>
    0.2126 * _linearizeSrgb(color.r) +
    0.7152 * _linearizeSrgb(color.g) +
    0.0722 * _linearizeSrgb(color.b);

double terminalContrastRatio(Color a, Color b) {
  final la = terminalRelativeLuminance(a);
  final lb = terminalRelativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

bool terminalIsDark(TerminalTheme theme) =>
    terminalRelativeLuminance(theme.background) < 0.5;

bool isTerminalGraphicCodepoint(int code) =>
    (code >= 0x2580 && code <= 0x259F) || (code >= 0xE0B0 && code <= 0xE0D7);

Color? resolveContrastingTextColor(
  Color foreground,
  Color background, {
  double minContrast = TerminalItalicOverlayPainter.minTextContrast,
}) {
  final fg = foreground.withValues(alpha: 1.0);
  final bg = background.withValues(alpha: 1.0);
  if (terminalContrastRatio(fg, bg) >= minContrast) return null;

  final darkContrast = terminalContrastRatio(Colors.black, bg);
  final lightContrast = terminalContrastRatio(Colors.white, bg);
  final darken = darkContrast >= lightContrast;

  Color lerpRgb(Color from, Color to, double t) => Color.from(
    alpha: 1.0,
    red: from.r + (to.r - from.r) * t,
    green: from.g + (to.g - from.g) * t,
    blue: from.b + (to.b - from.b) * t,
  );

  if (darken) {
    var lo = 0.0;
    var hi = 1.0;
    for (var i = 0; i < 12; i++) {
      final mid = (lo + hi) * 0.5;
      if (terminalContrastRatio(lerpRgb(fg, Colors.black, mid), bg) >=
          minContrast) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return lerpRgb(fg, Colors.black, hi).withValues(alpha: foreground.a);
  }

  // Lighten: scale vivid dark chromatic colors uniformly first to preserve
  // saturation, while mixing near-neutral dark tones straight toward white
  // so subtle cool/warm undertones do not turn overly saturated.
  final maxC = math.max(fg.r, math.max(fg.g, fg.b));
  final minC = math.min(fg.r, math.min(fg.g, fg.b));
  final chroma = maxC - minC;
  var base = fg;
  if (maxC >= 0.15 && chroma >= 0.20 && chroma / maxC >= 0.50) {
    final maxScale = 1.0 / maxC;
    Color scaled(double s) => Color.from(
      alpha: 1.0,
      red: (fg.r * s).clamp(0.0, 1.0),
      green: (fg.g * s).clamp(0.0, 1.0),
      blue: (fg.b * s).clamp(0.0, 1.0),
    );
    final peak = scaled(maxScale);
    if (terminalContrastRatio(peak, bg) >= minContrast) {
      var lo = 1.0;
      var hi = maxScale;
      for (var i = 0; i < 12; i++) {
        final mid = (lo + hi) * 0.5;
        if (terminalContrastRatio(scaled(mid), bg) >= minContrast) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      return scaled(hi).withValues(alpha: foreground.a);
    }
    base = peak;
  }

  var lo = 0.0;
  var hi = 1.0;
  for (var i = 0; i < 12; i++) {
    final mid = (lo + hi) * 0.5;
    if (terminalContrastRatio(lerpRgb(base, Colors.white, mid), bg) >=
        minContrast) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return lerpRgb(base, Colors.white, hi).withValues(alpha: foreground.a);
}

Color resolveContrastingForeground(Color background, TerminalTheme theme) {
  const lightFallback = Color(0xffe1e5e9);
  const darkFallback = Color(0xff17191c);
  final lightContrast = terminalContrastRatio(lightFallback, background);
  final darkContrast = terminalContrastRatio(darkFallback, background);
  if (lightContrast >= darkContrast) {
    return lightContrast < 4.5 &&
            terminalContrastRatio(Colors.white, background) > lightContrast
        ? Colors.white
        : lightFallback;
  }
  return darkContrast < 4.5 &&
          terminalContrastRatio(Colors.black, background) > darkContrast
      ? Colors.black
      : darkFallback;
}

Color resolveAnsiPaletteColor(
  TerminalTheme theme,
  int index, {
  bool brightWhite15 = true,
}) {
  switch (index) {
    case 0:
      return theme.black;
    case 1:
      return theme.red;
    case 2:
      return theme.green;
    case 3:
      return theme.yellow;
    case 4:
      return theme.blue;
    case 5:
      return theme.magenta;
    case 6:
      return theme.cyan;
    case 7:
      return theme.white;
    case 8:
      return theme.brightBlack;
    case 9:
      return theme.brightRed;
    case 10:
      return theme.brightGreen;
    case 11:
      return theme.brightYellow;
    case 12:
      return theme.brightBlue;
    case 13:
      return theme.brightMagenta;
    case 14:
      return theme.brightCyan;
    case 15:
      return brightWhite15 ? theme.brightWhite : theme.white;
  }
  if (index >= 16 && index < 232) {
    final i = index - 16;
    return Color.fromARGB(
      0xFF,
      _ansiColorCube[i ~/ 36],
      _ansiColorCube[(i ~/ 6) % 6],
      _ansiColorCube[i % 6],
    );
  }
  final gray = 8 + 10 * (index.clamp(232, 255) - 232);
  return Color.fromARGB(0xFF, gray, gray, gray);
}

enum _QueryScanState {
  ground,
  esc,
  csi,
  osc,
  oscEsc,
  stringSkip,
  stringSkipEsc,
}

// Streaming VT escape scanner for modern terminal protocols that xterm 4.0
// ignores: OSC 10/11/12/4 queries, CSI ? 996 n, DECSET 2031 (color scheme),
// DECSET 1004 (focus reporting), DECSCUSR (cursor shape/blink), and DECRQM.
class TerminalQueryScanner {
  TerminalQueryScanner({
    this.onOscColorQuery,
    this.onOscPaletteQuery,
    this.onColorSchemeQuery,
    this.onColorSchemeMode,
    this.onFocusReportingMode,
    this.onCursorStyle,
    this.onDecrqmQuery,
  });

  final void Function(int code, String terminator)? onOscColorQuery;
  final void Function(int index, String terminator)? onOscPaletteQuery;
  final VoidCallback? onColorSchemeQuery;
  final void Function(bool enabled)? onColorSchemeMode;
  final void Function(bool enabled)? onFocusReportingMode;
  final void Function(int style)? onCursorStyle;
  final void Function(int mode)? onDecrqmQuery;

  static const int _maxCsiLength = 64;
  static const int _maxOscLength = 256;

  _QueryScanState _state = _QueryScanState.ground;
  final StringBuffer _buf = StringBuffer();
  bool _overflow = false;

  void _begin(_QueryScanState next) {
    _buf.clear();
    _overflow = false;
    _state = next;
  }

  void scan(String chunk) {
    for (var i = 0; i < chunk.length; i++) {
      final ch = chunk.codeUnitAt(i);
      switch (_state) {
        case _QueryScanState.ground:
          if (ch == 0x1B) _state = _QueryScanState.esc;
        case _QueryScanState.esc:
          if (ch == 0x5B) {
            _begin(_QueryScanState.csi);
          } else if (ch == 0x5D) {
            _begin(_QueryScanState.osc);
          } else if (ch == 0x50 || ch == 0x58 || ch == 0x5E || ch == 0x5F) {
            _state = _QueryScanState.stringSkip;
          } else if (ch != 0x1B) {
            _state = _QueryScanState.ground;
          }
        case _QueryScanState.stringSkip:
          if (ch == 0x1B) {
            _state = _QueryScanState.stringSkipEsc;
          } else if (ch == 0x18 || ch == 0x1A) {
            _state = _QueryScanState.ground;
          }
        case _QueryScanState.stringSkipEsc:
          if (ch == 0x5C || ch == 0x18 || ch == 0x1A) {
            _state = _QueryScanState.ground;
          } else if (ch != 0x1B) {
            _state = _QueryScanState.stringSkip;
          }
        case _QueryScanState.csi:
          if (ch == 0x1B) {
            _state = _QueryScanState.esc;
          } else if (ch == 0x18 || ch == 0x1A) {
            _state = _QueryScanState.ground;
          } else if (ch >= 0x40 && ch <= 0x7E) {
            if (!_overflow) _handleCsi(_buf.toString(), ch);
            _state = _QueryScanState.ground;
          } else if (ch >= 0x20 && ch <= 0x3F) {
            if (_buf.length < _maxCsiLength) {
              _buf.writeCharCode(ch);
            } else {
              _overflow = true;
            }
          } else if (ch >= 0x7F) {
            _state = _QueryScanState.ground;
          }
        case _QueryScanState.osc:
          if (ch == 0x07) {
            if (!_overflow) _handleOsc(_buf.toString(), '\x07');
            _state = _QueryScanState.ground;
          } else if (ch == 0x1B) {
            _state = _QueryScanState.oscEsc;
          } else if (ch == 0x18 || ch == 0x1A) {
            _state = _QueryScanState.ground;
          } else if (_buf.length < _maxOscLength) {
            _buf.writeCharCode(ch);
          } else {
            _overflow = true;
          }
        case _QueryScanState.oscEsc:
          if (ch == 0x5C) {
            if (!_overflow) _handleOsc(_buf.toString(), '\x1b\\');
            _state = _QueryScanState.ground;
          } else if (ch == 0x5B) {
            _begin(_QueryScanState.csi);
          } else if (ch == 0x5D) {
            _begin(_QueryScanState.osc);
          } else if (ch != 0x1B) {
            _state = _QueryScanState.ground;
          }
      }
    }
  }

  void _handleCsi(String body, int finalByte) {
    // DECSCUSR: CSI Ps SP q (cursor shape & blink)
    if (finalByte == 0x71 && body.endsWith(' ')) {
      final raw = body.substring(0, body.length - 1);
      final code = raw.isEmpty ? 0 : int.tryParse(raw);
      if (code != null && code >= 0 && code <= 6) {
        onCursorStyle?.call(code);
      }
      return;
    }
    if (!body.startsWith('?')) return;
    // DECRQM: CSI ? Ps $ p (query DEC private mode support)
    if (finalByte == 0x70 && body.endsWith(r'$')) {
      final mode = int.tryParse(body.substring(1, body.length - 1));
      if (mode != null) onDecrqmQuery?.call(mode);
      return;
    }
    if (finalByte != 0x6E && finalByte != 0x68 && finalByte != 0x6C) return;
    final rawParams = body.substring(1);
    if (rawParams.isEmpty) return;
    final params = <int>[];
    for (final part in rawParams.split(';')) {
      if (part.isEmpty) {
        params.add(0);
        continue;
      }
      final v = int.tryParse(part);
      if (v == null) return;
      params.add(v);
    }
    if (finalByte == 0x6E && params.length == 1 && params[0] == 996) {
      onColorSchemeQuery?.call();
    } else if (finalByte == 0x68 || finalByte == 0x6C) {
      final enabled = finalByte == 0x68;
      if (params.contains(2031)) onColorSchemeMode?.call(enabled);
      if (params.contains(1004)) onFocusReportingMode?.call(enabled);
    }
  }

  void _handleOsc(String body, String terminator) {
    final parts = body.split(';');
    if (parts.length < 2) return;
    final ps = int.tryParse(parts[0]);
    if (ps == null) return;
    if (ps >= 10 && ps <= 12) {
      for (var i = 1; i < parts.length; i++) {
        final code = ps + (i - 1);
        if (code > 12) break;
        if (parts[i] == '?') {
          onOscColorQuery?.call(code, terminator);
        }
      }
    } else if (ps == 4) {
      for (var i = 1; i + 1 < parts.length; i += 2) {
        final idx = int.tryParse(parts[i]);
        if (idx != null && idx >= 0 && idx <= 255 && parts[i + 1] == '?') {
          onOscPaletteQuery?.call(idx, terminator);
        }
      }
    }
  }
}

class TermSink implements StringSink {
  TermSink(
    this.t, {
    this.scanner,
    this.syncTimeout = const Duration(milliseconds: 100),
  });

  static const int _maxSyncBufferChars = 512 * 1024;
  static const int _maxPendingCsi = 40;

  final Terminal t;
  final TerminalQueryScanner? scanner;
  final Duration syncTimeout;

  bool _syncActive = false;
  bool get syncActive => _syncActive;
  final StringBuffer _syncBuf = StringBuffer();
  final StringBuffer _csiPending = StringBuffer();
  Timer? _syncTimer;

  void _deliver(String text) {
    if (text.isEmpty) return;
    scanner?.scan(text);
    t.write(text);
  }

  void _emitOrBuffer(String text) {
    if (text.isEmpty) return;
    if (!_syncActive) {
      _deliver(text);
      return;
    }
    _syncBuf.write(text);
    if (_syncBuf.length >= _maxSyncBufferChars) {
      flush();
    }
  }

  void _startSync() {
    _syncActive = true;
    _syncTimer?.cancel();
    _syncTimer = Timer(syncTimeout, flush);
  }

  void _endSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _syncActive = false;
    if (_syncBuf.isNotEmpty) {
      final buffered = _syncBuf.toString();
      _syncBuf.clear();
      _deliver(buffered);
    }
  }

  void flush() {
    _syncTimer?.cancel();
    _syncTimer = null;
    final hadPending = _csiPending.isNotEmpty;
    final pending = hadPending ? _csiPending.toString() : '';
    if (hadPending) _csiPending.clear();
    _syncActive = false;
    if (_syncBuf.isNotEmpty) {
      final buffered = _syncBuf.toString();
      _syncBuf.clear();
      _deliver(buffered);
    }
    if (pending.isNotEmpty) _deliver(pending);
  }

  void dispose() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _syncBuf.clear();
    _csiPending.clear();
    _syncActive = false;
  }

  void _handleCompletePrivateCsi(String seq, bool set) {
    final paramsStr = seq.substring(3, seq.length - 1);
    final parts = paramsStr.split(';');
    if (!parts.contains('2026')) {
      _emitOrBuffer(seq);
      return;
    }
    final remaining = parts.where((p) => p != '2026').toList();
    if (remaining.isNotEmpty) {
      final tail = set ? 'h' : 'l';
      _emitOrBuffer('\x1b[?${remaining.join(';')}$tail');
    }
    if (set) {
      _startSync();
    } else {
      _endSync();
    }
  }

  @override
  void write(Object? data) {
    final text = '$data';
    if (text.isEmpty) return;
    var i = 0;
    final len = text.length;
    while (i < len) {
      if (_csiPending.isEmpty) {
        final esc = text.indexOf('\x1b', i);
        if (esc < 0) {
          _emitOrBuffer(text.substring(i));
          break;
        }
        if (esc > i) {
          _emitOrBuffer(text.substring(i, esc));
        }
        _csiPending.writeCharCode(0x1B);
        i = esc + 1;
        continue;
      }
      final ch = text.codeUnitAt(i);
      final pLen = _csiPending.length;
      if (pLen == 1) {
        if (ch == 0x5B) {
          _csiPending.writeCharCode(ch);
          i++;
          continue;
        }
      } else if (pLen == 2) {
        if (ch == 0x3F) {
          _csiPending.writeCharCode(ch);
          i++;
          continue;
        }
      } else if (pLen < _maxPendingCsi) {
        if ((ch >= 0x30 && ch <= 0x39) || ch == 0x3B) {
          _csiPending.writeCharCode(ch);
          i++;
          continue;
        }
        if (pLen > 3 && (ch == 0x68 || ch == 0x6C)) {
          _csiPending.writeCharCode(ch);
          final seq = _csiPending.toString();
          _csiPending.clear();
          _handleCompletePrivateCsi(seq, ch == 0x68);
          i++;
          continue;
        }
      }
      final pending = _csiPending.toString();
      _csiPending.clear();
      _emitOrBuffer(pending);
      if (ch == 0x1B) {
        _csiPending.writeCharCode(0x1B);
      } else {
        _emitOrBuffer(String.fromCharCode(ch));
      }
      i++;
    }
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));
  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));
  @override
  void writeln([Object? obj = '']) => write('$obj\n');
}

// Match the regular and bold variable-font axes of the 0.4 terminal, add
// platform CJK fallback, and avoid Flutter/Skia Windows DirectWrite double-skew
// on italic cells (DirectWrite oblique ~20° + SkParagraph fakeItalic ~14° ≈ 31°).
class DeskTerminalStyle extends TerminalStyle {
  DeskTerminalStyle({
    required super.fontFamily,
    required super.fontSize,
    required super.height,
    bool? customItalic,
    List<String>? fontFamilyFallback,
  }) : customItalic = customItalic ?? Platform.isWindows,
       super(fontFamilyFallback: fontFamilyFallback ?? defaultFallback());

  final bool customItalic;

  static List<String> defaultFallback() => [
    if (Platform.isWindows) 'Microsoft YaHei UI',
    if (Platform.isWindows) 'Microsoft YaHei',
    if (!Platform.isWindows) 'Noto Sans SC',
    'Menlo',
    'Monaco',
    'Consolas',
    'Liberation Mono',
    'Courier New',
    'Noto Sans Mono CJK SC',
    'Noto Sans Mono CJK TC',
    'Noto Sans Mono CJK KR',
    'Noto Sans Mono CJK JP',
    'Noto Sans Mono CJK HK',
    'Noto Color Emoji',
    'Noto Sans Symbols',
    'monospace',
    'sans-serif',
  ];

  TextStyle _uprightStyle({
    Color? color,
    Color? backgroundColor,
    bool bold = false,
    bool underline = false,
  }) => super
      .toTextStyle(
        color: color,
        backgroundColor: backgroundColor,
        bold: bold,
        italic: false,
        underline: underline,
      )
      .copyWith(
        fontWeight: bold ? const FontWeight(650) : const FontWeight(450),
        letterSpacing: 0,
        fontVariations: [FontVariation.weight(bold ? 650 : 450)],
      );

  @override
  TextStyle toTextStyle({
    Color? color,
    Color? backgroundColor,
    bool bold = false,
    bool italic = false,
    bool underline = false,
  }) {
    if (italic && customItalic) {
      // Reserve exact cell layout in TerminalView while TerminalItalicOverlayPainter
      // draws the italic glyphs with a single clean ~10° skew.
      return _uprightStyle(
        color: Colors.transparent,
        backgroundColor: backgroundColor,
        bold: bold,
        underline: false,
      );
    }
    return super
        .toTextStyle(
          color: color,
          backgroundColor: backgroundColor,
          bold: bold,
          italic: italic,
          underline: underline,
        )
        .copyWith(
          fontWeight: bold ? const FontWeight(650) : const FontWeight(450),
          letterSpacing: 0,
          fontVariations: [FontVariation.weight(bold ? 650 : 450)],
        );
  }

  TextStyle toItalicOverlayStyle({
    Color? color,
    bool bold = false,
    bool underline = false,
  }) => _uprightStyle(color: color, bold: bold, underline: underline);

  TextStyle toOverlayStyle({
    Color? color,
    bool bold = false,
    bool italic = false,
    bool underline = false,
  }) => italic && !customItalic
      ? super
            .toTextStyle(
              color: color,
              bold: bold,
              italic: true,
              underline: underline,
            )
            .copyWith(
              fontWeight: bold ? const FontWeight(650) : const FontWeight(450),
              letterSpacing: 0,
              fontVariations: [FontVariation.weight(bold ? 650 : 450)],
            )
      : _uprightStyle(color: color, bold: bold, underline: underline);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeskTerminalStyle &&
          fontFamily == other.fontFamily &&
          fontSize == other.fontSize &&
          height == other.height &&
          customItalic == other.customItalic;

  @override
  int get hashCode => Object.hash(fontFamily, fontSize, height, customItalic);
}

// Distribute sub-row leftover height evenly between top and bottom padding
// while keeping a safety slack so RenderTerminal never loses an integer row.
EdgeInsets balancedTerminalPadding({
  required double viewportHeight,
  required double cellHeight,
  required EdgeInsets base,
  double mediaVertical = 0,
}) {
  if (cellHeight <= 0) return base;
  final usable = viewportHeight - base.vertical - mediaVertical;
  if (usable < cellHeight) return base;
  final rows = usable ~/ cellHeight;
  final remainder = usable - rows * cellHeight;
  final extra = math.max(0.0, remainder - 0.5);
  if (extra <= 0) return base;
  final extraTop = ((base.bottom + remainder - base.top) / 2)
      .floorToDouble()
      .clamp(0.0, extra);
  final extraBottom = (extra - extraTop).floorToDouble().clamp(0.0, extra);
  return EdgeInsets.fromLTRB(
    base.left,
    base.top + extraTop,
    base.right,
    base.bottom + extraBottom,
  );
}

class TerminalItalicCache {
  DeskTerminalStyle? _style;
  TextScaler? _scaler;
  double? _cellHeight;
  final Map<int, Paragraph> _cache = {};
  final Map<(int, int), Color?> _contrastCache = {};

  Color? contrastColor(Color foreground, Color background) {
    final key = (foreground.toARGB32(), background.toARGB32());
    if (_contrastCache.containsKey(key)) return _contrastCache[key];
    if (_contrastCache.length >= 512) _contrastCache.clear();
    final rescued = resolveContrastingTextColor(foreground, background);
    _contrastCache[key] = rescued;
    return rescued;
  }

  double cellHeight(DeskTerminalStyle style, TextScaler textScaler) {
    if (_style != style || _scaler != textScaler) {
      clear();
      _style = style;
      _scaler = textScaler;
    }
    final existing = _cellHeight;
    if (existing != null) return existing;
    final textStyle = style.toTextStyle();
    final builder = ParagraphBuilder(textStyle.getParagraphStyle());
    builder.pushStyle(textStyle.getTextStyle(textScaler: textScaler));
    builder.addText('mmmmmmmmmm');
    final paragraph = builder.build();
    paragraph.layout(const ParagraphConstraints(width: double.infinity));
    final height = paragraph.height;
    paragraph.dispose();
    _cellHeight = height;
    return height;
  }

  Paragraph layout(
    int key,
    String char,
    DeskTerminalStyle style,
    Color color,
    bool bold,
    bool underline,
    TextScaler textScaler, {
    bool italic = false,
  }) {
    if (_style != style || _scaler != textScaler) {
      clear();
      _style = style;
      _scaler = textScaler;
    }
    final existing = _cache[key];
    if (existing != null) return existing;
    if (_cache.length >= 2048) clear();
    final textStyle = style.toOverlayStyle(
      color: color,
      bold: bold,
      italic: italic,
      underline: underline,
    );
    final builder = ParagraphBuilder(textStyle.getParagraphStyle());
    builder.pushStyle(textStyle.getTextStyle(textScaler: textScaler));
    builder.addText(char);
    final paragraph = builder.build();
    paragraph.layout(const ParagraphConstraints(width: double.infinity));
    _cache[key] = paragraph;
    return paragraph;
  }

  void clear() {
    for (final p in _cache.values) {
      p.dispose();
    }
    _cache.clear();
    _contrastCache.clear();
    _cellHeight = null;
  }
}

class TerminalItalicOverlayPainter extends CustomPainter {
  TerminalItalicOverlayPainter({
    required this.terminal,
    required this.terminalKey,
    required this.theme,
    required this.style,
    required this.textScaler,
    required this.cache,
    required super.repaint,
    this.controller,
    this.focusNode,
    this.hoveredLink,
    this.cursorType = TerminalCursorType.block,
    this.searchMatches = const [],
    this.activeSearchIndex = -1,
  });

  // Matches standard optical italic angle (~10.2°) for both CJK and Latin.
  static const double skewX = -0.18;
  static const double minDefaultFgContrast = 2.5;
  static const double minTextContrast = 4.0;
  static const double minCursorContrast = 2.2;

  final Terminal terminal;
  final GlobalKey<TerminalViewState> terminalKey;
  final TerminalTheme theme;
  final DeskTerminalStyle style;
  final TextScaler textScaler;
  final TerminalItalicCache cache;
  final TerminalController? controller;
  final FocusNode? focusNode;
  final ValueListenable<TerminalLinkMatch?>? hoveredLink;
  final TerminalCursorType cursorType;
  final List<TerminalSearchMatch> searchMatches;
  final int activeSearchIndex;

  Color _resolveColor(int cellColor, Color fallback) {
    final type = cellColor & CellColor.typeMask;
    final value = cellColor & CellColor.valueMask;
    switch (type) {
      case CellColor.normal:
        return fallback;
      case CellColor.named:
      case CellColor.palette:
        return resolveAnsiPaletteColor(theme, value, brightWhite15: false);
      case CellColor.rgb:
      default:
        return Color(value | 0xFF000000);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final viewState = terminalKey.currentState;
    if (viewState == null) return;
    final render = viewState.renderTerminal;
    if (!render.hasSize) return;
    final cellSize = render.cellSize;
    if (cellSize.width <= 0 || cellSize.height <= 0) return;
    final lines = terminal.buffer.lines;
    if (lines.length == 0) return;

    final origin = render.getOffset(const CellOffset(0, 0));
    final firstLine = ((-origin.dy) ~/ cellSize.height).clamp(
      0,
      lines.length - 1,
    );
    final lastLine = ((-origin.dy + size.height) ~/ cellSize.height).clamp(
      0,
      lines.length - 1,
    );
    final cellData = CellData.empty();
    final cellWidth = cellSize.width;
    final cellHeight = cellSize.height;
    final baselineShift = cellHeight * 0.82;
    final selection = controller?.selection?.normalized;
    final cursorRow = terminal.buffer.absoluteCursorY;
    final cursorCol = terminal.buffer.cursorX;
    var cursorCellRepainted = false;

    for (var row = firstLine; row <= lastLine; row++) {
      final line = lines[row];
      final lineY = (row * cellHeight + origin.dy).truncateToDouble();
      final pivotY = lineY + baselineShift;
      for (var col = 0; col < line.length; col++) {
        line.getCellData(col, cellData);
        final charWidth = cellData.content >> CellContent.widthShift;
        final widthScale = charWidth == 2 ? 2 : 1;
        final flags = cellData.flags;
        final invisible = (flags & CellFlags.invisible) != 0;
        final charCode = cellData.content & CellContent.codepointMask;
        if (!invisible && charCode != 0) {
          final italic = (flags & CellFlags.italic) != 0;
          final underline = (flags & CellFlags.underline) != 0;
          final inverse = (flags & CellFlags.inverse) != 0;
          final customItalicCell = style.customItalic && italic;
          Color? rescuedBg;
          Color? rescuedFg;
          final hasVisibleGlyph =
              charCode > 0x20 || (charCode == 0x20 && underline);
          if (hasVisibleGlyph && !isTerminalGraphicCodepoint(charCode)) {
            final fgCell = inverse ? cellData.background : cellData.foreground;
            final bgCell = inverse ? cellData.foreground : cellData.background;
            final fgIsNormal = (fgCell & CellColor.typeMask) == CellColor.normal;
            final bgIsNormal = (bgCell & CellColor.typeMask) == CellColor.normal;
            final fgColor = _resolveColor(
              fgCell,
              inverse ? theme.background : theme.foreground,
            );
            final bgColor = _resolveColor(
              bgCell,
              inverse ? theme.foreground : theme.background,
            );
            final explicitIdentical =
                !fgIsNormal && !bgIsNormal && fgColor == bgColor;
            if (!explicitIdentical) {
              if (!inverse && fgIsNormal && !bgIsNormal) {
                if (terminalContrastRatio(fgColor, bgColor) < minTextContrast) {
                  rescuedBg = bgColor;
                  rescuedFg = resolveContrastingForeground(bgColor, theme);
                }
              } else {
                final adjusted = cache.contrastColor(fgColor, bgColor);
                if (adjusted != null) {
                  rescuedBg = bgColor;
                  rescuedFg = adjusted;
                }
              }
            }
          }
          if (customItalicCell || rescuedFg != null) {
            var color =
                rescuedFg ??
                (inverse
                    ? _resolveColor(cellData.background, theme.background)
                    : _resolveColor(cellData.foreground, theme.foreground));
            if ((flags & CellFlags.faint) != 0) {
              color = color.withValues(alpha: color.a * 0.5);
            }
            final bold = (flags & CellFlags.bold) != 0;
            final renderedCode = underline && charCode == 0x20
                ? 0xA0
                : charCode;
            final nativeItalic = italic && !style.customItalic;
            final key = Object.hash(
              renderedCode,
              color.toARGB32(),
              bold,
              underline,
              nativeItalic,
            );
            final paragraph = cache.layout(
              key,
              String.fromCharCode(renderedCode),
              style,
              color,
              bold,
              underline,
              textScaler,
              italic: nativeItalic,
            );
            final x = origin.dx + col * cellWidth;
            if (rescuedBg != null && !customItalicCell) {
              final cellRect = Rect.fromLTWH(
                x,
                lineY,
                cellWidth * widthScale,
                cellHeight,
              );
              canvas.drawRect(cellRect, Paint()..color = rescuedBg);
              canvas.drawParagraph(paragraph, Offset(x, lineY));
              final selected =
                  selection != null &&
                  (selection.contains(CellOffset(col, row)) ||
                      (widthScale == 2 &&
                          selection.contains(CellOffset(col + 1, row))));
              if (selected) {
                canvas.drawRect(cellRect, Paint()..color = theme.selection);
              }
              if (row == cursorRow &&
                  cursorCol >= col &&
                  cursorCol < col + widthScale) {
                cursorCellRepainted = true;
              }
            } else {
              canvas.save();
              canvas.translate(x, pivotY);
              canvas.skew(skewX, 0);
              canvas.translate(0, -baselineShift);
              canvas.drawParagraph(paragraph, Offset.zero);
              canvas.restore();
            }
          }
        }
        if (charWidth == 2) col++;
      }
    }

    if (searchMatches.isNotEmpty) {
      for (var i = 0; i < searchMatches.length; i++) {
        final activeHit = i == activeSearchIndex;
        final base = activeHit
            ? theme.searchHitBackgroundCurrent
            : theme.searchHitBackground;
        final fill = Paint()
          ..color = base.withValues(alpha: activeHit ? 0.42 : 0.24);
        final border = activeHit
            ? (Paint()
                ..color = base.withValues(alpha: 0.9)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.4)
            : null;
        for (final seg in searchMatches[i].segments) {
          if (seg.row < firstLine || seg.row > lastLine) continue;
          final segY = (seg.row * cellHeight + origin.dy).truncateToDouble();
          final left = origin.dx + seg.startCol * cellWidth;
          final width = (seg.endCol - seg.startCol) * cellWidth;
          if (width <= 0) continue;
          final rrect = RRect.fromRectAndRadius(
            Rect.fromLTWH(left, segY, width, cellHeight),
            const Radius.circular(2),
          );
          canvas.drawRRect(rrect, fill);
          if (border != null) canvas.drawRRect(rrect, border);
        }
      }
    }

    final hovered = hoveredLink?.value;
    if (hovered != null) {
      for (final seg in hovered.segments) {
        if (seg.row < firstLine || seg.row > lastLine) continue;
        final line = lines[seg.row];
        Color accent = theme.blue;
        for (var col = seg.startCol;
            col < seg.endCol && col < line.length;
            col++) {
          line.getCellData(col, cellData);
          final code = cellData.content & CellContent.codepointMask;
          if (code > 0x20) {
            if ((cellData.foreground & CellColor.typeMask) != CellColor.normal) {
              final raw = _resolveColor(cellData.foreground, theme.blue);
              final linkBg = _resolveColor(
                cellData.background,
                theme.background,
              );
              accent = cache.contrastColor(raw, linkBg) ?? raw;
            }
            break;
          }
        }
        final lineY = (seg.row * cellHeight + origin.dy).truncateToDouble();
        final left = origin.dx + seg.startCol * cellWidth;
        final width = (seg.endCol - seg.startCol) * cellWidth;
        if (width <= 0) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, lineY, width, cellHeight),
            const Radius.circular(2),
          ),
          Paint()..color = accent.withValues(alpha: 0.14),
        );
        final underlineY = lineY + cellHeight - 1.5;
        canvas.drawLine(
          Offset(left, underlineY),
          Offset(left + width, underlineY),
          Paint()
            ..color = accent.withValues(alpha: 0.92)
            ..strokeWidth = 1.25,
        );
      }
    }

    if (terminal.cursorVisibleMode &&
        theme.cursor.a > 0 &&
        cursorRow >= firstLine &&
        cursorRow <= lastLine &&
        cursorCol >= 0 &&
        cursorCol < terminal.viewWidth) {
      final cursorLine = lines[cursorRow];
      var cursorBg = theme.background;
      var hasExplicitBg = false;
      if (cursorCol < cursorLine.length) {
        cursorLine.getCellData(cursorCol, cellData);
        final isInverse = (cellData.flags & CellFlags.inverse) != 0;
        cursorBg = isInverse
            ? _resolveColor(cellData.foreground, theme.foreground)
            : _resolveColor(cellData.background, theme.background);
        hasExplicitBg =
            isInverse ||
            (cellData.background & CellColor.typeMask) != CellColor.normal;
      }
      final cursorOpaque = theme.cursor.withValues(alpha: 1.0);
      final lowCursorContrast =
          hasExplicitBg &&
          terminalContrastRatio(cursorOpaque, cursorBg) < minCursorContrast;
      final isNonBlock = cursorType != TerminalCursorType.block;
      if (isNonBlock || cursorCellRepainted || lowCursorContrast) {
        final cursorOrigin = Offset(
          origin.dx + cursorCol * cellWidth,
          (cursorRow * cellHeight + origin.dy).truncateToDouble(),
        );
        final focused = focusNode?.hasFocus ?? true;
        if (cursorType == TerminalCursorType.block) {
          final blockColor = lowCursorContrast
              ? resolveContrastingForeground(cursorBg, theme).withValues(
                  alpha: theme.cursor.a > 0 ? theme.cursor.a : 0.45,
                )
              : theme.cursor;
          final paint = Paint()
            ..color = blockColor
            ..strokeWidth = 1
            ..style = focused ? PaintingStyle.fill : PaintingStyle.stroke;
          canvas.drawRect(cursorOrigin & cellSize, paint);
        } else {
          final barBase = lowCursorContrast
              ? resolveContrastingForeground(cursorBg, theme)
              : cursorOpaque;
          final paint = Paint()
            ..color = barBase.withValues(alpha: focused ? 0.95 : 0.45)
            ..style = PaintingStyle.fill;
          if (cursorType == TerminalCursorType.verticalBar) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  cursorOrigin.dx,
                  cursorOrigin.dy + 1,
                  2.0,
                  math.max(2.0, cellHeight - 2),
                ),
                const Radius.circular(0.8),
              ),
              paint,
            );
          } else {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  cursorOrigin.dx,
                  cursorOrigin.dy + cellHeight - 2.4,
                  cellWidth,
                  2.2,
                ),
                const Radius.circular(0.8),
              ),
              paint,
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant TerminalItalicOverlayPainter oldDelegate) =>
      terminal != oldDelegate.terminal ||
      style != oldDelegate.style ||
      textScaler != oldDelegate.textScaler ||
      controller != oldDelegate.controller ||
      focusNode != oldDelegate.focusNode ||
      hoveredLink != oldDelegate.hoveredLink ||
      cursorType != oldDelegate.cursorType ||
      searchMatches != oldDelegate.searchMatches ||
      activeSearchIndex != oldDelegate.activeSearchIndex ||
      theme.foreground != oldDelegate.theme.foreground ||
      theme.background != oldDelegate.theme.background ||
      theme.cursor != oldDelegate.theme.cursor ||
      theme.selection != oldDelegate.theme.selection ||
      theme.black != oldDelegate.theme.black ||
      theme.white != oldDelegate.theme.white ||
      theme.red != oldDelegate.theme.red ||
      theme.green != oldDelegate.theme.green ||
      theme.yellow != oldDelegate.theme.yellow ||
      theme.blue != oldDelegate.theme.blue ||
      theme.magenta != oldDelegate.theme.magenta ||
      theme.cyan != oldDelegate.theme.cyan ||
      theme.brightBlack != oldDelegate.theme.brightBlack ||
      theme.brightRed != oldDelegate.theme.brightRed ||
      theme.brightGreen != oldDelegate.theme.brightGreen ||
      theme.brightYellow != oldDelegate.theme.brightYellow ||
      theme.brightBlue != oldDelegate.theme.brightBlue ||
      theme.brightMagenta != oldDelegate.theme.brightMagenta ||
      theme.brightCyan != oldDelegate.theme.brightCyan ||
      theme.brightWhite != oldDelegate.theme.brightWhite;
}
