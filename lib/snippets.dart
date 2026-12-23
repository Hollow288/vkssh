part of 'main.dart';

extension _Snippets on _Desk {
  void fillCommand(Session s, String text, {bool execute = false}) {
    if (!s.ready) {
      toast('终端尚未连接');
      return;
    }
    if (text.isEmpty ||
        text.contains(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]'))) {
      toast('多行或含控制字符的指令请先复制核对');
      return;
    }
    s.full = false;
    s.insert(text);
    if (execute) {
      s.term.keyInput(TerminalKey.enter);
    }
    resumeInput(s, explicit: true);
    refresh();
  }

  Widget commands([Session? s]) {
    final history = s?.mode == 2;
    final items = (p['items'] as List).cast<J>();
    String current = s?.snippetFolder ?? folder;
    final trail = <J>[], seen = <String>{};
    var id = current;
    while (id.isNotEmpty && seen.add(id)) {
      final f = find('items', id);
      if (f == null || f['dir'] != true) {
        current = '';
        trail.clear();
        break;
      }
      trail.insert(0, f);
      id = f['parent'] ?? '';
    }
    final histQuery = history ? (s!.historySearch ?? '').trim().toLowerCase() : '';
    final histList = history
        ? (histQuery.isEmpty
              ? s!.history
              : s!.history
                    .where((cmd) => cmd.toLowerCase().contains(histQuery))
                    .toList())
        : const <String>[];
    final rows = history
        ? [
            for (final (i, cmd) in histList.indexed)
              <String, dynamic>{'cmd': cmd, 'name': '${i + 1}'},
          ]
        : items
              .where(
                (r) =>
                    (r['parent'] ?? '') == current &&
                    (s != null ||
                        query.isEmpty ||
                        '${r['name']} ${r['cmd'] ?? ''}'.toLowerCase().contains(
                          query.toLowerCase(),
                        )),
              )
              .toList();
    if (!history) {
      rows.sort(
        (a, b) =>
            (a['dir'] == true ? 0 : 1).compareTo(b['dir'] == true ? 0 : 1),
      );
    }
    final counts = <String, int>{};
    for (final x in items) {
      final String key = x['parent'] ?? '';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    void open(String dest) {
      if (s != null) {
        s.snippetFolder = dest;
        resumeInput(s);
      } else {
        folder = dest;
        closeDraft();
        editOrigin = null;
      }
      refresh();
    }

    Widget crumb(String label, String dest) {
      final active = dest == current;
      final content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        child: txt(label, bold: active, c: active ? ink : muted, fs: 12.5),
      );
      if (active) return content;
      return InkWell(
        onTap: () => open(dest),
        borderRadius: radius,
        child: content,
      );
    }
    return Material(
      color: paper,
      child: LayoutBuilder(
        builder: (_, box) {
          final home = s == null;
          final narrow = box.maxWidth < 500;
          final pad = narrow ? 8.0 : 14.0;
          final small = box.maxWidth < 375;
          final dense = !compact && MediaQuery.sizeOf(context).height <= 795;
          return Column(
            children: [
              if (history && s!.historySearch != null)
                Container(
                  height: dense ? 36 : 40,
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  decoration: BoxDecoration(color: paper, border: ruleBelow),
                  child: Row(
                    children: [
                      ico(L.search, size: 15),
                      gap,
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('history-search-${s.id}'),
                          initialValue: s.historySearch,
                          autofocus: true,
                          onChanged: (v) {
                            s.historySearch = v;
                            refresh();
                          },
                          cursorColor: green,
                          style: style(),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            hintText: '搜索历史记录',
                            hintStyle: style(c: muted),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      space(8),
                      txt(
                        '${rows.length}/${s.history.length}',
                        fs: 11.5,
                        c: muted,
                      ),
                    ],
                  ),
                ),
              if (!history)
                Container(
                  height: compact ? 45 : 41,
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  decoration: BoxDecoration(
                    color: home ? surface : null,
                    border: ruleBelow,
                  ),
                  child: Row(
                    children: [
                      if (trail.isNotEmpty)
                        tool(
                          L.arrowUp,
                          '上一级',
                          () => open(trail.last['parent'] ?? ''),
                        ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            key: ValueKey('trail-$current'),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                crumb('全部指令', ''),
                                for (final f in trail) ...[
                                  ico(L.chevronRight, size: 13),
                                  crumb(f['name'], f['id']),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (home) ...[
                        space(6),
                        txt('${rows.length} 项', fs: 11.5, c: muted),
                      ] else ...[
                        btn(
                          L.folderPlus,
                          '新建文件夹',
                          () => editInSession(s, 2, parent: current, dir: true),
                          text:
                              !narrow ||
                              box.maxWidth >= 340 ||
                              (trail.isEmpty && box.maxWidth > 300),
                          sz: 15,
                          h: compact ? 36 : 30,
                          fs: 12,
                        ),
                        space(5),
                        btn(
                          L.plus,
                          '新建指令',
                          () => editInSession(s, 2, parent: current),
                          text: !small || trail.isEmpty,
                          primary: true,
                          sz: 15,
                          h: compact ? 36 : 30,
                          fs: 12,
                        ),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: rows.isEmpty
                    ? SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: txt(
                              history
                                  ? (s!.historyLoading
                                        ? '正在读取历史记录…'
                                        : histQuery.isNotEmpty
                                        ? '未找到匹配的历史记录'
                                        : '暂无历史记录')
                                  : s == null && query.isNotEmpty
                                  ? '无匹配项'
                                  : '当前文件夹为空',
                              c: muted,
                              fs: 12.5,
                            ),
                          ),
                        ),
                      )
                    : Material(
                        color: paper,
                        clipBehavior: Clip.hardEdge,
                        child: ListView.builder(
                          primary: false,
                          key: ValueKey('${s?.id}-$current-$history'),
                          itemCount: rows.length,
                        itemBuilder: (_, index) {
                          final x = rows[index];
                          if (home) {
                            return librarySnippet(
                              x,
                              box.maxWidth,
                              counts[x['id']] ?? 0,
                              open,
                            );
                          }
                          final dir = x['dir'] == true;
                          final String name = x['name'], cmd = x['cmd'] ?? '';
                          void use() {
                            if (dir) {
                              open(x['id']);
                            } else {
                              fillCommand(s, cmd);
                            }
                          }

                          final label = txt(
                            name,
                            weight: history ? null : const FontWeight(520),
                            c: history ? muted : ink,
                            fs: history ? 12 : 13,
                          );
                          final displayCmd = history
                              ? cmd.replaceAll(RegExp(r'[\r\n]+'), ' ')
                              : cmd;
                          final code = Tooltip(
                            message: cmd,
                            child: txt(displayCmd, face: font, fs: 12, c: green),
                          );
                          return Ink(
                            decoration: BoxDecoration(border: ruleBelow),
                            child: InkWell(
                              onTap: use,
                              child: Container(
                                height: compact
                                    ? (dir ? 44 : 52)
                                    : dir
                                    ? 39
                                    : 40,
                                padding: EdgeInsets.symmetric(horizontal: pad),
                                child: Row(
                                  children: [
                                    if (dir) ...[
                                      Icon(
                                        Icons.folder_rounded,
                                        size: 18,
                                        color: tone(
                                          'folder',
                                          dark ? blue : const Color(0xff649ce0),
                                        ),
                                      ),
                                      space(12),
                                      Flexible(child: label),
                                      space(12),
                                      txt(
                                        '${counts[x['id']] ?? 0} 项',
                                        fs: 11,
                                        c: muted,
                                      ),
                                      space(12),
                                      ico(L.chevronRight, size: 13),
                                    ] else ...[
                                      space(4),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (_, b) {
                                            if (compact && !history) {
                                              return Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  label,
                                                  space(2),
                                                  code,
                                                ],
                                              );
                                            }
                                            return Row(
                                              children: [
                                                SizedBox(
                                                  width: history
                                                      ? 32
                                                      : math
                                                            .max(
                                                              86.0,
                                                              b.maxWidth * .22,
                                                            )
                                                            .clamp(
                                                              0,
                                                              b.maxWidth * .48,
                                                            ),
                                                  child: label,
                                                ),
                                                space(11),
                                                Expanded(child: code),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                      tool(
                                        L.play,
                                        '直接运行',
                                        () => fillCommand(
                                          s,
                                          cmd,
                                          execute: true,
                                        ),
                                        sz: 15,
                                      ),
                                      space(4),
                                      tool(L.copy, '复制指令', () {
                                        copyText(cmd, '已复制');
                                        resumeInput(s);
                                      }, sz: 15),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget librarySnippet(
    J x,
    double width,
    int count,
    ValueChanged<String> open,
  ) {
    final dir = x['dir'] == true, selected = x['id'] == draft?['id'];
    final slim = width < 545;
    final String name = x['name'], command = x['cmd'] ?? '';
    final String kind = dir ? '文件夹' : '指令';
    final title = Tooltip(
      message: name,
      child: txt(name, weight: const FontWeight(520)),
    );
    final detail = dir
        ? txt('$count 项', c: muted, fs: 12)
        : Tooltip(
            message: command,
            child: txt(
              command.replaceAll(RegExp(r'[\r\n]+'), ' '),
              face: font,
              fs: 12,
              c: green,
            ),
          );
    void activate() {
      if (dir) {
        open(x['id']);
      } else {
        edit(x);
      }
    }

    final buttonWidth = compact ? 36.0 : 31.0;
    return Material(
      key: ValueKey('snippet-${x['id']}'),
      color: selected ? activeBg : paper,
      child: InkWell(
        onTap: activate,
        child: Container(
          padding: EdgeInsets.only(left: slim ? 10 : 17, right: slim ? 5 : 12),
          height: slim ? 58 : 46,
          decoration: BoxDecoration(border: ruleBelow),
          child: Row(
            children: [
              if (dir)
                Icon(
                  Icons.folder_rounded,
                  size: 18,
                  color: tone('folder', dark ? blue : const Color(0xff649ce0)),
                )
              else
                ico(L.squareTerminal, size: 17, c: green),
              space(slim ? 8 : 11),
              Expanded(
                child: slim
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [title, space(3), detail],
                      )
                    : Row(
                        children: [
                          SizedBox(
                            width: (width * .25).clamp(128.0, 262.0),
                            child: title,
                          ),
                          space(14),
                          Expanded(child: detail),
                        ],
                      ),
              ),
              space(6),
              if (dir)
                tool(
                  L.chevronRight,
                  '打开文件夹',
                  activate,
                  width: buttonWidth,
                  sz: 15,
                )
              else
                tool(
                  L.copy,
                  '复制指令',
                  () => copyText(command, '已复制'),
                  width: buttonWidth,
                  sz: 15,
                ),
              tool(
                L.pencil,
                '编辑$kind',
                () => edit(x),
                width: buttonWidth,
                sz: 15,
              ),
              tool(
                L.trash2,
                '删除$kind',
                () => removeRecord(x),
                width: buttonWidth,
                sz: 15,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
