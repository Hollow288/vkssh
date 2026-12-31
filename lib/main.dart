import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui'
    show
        AppExitResponse,
        Paragraph,
        ParagraphBuilder,
        ParagraphConstraints,
        PlatformDispatcher,
        SemanticsRole;
import 'dart:ui' as ui_image show ImageDescriptor, ImmutableBuffer, Image;
import 'dart:ui' as ui_gfx show Gradient, PictureRecorder;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, defaultTargetPlatform;
import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        PointerDeviceKind,
        PointerScrollEvent,
        kDoubleTapTimeout,
        kPrimaryButton;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:xterm/xterm.dart';
import 'package:path/path.dart' as paths;
import 'engine.dart';
import 'system_proxy.dart';

part 'library.dart';
part 'snippets.dart';
part 'transfer.dart';
part 'transfer_pane.dart';
part 'preview.dart';
part 'terminal_links.dart';
part 'workspace.dart';
part 'chrome.dart';
part 'app_menu.dart';
part 'metrics.dart';
part 'dock.dart';
part 'path_bar.dart';
part 'settings.dart';
part 'shortcuts.dart';
part 'sync.dart';
part 'update.dart';
part 'palette.dart';
part 'os_icons.dart';
part 'winter.dart';

typedef L = LucideIcons;
const mono = 'JetBrains Mono';
const navNames = ['主机', '代理', '快捷指令', '外观与字体', '账户与同步', '已知主机', '实验性', '通用', '快捷键'];
const navIcons = [
  L.server,
  L.route,
  L.squareTerminal,
  L.palette,
  L.cloud,
  L.shieldCheck,
  L.flaskConical,
  L.settings,
  L.keyboard,
];
const settingsNavOrder = [7, 3, 8, 4, 5, 6];
const scrollbackOptions = <String, String>{
  '5000': '5,000 行',
  '10000': '10,000 行',
  '20000': '20,000 行',
  '50000': '50,000 行',
};
const cursorShapeOptions = <String, String>{
  'block': '块状',
  'bar': '竖线',
  'underline': '下划线',
};
const double minTerminalFontSize = 10;
const double maxTerminalFontSize = 26;
const collections = ['hosts', 'proxies', 'items'];
const gap = SizedBox(width: 8, height: 8);
const radius = BorderRadius.all(Radius.circular(6));
String uid() => List.generate(
  16,
  (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
J blank(String name) => {
  'name': name,
  'hosts': [],
  'proxies': [],
  'items': <J>[
    {'name': '系统检查', 'id': 'sys', 'dir': true, 'parent': ''},
    for (final x in [
      ('磁盘使用情况', 'df -h', 'sys'),
      ('负载与运行时间', 'uptime', 'sys'),
      ('当前目录', 'pwd', ''),
    ])
      {'name': x.$1, 'cmd': x.$2, 'parent': x.$3, 'id': uid()},
  ],
  'known': <String, dynamic>{},
  'sync': <String, dynamic>{},
};
// Flutter 3.50+ on Windows rejects TextInput.setClient when viewId is null,
// which breaks xterm's CustomTextEdit for CJK IME composition and commits.
// Patch missing viewId and forward caret rects to TextInput.setMarkedTextRect
// so native IME candidate windows track the terminal cursor cleanly.
class WindowsTextInputMessenger extends BinaryMessenger {
  WindowsTextInputMessenger(this._inner, {int Function()? resolveViewId})
    : _resolveViewId = resolveViewId ?? _defaultWindowsViewId;

  final BinaryMessenger _inner;
  final int Function() _resolveViewId;
  int? _patchedClient;
  static const _codec = JSONMethodCodec();

  static int _defaultWindowsViewId() =>
      PlatformDispatcher.instance.implicitView?.viewId ??
      PlatformDispatcher.instance.views.firstOrNull?.viewId ??
      0;

  @override
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) =>
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _inner.setMessageHandler(channel, handler);

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel != SystemChannels.textInput.name || message == null) {
      return _inner.send(channel, message);
    }
    MethodCall call;
    try {
      call = _codec.decodeMethodCall(message);
    } catch (_) {
      return _inner.send(channel, message);
    }
    switch (call.method) {
      case 'TextInput.setClient':
        final args = call.arguments;
        if (args is List && args.length >= 2 && args[1] is Map) {
          final config = Map<String, dynamic>.from(args[1] as Map);
          if (config['viewId'] == null) {
            config['viewId'] = _resolveViewId();
            _patchedClient = args[0] is int ? args[0] as int : null;
            final next = List<dynamic>.from(args)..[1] = config;
            return _inner.send(
              channel,
              _codec.encodeMethodCall(MethodCall(call.method, next)),
            );
          }
          _patchedClient = null;
        }
        return _inner.send(channel, message);
      case 'TextInput.clearClient':
        _patchedClient = null;
        return _inner.send(channel, message);
      case 'TextInput.setEditableSizeAndTransform':
        if (_patchedClient != null && call.arguments is Map) {
          final map = Map<String, dynamic>.from(call.arguments as Map);
          final w = (map['width'] as num?)?.toDouble() ?? 1.0;
          final h = (map['height'] as num?)?.toDouble() ?? 1.0;
          map['width'] = w.isFinite && w >= 1.0 ? w : 1.0;
          map['height'] = h.isFinite && h >= 1.0 ? h : 1.0;
          return _inner.send(
            channel,
            _codec.encodeMethodCall(MethodCall(call.method, map)),
          );
        }
        return _inner.send(channel, message);
      case 'TextInput.setCaretRect':
        if (_patchedClient != null && call.arguments is Map) {
          final map = Map<String, dynamic>.from(call.arguments as Map);
          final x = (map['x'] as num?)?.toDouble();
          final y = (map['y'] as num?)?.toDouble();
          final w = (map['width'] as num?)?.toDouble();
          final h = (map['height'] as num?)?.toDouble();
          if (x != null &&
              y != null &&
              w != null &&
              h != null &&
              x.isFinite &&
              y.isFinite &&
              w.isFinite &&
              h.isFinite &&
              w >= 0 &&
              h >= 0) {
            unawaited(
              _inner.send(
                channel,
                _codec.encodeMethodCall(
                  MethodCall('TextInput.setMarkedTextRect', {
                    'x': x,
                    'y': y,
                    'width': w,
                    'height': h,
                  }),
                ),
              ),
            );
          }
        }
        return _inner.send(channel, message);
      default:
        return _inner.send(channel, message);
    }
  }
}

class DeskBinding extends WidgetsFlutterBinding {
  static bool _ready = false;
  static WidgetsBinding ensureInitialized() {
    if (!_ready) {
      _ready = true;
      DeskBinding();
    }
    return WidgetsBinding.instance;
  }

  @override
  BinaryMessenger createBinaryMessenger() {
    final base = super.createBinaryMessenger();
    if (!Platform.isWindows) return base;
    return WindowsTextInputMessenger(base);
  }
}

class _HoverValue<T> implements WidgetStateProperty<T> {
  const _HoverValue(this.normal, this.active);
  final T normal;
  final T active;

  @override
  T resolve(Set<WidgetState> states) =>
      states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.dragged)
      ? active
      : normal;

  @override
  bool operator ==(Object other) =>
      other is _HoverValue<T> &&
      other.normal == normal &&
      other.active == active;

  @override
  int get hashCode => Object.hash(normal, active);
}

void main() {
  DeskBinding.ensureInitialized();
  if (Platform.isWindows) {
    HttpOverrides.global = SystemProxyHttpOverrides();
  }
  runApp(const DeskApp());
}

class DeskApp extends StatelessWidget {
  const DeskApp({super.key, this.seed, this.engine});
  final Engine? engine;
  final J? seed;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'vkssh',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorSchemeSeed: const Color(0xff5256db),
      scaffoldBackgroundColor: const Color(0xfff7f8fc),
      fontFamily: 'Inter',
      fontFamilyFallback: [
        if (!Platform.isWindows) 'Noto Sans SC',
        if (Platform.isWindows) 'Microsoft YaHei UI',
        'sans-serif',
      ],
    ),
    home: Desk(seed: seed, engine: engine),
  );
}

class Desk extends StatefulWidget {
  const Desk({super.key, this.seed, this.engine});
  final Engine? engine;
  final J? seed;
  @override
  State<Desk> createState() => _Desk();
}

class _Desk extends State<Desk> with SingleTickerProviderStateMixin {
  late final Engine core = widget.engine ?? Engine();
  J data = {};
  bool loaded = false;
  String? failure;
  List get people => data['people'];
  J get selectedProfile => people[data['user'] ?? 0];
  // A remembered cloud profile stays locked until this login is verified.
  J get p {
    if (cloud.online && cloud.temporary && cloud.temporaryProfile != null) {
      return cloud.temporaryProfile!;
    }
    return !cloud.online && data['localUser'] != null
        ? people[data['localUser']]
        : selectedProfile;
  }
  J get ui => data['ui'];
  String get themeId {
    final id = ui['theme'] as String? ?? defaultThemeId;
    if (id == 'custom' && ui['custom'] is J) return 'custom';
    return builtinThemeById(id)?.id ?? defaultThemeId;
  }

  J get palette => themeId == 'custom'
      ? ui['custom'] as J
      : builtinThemeById(themeId)?.palette ?? const {};
  bool get dark => (palette['base'] ?? builtinThemeById(themeId)?.base) != 'light';
  Color get bg =>
      tone('paper', dark ? const Color(0xff111315) : const Color(0xfff5f8f9));
  Color get surface =>
      tone('surface', dark ? const Color(0xff1b1d21) : const Color(0xfff1f5f6));
  Color get rail =>
      tone('sidebg', dark ? const Color(0xff16181b) : const Color(0xfff3f7f8));
  Color get topBg =>
      tone('barbg', dark ? const Color(0xff202226) : const Color(0xffd7e1e5));
  Color get ink =>
      tone('ink', dark ? const Color(0xffe1e5e9) : const Color(0xff243643));
  Color get muted =>
      tone('muted', dark ? const Color(0xffa5adb7) : const Color(0xff536775));
  Color get green =>
      tone('green', dark ? const Color(0xff60d9b2) : const Color(0xff007964));
  Color get blue =>
      tone('blue', dark ? const Color(0xff7eb0ff) : const Color(0xff3979cb));
  Color get line =>
      tone('line', dark ? const Color(0xff2d3136) : const Color(0xffd6e0e4));
  Color get black => tone(
    'terminal',
    dark ? const Color(0xff0b0c0e) : const Color(0xffe7eef1),
  );
  Color get red =>
      tone('error', dark ? const Color(0xffff9184) : const Color(0xffae302e));
  Color get inputFill =>
      tone('input', dark ? const Color(0xff111315) : Colors.white);
  Color get activeBg => green.withValues(alpha: .11);
  String get font => ui['font'] ?? mono;
  double get defaultFontSize => compact ? 13 : 14;
  double get size => (ui['size'] ?? defaultFontSize).toDouble();
  int get scrollbackLines {
    final raw = ui['scrollback'];
    final parsed = raw is int
        ? raw
        : raw is num
        ? raw.toInt()
        : raw is String
        ? int.tryParse(raw)
        : null;
    if (parsed == null) return 10000;
    return parsed.clamp(1000, 100000);
  }
  bool get pasteConfirmEnabled => ui['pasteConfirm'] != false;
  String get cursorShapeId {
    final raw = ui['cursorShape'];
    return raw is String && cursorShapeOptions.containsKey(raw) ? raw : 'block';
  }
  TerminalCursorType get defaultCursorShape => switch (cursorShapeId) {
    'bar' => TerminalCursorType.verticalBar,
    'underline' => TerminalCursorType.underline,
    _ => TerminalCursorType.block,
  };
  bool get defaultCursorBlink => ui['cursorBlink'] == true;
  bool get supportsLaunchAtLogin => Platform.isWindows && core.desktopWindow;
  bool? launchAtLogin;
  bool launchAtLoginBusy = false;
  bool get supportsOutsideWinter => Platform.isWindows && core.desktopWindow;
  WinterConfig get winter =>
      WinterConfig.fromUi(ui, supportsOutside: supportsOutsideWinter);
  void updateWinter(WinterConfig next) {
    ui['winter'] = next.toJson();
    save();
  }
  String get defaultDownloadDir => core.defaultDownloadDirectory();
  String get customDownloadDir => (ui['downloadDir'] as String?)?.trim() ?? '';
  String get downloadDir =>
      customDownloadDir.isNotEmpty ? customDownloadDir : defaultDownloadDir;
  void setDownloadDir(String? dir) {
    final trimmed = dir?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == defaultDownloadDir) {
      ui.remove('downloadDir');
    } else {
      ui['downloadDir'] = trimmed;
    }
    save();
  }
  bool compact = false, wide = false, maximized = false;
  double get editorWidth => MediaQuery.sizeOf(context).width >= 1450
      ? 370
      : wide
      ? 336
      : 307;
  int page = 0, sessionId = 0;
  bool listing = false, advanced = false;
  String group = '', folder = '', query = '';
  J? draft;
  int draftNo = 0;
  Widget? _closingEditor;
  late final AnimationController editorAnim;
  late final CurvedAnimation editorCurve;
  double get currentEditorWidth =>
      !compact ? editorWidth * editorCurve.value : 0.0;
  final terminals = <Session>[];
  Session? transfer;
  Session? leftTransfer;
  Iterable<Session> get sessions => [...terminals, ?transfer, ?leftTransfer];
  bool get hasSessions =>
      terminals.isNotEmpty ||
      transfer?.host.isNotEmpty == true ||
      leftTransfer?.host.isNotEmpty == true;
  final advancedKey = GlobalKey();
  final leftPaneKey = GlobalKey();
  final rightPaneKey = GlobalKey();
  final dockPaneKey = GlobalKey();
  String? externalDropTarget;
  bool draggingOut = false;
  bool dragOutHandedOff = false;
  Offset? dragOutOrigin;
  Offset? dragOutPointer;
  int dragOutSerial = 0;
  final Map<int, ({String source, Map<String, TransferJob> jobs})> dragOutRuns =
      {};
  MenuController? openMenu;
  OverlayEntry? entryMenuOverlay;
  Completer<String?>? entryMenuCompleter;
  bool exiting = false;
  AppLifecycleListener? exitListener;
  final tabScroll = ScrollController();

  Session? active, editOrigin;
  bool? _lastTerminalDark;
  bool windowFocused = true;
  String? recordingShortcutId;
  String? shortcutError;
  String? fontZoomHud;
  Timer? fontZoomHudTimer;
  final cloud = SyncState();
  final updates = UpdateState();
  J creds = {}, fileDraft = {};
  @override
  void initState() {
    super.initState();
    editorAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 180),
    );
    editorCurve = CurvedAnimation(
      parent: editorAnim,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    editorAnim.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && draft == null) {
        _closingEditor = null;
        refresh();
      }
    });
    FocusManager.instance.addEarlyKeyEventHandler(menuShortcut);
    HardwareKeyboard.instance.addHandler(terminalModifierChanged);
    exitListener = AppLifecycleListener(
      onExitRequested: core.desktopWindow
          ? () async {
              if (!loaded) return AppExitResponse.exit;
              return await prepareExit()
                  ? AppExitResponse.exit
                  : AppExitResponse.cancel;
            }
          : null,
      onStateChange: (state) {
        final focused = state == AppLifecycleState.resumed;
        if (windowFocused == focused) return;
        windowFocused = focused;
        syncTerminalFocusReports();
      },
    );
    if (core.desktopWindow || Platform.isMacOS) {
      platform.setMethodCallHandler((call) async {
        if (!mounted) return;
        if (call.method == 'maximized') {
          setState(() => maximized = call.arguments == true);
        } else if (call.method == 'externalDrag' && call.arguments is Map) {
          handleExternalDrag(Map<String, dynamic>.from(call.arguments as Map));
        }
      });
    }
    init();
  }

  Future<void> init() async {
    try {
      core.event = onEvent;
      data = widget.seed ?? await core.open();
      data.putIfAbsent('people', () => [blank('本地')]);
      data.putIfAbsent('ui', () => <String, dynamic>{});
      ensureLocalProfile();
      if (widget.seed == null) await core.request('save', {'data': data});
      loaded = true;
      _lastTerminalDark = terminalIsDark(terminalTheme());
      if (widget.seed == null) beginUpdateChecks();
      unawaited(restoreCloudLogin());
    } catch (e) {
      failure = '$e';
    }
    refresh();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  void toast(Object msg) {
    if (!mounted) return;
    final s = ScaffoldMessenger.of(context);
    s.clearSnackBars();
    s.showSnackBar(
      SnackBar(
        content: Text('$msg', style: const TextStyle(color: Colors.white)),
        backgroundColor: const Color(0xff27434a),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void save({bool config = false, bool profileOnly = false}) {
    if (config) {
      p['sync']['dirty'] = true;
      queueSync();
    }
    if (widget.seed == null &&
        !((config || profileOnly) && cloud.online && cloud.temporary)) {
      core.request('save', {'data': data}).catchError((Object e) {
        toast('写入本地失败 · $e');
      });
    }
    syncTerminalColorScheme();
    syncTerminalCursorBlinks();
    refresh();
  }

  void closeDraft({bool immediate = false}) {
    draft = null;
    if (immediate || compact) {
      editorAnim.value = 0;
      _closingEditor = null;
    } else if (editorAnim.value > 0) {
      editorAnim.reverse();
    }
  }

  void go(int i) {
    dismissEntryMenu();
    recordingShortcutId = null;
    shortcutError = null;
    active = null;
    editOrigin = null;
    page = i;
    closeDraft(immediate: i >= 3);
    group = '';
    folder = '';
    query = '';
    creds = {};
    syncTerminalFocusReports();
    refresh();
    if (i == 7 && supportsLaunchAtLogin) unawaited(updateLaunchAtLogin());
  }

  void clearSessions() {
    for (final s in sessions) {
      s.close(core);
    }
    terminals.clear();
    transfer = null;
    leftTransfer = null;
    active = null;
    editOrigin = null;
  }

  @override
  void dispose() {
    dismissEntryMenu();
    fontZoomHudTimer?.cancel();
    exitListener?.dispose();
    if (core.desktopWindow || Platform.isMacOS) {
      platform.setMethodCallHandler(null);
    }
    HardwareKeyboard.instance.removeHandler(terminalModifierChanged);
    FocusManager.instance.removeEarlyKeyEventHandler(menuShortcut);
    editorCurve.dispose();
    editorAnim.dispose();
    tabScroll.dispose();
    cloud.reset();
    updates.dispose();
    clearSessions();
    if (widget.seed == null) core.stop();
    super.dispose();
  }

  TextStyle style({
    double fs = 13,
    Color? c,
    bool bold = false,
    String? face,
  }) => TextStyle(
    fontSize: fs,
    color: c ?? ink,
    fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    fontFamily: face ?? 'Inter',
    fontFamilyFallback: [
      if (!Platform.isWindows) 'Noto Sans SC',
      if (Platform.isWindows) 'Microsoft YaHei UI',
      'sans-serif',
    ],
    letterSpacing: 0,
    height: 1.35,
  );
  Widget txt(
    Object? v, {
    Key? key,
    Color? c,
    double fs = 13,
    bool bold = false,
    String? face,
    int lines = 1,
    FontWeight? weight,
  }) => Text(
    '${v ?? ''}',
    key: key,
    style: style(
      c: c,
      fs: fs,
      bold: bold,
      face: face,
    ).copyWith(fontWeight: weight),
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
  );
  Widget ico(IconData i, {Color? c, double size = 16}) =>
      Icon(i, color: c ?? muted, size: size);
  Widget btn(
    IconData i,
    String label,
    VoidCallback? action, {
    bool text = false,
    bool primary = false,
    bool chosen = false,
    Color? fill,
    Color? color,
    double? width,
    double? h,
    double sz = 16,
    double fs = 13,
  }) {
    final fg = primary
        ? tone('onaccent', dark ? const Color(0xff09281e) : Colors.white)
        : color ?? (chosen ? green : ink);
    final w = SizedBox(
      width: width ?? (text ? null : (compact ? 36 : 31)),
      height: h ?? (compact ? 37 : 33),
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: primary
              ? green
              : chosen
              ? activeBg
              : fill ?? Colors.transparent,
          foregroundColor: fg,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.symmetric(
            horizontal: text
                ? (width != null && !compact
                      ? 14
                      : primary && fs >= 13
                      ? 12
                      : 9)
                : 0,
          ),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          alignment: text && width != null
              ? Alignment.centerLeft
              : Alignment.center,
        ),
        onPressed: action,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ico(i, c: action == null ? muted : fg, size: sz),
            if (text) ...[
              const SizedBox(width: 7),
              Flexible(
                child: txt(
                  label,
                  c: fg,
                  fs: fs,
                  bold: primary || chosen,
                  weight: primary ? const FontWeight(550) : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return text ? w : Tooltip(message: label, child: w);
  }

  List<(String, IconData, VoidCallback)> sessionMenu() => [
    for (final s in terminals)
      (tabTitle(s), L.squareTerminal, () => selectSession(s)),
    ('主机', L.server, () => go(0)),
    ('SFTP', L.folderOpen, () => start(null, true)),
    if (active case final s? when !s.ftp)
      ('关闭当前会话', L.x, () => closeSession(s)),
  ];
  Future<bool> confirm(
    String title,
    String message, {
    String yes = '确认',
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: surface,
          shape: const RoundedRectangleBorder(borderRadius: radius),
          title: txt(title, fs: 16, bold: true),
          content: SelectableText(message, style: style()),
          actions: [
            btn(L.x, '取消', () => Navigator.pop(ctx, false), text: true),
            btn(
              L.check,
              yes,
              () => Navigator.pop(ctx, true),
              primary: true,
              text: true,
            ),
          ],
        ),
      ) ??
      false;
  Future<bool> prepareExit() async {
    if (exiting) return false;
    dismissEntryMenu();
    exiting = true;
    final wasTemporary = cloud.temporary;
    clearSessions();
    cloud.reset();
    refresh();
    if (wasTemporary) {
      await core.clearStaging();
    }
    if (widget.seed == null) {
      try {
        await core.request('save', {'data': data});
      } catch (e) {
        exiting = false;
        refresh();
        toast('写入本地失败 · $e');
        return false;
      }
    }
    return true;
  }

  Future<void> exitDesk() async {
    if (!await prepareExit()) return;
    if (Platform.isWindows && widget.seed == null) {
      exit(0);
    } else {
      SystemNavigator.pop();
    }
  }

  Widget navigation() {
    final indices = page < 3 ? const [0, 1, 2] : settingsNavOrder;
    final buttons = [
      for (final i in indices)
        if (compact)
          Expanded(
            child: InkWell(
              onTap: () => go(i),
              child: Container(
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: page == i ? activeBg : null,
                  borderRadius: radius,
                ),
                child: txt(
                  navNames[i],
                  fs: 12,
                  c: page == i ? green : muted,
                  bold: i == page,
                ),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: btn(
              navIcons[i],
              navNames[i],
              () => go(i),
              text: true,
              chosen: page == i,
              color: page == i ? green : muted,
              width: double.infinity,
              h: 38,
            ),
          ),
    ];
    return Container(
      width: compact
          ? null
          : MediaQuery.sizeOf(context).width >= 1450
          ? 198
          : wide
          ? 184
          : 146,
      padding: EdgeInsets.symmetric(vertical: compact ? 4 : 14, horizontal: 9),
      decoration: BoxDecoration(
        color: rail,
        border: compact
            ? Border(bottom: BorderSide(color: line))
            : Border(right: BorderSide(color: line)),
      ),
      child: compact ? Row(children: buttons) : Column(children: buttons),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return Scaffold(
        body: Column(
          children: [
            if (core.desktopWindow)
              SizedBox(
                height: 43,
                child: windowFrame(const SizedBox(), const Color(0xff292f45)),
              ),
            Expanded(
              child: Center(
                child: failure == null
                    ? const CircularProgressIndicator()
                    : Text('无法打开加密配置\n$failure'),
              ),
            ),
          ],
        ),
      );
    }
    final media = MediaQuery.of(context);
    compact =
        media.size.width < 761 ||
        (media.size.width <= 1024 && media.size.height < 520);
    wide = media.size.width > 1050;
    final theme = ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      colorSchemeSeed: green,
      scaffoldBackgroundColor: bg,
      dividerColor: line,
      hoverColor: hoverFill,
      splashFactory: NoSplash.splashFactory,
      scrollbarTheme: ScrollbarThemeData(
        thickness: const _HoverValue<double>(4.5, 6.5),
        radius: const Radius.circular(4),
        crossAxisMargin: 2,
        mainAxisMargin: 4,
        thumbColor: _HoverValue<Color>(
          muted.withValues(alpha: dark ? 0.32 : 0.28),
          muted.withValues(alpha: dark ? 0.56 : 0.48),
        ),
        trackColor: const WidgetStatePropertyAll(Colors.transparent),
        trackBorderColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      visualDensity: VisualDensity.compact,
      fontFamily: 'Inter',
      fontFamilyFallback: [
        if (!Platform.isWindows) 'Noto Sans SC',
        if (Platform.isWindows) 'Microsoft YaHei UI',
        'sans-serif',
      ],
    );
    return Theme(
      data: theme,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (did) return;
          if (entryMenuOverlay != null) {
            dismissEntryMenu();
          } else if (openMenu?.isOpen == true) {
            openMenu!.close();
          } else if (draft != null) {
            finishEdit();
          } else if (active == null && page == 0) {
            exitDesk();
          } else {
            go(0);
          }
        },
        child: AbsorbPointer(
          absorbing: exiting,
          child: Scaffold(
            backgroundColor: bg,
            body: SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Column(
                    children: [
                      bar(),
                      Expanded(
                        child: active != null
                            ? workspace(active!)
                            : compact && draft != null
                            ? editor()
                            : Builder(
                                builder: (_) {
                                  final editorWidget = !compact && draft != null
                                      ? (_closingEditor = editor())
                                      : _closingEditor;
                                  final width = editorWidth;
                                  return AnimatedBuilder(
                                    animation: editorCurve,
                                    builder: (_, _) {
                                      final t = editorCurve.value;
                                      final showPanel =
                                          !compact &&
                                          editorWidget != null &&
                                          (draft != null || t > 0);
                                      final panelWidth = width * t;
                                      return Flex(
                                        direction: compact
                                            ? Axis.vertical
                                            : Axis.horizontal,
                                        children: [
                                          navigation(),
                                          Expanded(
                                            child: page < 3
                                                ? library()
                                                : settings(),
                                          ),
                                          if (showPanel)
                                            SizedBox(
                                              key: const ValueKey(
                                                'editor-drawer-slot',
                                              ),
                                              width: panelWidth,
                                              child: ClipRect(
                                                child: OverflowBox(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  minWidth: width,
                                                  maxWidth: width,
                                                  child: IgnorePointer(
                                                    ignoring: draft == null,
                                                    child: ExcludeFocus(
                                                      excluding: draft == null,
                                                      child: Opacity(
                                                        opacity: t.clamp(
                                                          0.0,
                                                          1.0,
                                                        ),
                                                        child: RepaintBoundary(
                                                          child: editorWidget,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                      if (!compact) statusBar(),
                    ],
                  ),
                  WinterOverlay(
                    config: winter,
                    dark: dark,
                    topBg: topBg,
                    accent: green,
                    barHeight: compact ? 45.0 : 43.0,
                    maximized: maximized,
                    supportsOutsideCrown: supportsOutsideWinter,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
