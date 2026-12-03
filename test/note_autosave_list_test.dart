import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/core/database/database.dart';
import 'package:taskmanager/core/database/database_provider.dart';
import 'package:taskmanager/features/memo/data/note_repository.dart';
import 'package:taskmanager/features/memo/providers/note_provider.dart';

void main() {
  test('자동 저장: 제목이 그대로면 목록을 바꾸지 않음, 제목이 바뀌면 제목만 반영', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final c = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(c.dispose);

    final created = await NoteRepository(db).createNote(sortOrder: 0);
    final list = c.read(noteListProvider.notifier);
    await c.read(noteListProvider.future);
    expect(c.read(noteListProvider).value!.single.contentLoaded, isFalse);

    var changes = 0;
    c.listen(noteListProvider, (_, _) => changes++);
    final before = c.read(noteListProvider).value!;
    final listed = before.single;

    // 본문만 바뀜 → DB에는 저장, 목록은 그대로
    await list.saveNote(listed.copyWith(content: '{"document":{}}'));
    expect(changes, 0);
    expect(identical(c.read(noteListProvider).value, before), isTrue);
    final saved = await list.loadContent(listed);
    expect(saved.content, '{"document":{}}');

    // 제목이 바뀜 → 목록에 제목 반영 (본문은 목록에 들고 있지 않음)
    await list.saveNote(listed.copyWith(title: '새 제목', content: 'x'));
    expect(changes, 1);
    final after = c.read(noteListProvider).value!.single;
    expect(after.id, created.id);
    expect(after.title, '새 제목');
    expect(after.contentLoaded, isFalse);
  });
}
