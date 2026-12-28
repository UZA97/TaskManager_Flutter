import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/features/memo/editor_v2/block_editor.dart';
import 'package:taskmanager/features/memo/editor_v2/block_editor_controller.dart';
import 'package:taskmanager/features/memo/editor_v2/editor_block.dart';
import 'package:taskmanager/features/memo/editor_v2/table_block.dart';

Future<BlockEditorController> _pump(
  WidgetTester tester,
  EditorBlock table,
) async {
  final controller = BlockEditorController([
    table,
    EditorBlock(type: 'paragraph'),
  ]);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: BlockEditor(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Finder _cells() => find.descendant(
  of: find.byType(TableBlockView),
  matching: find.byType(TextField),
);

TextField _field(WidgetTester tester, int index) =>
    tester.widget<TextField>(_cells().at(index));

void main() {
  testWidgets('Tab moves to next cell and adds a row at the last cell', (
    tester,
  ) async {
    final table = EditorBlock.table(rows: 2, columns: 2);
    await _pump(tester, table);
    expect(_cells(), findsNWidgets(4));

    await tester.tap(_cells().at(0));
    await tester.pump();
    expect(_field(tester, 0).focusNode!.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_field(tester, 1).focusNode!.hasFocus, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_field(tester, 0).focusNode!.hasFocus, isTrue);

    // 마지막 칸에서 Tab → 새 행, 그 첫 칸으로
    await tester.tap(_cells().at(3));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_cells(), findsNWidgets(6));
    expect((table.rawData['rows'] as List).length, 3);
    expect(_field(tester, 4).focusNode!.hasFocus, isTrue);
    await tester.pump(const Duration(seconds: 2)); // 실행 취소 기록 타이머
  });

  testWidgets('Ctrl+B in a cell saves formatting next to plain rows', (
    tester,
  ) async {
    final table = EditorBlock.table(rows: 2, columns: 2);
    final controller = await _pump(tester, table);

    await tester.tap(_cells().at(2));
    await tester.enterText(_cells().at(2), 'hello');
    await tester.pump();
    final cell = _field(tester, 2).controller!;
    cell.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(controller.isMarkActive('bold'), isTrue);
    final rows = table.rawData['rows'] as List;
    expect(rows[1][0], 'hello');
    final deltas = table.rawData['cell_deltas'] as List;
    expect(deltas[1][0], [
      {
        'insert': 'hello',
        'attributes': {'bold': true},
      },
    ]);
    // 글자 서식을 끄면 칸별 서식 저장도 사라짐
    controller.toggleMark('bold');
    await tester.pumpAndSettle();
    expect(table.rawData.containsKey('cell_deltas'), isFalse);
    await tester.pump(const Duration(seconds: 2)); // 실행 취소 기록 타이머
  });

  test('cell formatting is dropped when an old client changed the text', () {
    final table = EditorBlock.object(localTableType, {
      'rows': [
        ['new text', 'b'],
      ],
      'cell_deltas': [
        [
          [
            {
              'insert': 'old',
              'attributes': {'bold': true},
            },
          ],
          [
            {
              'insert': 'b',
              'attributes': {'italic': true},
            },
          ],
        ],
      ],
    });
    final deltas = tableCellDeltasOf(table);
    expect(deltas[0][0], [
      {'insert': 'new text'},
    ]);
    expect(deltas[0][1].single['attributes'], {'italic': true});
  });
}
