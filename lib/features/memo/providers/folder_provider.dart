import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/folder_repository.dart';
import '../data/note_repository.dart';
import '../models/folder.dart';
import '../models/note.dart';
import 'note_provider.dart';
import 'tab_provider.dart';

// 전체 폴더 상태
class FolderListNotifier extends AsyncNotifier<List<Folder>> {
  @override
  Future<List<Folder>> build() async {
    final repo = ref.watch(folderRepositoryProvider);
    return repo.getAllFolders();
  }

  Future<void> moveFolderWithOrder(
    int id,
    int? newParentId,
    double newSortOrder,
  ) async {
    final allFolders = state.value ?? [];
    final repo = ref.read(folderRepositoryProvider);

    // 순환 참조 방지
    final descendants = repo.collectDescendantIds(allFolders, id);
    if (newParentId != null && descendants.contains(newParentId)) return;

    await repo.moveFolder(id, newParentId);
    await repo.updateSortOrder(id, newSortOrder);
    ref.invalidateSelf();
  }

  Future<void> createFolder({required String name, int? parentId}) async {
    final repo = ref.read(folderRepositoryProvider);
    await repo.createFolder(name: name, parentId: parentId);
    ref.invalidateSelf();
  }

  Future<void> renameFolder(int id, String name) async {
    final repo = ref.read(folderRepositoryProvider);
    await repo.renameFolder(id, name);
    ref.invalidateSelf();
  }

  Future<void> deleteFolder(int id) async {
    final repo = ref.read(folderRepositoryProvider);
    final allFolders = state.value ?? [];

    // 하위 폴더 id 전부 수집
    final folderIds = repo.collectDescendantIds(allFolders, id);

    // 각 폴더의 메모는 휴지통으로 (복원 시 폴더가 없으면 루트로 감)
    final noteRepo = ref.read(noteRepositoryProvider);
    final deletedNoteIds = <int>{};
    for (final folderId in folderIds) {
      deletedNoteIds.addAll(await noteRepo.deleteNotesByFolder(folderId));
    }

    // 폴더 삭제 (하위부터 역순으로)
    for (final folderId in folderIds.reversed) {
      await repo.deleteFolder(folderId);
    }

    // 삭제된 폴더/메모를 가리키던 선택·탭 정리
    if (folderIds.contains(ref.read(selectedFolderProvider)?.id)) {
      ref.read(selectedFolderProvider.notifier).clear();
    }
    if (deletedNoteIds.contains(ref.read(selectedNoteProvider)?.id)) {
      ref.read(selectedNoteProvider.notifier).select(null);
    }
    final openTabs = ref.read(tabProvider).value?.tabNoteIds ?? const <int>[];
    for (final noteId in openTabs.where(deletedNoteIds.contains).toList()) {
      await ref.read(tabProvider.notifier).closeTab(noteId);
    }

    ref.invalidateSelf();
    ref.invalidate(noteListProvider);
    ref.invalidate(trashProvider);
  }

  Future<void> moveFolder(int id, int? newParentId) async {
    // 순환 참조 방지 — 자기 자신이나 자손으로 이동 불가
    final allFolders = state.value ?? [];
    final repo = ref.read(folderRepositoryProvider);
    final descendantIds = repo.collectDescendantIds(allFolders, id);
    if (newParentId != null && descendantIds.contains(newParentId)) return;

    await repo.moveFolder(id, newParentId);
    ref.invalidateSelf();
  }

  Future<void> togglePin(int id, bool isPinned) async {
    final repo = ref.read(folderRepositoryProvider);
    await repo.togglePin(id, isPinned);
    ref.invalidateSelf();
  }

  Future<void> toggleFavorite(int id, bool isFavorite) async {
    final repo = ref.read(folderRepositoryProvider);
    final folders = state.value ?? [];
    final maxOrder = folders
        .where((f) => f.isFavorite)
        .fold(
          0.0,
          (max, f) => f.favoriteSortOrder > max ? f.favoriteSortOrder : max,
        );
    await repo.toggleFavorite(
      id,
      isFavorite,
      isFavorite ? maxOrder + 1.0 : 0.0,
    );
    ref.invalidateSelf();
  }

  Future<void> updateFolderFavoriteSortOrder(int id, double sortOrder) async {
    final repo = ref.read(folderRepositoryProvider);
    await repo.updateFavoriteSortOrder(id, sortOrder);
    ref.invalidateSelf();
  }
}

final folderListProvider =
    AsyncNotifierProvider<FolderListNotifier, List<Folder>>(
      FolderListNotifier.new,
    );

// 메모 목록에서 하이라이트된 폴더 (한 번에 폴더·메모 중 하나만 하이라이트)
// - 폴더를 누르면 그 폴더만 하이라이트 (열린 메모는 그대로, 목록 하이라이트만 꺼짐)
// - 메모를 열면 폴더 하이라이트는 풀림
// - 새 메모는 하이라이트된 폴더 → 하이라이트된 메모의 폴더 → 최상위 순으로 만들어짐
class SelectedFolderNotifier extends Notifier<Folder?> {
  @override
  Folder? build() => null;

  void select(Folder? folder) {
    state = folder;
    if (folder != null) ref.read(noteHighlightProvider.notifier).set(false);
  }

  void clear() => state = null;
}

/// 열린 메모를 목록에서 하이라이트할지 (폴더를 누르거나 빈 곳을 누르면 꺼짐)
class NoteHighlightNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}

final noteHighlightProvider = NotifierProvider<NoteHighlightNotifier, bool>(
  NoteHighlightNotifier.new,
);

/// 트리에서 위치를 보여 달라는 메모 (즐겨찾기에서 메모를 열 때).
/// [folderIds]: 펼칠 조상 폴더, [noteId]: 펼친 뒤 화면에 보이게 스크롤할 메모.
typedef TreeReveal = ({int? noteId, Set<int> folderIds});

/// 폴더 노드는 펼치기만 하고 접지 않음 → 다른 메모를 눌러도 펼친 채로 남음.
/// 펼친 뒤에는 비움 (나중에 폴더를 접었다 열 때 하위 폴더가 다시 펼쳐지지 않게)
class FolderRevealNotifier extends Notifier<TreeReveal> {
  static const TreeReveal none = (noteId: null, folderIds: <int>{});

  @override
  TreeReveal build() => none;

  /// [note]가 든 폴더와 그 조상 폴더를 모두 펼치고 그 메모로 스크롤
  void revealNote(Note note) {
    final byId = {
      for (final f in ref.read(folderListProvider).value ?? const <Folder>[])
        f.id: f,
    };
    final ids = <int>{};
    int? id = note.folderId;
    while (id != null && ids.add(id)) {
      id = byId[id]?.parentId;
    }
    state = (noteId: note.id, folderIds: ids);
  }

  /// 아직 스크롤해 보여 주지 못한 메모 (트리에 그 줄이 만들어지면 그 줄이 처리)
  int? get pendingNoteId => state.noteId;

  /// 스크롤까지 끝났거나 포기함 (펼치기 요청도 함께 비움 —
  /// 나중에 폴더를 접었다 열 때 하위 폴더가 다시 펼쳐지지 않게)
  void clear() {
    if (state.noteId != null || state.folderIds.isNotEmpty) state = none;
  }
}

final folderRevealProvider =
    NotifierProvider<FolderRevealNotifier, TreeReveal>(
      FolderRevealNotifier.new,
    );

final selectedFolderProvider =
    NotifierProvider<SelectedFolderNotifier, Folder?>(
      SelectedFolderNotifier.new,
    );

// 선택된 폴더의 메모만 필터
final filteredNotesProvider = Provider<List<Note>>((ref) {
  final notes = ref.watch(noteListProvider).value ?? [];
  final selectedFolder = ref.watch(selectedFolderProvider);
  // null이면 루트 메모 (folderId == null)
  return notes.where((n) => n.folderId == selectedFolder?.id).toList();
});
