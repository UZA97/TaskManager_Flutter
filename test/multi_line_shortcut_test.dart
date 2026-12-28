import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/features/memo/editor_v2/block_editor.dart';
import 'package:taskmanager/features/memo/editor_v2/block_editor_controller.dart';
import 'package:taskmanager/features/memo/editor_v2/editor_block.dart';

EditorBlock _line(String text) => EditorBlock(
  type: 'paragraph',
  delta: [
    {'insert': text},
  ],
);

/// 'first' ~ 'second' 두 줄 전체를 선택한 에디터 (커서는 둘째 줄)
Future<BlockEditorController> _selectTwoLines(WidgetTester tester) async {
  final controller = BlockEditorController([
    _line('first'),
    _line('second'),
    _line('third'),
  ]);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: BlockEditor(controller: controller)),
    ),
  );
  final first = controller.blocks[0];
  final second = controller.blocks[1];
  controller.focus(second, second.controller.text.length);
  await tester.pumpAndSettle();
  controller.setSelection(
    BlockSelection(first, 0, second, second.controller.text.length),
  );
  await tester.pump();
  return controller;
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

List<String> _texts(BlockEditorController c) => [
  for (final b in c.blocks) b.controller.text,
];

void main() {
  testWidgets('ctrl+shift+x on several lines strikes through, not cut', (
    tester,
  ) async {
    final controller = await _selectTwoLines(tester);
    await _press(tester, LogicalKeyboardKey.keyX, ctrl: true, shift: true);

    expect(_texts(controller), ['first', 'second', 'third']);
    expect(controller.isMarkActive('strikethrough'), isTrue);
    expect(
      controller.blocks[0].controller.rangeHas('strikethrough', true, 0, 5),
      isTrue,
    );
    expect(controller.blocks[2].controller.marks.first, isEmpty);
    await tester.pump(const Duration(seconds: 2)); // 실행 취소 기록 타이머
  });

  testWidgets(
    'ctrl+shift+c on several lines inserts a code block, keeps text',
    (tester) async {
      final controller = await _selectTwoLines(tester);
      await _press(tester, LogicalKeyboardKey.keyC, ctrl: true, shift: true);

      expect(controller.selection, isNull);
      expect(
        controller.blocks.where((b) => b.type == localCodeType),
        hasLength(1),
      );
      expect(
        _texts(controller).where((t) => t.isNotEmpty),
        containsAll(['first', 'second', 'third']),
      );
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('ctrl+shift+r aligns every selected line', (tester) async {
    final controller = await _selectTwoLines(tester);
    await _press(tester, LogicalKeyboardKey.keyR, ctrl: true, shift: true);

    expect(controller.blocks[0].align, 'right');
    expect(controller.blocks[1].align, 'right');
    expect(controller.blocks[2].align, isNot('right')); // 선택 밖 줄은 그대로
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('alt+down moves every selected line together', (tester) async {
    final controller = await _selectTwoLines(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown, alt: true);

    expect(_texts(controller), ['third', 'first', 'second']);
    expect(controller.selection, isNotNull); // 선택은 그대로

    await _press(tester, LogicalKeyboardKey.arrowUp, alt: true);
    expect(_texts(controller), ['first', 'second', 'third']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('ctrl+x on several lines still cuts', (tester) async {
    final controller = await _selectTwoLines(tester);
    await _press(tester, LogicalKeyboardKey.keyX, ctrl: true);

    expect(_texts(controller).join('|'), isNot(contains('first')));
    expect(_texts(controller), contains('third'));
    await tester.pump(const Duration(seconds: 2));
  });
}
