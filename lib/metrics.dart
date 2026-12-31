part of 'main.dart';

typedef ProcessSample = ({String name, double cpu, int rss});

typedef TrafficRate = ({String value, String unit, String shortUnit});

TrafficRate formatTrafficRate(double mbps) {
  final safe = mbps.isFinite && mbps > 0 ? mbps : 0.0;
  if (safe >= 1024) {
    return (
      value: (safe / 1024).toStringAsFixed(safe >= 10240 ? 1 : 2),
      unit: 'GB/s',
      shortUnit: 'G',
    );
  }
  if (safe >= 1) {
    return (
      value: safe >= 100
          ? safe.toStringAsFixed(0)
          : safe >= 10
          ? safe.toStringAsFixed(1)
          : safe.toStringAsFixed(2),
      unit: 'MB/s',
      shortUnit: 'M',
    );
  }
  final kbps = safe * 1024;
  return (
    value: kbps >= 100 ? kbps.toStringAsFixed(0) : kbps.toStringAsFixed(1),
    unit: 'KB/s',
    shortUnit: 'K',
  );
}

// Pick a clean ceiling (in MB/s) whose half-step also renders without ugly decimals.
double trafficCeiling(double peakMbps) {
  final kbps = (peakMbps.isFinite && peakMbps > 0 ? peakMbps : 0.0) * 1024 * 1.12;
  const stepsKbps = <double>[
    4,
    10,
    20,
    40,
    100,
    200,
    500,
    1024,
    2048,
    4096,
    10240,
    20480,
    40960,
    102400,
    204800,
    512000,
    1048576,
  ];
  for (final step in stepsKbps) {
    if (kbps <= step) return step / 1024;
  }
  var step = 2097152.0;
  while (step < kbps) {
    step *= 2;
  }
  return step / 1024;
}

String formatTrafficTick(double mbps) {
  if (mbps <= 0) return '0';
  String trim(double v) =>
      v.toStringAsFixed(v >= 10 || v == v.roundToDouble() ? 0 : 1)
          .replaceFirst(RegExp(r'\.0$'), '');
  if (mbps >= 1024) return '${trim(mbps / 1024)} G';
  if (mbps >= 0.5) return '${trim(mbps)} M';
  return '${trim(mbps * 1024)} K';
}

class ServerStats extends ChangeNotifier {
  bool memory = false, busy = false, showUp = true, showDown = true;
  bool hasSwap = false;
  String os = '', uptime = '', averages = '', error = '';
  int? ms;
  List<double> load = [0, 0, 0, 0], previous = [];
  List<String> info = ['—', '—', '—', '—'];
  List<ProcessSample> processes = [];
  final samples = <List<double>>[];
  void toggleTraffic(int i) {
    if (i == 0) {
      showUp = !showUp;
    } else {
      showDown = !showDown;
    }
    notifyListeners();
  }
  String percent(int i) {
    if (previous.isEmpty || (i == 2 && !hasSwap)) return '—';
    final value = double.parse((load[i] * 100).toStringAsFixed(i == 0 ? 2 : 0));
    return '${value.toString().replaceFirst(RegExp(r'\.0$'), '')}%';
  }

  TrafficRate rateParts(int i) =>
      formatTrafficRate(samples.isEmpty ? 0.0 : samples.last[i]);

  String rate(int i) => rateParts(i).value;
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
        mem.length < 2 ||
        mem[0] <= 0 ||
        disk.length < 2 ||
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
    String mb(double v) => double.parse(
      (v / 1024).toStringAsFixed(1),
    ).toString().replaceFirst(RegExp(r'\.0$'), '');
    final swapTotal = mem.length >= 4 ? mem[2] : 0.0;
    final swapFree = mem.length >= 4 ? mem[3] : 0.0;
    final swapEnabled = swapTotal > 0;
    final swapUsed = swapEnabled
        ? (swapTotal - swapFree).clamp(0.0, swapTotal).toDouble()
        : 0.0;
    final swapInfo = !swapEnabled
        ? '未启用'
        : swapTotal >= 1048576
        ? '${gb(swapUsed)} / ${gb(swapTotal)} GB'
        : '${mb(swapUsed)} / ${mb(swapTotal)} MB';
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
    hasSwap = swapEnabled;
    load = [
      usage,
      1 - ratio(mem[1], mem[0]),
      swapEnabled ? ratio(swapUsed, swapTotal) : 0.0,
      ratio(disk[1], disk[0]),
    ];
    info = [
      '${a[5]} 核',
      '${gb(mem[0] - mem[1])} / ${gb(mem[0])} GB',
      swapInfo,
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
  _Traffic(
    this.values,
    this.up,
    this.down,
    this.grid,
    this.labelColor,
    this.dark,
    this.showUp,
    this.showDown,
  );
  final List<List<double>> values;
  final Color up, down, grid, labelColor;
  final bool dark, showUp, showDown;

  static Path _smoothPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    final n = pts.length;
    if (n == 2) {
      path.lineTo(pts[1].dx, pts[1].dy);
      return path;
    }
    // Fritsch-Carlson monotone cubic Hermite spline: smooth curves with zero overshoot.
    final dx = pts[1].dx - pts[0].dx;
    if (dx <= 0) {
      for (int i = 1; i < n; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      return path;
    }
    final d = List<double>.generate(n - 1, (k) => (pts[k + 1].dy - pts[k].dy) / dx);
    final m = List<double>.filled(n, 0);
    m[0] = d[0];
    m[n - 1] = d[n - 2];
    for (int k = 1; k < n - 1; k++) {
      if (d[k - 1] * d[k] > 0) {
        m[k] = 2 * d[k - 1] * d[k] / (d[k - 1] + d[k]);
      }
    }
    for (int k = 0; k < n - 1; k++) {
      if (d[k] == 0) {
        m[k] = 0;
        m[k + 1] = 0;
      } else {
        final a = m[k] / d[k], b = m[k + 1] / d[k];
        final sq = a * a + b * b;
        if (sq > 9) {
          final t = 3 / math.sqrt(sq);
          m[k] = t * a * d[k];
          m[k + 1] = t * b * d[k];
        }
      }
    }
    final step = dx / 3;
    for (int k = 0; k < n - 1; k++) {
      final p0 = pts[k], p1 = pts[k + 1];
      path.cubicTo(
        p0.dx + step,
        p0.dy + m[k] * step,
        p1.dx - step,
        p1.dy - m[k + 1] * step,
        p1.dx,
        p1.dy,
      );
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 12) return;
    final visible = <int>[if (showDown) 1, if (showUp) 0];
    var rawPeak = 0.0;
    for (final row in values) {
      for (final i in visible) {
        if (row[i] > rawPeak) rawPeak = row[i];
      }
    }
    final peak = trafficCeiling(rawPeak);
    final labels = [
      formatTrafficTick(peak),
      formatTrafficTick(peak / 2),
      '0',
    ];
    final labelStyle = TextStyle(
      fontSize: 10,
      color: labelColor,
      fontFamily: 'Inter',
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.0,
    );
    final painters = <TextPainter>[];
    var maxLabelW = 24.0;
    for (final text in labels) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      painters.add(tp);
      maxLabelW = math.max(maxLabelW, tp.width);
    }
    final axisW = maxLabelW.ceilToDouble();
    final plotLeft = axisW + 6.0;
    final plotWidth = size.width - plotLeft;
    if (plotWidth <= 8) return;
    const topPad = 6.0, bottomPad = 5.0;
    final plotTop = topPad;
    final plotBottom = size.height - bottomPad;
    final plotHeight = math.max(1.0, plotBottom - plotTop);

    final dotted = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final baseLine = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (int j = 0; j < 3; j++) {
      final y = (plotTop + plotHeight * j / 2).floorToDouble() + .5;
      final tp = painters[j];
      tp.paint(
        canvas,
        Offset(axisW - tp.width, (y - tp.height / 2).clamp(0.0, size.height - tp.height)),
      );
      if (j == 2) {
        canvas.drawLine(Offset(plotLeft, y), Offset(size.width, y), baseLine);
      } else {
        for (double x = plotLeft; x < size.width; x += 5) {
          canvas.drawLine(
            Offset(x, y),
            Offset(math.min(x + 2.6, size.width), y),
            dotted,
          );
        }
      }
    }
    if (values.isEmpty || visible.isEmpty) return;

    for (final i in visible) {
      final color = i == 0 ? up : down;
      final pts = <Offset>[];
      for (int j = 0; j <= 20; j++) {
        final index = values.length - 21 + j;
        final amount = index < 0 ? 0.0 : values[index][i];
        final ratio = (amount / peak).clamp(0.0, 1.0);
        pts.add(
          Offset(
            plotLeft + j * plotWidth / 20,
            plotBottom - plotHeight * ratio,
          ),
        );
      }
      final stroke = _smoothPath(pts);
      final fill = Path.from(stroke)
        ..lineTo(size.width, plotBottom)
        ..lineTo(plotLeft, plotBottom)
        ..close();
      final fillRect = Rect.fromLTRB(plotLeft, plotTop, size.width, plotBottom);
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: dark ? .20 : .18),
              color.withValues(alpha: .01),
            ],
          ).createShader(fillRect),
      );
      canvas.drawPath(
        stroke,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color
          ..strokeWidth = 1.55,
      );
      final last = pts.last;
      canvas.drawCircle(last, 2.3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Traffic old) =>
      old.up != up ||
      old.down != down ||
      old.grid != grid ||
      old.labelColor != labelColor ||
      old.dark != dark ||
      old.showUp != showUp ||
      old.showDown != showDown ||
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
      if (sessions.contains(s) && s.ready) m.failed();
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

  Widget metrics(Session s, {bool sheet = false}) => ListenableBuilder(
    listenable: s.metrics,
    builder: (_, unused) {
      final m = s.metrics;
      final screen = MediaQuery.sizeOf(context);
      return LayoutBuilder(
        builder: (ctx, box) {
          // Only the mobile detail sheet scrolls. The chart takes the remaining
          // desktop height after the fixed rows and their gutters are laid out.
          final offline = !s.ready && s.everReady;
          final showError = !offline && m.error.isNotEmpty;
          final height = box.maxHeight.clamp(544.0, 855.0);
          final room = height - (showError ? 24 : 0);
          final dense = room < 746;
          final tight = room < 615;
          final padding = dense
              ? ((room - 520) / 8).floorToDouble().clamp(6.0, 12.0)
              : 18.0;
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
          final offlineTone = Color.lerp(muted, track, 0.35)!;
          Widget fact(String label, String value) => Opacity(
            opacity: offline ? 0.58 : 1.0,
            child: Padding(
              padding: EdgeInsets.only(top: dense ? 5 : 9),
              child: Row(
                children: [
                  txt(label, c: muted, fs: 12),
                  gap,
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: txt(
                        value.isEmpty ? '—' : value,
                        c: offline ? muted : ink,
                        fs: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          final swapColor = dark
              ? ansiColor('magenta', const Color(0xffb694f6))
              : const Color(0xff8e63ce);
          Widget meter(int i) => Opacity(
            opacity: offline ? 0.50 : 1.0,
            child: Padding(
              padding: EdgeInsets.only(
                top: i == 0
                    ? 0
                    : tight
                    ? 7
                    : dense
                    ? 9
                    : 13,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      ico(
                        [L.cpu, L.memoryStick, L.arrowLeftRight, L.hardDrive][i],
                        size: 15,
                      ),
                      space(7),
                      txt(
                        ['CPU', '内存', 'Swap', '磁盘'][i],
                        fs: 12.5,
                        bold: true,
                        c: offline ? muted : ink,
                      ),
                      space(7),
                      Expanded(
                        child: Tooltip(
                          message: m.info[i],
                          child: txt(m.info[i], fs: 11, c: muted),
                        ),
                      ),
                      space(3),
                      txt(
                        m.percent(i),
                        fs: 12.5,
                        bold: true,
                        c: offline ? muted : ink,
                      ),
                    ],
                  ),
                  space(dense ? 6 : 8),
                  LinearProgressIndicator(
                    value: m.load[i],
                    backgroundColor: track,
                    minHeight: 5,
                    borderRadius: BorderRadius.circular(2),
                    color: offline
                        ? offlineTone
                        : dark
                        ? [green, blue, swapColor, warn][i]
                        : [
                            const Color(0xff0f9e83),
                            const Color(0xff4983d6),
                            swapColor,
                            const Color(0xffdca044),
                          ][i],
                  ),
                ],
              ),
            ),
          );
          Widget rate(int i) {
            final c = offline ? muted : (i == 0 ? blue : green);
            final on = i == 0 ? m.showUp : m.showDown;
            final name = i == 0 ? '上传' : '下载';
            final r = m.rateParts(i);
            return Flexible(
              child: Tooltip(
                message: on ? '点击隐藏$name曲线' : '点击显示$name曲线',
                child: Material(
                  color: Colors.transparent,
                  borderRadius: radius,
                  child: InkWell(
                    key: ValueKey('traffic-toggle-$i'),
                    borderRadius: radius,
                    onTap: () => m.toggleTraffic(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      child: Opacity(
                        opacity: (on ? 1 : .55) * (offline ? 0.52 : 1.0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            ico(
                              i == 0 ? L.arrowUp : L.arrowDown,
                              size: 13,
                              c: on ? c : muted,
                            ),
                            space(3),
                            Flexible(
                              child: Text.rich(
                                TextSpan(
                                  style: style(c: muted, fs: 10.5),
                                  children: [
                                    TextSpan(
                                      text: r.value,
                                      style: style(
                                        c: on ? c : muted,
                                        fs: 12.5,
                                        bold: true,
                                      ).copyWith(
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const TextSpan(text: ' '),
                                    TextSpan(text: r.unit),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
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
                  child: txt(
                    v,
                    fs: header ? 11 : 12,
                    c: header || offline ? muted : ink,
                  ),
                ),
              ),
            );
            return Opacity(
              opacity: offline ? 0.52 : 1.0,
              child: Container(
                height: procHeight,
                decoration: header ? BoxDecoration(border: ruleBelow) : null,
                child: Row(
                  children: [
                    cell(name, 155, false),
                    cell(cpu, 86, true),
                    cell(mem, 100, true),
                  ],
                ),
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
          final chart = Opacity(
            opacity: offline ? 0.55 : 1.0,
            child: CustomPaint(
              painter: _Traffic(
                [...m.samples],
                offline ? offlineTone : blue,
                offline ? offlineTone.withValues(alpha: 0.72) : green,
                line,
                muted,
                dark,
                m.showUp,
                m.showDown,
              ),
              child: const SizedBox.expand(),
            ),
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
                if (offline)
                  Container(
                    key: const ValueKey('monitor-offline-badge'),
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      color: red.withValues(alpha: dark ? .15 : .10),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: red,
                          ),
                        ),
                        space(5),
                        txt('已离线', c: red, fs: 11.5, bold: true),
                      ],
                    ),
                  )
                else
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
            if (showError) ...[gap, txt(m.error, c: warn, fs: 11.5)],
            divider(),
            for (int i = 0; i < 4; i++) meter(i),
            divider(),
            Opacity(
              opacity: offline ? 0.52 : 1.0,
              child: Row(
                children: [
                  txt('网络流量', bold: true, c: offline ? muted : ink),
                  const Spacer(),
                  txt('合计', fs: 11.5, c: muted),
                ],
              ),
            ),
            space(dense ? 8 : 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [rate(0), rate(1)],
            ),
            space(dense ? 8 : 9),
            if (sheet)
              SizedBox(height: 82, child: chart)
            else
              Flexible(
                child: ConstrainedBox(
                  key: const ValueKey('traffic-chart-box'),
                  constraints: const BoxConstraints(maxHeight: 132),
                  child: chart,
                ),
              ),
            divider(),
            Opacity(
              opacity: offline ? 0.52 : 1.0,
              child: Row(
                children: [
                  txt('活跃进程', bold: true, c: offline ? muted : ink),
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
                            ico(
                              m.memory ? L.chevronDown : L.chevronUp,
                              size: 14,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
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
