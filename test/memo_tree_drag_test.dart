import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/core/database/database.dart';
import 'package:taskmanager/core/database/database_provider.dart';
import 'package:taskmanager/features/memo/data/folder_repository.dart';
import 'package:taskmanager/features/memo/data/note_repository.dart';
import 'package:taskmanager/features/memo/views/memo_list_view.dart';

/// [from]을 눌러 [to]까지 끌어다 놓음
Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final g = await tester.startGesture(from);
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveBy(const Offset(0, 8));
  await tester.pump();
  await g.moveTo(to);
  await tester.pump();
  await g.moveTo(to + const Offset(0, 0.5));
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('메모 목록: 폴더 안 메모를 끌어 폴더 밖 최상위로', (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final folders = FolderRepository(db);
    final notes = NoteRepository(db);
    final folder = await folders.createFolder(name: '작업일지');
    await folders.updateSortOrder(folder.id!, 1);
    Future<int> note(String title, int? folderId, double sort) async {
      final n = await notes.createNote(folderId: folderId, sortOrder: sort);
      await (db.update(db.noteTable)..where((t) => t.id.equals(n.id!))).write(
        NoteTableCompanion(title: Value(title)),
      );
      return n.id!;
    }

    final ai = await note('AI', folder.id, 0);
    final root = await note('루트 메모', null, 2);
    Future<NoteTableData> row(int id) =>
        (db.select(db.noteTable)..where((t) => t.id.equals(id))).getSingle();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: Scaffold(body: MemoListView())),
      ),
    );
    await tester.pumpAndSettle();

    // 폴더를 펼침
    await tester.tap(find.text('작업일지'));
    await tester.pumpAndSettle();
    expect(find.text('AI'), findsOneWidget);

    // 폴더 줄 위쪽 가장자리에 놓으면 폴더 앞(최상위 맨 위)
    final folderTop = tester.getRect(find.text('작업일지')).center.dy - 12;
    await _drag(
      tester,
      tester.getCenter(find.text('AI')),
      Offset(150, folderTop),
    );
    var aiRow = await row(ai);
    expect(aiRow.folderId, isNull);
    expect(aiRow.sortOrder, lessThan(1));

    // 폴더 줄 가운데에 놓으면 폴더 안
    await _drag(
      tester,
      tester.getCenter(find.text('루트 메모')),
      tester.getCenter(find.text('작업일지')),
    );
    expect((await row(root)).folderId, folder.id);

    // 메모 줄 아래쪽 절반에 놓으면 그 뒤 (최상위)
    final aiRect = tester.getRect(find.text('AI'));
    await _drag(
      tester,
      tester.getCenter(find.text('루트 메모')),
      Offset(150, aiRect.center.dy + 7),
    );
    final rootRow = await row(root);
    aiRow = await row(ai);
    expect(rootRow.folderId, isNull);
    expect(rootRow.sortOrder, greaterThan(aiRow.sortOrder));
    expect(rootRow.sortOrder, lessThan(1));

    // 목록 아래 빈 곳에 놓으면 최상위 맨 끝
    await _drag(
      tester,
      tester.getCenter(find.text('AI')),
      tester.getCenter(find.byKey(const ValueKey('memo-tree-root-end'))),
    );
    aiRow = await row(ai);
    expect(aiRow.folderId, isNull);
    expect(aiRow.sortOrder, greaterThan(1));
  });
}
