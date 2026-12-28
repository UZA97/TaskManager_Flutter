import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import 'block_editor_controller.dart';
import 'editor_block.dart';
import 'styled_text_controller.dart';

/// 표 블록: rawData['rows']에 칸 글자를 2차원 목록으로 저장 (첫 행은 머리글).
/// 칸 글자 서식은 rawData['cell_deltas']에 칸마다 delta로 함께 저장
/// ('rows'는 그대로 두어 옛 버전·내보내기에서도 글자는 보임).
class TableBlockView extends StatefulWidget {
  const TableBlockView({
    super.key,
    required this.block,
    required this.editor,
    required this.onChanged,
    required this.onDelete,
    required this.onExit,
  });

  final EditorBlock block;
  final BlockEditorController editor;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  /// 첫 행에서 ↑(-1) / 마지막 행에서 ↓(1): 표 밖 윗줄·아랫줄로
  final ValueChanged<int> onExit;

  @override
  State<TableBlockView> createState() => _TableBlockViewState();
}

enum _TableAction {
  rowAbove,
  rowBelow,
  colLeft,
  colRight,
  deleteRow,
  deleteCol,
  deleteTable,
}

class _TableBlockViewState extends State<TableBlockView> {
  /// 칸 입력창 (서식 있는 글자). [_cellFocus]와 같은 모양.
  late List<List<StyledTextController>> _cells;
  late List<List<FocusNode>> _cellFocus;

  /// 마우스를 올렸는지 (표 전체 대신 버튼·손잡이만 다시 그림)
  final _hovered = ValueNotifier(false);

  /// 열 너비 (null이면 표가 줄 너비를 똑같이 나눠 씀). 크기를 조절하면 저장됨.
  List<double>? _widths;

  /// 행 최소 높이 (null이면 글자에 맞춤). 글자가 더 많으면 행은 그만큼 늘어남.
  List<double>? _heights;
  bool _resizing = false;
  List<double> _dragStartWidths = const [];
  List<double> _dragStartHeights = const [];
  double _dragDistance = 0;
  double _dragDistanceY = 0;
  final _tableKey = GlobalKey();
  late List<GlobalKey> _headerKeys;

  static const _minColumnWidth = 48.0;
  static const _minRowHeight = 32.0;

  Map<String, Object?> get _data => widget.block.rawData;

  FocusNode get _focus => widget.block.focusNode;

  /// 표나 표의 칸에 커서가 있으면 고른 상태
  bool get _selected => _focus.hasFocus;

  @override
  void initState() {
    super.initState();
    final deltas = tableCellDeltasOf(widget.block);
    _cells = [
      for (final row in deltas) [for (final delta in row) _newCell(delta)],
    ];
    _cellFocus = [
      for (final row in _cells) [for (final cell in row) cell.focusNode!],
    ];
    final widths = _data['col_widths'];
    if (widths is List && widths.length == _columns) {
      _widths = [for (final w in widths) (w as num).toDouble()];
    }
    final heights = _data['row_heights'];
    if (heights is List && heights.length == _cells.length) {
      _heights = [for (final h in heights) (h as num).toDouble()];
    }
    _headerKeys = [for (var c = 0; c < _columns; c++) GlobalKey()];
    _focus.addListener(_onFocusChanged);
  }

  /// 칸 하나 (입력창 + 포커스). 칸에 커서가 오면 툴바 서식이 이 칸에 적용됨.
  StyledTextController _newCell([List<Map<String, Object?>> delta = const []]) {
    final cell = StyledTextController.fromDelta(delta);
    final focus = FocusNode(debugLabel: 'table cell');
    cell
      ..focusNode = focus
      ..onEdited = _save;
    focus
      ..onKeyEvent = _onCellKey
      ..addListener(() {
        if (focus.hasFocus) widget.editor.setActiveCell(widget.block, cell);
      });
    return cell;
  }

  void _disposeCell(StyledTextController cell) {
    widget.editor.releaseCell(cell);
    final focus = cell.focusNode;
    cell.dispose();
    // 포커스가 다른 칸으로 옮겨간 뒤에 정리
    WidgetsBinding.instance.addPostFrameCallback((_) => focus?.dispose());
  }

  void _onFocusChanged() {
    // 칸이 아니라 표 자체를 고르면 툴바 서식은 표 칸에 적용되지 않음
    if (_focus.hasPrimaryFocus) {
      widget.editor.setActiveCell(widget.block, null);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _hovered.dispose();
    for (final row in _cells) {
      row.forEach(_disposeCell);
    }
    super.dispose();
  }

  int get _columns => _cells.isEmpty ? 0 : _cells.first.length;

  void _save() {
    _data['rows'] = [
      for (final row in _cells) [for (final cell in row) cell.text],
    ];
    // 서식이 하나라도 있을 때만 칸별 delta 저장 (없으면 글자만)
    final styled = _cells.any(
      (row) => row.any((c) => c.marks.any((m) => m.isNotEmpty)),
    );
    if (styled) {
      _data['cell_deltas'] = [
        for (final row in _cells) [for (final cell in row) cell.toDelta()],
      ];
    } else {
      _data.remove('cell_deltas');
    }
    final widths = _widths;
    if (widths == null) {
      _data.remove('col_widths');
    } else {
      _data['col_widths'] = [for (final w in widths) w.roundToDouble()];
    }
    final heights = _heights;
    if (heights == null) {
      _data.remove('row_heights');
    } else {
      _data['row_heights'] = [for (final h in heights) h.roundToDouble()];
    }
    widget.onChanged();
  }

  // ───────────── 키보드 (칸 이동·서식)

  (int, int)? _positionOf(FocusNode node) {
    for (var r = 0; r < _cellFocus.length; r++) {
      final c = _cellFocus[r].indexOf(node);
      if (c >= 0) return (r, c);
    }
    return null;
  }

  /// 칸에 커서 (처음 또는 끝)
  void _focusCell(int row, int col, {bool atEnd = true}) {
    final cell = _cells[row][col];
    cell.selection = TextSelection.collapsed(
      offset: atEnd ? cell.text.length : 0,
    );
    _cellFocus[row][col].requestFocus();
  }

  KeyEventResult _onCellKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final pos = _positionOf(node);
    if (pos == null) return KeyEventResult.ignored;
    final (row, col) = pos;
    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed;
    final shift = keyboard.isShiftPressed;
    final key = event.logicalKey;
    if (keyboard.isAltPressed) return KeyEventResult.ignored;

    if (ctrl) {
      final mark = switch (key) {
        LogicalKeyboardKey.keyB => 'bold',
        LogicalKeyboardKey.keyI => 'italic',
        LogicalKeyboardKey.keyU => 'underline',
        LogicalKeyboardKey.keyX when shift => 'strikethrough',
        _ => null,
      };
      if (mark == null) return KeyEventResult.ignored;
      widget.editor.toggleMark(mark);
      return KeyEventResult.handled;
    }

    // Tab: 다음 칸 (마지막 칸이면 새 행), Shift+Tab: 이전 칸
    if (key == LogicalKeyboardKey.tab) {
      if (shift) {
        if (col > 0) {
          _focusCell(row, col - 1);
        } else if (row > 0) {
          _focusCell(row - 1, _columns - 1);
        }
      } else if (col < _columns - 1) {
        _focusCell(row, col + 1);
      } else if (row < _cells.length - 1) {
        _focusCell(row + 1, 0);
      } else {
        _insertRow(_cells.length);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusCell(_cells.length - 1, 0);
        });
      }
      return KeyEventResult.handled;
    }

    // ↑↓: 칸 안 첫 줄/마지막 줄에서만 위아래 칸으로 (칸 안 여러 줄은 그 안에서 이동)
    final cell = _cells[row][col];
    final sel = cell.selection;
    if (!shift && sel.isValid && sel.isCollapsed) {
      if (key == LogicalKeyboardKey.arrowUp &&
          !cell.text.substring(0, sel.start).contains('\n')) {
        row > 0 ? _focusCell(row - 1, col) : widget.onExit(-1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown &&
          !cell.text.substring(sel.end).contains('\n')) {
        row < _cells.length - 1 ? _focusCell(row + 1, col) : widget.onExit(1);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  // ───────────── 크기 조절

  /// 지금 화면에 보이는 열 너비
  List<double> _currentWidths() => [
    for (var c = 0; c < _columns; c++)
      (_headerKeys[c].currentContext?.findRenderObject() as RenderBox?)
              ?.size
              .width ??
          120,
  ];

  /// 지금 화면에 보이는 행 높이
  List<double> _currentHeights() {
    final table = _tableKey.currentContext?.findRenderObject();
    return [
      for (var r = 0; r < _cells.length; r++)
        table is RenderTable && table.hasSize ? table.getRowBox(r).height : 36,
    ];
  }

  /// 표가 쓸 수 있는 최대 너비 (줄 너비)
  double get _maxTableWidth {
    final box = _tableKey.currentContext?.findRenderObject() as RenderBox?;
    final max = box?.constraints.maxWidth;
    return max == null || !max.isFinite ? 2000 : max;
  }

  void _startResize() {
    _dragStartWidths = _widths ?? _currentWidths();
    _dragStartHeights = _heights ?? _currentHeights();
    _dragDistance = 0;
    _dragDistanceY = 0;
    setState(() => _resizing = true);
  }

  /// 칸 아래 경계 끌기: 그 행만 높이거나 낮춤
  void _resizeRow(int row, double dy) {
    _dragDistanceY += dy;
    final height = max(_minRowHeight, _dragStartHeights[row] + _dragDistanceY);
    setState(() => _heights = [..._dragStartHeights]..[row] = height);
  }

  /// 열 경계 끌기: 그 열만 넓히거나 좁힘
  void _resizeColumn(int column, double dx) {
    _dragDistance += dx;
    final others =
        _dragStartWidths.fold(0.0, (sum, w) => sum + w) -
        _dragStartWidths[column];
    final width = (_dragStartWidths[column] + _dragDistance)
        .clamp(_minColumnWidth, max(_minColumnWidth, _maxTableWidth - others))
        .toDouble();
    setState(() => _widths = [..._dragStartWidths]..[column] = width);
  }

  /// 오른쪽 아래 손잡이 끌기: 모든 열·행을 같은 비율로
  void _resizeTable(Offset delta) {
    _dragDistance += delta.dx;
    _dragDistanceY += delta.dy;
    final total = _dragStartWidths.fold(0.0, (sum, w) => sum + w);
    final target = (total + _dragDistance)
        .clamp(
          _minColumnWidth * _columns,
          max(_minColumnWidth * _columns, _maxTableWidth),
        )
        .toDouble();
    final scale = target / total;
    // 세로로 거의 안 움직였으면 행 높이는 그대로 (글자에 맞춰 줄어드는 상태 유지)
    final verticalMoved = _dragDistanceY.abs() > 2;
    final totalHeight = _dragStartHeights.fold(0.0, (sum, h) => sum + h);
    final targetHeight = max(
      _minRowHeight * _cells.length,
      totalHeight + _dragDistanceY,
    );
    final scaleY = targetHeight / totalHeight;
    setState(() {
      _widths = [for (final w in _dragStartWidths) w * scale];
      if (verticalMoved) {
        _heights = [
          for (final h in _dragStartHeights) max(_minRowHeight, h * scaleY),
        ];
      }
    });
  }

  void _endResize() {
    if (!_resizing) return;
    setState(() => _resizing = false);
    _save();
  }

  /// 칸 구성이 바뀐 뒤 포커스 목록을 칸에 맞춤
  void _syncFocus() {
    _cellFocus = [
      for (final row in _cells) [for (final cell in row) cell.focusNode!],
    ];
  }

  void _insertRow(int at) {
    setState(() {
      _cells.insert(at, [for (var c = 0; c < _columns; c++) _newCell()]);
      _syncFocus();
      _heights?.insert(at, _minRowHeight);
    });
    _save();
  }

  void _insertColumn(int at) {
    setState(() {
      for (final row in _cells) {
        row.insert(at, _newCell());
      }
      _syncFocus();
      _headerKeys.insert(at, GlobalKey());
      final widths = _widths;
      if (widths != null) {
        // 새 열은 다른 열의 평균 너비
        widths.insert(at, widths.fold(0.0, (a, b) => a + b) / widths.length);
      }
    });
    _save();
  }

  void _deleteRow(int index) {
    if (_cells.length <= 1) return widget.onDelete();
    setState(() {
      _cells.removeAt(index).forEach(_disposeCell);
      _syncFocus();
      _heights?.removeAt(index);
    });
    _save();
  }

  void _deleteColumn(int index) {
    if (_columns <= 1) return widget.onDelete();
    setState(() {
      for (final row in _cells) {
        _disposeCell(row.removeAt(index));
      }
      _syncFocus();
      _headerKeys.removeAt(index);
      _widths?.removeAt(index);
    });
    _save();
  }

  Future<void> _showMenu(Offset position, int row, int col) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    PopupMenuItem<_TableAction> item(_TableAction value, String label) =>
        PopupMenuItem(
          value: value,
          height: 36,
          child: Text(label, style: const TextStyle(fontSize: 13)),
        );
    final action = await showMenu<_TableAction>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        item(_TableAction.rowAbove, '위에 행 추가'),
        item(_TableAction.rowBelow, '아래에 행 추가'),
        item(_TableAction.colLeft, '왼쪽에 열 추가'),
        item(_TableAction.colRight, '오른쪽에 열 추가'),
        const PopupMenuDivider(),
        item(_TableAction.deleteRow, '행 삭제'),
        item(_TableAction.deleteCol, '열 삭제'),
        item(_TableAction.deleteTable, '표 삭제'),
      ],
    );
    switch (action) {
      case _TableAction.rowAbove:
        _insertRow(row);
      case _TableAction.rowBelow:
        _insertRow(row + 1);
      case _TableAction.colLeft:
        _insertColumn(col);
      case _TableAction.colRight:
        _insertColumn(col + 1);
      case _TableAction.deleteRow:
        _deleteRow(row);
      case _TableAction.deleteCol:
        _deleteColumn(col);
      case _TableAction.deleteTable:
        widget.onDelete();
      case null:
    }
  }

  Widget _cell(int row, int col) {
    return GestureDetector(
      key: row == 0 ? _headerKeys[col] : null,
      onSecondaryTapDown: (details) =>
          _showMenu(details.globalPosition, row, col),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: _heights?[row] ?? 0),
        child: Stack(
          children: [
            _cellField(row, col),
            // 칸 아래 경계를 끌면 행 높이 조절
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 6,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeRow,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) => _startResize(),
                  onVerticalDragUpdate: (d) => _resizeRow(row, d.delta.dy),
                  onVerticalDragEnd: (_) => _endResize(),
                  onVerticalDragCancel: _endResize,
                ),
              ),
            ),
            // 칸 오른쪽 경계를 끌면 열 너비 조절
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: 6,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _startResize(),
                  onHorizontalDragUpdate: (d) => _resizeColumn(col, d.delta.dx),
                  onHorizontalDragEnd: (_) => _endResize(),
                  onHorizontalDragCancel: _endResize,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cellField(int row, int col) {
    final header = row == 0;
    return Container(
      color: header ? context.surfaceSoft : null,
      child: TextField(
        key: ObjectKey(_cells[row][col]),
        controller: _cells[row][col],
        focusNode: _cellFocus[row][col],
        maxLines: null,
        style: TextStyle(
          fontSize: 14,
          fontWeight: header ? FontWeight.w600 : null,
        ),
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        ),
        onChanged: (_) => _save(),
      ),
    );
  }

  /// 표 가장자리의 추가 버튼 (마우스를 올렸을 때만)
  Widget _addButton(String tooltip, VoidCallback onTap, {required bool wide}) {
    return ValueListenableBuilder<bool>(
      valueListenable: _hovered,
      builder: (context, hovered, child) => AnimatedOpacity(
        opacity: hovered ? 1 : 0,
        duration: const Duration(milliseconds: 120),
        child: child,
      ),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Container(
            width: wide ? double.infinity : 20,
            height: wide ? 20 : null,
            decoration: BoxDecoration(
              color: context.surfaceSoft,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Icon(Icons.add, size: 14, color: Colors.grey),
          ),
        ),
      ),
    );
  }

  /// 고른 표는 테두리를 강조하고, 오른쪽 아래에 전체 크기 조절 손잡이
  Widget _frame(Widget table) {
    final active = _selected || _resizing;
    return Stack(
      children: [
        table,
        if (active)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: context.accent, width: 2),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        Positioned(
          right: 0,
          bottom: 0,
          child: ValueListenableBuilder<bool>(
            valueListenable: _hovered,
            builder: (context, hovered, handle) =>
                active || hovered ? handle! : const SizedBox.shrink(),
            child: Tooltip(
              message: '끌어서 표 크기 조절',
              waitDuration: const Duration(milliseconds: 600),
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeUpLeftDownRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => _startResize(),
                  onPanUpdate: (d) => _resizeTable(d.delta),
                  onPanEnd: (_) => _endResize(),
                  onPanCancel: _endResize,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: context.accent,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(4),
                        bottomRight: Radius.circular(6),
                      ),
                    ),
                    child: const Icon(
                      Icons.open_in_full,
                      color: Colors.white,
                      size: 10,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final border = BorderSide(color: context.line);
    return MouseRegion(
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: _frame(
                      Table(
                        key: _tableKey,
                        columnWidths: _widths == null
                            ? null
                            : {
                                for (var c = 0; c < _columns; c++)
                                  c: FixedColumnWidth(_widths![c]),
                              },
                        border: TableBorder(
                          top: border,
                          bottom: border,
                          left: border,
                          right: border,
                          horizontalInside: border,
                          verticalInside: border,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        defaultVerticalAlignment:
                            TableCellVerticalAlignment.top,
                        children: [
                          for (var r = 0; r < _cells.length; r++)
                            TableRow(
                              children: [
                                for (var c = 0; c < _columns; c++) _cell(r, c),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _addButton(
                    '열 추가',
                    () => _insertColumn(_columns),
                    wide: false,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // 행 추가 버튼은 표 너비에 맞춤 (오른쪽 열 추가 버튼 자리만큼 비움)
            Padding(
              padding: const EdgeInsets.only(right: 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: _widths?.fold<double>(0, (sum, w) => sum + w),
                  child: _addButton(
                    '행 추가',
                    () => _insertRow(_cells.length),
                    wide: true,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 저장된 표 칸 글자 (형식이 깨졌으면 빈 3×3)
List<List<String>> tableRowsOf(EditorBlock block) {
  final rows = block.rawData['rows'];
  if (rows is List && rows.isNotEmpty && rows.first is List) {
    final columns = (rows.first as List).length;
    if (columns > 0) {
      return [
        for (final row in rows)
          [
            for (var c = 0; c < columns; c++)
              row is List && c < row.length ? '${row[c] ?? ''}' : '',
          ],
      ];
    }
  }
  return List.generate(3, (_) => List.filled(3, ''));
}

/// 칸마다 글자 서식(delta). 서식이 없거나, 옛 버전이 글자만 고쳐
/// 'rows'와 맞지 않으면 그 칸은 서식 없이 'rows'의 글자를 씀.
List<List<List<Map<String, Object?>>>> tableCellDeltasOf(EditorBlock block) {
  final rows = tableRowsOf(block);
  final saved = block.rawData['cell_deltas'];
  List<Map<String, Object?>> deltaOf(int r, int c, String text) {
    if (saved is List && r < saved.length) {
      final row = saved[r];
      if (row is List && c < row.length && row[c] is List) {
        final ops = [
          for (final op in row[c] as List)
            if (op is Map) Map<String, Object?>.from(op),
        ];
        final plain = ops.map((op) => op['insert']).whereType<String>().join();
        if (plain == text) return ops;
      }
    }
    return text.isEmpty
        ? const []
        : [
            {'insert': text},
          ];
  }

  return [
    for (var r = 0; r < rows.length; r++)
      [for (var c = 0; c < rows[r].length; c++) deltaOf(r, c, rows[r][c])],
  ];
}
