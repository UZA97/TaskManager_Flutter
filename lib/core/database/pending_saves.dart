/// 몇 초 모았다가 저장하는 화면(메모 편집 등)의 대기 중인 저장을
/// 앱 종료·드라이브 업로드·업데이트 직전에 바로 실행시키는 곳.
class PendingSaves {
  PendingSaves._();

  static final _flushers = <Future<void> Function()>{};

  static void register(Future<void> Function() flush) => _flushers.add(flush);

  static void unregister(Future<void> Function() flush) =>
      _flushers.remove(flush);

  /// 대기 중인 저장을 모두 끝냄 (저장 하나가 실패해도 나머지는 진행)
  static Future<void> flushAll() async {
    await Future.wait([
      for (final flush in _flushers.toList())
        flush().catchError((Object _) {}),
    ]);
  }
}
