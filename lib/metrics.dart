part of 'main.dart';

typedef ProcessSample = ({String name, double cpu, int rss});

class ServerStats extends ChangeNotifier {
  bool memory = false, busy = false;
  String os = '', uptime = '', averages = '', error = '';
  int? ms;
  List<double> load = [0, 0, 0], previous = [];
  List<String> info = ['—', '—', '—'];
  List<ProcessSample> processes = [];
  final samples = <List<double>>[];
  String percent(int i) {
    if (previous.isEmpty) return '—';
    final value = double.parse((load[i] * 100).toStringAsFixed(i == 0 ? 2 : 0));
    return '${value.toString().replaceFirst(RegExp(r'\.0$'), '')}%';
  }

  String rate(int i) =>
      samples.isEmpty ? '0.00' : samples.last[i].toStringAsFixed(2);
  void update(String raw, int elapsed) {
    final a = raw.trim().split('\n');
    List<String> fields(int index) => a[index].trim().split(RegExp(r'\s+'));
    List<double> numbers(int index) => fields(index).map(double.parse).toList();
    final cpu = fields(0).skip(1).take(8).map(double.parse).toList();
    final mem = numbers(1),
        disk = numbers(2),
        net = numbers(3),
        time = numbers(6).first;
    final total = cpu.reduce((a, b) => a + b),
        idle = cpu[3] + cpu[4],
        prev = previous;
    if (total <= 0 ||
        mem[0] <= 0 ||
        disk[0] <= 0 ||
        net.length < 2 ||
        ![...cpu, ...mem, ...disk, ...net, time].every((v) => v.isFinite)) {
      throw const FormatException();
    }
    double ratio(double a, double b) => (a / b).clamp(0, 1).toDouble();
    final usage = prev.isNotEmpty && total > prev[0]
        ? 1 - ratio(idle - prev[1], total - prev[0])
        : 1 - ratio(idle, total);
    String gb(double v) => double.parse(
      (v / 1048576).toStringAsFixed(2),
    ).toString().replaceFirst(RegExp(r'\.0$'), '');
    final avg = numbers(7)
        .take(3)
        .map((v) => v.toString().replaceFirst(RegExp(r'\.0$'), ''))
        .join('  ');
    final procs = <ProcessSample>[];
    for (int i = 8; i < a.length && i < 13; i++) {
      final row = fields(i);
      if (row.length < 3) continue;
      procs.add((
        name: row.skip(2).join(' '),
        cpu: double.tryParse(row[0]) ?? 0,
        rss: ((int.tryParse(row[1]) ?? 0) / 1024).round(),
      ));
    }
    ms = elapsed;
    os = a[4];
    uptime = '${time ~/ 86400} 天 ${time ~/ 3600 % 24} 小时';
    averages = avg;
    load = [usage, 1 - ratio(mem[1], mem[0]), ratio(disk[1], disk[0])];
    info = [
      '${a[5]} 核',
      '${gb(mem[0] - mem[1])} / ${gb(mem[0])} GB',
      '${gb(disk[1])} / ${gb(disk[0])} GB',
    ];
    if (prev.isNotEmpty && time > prev[4]) {
      samples.add([
        for (int i = 0; i < 2; i++)
          math.max(0.0, (net[i] - prev[i + 2]) / (time - prev[4]) / 1048576),
      ]);
      if (samples.length > 21) samples.removeAt(0);
    }
    previous = [total, idle, ...net, time];
    processes = procs;
    error = '';
    notifyListeners();
  }

  void failed() {
    error = '暂时无法读取系统指标';
    notifyListeners();
  }
}

class _Traffic extends CustomPainter {
  _Traffic(this.values, this.up, this.down, this.grid);
  final List<List<double>> values;
  final Color up, down, grid;
  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height - 1;
    final dotted = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (int j = 0; j < 4; j++) {
      final y = (height * j / 3).floorToDouble() + .5;
      for (double x = 0; x < size.width; x += 5) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 2.6, size.width), y),
          dotted,
        );
      }
    }
    final peak = values.expand((v) => v).fold(.01, math.max);
    for (final i in [1, 0]) {
      final color = i == 0 ? up : down;
      final path = Path();
      for (int j = 0; j <= 20; j++) {
        final index = values.length - 21 + j;
        final amount = index < 0 ? 0 : values[index][i];
        final x = j * size.width / 20,
            y = height - (height - 5) * amount / peak;
        if (j == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..color = color
          ..strokeWidth = 1.55,
      );
      path.lineTo(size.width, height);
      path.lineTo(0, height);
      path.close();
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: .115));
    }
  }

  @override
  bool shouldRepaint(_Traffic old) =>
      old.up != up ||
      old.down != down ||
      old.grid != grid ||
      old.values != values;
}

extension _Monitoring on _Desk {
  Future<void> sample(Session s) async {
    final m = s.metrics;
    if (m.busy || !s.ready) return;
    m.busy = true;
    final watch = Stopwatch()..start();
    try {
      final raw = await rpc(s, 'monitor', {'memory': m.memory}) as String;
      if (sessions.contains(s) && s.ready) {
        m.update(raw, watch.elapsedMilliseconds);
      }
    } catch (_) {
      if (sessions.contains(s)) m.failed();
    } finally {
      m.busy = false;
    }
  }

  Future<void> showMetrics(Session s) => showModalBottomSheet<void>(
    context: context,
    backgroundColor: rail,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        FractionallySizedBox(heightFactor: .82, child: metrics(s, sheet: true)),
  );
  Widget summary(Session s) => ListenableBuilder(
    listenable: s.metrics,
    builder: (_, unused) {
      final m = s.metrics;
      return Material(
        color: rail,
        child: InkWell(
          onTap: () => showMetrics(s),
          child: Container(
            height: 33,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(border: ruleBelow),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final (i, icon) in [
                  L.cpu,
                  L.memoryStick,
                  L.hardDrive,
                ].indexed)
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ico(icon, size: 14),
                        space(4),
                        Flexible(
                          child: txt(
                            i == 0 && m.previous.isNotEmpty
                                ? '${(100 * m.load.first).round()}%'
                                : m.percent(i),
                            fs: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                for (int i = 0; i < 2; i++)
                  Flexible(
                    child: txt(
                      '${i == 0 ? "↑" : "↓"}${m.rate(i)}M',
                      c: i == 0 ? blue : green,
                      fs: 11.5,
                    ),
                  ),
                ico(L.chevronDown, size: 13),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget metrics(Session s, {bool sheet = false}) => ListenableBuilder(
    listenable: s.metrics,
    builder: (_, unused) {
      final m = s.metrics;
      final screen = MediaQuery.sizeOf(context);
      return LayoutBuilder(
        builder: (ctx, box) {
          // Only the mobile detail sheet scrolls. The chart takes the remaining
          // desktop height after the fixed rows and their gutters are laid out.
          final height = box.maxHeight.clamp(520.0, 855.0);
          final room = height - (m.error.isEmpty ? 0 : 24);
          final dense = room < 726;
          final tight = room < 595;
          final padding = dense
              ? ((room - 500) / 8).floorToDouble().clamp(6.0, 13.0)
              : 19.0;
          final gutter = screen.width <= 1100
              ? 14.0
              : dense
              ? 15.0
              : 18.0;
          final procHeight = tight
              ? 21.0
              : dense
              ? 24.0
              : 28.0;
          final track = tone(
            'rail',
            dark ? const Color(0xff2e3238) : const Color(0xffdfe8eb),
          );
          Widget fact(String label, String value) => Padding(
            padding: EdgeInsets.only(top: dense ? 5 : 9),
            child: Row(
              children: [
                txt(label, c: muted, fs: 12),
                gap,
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: txt(value.isEmpty ? '—' : value, fs: 12),
                  ),
                ),
              ],
            ),
          );
          Widget meter(int i) => Padding(
            padding: EdgeInsets.only(
              top: i == 0
                  ? 0
                  : tight
                  ? 8
                  : dense
                  ? 11
                  : 16,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    ico([L.cpu, L.memoryStick, L.hardDrive][i], size: 15),
                    space(7),
                    txt(['CPU', '内存', '磁盘'][i], fs: 12.5, bold: true),
                    space(7),
                    Expanded(
                      child: Tooltip(
                        message: m.info[i],
                        child: txt(m.info[i], fs: 11, c: muted),
                      ),
                    ),
                    space(3),
                    txt(m.percent(i), fs: 12.5, bold: true),
                  ],
                ),
                space(dense ? 6 : 8),
                LinearProgressIndicator(
                  value: m.load[i],
                  backgroundColor: track,
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(2),
                  color: dark
                      ? [green, blue, warn][i]
                      : const [
                          Color(0xff0f9e83),
                          Color(0xff4983d6),
                          Color(0xffdca044),
                        ][i],
                ),
              ],
            ),
          );
          Widget rate(int i) {
            final c = i == 0 ? blue : green;
            return Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ico(i == 0 ? L.arrowUp : L.arrowDown, size: 14, c: c),
                  space(3),
                  Flexible(child: txt(m.rate(i), c: c, fs: 13, bold: true)),
                  space(3),
                  txt('MB/s', fs: 11, c: muted),
                ],
              ),
            );
          }

          Widget process(
            String name,
            String cpu,
            String mem, {
            bool header = false,
          }) {
            Widget cell(String v, int flex, bool right) => Expanded(
              flex: flex,
              child: Align(
                alignment: right ? Alignment.centerRight : Alignment.centerLeft,
                child: Tooltip(
                  message: v,
                  child: txt(v, fs: header ? 11 : 12, c: header ? muted : ink),
                ),
              ),
            );
            return Container(
              height: procHeight,
              decoration: header ? BoxDecoration(border: ruleBelow) : null,
              child: Row(
                children: [
                  cell(name, 155, false),
                  cell(cpu, 86, true),
                  cell(mem, 100, true),
                ],
              ),
            );
          }

          Widget divider() => Padding(
            padding: EdgeInsets.symmetric(vertical: padding),
            child: Container(height: 1, color: line),
          );
          final entries = [...m.processes]
            ..sort(
              (a, b) =>
                  m.memory ? b.rss.compareTo(a.rss) : b.cpu.compareTo(a.cpu),
            );
          final inset = EdgeInsets.fromLTRB(
            gutter,
            padding,
            gutter + (sheet ? 0 : 1),
            padding,
          );
          final chart = CustomPaint(
            painter: _Traffic([...m.samples], blue, green, line),
            child: const SizedBox.expand(),
          );
          final osText = m.os.isNotEmpty ? m.os : s.osLabel;
          final children = <Widget>[
            Row(
              children: [
                hostGlyph(s.host, size: 25, fallbackIcon: L.hardDrive),
                space(10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Tooltip(
                        message: s.title,
                        child: txt(s.title, fs: 15, bold: true),
                      ),
                      space(3),
                      Tooltip(
                        message: osText,
                        child: txt(
                          osText.isEmpty ? '—' : osText,
                          fs: 11.5,
                          c: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                space(8),
                if (!sheet)
                  tool(
                    L.panelLeftClose,
                    '隐藏侧栏',
                    () => toggleMonitor(s),
                    width: 23,
                  ),
              ],
            ),
            space(dense ? 7 : 14),
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: s.host['ip'],
                          child: txt(s.host['ip'], fs: 12.5),
                        ),
                      ),
                      tool(
                        L.copy,
                        '复制 IP 地址',
                        () {
                          Clipboard.setData(ClipboardData(text: s.host['ip']));
                          toast('地址已复制');
                        },
                        width: 24,
                        h: 24,
                        sz: 14,
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: '监控请求往返耗时',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ico(L.signal, c: green, size: 14),
                      space(5),
                      txt(
                        m.ms == null ? '—' : '${m.ms} ms',
                        c: green,
                        fs: 11.5,
                        bold: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            fact('运行时间', m.uptime),
            fact('平均负载', m.averages),
            if (m.error.isNotEmpty) ...[gap, txt(m.error, c: warn, fs: 11.5)],
            divider(),
            for (int i = 0; i < 3; i++) meter(i),
            divider(),
            Row(
              children: [
                txt('网络流量', bold: true),
                const Spacer(),
                txt('合计', fs: 11.5, c: muted),
              ],
            ),
            space(dense ? 8 : 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [rate(0), rate(1)],
            ),
            space(dense ? 8 : 9),
            if (sheet)
              SizedBox(height: 70, child: chart)
            else
              Expanded(child: chart),
            space(5),
            Row(
              children: [
                txt('最近 20 个间隔', fs: 10.5, c: muted),
                const Spacer(),
                txt('现在', fs: 10.5, c: muted),
              ],
            ),
            divider(),
            Row(
              children: [
                txt('活跃进程', bold: true),
                const Spacer(),
                Tooltip(
                  message: m.memory ? '按 CPU 排序' : '按内存排序',
                  child: InkWell(
                    onTap: () {
                      m.memory = !m.memory;
                      refresh();
                      sample(s);
                    },
                    child: SizedBox(
                      height: sheet ? 32 : 20,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          txt(m.memory ? '内存' : 'CPU', fs: 11.5, c: muted),
                          space(2),
                          ico(m.memory ? L.chevronDown : L.chevronUp, size: 14),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            space(dense ? 4 : 7),
            process('进程名', 'CPU', '内存', header: true),
            space(2),
            for (final row in entries)
              process(
                row.name,
                '${row.cpu.toStringAsFixed(1)}%',
                '${row.rss} M',
              ),
          ];
          if (sheet) {
            return ListView(padding: inset, primary: false, children: children);
          }
          final scale = MediaQuery.textScalerOf(ctx).scale(13) / 13;
          final contentHeight = height + math.max(0.0, scale - 1) * 440;
          final factor = math.max(
            1.0,
            contentHeight / math.max(1.0, box.maxHeight),
          );
          return DecoratedBox(
            key: const ValueKey('monitor-rail'),
            decoration: BoxDecoration(
              color: rail,
              border: Border(right: BorderSide(color: line)),
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: box.maxWidth * factor,
                  height: contentHeight,
                  child: Padding(
                    padding: inset,
                    child: Column(children: children),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
