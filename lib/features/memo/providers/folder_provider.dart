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
