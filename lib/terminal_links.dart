part of 'main.dart';

// xterm 4.0's Buffer.scrollUp, Buffer.scrollDown, and Buffer.deleteLines shift
// lines via `lines[i] = lines[i ± k]` without `lines.swap`, which detaches the
// moved BufferLines on the next iteration and causes CellAnchor.attached to be
// false on every scrolled row (breaking selection and OSC 8 links in tmux/alt
// buffer). CircularBuffer.trimStart also leaves stale line indices.
void repairTerminalBufferAnchors(Terminal term, {bool full = false}) {
  final lines = term.buffer.lines;
  final len = lines.length;
  if (len == 0) return;
  final start = (full || term.isUsingAltBuffer)
      ? 0
      : math.max(0, len - term.viewHeight);
  for (var i = start; i < len; i++) {
    final line = lines[i];
    if (!line.attached || line.index != i) {
      lines[i] = line;
    }
  }
  if (start > 0) {
    final first = lines[0];
    if (!first.attached || first.index != 0) {
      for (var i = 0; i < start; i++) {
        final line = lines[i];
        if (!line.attached || line.index != i) {
          lines[i] = line;
        }
      }
    }
  }
}

class DeskTerminal extends Terminal {
  DeskTerminal({
    super.maxLines,
    super.onBell,
    super.onTitleChange,
    super.onIconChange,
    super.onOutput,
    super.onResize,
    super.platform,
    super.inputHandler,
    super.mouseHandler,
    super.onPrivateOSC,
    super.reflowEnabled,
    super.wordSeparators,
  });

  @override
  void textInput(String text) {
    // Android IMEs can insert a newline for Enter. In tmux, a literal LF
    // is Ctrl+J, which applications can handle differently from Enter.
    if (defaultTargetPlatform == TargetPlatform.android &&
        (text == '\n' || text == '\r\n') &&
        keyInput(TerminalKey.enter)) {
      return;
    }
    super.textInput(text);
  }

  @override
  void paste(String text) {
    // xterm normally routes unbracketed paste through textInput.
    if (bracketedPasteMode) {
      super.paste(text);
    } else {
      super.textInput(text);
    }
  }

  @override
  void writeChar(int char) {
    final mayWrap = buffer.cursorX >= viewWidth - 1;
    super.writeChar(char);
    if (mayWrap) repairTerminalBufferAnchors(this);
  }

  @override
  void repeatPreviousCharacter(int count) {
    super.repeatPreviousCharacter(count);
    repairTerminalBufferAnchors(this);
  }

  @override
  void lineFeed() {
    super.lineFeed();
    repairTerminalBufferAnchors(this);
  }

  @override
  void index() {
    super.index();
    repairTerminalBufferAnchors(this);
  }

  @override
  void nextLine() {
    super.nextLine();
    repairTerminalBufferAnchors(this);
  }

  @override
  void reverseIndex() {
    super.reverseIndex();
    repairTerminalBufferAnchors(this);
  }

  @override
  void scrollUp(int amount) {
    super.scrollUp(amount);
    repairTerminalBufferAnchors(this);
  }

  @override
  void scrollDown(int amount) {
    super.scrollDown(amount);
    repairTerminalBufferAnchors(this);
  }

  @override
  void deleteLines(int amount) {
    super.deleteLines(amount);
    repairTerminalBufferAnchors(this);
  }

  @override
  void eraseScrollbackOnly() {
    super.eraseScrollbackOnly();
    repairTerminalBufferAnchors(this, full: true);
  }

  @override
  void resize(
    int newWidth,
    int newHeight, [
    int? pixelWidth,
    int? pixelHeight,
  ]) {
    super.resize(newWidth, newHeight, pixelWidth, pixelHeight);
    repairTerminalBufferAnchors(this, full: true);
  }
}

class TerminalLinkSegment {
  const TerminalLinkSegment({
    required this.row,
    required this.startCol,
    required this.endCol,
  });

  final int row;
  final int startCol;
  final int endCol;

  bool contains(CellOffset cell) =>
      cell.y == row && cell.x >= startCol && cell.x < endCol;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TerminalLinkSegment &&
          row == other.row &&
          startCol == other.startCol &&
          endCol == other.endCol;

  @override
  int get hashCode => Object.hash(row, startCol, endCol);

  @override
  String toString() => 'TerminalLinkSegment(row:$row, $startCol..$endCol)';
}

class TerminalLinkMatch {
  const TerminalLinkMatch({
    required this.url,
    required this.segments,
    this.isOsc8 = false,
  });

  final String url;
  final List<TerminalLinkSegment> segments;
  final bool isOsc8;

  bool contains(CellOffset cell) => segments.any((s) => s.contains(cell));

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! TerminalLinkMatch ||
        url != other.url ||
        isOsc8 != other.isOsc8 ||
        segments.length != other.segments.length) {
      return false;
    }
    for (var i = 0; i < segments.length; i++) {
      if (segments[i] != other.segments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(url, isOsc8, Object.hashAll(segments));
}

class _ActiveOsc8 {
  _ActiveOsc8({
    required this.url,
    required this.id,
    required this.altBuffer,
    required this.start,
    required this.startLastContent,
  });

  final String url;
  final String? id;
  final bool altBuffer;
  final CellAnchor start;
  final int startLastContent;
}

class _Osc8Span {
  _Osc8Span({
    required this.url,
    required this.id,
    required this.start,
    required this.end,
    required this.expectedText,
  });

  final String url;
  final String? id;
  final CellAnchor start;
  final CellAnchor end;
  final String expectedText;

  bool get attached => start.attached && end.attached;

  BufferRangeLine get range => BufferRangeLine(start.offset, end.offset);

  void dispose() {
    start.dispose();
    end.dispose();
  }
}

class TerminalLinkTracker {
  static const int maxSpansPerBuffer = 500;

  _ActiveOsc8? _active;
  final List<_Osc8Span> _mainSpans = [];
  final List<_Osc8Span> _altSpans = [];

  List<_Osc8Span> _spansFor(bool altBuffer) =>
      altBuffer ? _altSpans : _mainSpans;

  static String? _parseOsc8Id(String params) {
    if (params.isEmpty) return null;
    for (final part in params.split(':')) {
      final eq = part.indexOf('=');
      if (eq > 0 && part.substring(0, eq) == 'id') {
        final value = part.substring(eq + 1);
        return value.isEmpty ? null : value;
      }
    }
    return null;
  }

  static bool _isBefore(CellOffset a, CellOffset b) =>
      a.y < b.y || (a.y == b.y && a.x < b.x);

  static bool _rangesOverlap(
    CellOffset aStart,
    CellOffset aEnd,
    CellOffset bStart,
    CellOffset bEnd,
  ) => _isBefore(aStart, bEnd) && _isBefore(bStart, aEnd);

  static bool _isBoxDrawing(int cp) => cp >= 0x2500 && cp <= 0x257F;

  void _closeActive(Terminal term) {
    final active = _active;
    _active = null;
    if (active == null) return;
    if (!active.start.attached || active.altBuffer != term.isUsingAltBuffer) {
      active.start.dispose();
      return;
    }
    final buf = term.buffer;
    final start = active.start.offset;
    final endRow = buf.absoluteCursorY.clamp(0, buf.lines.length - 1);
    var endCol = buf.cursorX.clamp(0, term.viewWidth);
    final lastCol = term.viewWidth - 1;
    if (lastCol >= 0 && endCol == lastCol && endRow < buf.lines.length) {
      final endLine = buf.lines[endRow];
      final lastCode = lastCol < endLine.length
          ? endLine.getCodePoint(lastCol)
          : 0;
      final prevWide =
          lastCol > 0 &&
          lastCol - 1 < endLine.length &&
          endLine.getWidth(lastCol - 1) == 2;
      final unchangedSameRow =
          endRow == start.y &&
          lastCol < endLine.length &&
          endLine.getContent(lastCol) == active.startLastContent;
      if (!unchangedSameRow &&
          (prevWide || (lastCode != 0 && !_isBoxDrawing(lastCode)))) {
        endCol = term.viewWidth;
      }
    }
    final end = CellOffset(endCol, endRow);
    if (!_isBefore(start, end)) {
      active.start.dispose();
      return;
    }
    final endAnchor = buf.createAnchor(endCol, endRow);
    final expectedText = buf.getText(BufferRangeLine(start, end));
    if (expectedText.trim().isEmpty) {
      active.start.dispose();
      endAnchor.dispose();
      return;
    }
    final spans = _spansFor(active.altBuffer);
    for (var i = spans.length - 1; i >= 0; i--) {
      final existing = spans[i];
      if (!existing.attached ||
          _rangesOverlap(
            existing.start.offset,
            existing.end.offset,
            start,
            end,
          )) {
        existing.dispose();
        spans.removeAt(i);
      }
    }
    spans.add(
      _Osc8Span(
        url: active.url,
        id: active.id,
        start: active.start,
        end: endAnchor,
        expectedText: expectedText,
      ),
    );
    while (spans.length > maxSpansPerBuffer) {
      spans.removeAt(0).dispose();
    }
  }

  void handleOsc8(Terminal term, List<String> args) {
    repairTerminalBufferAnchors(term);
    _closeActive(term);
    final rawParams = args.isNotEmpty ? args[0] : '';
    final rawUri = args.length >= 2 ? args.sublist(1).join(';').trim() : '';
    if (rawUri.isEmpty) return;
    final url = parseExternalHttpUrl(rawUri);
    if (url == null) return;
    final buf = term.buffer;
    if (buf.lines.length == 0) return;
    final row = buf.absoluteCursorY.clamp(0, buf.lines.length - 1);
    final col = buf.cursorX.clamp(0, term.viewWidth);
    final line = buf.lines[row];
    final lastCol = term.viewWidth - 1;
    final startLastContent = lastCol >= 0 && lastCol < line.length
        ? line.getContent(lastCol)
        : 0;
    _active = _ActiveOsc8(
      url: url,
      id: _parseOsc8Id(rawParams),
      altBuffer: term.isUsingAltBuffer,
      start: buf.createAnchor(col, row),
      startLastContent: startLastContent,
    );
  }

  static List<TerminalLinkSegment> _segmentsForRange(
    Terminal term,
    CellOffset start,
    CellOffset end,
  ) {
    final segments = <TerminalLinkSegment>[];
    final lines = term.buffer.lines;
    final beginRow = start.y.clamp(0, lines.length - 1);
    final endRow = end.y.clamp(0, lines.length - 1);
    for (var row = beginRow; row <= endRow; row++) {
      final line = lines[row];
      final sCol = row == beginRow ? start.x : 0;
      final rawEnd = row == endRow
          ? end.x
          : math.min(term.viewWidth, line.getTrimmedLength(term.viewWidth));
      final eCol = rawEnd.clamp(0, term.viewWidth);
      if (eCol > sCol) {
        segments.add(
          TerminalLinkSegment(row: row, startCol: sCol, endCol: eCol),
        );
      }
    }
    return segments;
  }

  bool _isSpanValid(Terminal term, _Osc8Span span) {
    if (!span.attached) return false;
    final range = span.range;
    if (!_isBefore(range.begin, range.end)) return false;
    return term.buffer.getText(range) == span.expectedText;
  }

  TerminalLinkMatch? hitTest(Terminal term, CellOffset cell) {
    final spans = _spansFor(term.isUsingAltBuffer);
    _Osc8Span? hit;
    for (var i = spans.length - 1; i >= 0; i--) {
      final span = spans[i];
      if (!span.attached) {
        span.dispose();
        spans.removeAt(i);
        continue;
      }
      final start = span.start.offset;
      final end = span.end.offset;
      if (!_isBefore(cell, start) && _isBefore(cell, end)) {
        if (!_isSpanValid(term, span)) {
          span.dispose();
          spans.removeAt(i);
          continue;
        }
        hit = span;
        break;
      }
    }
    if (hit != null) {
      final matchedSegments = <TerminalLinkSegment>[];
      if (hit.id != null) {
        for (var i = spans.length - 1; i >= 0; i--) {
          final s = spans[i];
          if (s.id == hit.id && s.url == hit.url) {
            if (_isSpanValid(term, s)) {
              matchedSegments.addAll(
                _segmentsForRange(term, s.start.offset, s.end.offset),
              );
            } else {
              s.dispose();
              spans.removeAt(i);
            }
          }
        }
      } else {
        matchedSegments.addAll(
          _segmentsForRange(term, hit.start.offset, hit.end.offset),
        );
      }
      matchedSegments.sort(
        (a, b) => a.row != b.row
            ? a.row.compareTo(b.row)
            : a.startCol.compareTo(b.startCol),
      );
      if (matchedSegments.isNotEmpty) {
        return TerminalLinkMatch(
          url: hit.url,
          segments: matchedSegments,
          isOsc8: true,
        );
      }
    }
    return detectPlainTerminalLink(term, cell);
  }

  void clear() {
    _active?.start.dispose();
    _active = null;
    for (final s in _mainSpans) {
      s.dispose();
    }
    _mainSpans.clear();
    for (final s in _altSpans) {
      s.dispose();
    }
    _altSpans.clear();
  }
}

final _plainUrlPattern = RegExp(
  r'''https?://[^\s<>"'`\u0000-\u001f\u007f\u2500-\u257f\u3000-\u303f\uff00-\uffef\u4e00-\u9fff]+''',
  caseSensitive: false,
);

bool _isUrlContinuationChar(int cp) {
  if (cp <= 0x20 || cp == 0x7f) return false;
  if (cp >= 0x2500 && cp <= 0x257f) return false;
  if (cp >= 0x3000 && cp <= 0x303f) return false;
  if (cp >= 0x4e00 && cp <= 0x9fff) return false;
  if (cp >= 0xff00 && cp <= 0xffef) return false;
  return cp != 0x3c && // <
      cp != 0x3e && // >
      cp != 0x22 && // "
      cp != 0x27 && // '
      cp != 0x60; // `
}

bool _startsWithHttpScheme(BufferLine line, int viewWidth) {
  final sample = line.getText(0, math.min(8, viewWidth)).toLowerCase();
  return sample.startsWith('http://') || sample.startsWith('https://');
}

bool _canSoftJoinAltLines(BufferLine upper, BufferLine lower, int viewWidth) {
  if (viewWidth <= 1 || upper.length < viewWidth || lower.length == 0) {
    return false;
  }
  final lastCp = upper.getCodePoint(viewWidth - 1);
  if (!_isUrlContinuationChar(lastCp)) return false;
  final firstCp = lower.getCodePoint(0);
  if (!_isUrlContinuationChar(firstCp)) return false;
  if (_startsWithHttpScheme(lower, viewWidth)) return false;
  return true;
}

int _trimUrlEnd(String text, int start, int end) {
  var trimmedEnd = end;
  while (trimmedEnd > start) {
    final last = text.codeUnitAt(trimmedEnd - 1);
    if (last == 0x2e || // .
        last == 0x2c || // ,
        last == 0x3b || // ;
        last == 0x3a || // :
        last == 0x21 || // !
        last == 0x3f || // ?
        last == 0x27 || // '
        last == 0x22) {
      // "
      trimmedEnd--;
      continue;
    }
    if (last == 0x29 || last == 0x5d || last == 0x7d) {
      final open = last == 0x29
          ? 0x28
          : last == 0x5d
          ? 0x5b
          : 0x7b;
      var opens = 0;
      var closes = 0;
      for (var i = start; i < trimmedEnd; i++) {
        final c = text.codeUnitAt(i);
        if (c == open) {
          opens++;
        } else if (c == last) {
          closes++;
        }
      }
      if (closes > opens) {
        trimmedEnd--;
        continue;
      }
    }
    break;
  }
  return trimmedEnd;
}

TerminalLinkMatch? detectPlainTerminalLink(Terminal term, CellOffset cell) {
  final lines = term.buffer.lines;
  final totalLines = lines.length;
  final viewWidth = term.viewWidth;
  if (totalLines == 0 ||
      viewWidth <= 0 ||
      cell.y < 0 ||
      cell.y >= totalLines ||
      cell.x < 0 ||
      cell.x >= viewWidth) {
    return null;
  }

  const maxSpanLines = 4;
  final softWrap = term.isUsingAltBuffer;
  var startRow = cell.y;
  while (startRow > 0 && cell.y - startRow < maxSpanLines) {
    final cur = lines[startRow];
    final prev = lines[startRow - 1];
    if (cur.isWrapped || (softWrap && _canSoftJoinAltLines(prev, cur, viewWidth))) {
      startRow--;
    } else {
      break;
    }
  }
  var endRow = cell.y;
  while (endRow + 1 < totalLines && endRow - cell.y < maxSpanLines) {
    final cur = lines[endRow];
    final next = lines[endRow + 1];
    if (next.isWrapped ||
        (softWrap && _canSoftJoinAltLines(cur, next, viewWidth))) {
      endRow++;
    } else {
      break;
    }
  }

  final text = StringBuffer();
  final cellMap = <({int row, int col, int width})>[];
  for (var row = startRow; row <= endRow; row++) {
    final line = lines[row];
    final limit = math.min(line.length, viewWidth);
    final trimmed = math.min(line.getTrimmedLength(limit), limit);
    for (var col = 0; col < trimmed;) {
      final cp = line.getCodePoint(col);
      final w = line.getWidth(col);
      final step = w == 2 ? 2 : 1;
      final ch = cp == 0 ? ' ' : String.fromCharCode(cp);
      text.write(ch);
      for (var u = 0; u < ch.length; u++) {
        cellMap.add((row: row, col: col, width: step));
      }
      col += step;
    }
    if (row < endRow && trimmed < viewWidth) {
      // Preserve a logical break if a line didn't actually reach the right edge.
      text.write(' ');
      cellMap.add((row: row, col: trimmed, width: 1));
    }
  }

  final joined = text.toString();
  if (joined.isEmpty) return null;

  for (final m in _plainUrlPattern.allMatches(joined)) {
    final trimmedEnd = _trimUrlEnd(joined, m.start, m.end);
    if (trimmedEnd <= m.start) continue;
    final raw = joined.substring(m.start, trimmedEnd);
    final url = parseExternalHttpUrl(raw);
    if (url == null) continue;

    final segments = <TerminalLinkSegment>[];
    var segRow = -1;
    var segStart = -1;
    var segEnd = -1;
    for (var i = m.start; i < trimmedEnd; i++) {
      final info = cellMap[i];
      final cellEnd = math.min(viewWidth, info.col + info.width);
      if (info.row == segRow && info.col <= segEnd) {
        if (cellEnd > segEnd) segEnd = cellEnd;
      } else {
        if (segRow >= 0 && segEnd > segStart) {
          segments.add(
            TerminalLinkSegment(row: segRow, startCol: segStart, endCol: segEnd),
          );
        }
        segRow = info.row;
        segStart = info.col;
        segEnd = cellEnd;
      }
    }
    if (segRow >= 0 && segEnd > segStart) {
      segments.add(
        TerminalLinkSegment(row: segRow, startCol: segStart, endCol: segEnd),
      );
    }

    final match = TerminalLinkMatch(url: url, segments: segments);
    if (match.contains(cell)) return match;
  }
  return null;
}

CellOffset? hitTestTerminalCellMetrics(
  Size cellSize,
  Offset origin,
  Terminal term,
  Offset localPosition,
) {
  if (cellSize.width <= 0 || cellSize.height <= 0) return null;
  final x = localPosition.dx - origin.dx;
  final y = localPosition.dy - origin.dy;
  if (x < 0 || y < 0) return null;
  final col = x ~/ cellSize.width;
  final row = y ~/ cellSize.height;
  if (col < 0 || col >= term.viewWidth) return null;
  if (row < 0 || row >= term.buffer.lines.length) return null;
  return CellOffset(col, row);
}

CellOffset? hitTestTerminalCell(
  TerminalViewState viewState,
  Terminal term,
  Offset localPosition,
) {
  final render = viewState.renderTerminal;
  if (!render.hasSize) return null;
  return hitTestTerminalCellMetrics(
    render.cellSize,
    render.getOffset(const CellOffset(0, 0)),
    term,
    localPosition,
  );
}

int snapSelectionStartCol(BufferLine line, int col, int viewWidth) {
  final clamped = col.clamp(0, math.max(0, viewWidth - 1)).toInt();
  if (clamped > 0 &&
      clamped < line.length &&
      line.getCodePoint(clamped) == 0 &&
      line.getWidth(clamped - 1) == 2) {
    return clamped - 1;
  }
  return clamped;
}

int snapSelectionEndCol(BufferLine line, int col, int viewWidth) {
  final clamped = col.clamp(0, math.max(0, viewWidth - 1)).toInt();
  if (clamped < line.length && line.getWidth(clamped) == 2) {
    return math.min(viewWidth, clamped + 2);
  }
  return math.min(viewWidth, clamped + 1);
}

void selectTerminalCellRange(
  Terminal term,
  TerminalController controller,
  CellOffset fromCell,
  CellOffset toCell,
) {
  repairTerminalBufferAnchors(term);
  final lines = term.buffer.lines;
  if (lines.length == 0 || term.viewWidth <= 0) return;
  final fromRow = fromCell.y.clamp(0, lines.length - 1);
  final toRow = toCell.y.clamp(0, lines.length - 1);
  final from = CellOffset(
    fromCell.x.clamp(0, term.viewWidth - 1),
    fromRow,
  );
  final to = CellOffset(
    toCell.x.clamp(0, term.viewWidth - 1),
    toRow,
  );
  final forward = from.y < to.y || (from.y == to.y && from.x <= to.x);
  if (forward) {
    final startCol = snapSelectionStartCol(lines[from.y], from.x, term.viewWidth);
    final endCol = snapSelectionEndCol(lines[to.y], to.x, term.viewWidth);
    controller.setSelection(
      term.buffer.createAnchor(startCol, from.y),
      term.buffer.createAnchor(endCol, to.y),
    );
  } else {
    final startCol = snapSelectionStartCol(lines[to.y], to.x, term.viewWidth);
    final endCol = snapSelectionEndCol(lines[from.y], from.x, term.viewWidth);
    // Keep base at the drag origin so subsequent Shift+Click extends from it.
    controller.setSelection(
      term.buffer.createAnchor(endCol, from.y),
      term.buffer.createAnchor(startCol, to.y),
    );
  }
}

bool hasNonEmptyTerminalSelection(TerminalController controller) {
  final sel = controller.selection;
  return sel != null && sel.begin != sel.end;
}

String? decodeOsc52Payload(List<String> args) {
  if (args.length < 2) return null;
  final payload = args[1].trim();
  if (payload.isEmpty || payload == '?' || payload.length > 1400000) {
    return null;
  }
  try {
    final clean = payload.replaceAll(RegExp(r'\s+'), '');
    return utf8.decode(base64Decode(clean), allowMalformed: true);
  } catch (_) {
    return null;
  }
}
