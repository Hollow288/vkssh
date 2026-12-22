part of 'main.dart';

class _PathBar extends StatefulWidget {
  const _PathBar({
    required super.key,
    required this.desk,
    required this.session,
    required this.local,
    required this.path,
    required this.entries,
    required this.navigate,
    this.sideId,
  });
  final _Desk desk;
  final Session session;
  final bool local;
  final String path;
  final List<(String, String)> entries;
  final ValueChanged<String> navigate;
  final String? sideId;

  @override
  State<_PathBar> createState() => _PathBarState();
}

class _PathBarState extends State<_PathBar> {
  final controller = TextEditingController();
  final focus = FocusNode(debugLabel: 'Directory path');
  bool editing = false;
  String base = '';
  String get side => widget.sideId ?? (widget.local ? 'local' : 'remote');

  @override
  void initState() {
    super.initState();
    focus.addListener(focusChanged);
  }

  @override
  void dispose() {
    focus.removeListener(focusChanged);
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  void focusChanged() {
    if (!focus.hasFocus && editing) finish(restore: false);
  }

  void edit() {
    if (editing || (!widget.local && !widget.session.files)) return;
    base = widget.path;
    controller.value = TextEditingValue(
      text: base,
      selection: TextSelection(baseOffset: 0, extentOffset: base.length),
    );
    setState(() => editing = true);
    focus.requestFocus();
  }

  void finish({bool submit = false, bool restore = true}) {
    if (!editing) return;
    final desk = widget.desk;
    final s = widget.session;
    final text = controller.text;
    setState(() => editing = false);
    focus.unfocus();
    if (desk.compact) desk.refresh();
    if (submit && text.isNotEmpty && text != widget.path) {
      final syntax = widget.local ? paths.context : paths.posix;
      final home = widget.local ? desk.core.home : s.home;
      var dest = text;
      if (!widget.local &&
          home.isNotEmpty &&
          (dest == '~' || dest.startsWith('~/'))) {
        dest = home + dest.substring(1);
      }
      if (dest.contains(RegExp(r'[\x00-\x1f]'))) {
        desk.toast('目录路径包含无效字符');
      } else {
        widget.navigate(syntax.normalize(syntax.join(base, dest)));
      }
    }
    if (restore && !s.ftp) desk.resumeInput(s);
  }

  @override
  Widget build(BuildContext context) {
    final desk = widget.desk;
    if (editing) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => finish(),
        },
        child: Container(
          height: desk.compact ? 34 : 29,
          padding: const EdgeInsets.only(left: 7, right: 2),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: desk.inputFill,
            border: Border.all(color: desk.green),
            borderRadius: radius,
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('path-input-$side'),
                  controller: controller,
                  focusNode: focus,
                  textInputAction: TextInputAction.go,
                  autocorrect: false,
                  enableSuggestions: false,
                  smartDashesType: SmartDashesType.disabled,
                  smartQuotesType: SmartQuotesType.disabled,
                  style: desk.style(fs: 12.5, face: desk.font),
                  cursorColor: desk.green,
                  decoration: const InputDecoration.collapsed(hintText: null),
                  onEditingComplete: () {},
                  onSubmitted: (_) => finish(submit: true),
                  onTapOutside: (_) => finish(restore: false),
                ),
              ),
              TextFieldTapRegion(
                child: ExcludeFocus(
                  child: desk.tool(
                    L.arrowRight,
                    '打开路径',
                    () => finish(submit: true),
                    c: desk.green,
                    width: desk.compact ? 29 : 25,
                    h: desk.compact ? 30 : 25,
                    sz: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        key: ValueKey('path-bar-$side'),
        behavior: HitTestBehavior.opaque,
        onTap: edit,
        child: Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            key: ValueKey((side, widget.path)),
            reverse: true,
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, part) in widget.entries.indexed) ...[
                  if (i > 0) desk.ico(L.chevronRight, size: 13),
                  desk.pathPiece(
                    part.$1,
                    part.$2,
                    i == widget.entries.length - 1,
                    i == widget.entries.length - 1
                        ? edit
                        : () => widget.navigate(part.$2),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
