import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/core/database/pending_saves.dart';

void main() {
  test('flushAll runs every registered save, even if one fails', () async {
    final ran = <String>[];
    Future<void> a() async => ran.add('a');
    Future<void> broken() async => throw StateError('db');
    Future<void> b() async => ran.add('b');

    PendingSaves.register(a);
    PendingSaves.register(broken);
    PendingSaves.register(b);
    await PendingSaves.flushAll();
    expect(ran, containsAll(['a', 'b']));

    // 화면이 닫혀 등록을 뺀 저장은 더 이상 부르지 않음
    PendingSaves.unregister(a);
    PendingSaves.unregister(broken);
    PendingSaves.unregister(b);
    ran.clear();
    await PendingSaves.flushAll();
    expect(ran, isEmpty);
  });
}
