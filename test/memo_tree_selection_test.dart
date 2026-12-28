import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/core/database/database.dart';
import 'package:taskmanager/core/database/database_provider.dart';
import 'package:taskmanager/features/memo/data/folder_repository.dart';
import 'package:taskmanager/features/memo/data/note_repository.dart';
import 'package:taskmanager/features/memo/providers/folder_provider.dart';
import 'package:taskmanager/features/memo/providers/note_provider.dart';
import 'package:taskmanager/features/memo/views/memo_list_view.dart';

void main() {
  testWidgets('메모 목록: 하이라이트는 하나만, 새 메모 위치, Delete로 삭제', (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final folders = FolderRepository(db);
    final notes = NoteRepository(db);
    final folder = await folders.createFolder(name: '작업일지');
    Future<int> note(String title, int? folderId, double sort) async {
      final n = await notes.createNote(folderId: folderId, sortOrder: sort);
      await (db.update(db.noteTable)..where((t) => t.id.equals(n.id!))).write(
        NoteTableCompanion(title: Value(title)),
      );
      return n.id!;
    }

    final inner = await note('안쪽 메모', folder.id, 0);
    final root = await note('루트 메모', null, 2);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: Scaffold(body: MemoListView())),
      ),
    );
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(
      tester.element(find.byType(MemoListView)),
    );
    bool noteLit(int id) =>
        c.read(noteHighlightProvider) && c.read(selectedNoteProvider)?.id == id;

    // 폴더 클릭 → 폴더만 하이라이트, 다시 눌러 접어도 하이라이트 유지
    await tester.tap(find.text('작업일지'));
    await tester.pumpAndSettle();
    expect(c.read(selectedFolderProvider)?.id, folder.id);
    await tester.tap(find.text('작업일지'));
    await tester.pumpAndSettle();
    expect(c.read(selectedFolderProvider)?.id, folder.id);
    await tester.tap(find.text('작업일지'));
    await tester.pumpAndSettle();

    // 메모 클릭 → 폴더 하이라이트 풀림, 메모만 하이라이트
    await tester.tap(find.text('안쪽 메모'));
    await tester.pumpAndSettle();
    expect(c.read(selectedFolderProvider), isNull);
    expect(noteLit(inner), isTrue);

    // 폴더 클릭 → 메모는 열린 채 하이라이트만 꺼짐
    await tester.tap(find.text('작업일지'));
    await tester.pumpAndSettle();
    expect(c.read(selectedNoteProvider)?.id, inner);
    expect(noteLit(inner), isFalse);

    // 안쪽 메모를 보고 있으면 새 메모는 같은 폴더에
    await tester.tap(find.text('작업일지')); // 펼치기
    await tester.pumpAndSettle();
    await tester.tap(find.text('안쪽 메모'));
    await tester.pumpAndSettle();
    await c.read(noteListProvider.notifier).createNote();
    await tester.pumpAndSettle();
    expect(c.read(selectedNoteProvider)?.folderId, folder.id);
    expect(c.read(selectedNoteProvider)?.id, isNot(inner));

    // 빈 곳 클릭 → 하이라이트 없음, 새 메모는 최상위
    await tester.tap(find.text('작업일지')); // 접기 (폴더 하이라이트)
    await tester.pumpAndSettle();
    expect(c.read(selectedFolderProvider)?.id, folder.id);
    await tester.tapAt(const Offset(200, 650));
    await tester.pumpAndSettle();
    expect(c.read(selectedFolderProvider), isNull);
    expect(c.read(noteHighlightProvider), isFalse);
    await c.read(noteListProvider.notifier).createNote();
    await tester.pumpAndSettle();
    expect(c.read(selectedNoteProvider)?.folderId, isNull);

    // 메모 선택 후 Delete → 휴지통으로
    await tester.tap(find.text('루트 메모'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    final rootRow = await (db.select(
      db.noteTable,
    )..where((t) => t.id.equals(root))).getSingle();
    expect(rootRow.deletedAt, isNotNull);
    expect(find.text('루트 메모'), findsNothing);

    // 폴더 선택 후 Delete → 확인 창 → 삭제
    await tester.tap(find.text('작업일지'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('폴더 삭제'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text('작업일지'), findsNothing);
    expect(c.read(selectedFolderProvider), isNull);
  });

  testWidgets('즐겨찾기에서 메모를 열면 트리에서 위치를 펼쳐 보여줌 (이미 펼친 폴더는 그대로)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final folders = FolderRepository(db);
    final notes = NoteRepository(db);
    final outer = await folders.createFolder(name: '바깥 폴더');
    final sub = await folders.createFolder(name: '안쪽 폴더', parentId: outer.id);
    final other = await folders.createFolder(name: '다른 폴더');
    Future<void> favNote(String title, int folderId, double order) async {
      final n = await notes.createNote(folderId: folderId, sortOrder: 0);
      await (db.update(db.noteTable)..where((t) => t.id.equals(n.id!))).write(
        NoteTableCompanion(title: Value(title)),
      );
      await notes.toggleFavorite(n.id!, true, order);
    }

    await favNote('깊은 메모', sub.id!, 1);
    await favNote('다른 메모', other.id!, 2);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: Scaffold(body: MemoListView())),
      ),
    );
    await tester.pumpAndSettle();
    // 처음엔 즐겨찾기에만 보임 (트리는 접혀 있음)
    expect(find.text('깊은 메모'), findsOneWidget);
    expect(find.text('안쪽 폴더'), findsNothing);

    // 즐겨찾기에서 누르면 조상 폴더가 모두 펼쳐져 트리에도 보임
    await tester.tap(find.text('깊은 메모'));
    await tester.pumpAndSettle();
    expect(find.text('안쪽 폴더'), findsOneWidget);
    expect(find.text('깊은 메모'), findsNWidgets(2));

    // 다른 즐겨찾기 메모를 눌러도 앞서 펼친 폴더는 그대로
    await tester.tap(find.text('다른 메모'));
    await tester.pumpAndSettle();
    expect(find.text('다른 메모'), findsNWidgets(2));
    expect(find.text('깊은 메모'), findsNWidgets(2));

    // 펼치기 요청은 한 번만: 바깥 폴더를 접었다 다시 열면 안쪽 폴더는 접힌 채
    await tester.tap(find.text('바깥 폴더'));
    await tester.pumpAndSettle();
    expect(find.text('안쪽 폴더'), findsNothing);
    await tester.tap(find.text('바깥 폴더'));
    await tester.pumpAndSettle();
    expect(find.text('안쪽 폴더'), findsOneWidget);
    expect(find.text('깊은 메모'), findsOneWidget);
  });

  testWidgets('즐겨찾기에서 연 메모가 트리 아래쪽 멀리 있으면 그 줄까지 스크롤', (tester) async {
    tester.view.physicalSize = const Size(400, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final folders = FolderRepository(db);
    final notes = NoteRepository(db);
    // 루트 메모 80개 뒤에 폴더 (트리 맨 아래)
    for (var i = 0; i < 80; i++) {
      await notes.createNote(sortOrder: i.toDouble());
    }
    final last = await folders.createFolder(name: '맨 아래 폴더');
    await (db.update(db.folderTable)..where((t) => t.id.equals(last.id!)))
        .write(const FolderTableCompanion(sortOrder: Value(1000)));
    final n = await notes.createNote(folderId: last.id, sortOrder: 0);
    await (db.update(db.noteTable)..where((t) => t.id.equals(n.id!))).write(
      const NoteTableCompanion(title: Value('멀리 있는 메모')),
    );
    await notes.toggleFavorite(n.id!, true, 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: Scaffold(body: MemoListView())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('맨 아래 폴더'), findsNothing); // 화면 밖이라 아직 안 만들어짐

    await tester.tap(find.text('멀리 있는 메모'));
    await tester.pumpAndSettle();
    final row = find.text('멀리 있는 메모');
    expect(row, findsOneWidget);
    // 트리 줄이 화면 안에 (즐겨찾기 줄은 위로 밀려남)
    expect(find.text('맨 아래 폴더'), findsOneWidget);
    final rect = tester.getRect(row);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(500));
  });
}
