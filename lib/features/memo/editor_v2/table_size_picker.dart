import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// 툴바 표 버튼: 칸 격자에 마우스를 올려 크기를 고르면 (행, 열)을 돌려줌.
/// 툴바가 화면 아래에 있으므로 버튼 위쪽에 펼침.
Future<(int, int)?> showTableSizePicker(BuildContext buttonContext) {
  final box = buttonContext.findRenderObject() as RenderBox;
  final overlay =
      Overlay.of(buttonContext).context.findRenderObject() as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  return showMenu<(int, int)>(
    context: buttonContext,
    position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
    items: [const _TableSizeEntry()],
  );
}

class _TableSizeEntry extends PopupMenuEntry<(int, int)> {
  const _TableSizeEntry();

  static const maxRows = 8;
  static const maxColumns = 10;
  static const cell = 18.0;
  static const gap = 3.0;

  @override
  double get height => maxRows * (cell + gap) + 40;

  @override
  bool represents((int, int)? value) => false;

  @override
  State<_TableSizeEntry> createState() => _TableSizeEntryState();
}

class _TableSizeEntryState extends State<_TableSizeEntry> {
  /// 마우스가 가리키는 크기 (처음엔 3×3)
  int _rows = 3;
  int _columns = 3;

  void _hover(Offset local) {
    const step = _TableSizeEntry.cell + _TableSizeEntry.gap;
    final columns = (local.dx ~/ step + 1).clamp(1, _TableSizeEntry.maxColumns);
    final rows = (local.dy ~/ step + 1).clamp(1, _TableSizeEntry.maxRows);
    if (rows != _rows || columns != _columns) {
      setState(() {
        _rows = rows;
        _columns = columns;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const step = _TableSizeEntry.cell + _TableSizeEntry.gap;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '표 $_rows × $_columns',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            onHover: (e) => _hover(e.localPosition),
            child: GestureDetector(
              key: const Key('table-size-grid'),
              onTapUp: (d) {
                _hover(d.localPosition);
                Navigator.of(context).pop((_rows, _columns));
              },
              child: SizedBox(
                width: _TableSizeEntry.maxColumns * step - _TableSizeEntry.gap,
                height: _TableSizeEntry.maxRows * step - _TableSizeEntry.gap,
                child: CustomPaint(
                  painter: _GridPainter(
                    rows: _rows,
                    columns: _columns,
                    on: context.accent,
                    off: context.line,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.rows,
    required this.columns,
    required this.on,
    required this.off,
  });

  final int rows;
  final int columns;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    const step = _TableSizeEntry.cell + _TableSizeEntry.gap;
    final fill = Paint();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var r = 0; r < _TableSizeEntry.maxRows; r++) {
      for (var c = 0; c < _TableSizeEntry.maxColumns; c++) {
        final selected = r < rows && c < columns;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            c * step,
            r * step,
            _TableSizeEntry.cell,
            _TableSizeEntry.cell,
          ).deflate(0.5),
          const Radius.circular(3),
        );
        if (selected) {
          canvas.drawRRect(rect, fill..color = on.withValues(alpha: 0.25));
        }
        canvas.drawRRect(rect, stroke..color = selected ? on : off);
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.rows != rows ||
      old.columns != columns ||
      old.on != on ||
      old.off != off;
}
