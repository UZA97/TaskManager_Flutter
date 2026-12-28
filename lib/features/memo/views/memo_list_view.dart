import 'dart:async';
import 'package:taskmanager/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/folder.dart';
import '../models/note.dart';
import '../providers/folder_provider.dart';
import '../providers/note_provider.dart';
import '../data/note_repository.dart';
import '../data/folder_repository.dart';
import '../models/tree_drag_data.dart';

class MemoListView extends ConsumerStatefulWidget {
  const MemoListView({super.key});

  @override
  ConsumerState<MemoListView> createState() => _MemoListViewState();
}

class _MemoListViewState extends ConsumerState<MemoListView> {
  /// 목록을 누르면 목록이 키 입력을 받음 (Delete로 하이라이트된 항목 삭제)
  final _treeFocus = FocusNode(debugLabel: 'memo-tree');

  @override
  void dispose() {
    _treeFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onTreeKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.delete) {
      return KeyEventResult.ignored;
    }
    final folder = ref.read(selectedFolderProvider);
    if (folder != null) {
      _confirmDeleteFolder(context, ref, folder);
      return KeyEventResult.handled;
    }
    final note = ref.read(selectedNoteProvider);
    if (note != null && ref.read(noteHighlightProvider)) {
      ref.read(noteListProvider.notifier).deleteNote(note.id!);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final foldersAsync = ref.watch(folderListProvider);
    final notesAsync = ref.watch(noteListProvider);

    return Column(
      children: [
        // 상단: 제목과 새 폴더·새 메모 버튼
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
          child: _buildActionBar(context, ref),
        ),

        // 검색창: 현재 메모 목록을 빠르게 필터링합니다.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _buildSearchField(context, ref),
        ),

        const SizedBox(height: 10),

        // 트리 형태의 폴더/메모 구조를 렌더링합니다.
        Expanded(
          child: Focus(
            focusNode: _treeFocus,
            onKeyEvent: _onTreeKey,
            child: _TreeFocus(
              node: _treeFocus,
              // 항목이 아닌 빈 곳을 누르면 하이라이트를 모두 끔 (새 메모는 최상위에)
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _treeFocus.requestFocus();
                  ref.read(selectedFolderProvider.notifier).clear();
                  ref.read(noteHighlightProvider.notifier).set(false);
                },
                child: foldersAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('오류: $e')),
                  data: (folders) => notesAsync.when(
                    // 검색어가 바뀌어 다시 읽는 동안에도 이전 목록 유지 (깜빡임·펼침 상태 유지)
                    skipLoadingOnReload: true,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(child: Text('오류: $e')),
                    data: (notes) => _FolderTree(folders: folders, notes: notes),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 메모 목록 상단의 폴더/메모 생성 버튼을 구성합니다.
  Widget _buildActionBar(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    ButtonStyle square(Color? background, Color? foreground) =>
        IconButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        );
    return Row(
      children: [
        const Expanded(
          child: Text(
            '메모',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: '새 폴더',
          onPressed: () => _showCreateFolderDialog(context, ref, null),
          icon: const Icon(Icons.create_new_folder_outlined, size: 17),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          style: square(scheme.surfaceContainerHigh, scheme.onSurface),
        ),
        const SizedBox(width: 6),
        // 툴팁에 새 메모가 들어갈 곳을 보여줌 (이 버튼만 다시 그림)
        Consumer(
          builder: (context, ref, _) {
            final folderId = ref.watch(newNoteFolderIdProvider);
            final folderName = folderId == null
                ? null
                : ref.watch(
                    folderListProvider.select(
                      (s) => s.value
                          ?.where((f) => f.id == folderId)
                          .firstOrNull
                          ?.name,
                    ),
                  );
            return IconButton(
              tooltip: folderId == null
                  ? '새 메모 (최상위)'
                  : folderName == null
                  ? '새 메모'
                  : "새 메모 ('$folderName' 폴더)",
              onPressed: () =>
                  ref.read(noteListProvider.notifier).createNote(),
              icon: const Icon(Icons.add, size: 18),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              style: square(context.accent, scheme.onPrimary),
            );
          },
        ),
      ],
    );
  }

  /// 메모 목록 검색 입력창을 구성합니다.
  Widget _buildSearchField(BuildContext context, WidgetRef ref) {
    return const _SearchField();
  }

  /// 새 폴더를 생성하기 위한 다이얼로그를 표시합니다.
  void _showCreateFolderDialog(
    BuildContext context,
    WidgetRef ref,
    int? parentId,
  ) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('새 폴더'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '폴더 이름'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                ref
                    .read(folderListProvider.notifier)
                    .createFolder(name: controller.text, parentId: parentId);
                Navigator.pop(context);
              }
            },
            child: const Text('만들기'),
          ),
        ],
      ),
    );
  }
}

/// 목록의 키 입력 포커스. 항목을 누르면 목록이 포커스를 받아 Delete가 동작함
class _TreeFocus extends InheritedWidget {
  const _TreeFocus({required this.node, required super.child});

  final FocusNode node;

  static void request(BuildContext context) => context
      .getInheritedWidgetOfExactType<_TreeFocus>()
      ?.node
      .requestFocus();

  @override
  bool updateShouldNotify(_TreeFocus oldWidget) => node != oldWidget.node;
}

/// 폴더 삭제 확인 (하위 폴더도 삭제, 안의 메모는 휴지통으로)
void _confirmDeleteFolder(BuildContext context, WidgetRef ref, Folder folder) {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('폴더 삭제'),
      content: Text(
        '"${folder.name}" 폴더와 하위 폴더가 삭제되고, 안의 메모는 휴지통으로 이동합니다. 계속할까요?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        TextButton(
          autofocus: true,
          onPressed: () {
            ref.read(folderListProvider.notifier).deleteFolder(folder.id!);
            Navigator.pop(context);
          },
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('삭제'),
        ),
      ],
    ),
  );
}

// 검색창: 입력이 멈춘 뒤(300ms) 검색어 반영 → 목록은 검색어를 구독해 다시 읽음
class _SearchField extends ConsumerStatefulWidget {
  const _SearchField();

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  late final _controller = TextEditingController(
    text: ref.read(searchQueryProvider),
  );
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) ref.read(searchQueryProvider.notifier).update(value);
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: '검색',
        prefixIcon: const Icon(Icons.search, size: 17),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: context.accent),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 9),
        isDense: true,
      ),
      onChanged: _onChanged,
    );
  }
}

// 트리 루트
class _FolderTree extends ConsumerWidget {
  final List<Folder> folders;
  final List<Note> notes;

  const _FolderTree({required this.folders, required this.notes});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchQuery = ref.watch(searchQueryProvider);

    if (searchQuery.isNotEmpty) {
      return _buildSearchResult(searchQuery);
    }
    final index = _TreeIndex(folders, notes);

    final favFolders = folders.where((f) => f.isFavorite).toList()
      ..sort((a, b) => a.favoriteSortOrder.compareTo(b.favoriteSortOrder));
    final favNotes = notes.where((n) => n.isFavorite).toList()
      ..sort((a, b) => a.favoriteSortOrder.compareTo(b.favoriteSortOrder));

    final rootFolders = folders.where((f) => f.parentId == null).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final rootNotes = notes.where((n) => n.folderId == null).toList()
      ..sort((a, b) => (a.sortOrder ?? 0.0).compareTo(b.sortOrder ?? 0.0));

    final favItems = [
      ...favFolders.map((f) => _TreeItem.folder(f)),
      ...favNotes.map((n) => _TreeItem.note(n)),
    ]..sort((a, b) => a.favoriteSortOrder.compareTo(b.favoriteSortOrder));

    final favWidgets = <Widget>[];

    // 즐겨찾기 첫 번째 DropIndicator
    favWidgets.add(
      _FavoriteDropIndicator(
        beforeSortOrder: favItems.isEmpty
            ? 0.0
            : favItems.first.favoriteSortOrder - 1.0,
        afterSortOrder: favItems.isEmpty
            ? 1.0
            : favItems.first.favoriteSortOrder,
      ),
    );

    for (int i = 0; i < favItems.length; i++) {
      final item = favItems[i];
      if (item.isFolder) {
        favWidgets.add(
          _FavoriteItem(
            folder: item.folder!,
            allFolders: folders,
            allNotes: notes,
          ),
        );
      } else {
        favWidgets.add(_FavoriteNoteItem(note: item.note!));
      }

      final after = i < favItems.length - 1
          ? favItems[i + 1].favoriteSortOrder
          : favItems[i].favoriteSortOrder + 1.0;

      favWidgets.add(
        _FavoriteDropIndicator(
          beforeSortOrder: favItems[i].favoriteSortOrder,
          afterSortOrder: after,
        ),
      );
    }

    // 일반 트리
    final allItems = [
      ...rootFolders.map((f) => _TreeItem.folder(f)),
      ...rootNotes.map((n) => _TreeItem.note(n)),
    ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final normalWidgets = <Widget>[];
    normalWidgets.add(
      _DropIndicator(
        parentId: null,
        beforeSortOrder: allItems.isEmpty
            ? 0.0
            : allItems.first.sortOrder - 1.0,
        afterSortOrder: allItems.isEmpty ? 1.0 : allItems.first.sortOrder,
      ),
    );

    for (int i = 0; i < allItems.length; i++) {
      final item = allItems[i];
      final prev = i > 0 ? allItems[i - 1].sortOrder : null;
      final next = i < allItems.length - 1 ? allItems[i + 1].sortOrder : null;
      if (item.isFolder) {
        normalWidgets.add(
          _FolderNode(
            key: ValueKey('folder-${item.folder!.id}'),
            folder: item.folder!,
            index: index,
            depth: 0,
            prevSortOrder: prev,
            nextSortOrder: next,
          ),
        );
      } else {
        normalWidgets.add(
          _NoteNode(
            key: ValueKey('note-${item.note!.id}'),
            note: item.note!,
            depth: 0,
            prevSortOrder: prev,
            nextSortOrder: next,
          ),
        );
      }

      final after = i < allItems.length - 1
          ? allItems[i + 1].sortOrder
          : allItems[i].sortOrder + 1.0;

      normalWidgets.add(
        _DropIndicator(
          parentId: null,
          beforeSortOrder: allItems[i].sortOrder,
          afterSortOrder: after,
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        // 즐겨찾기 섹션 (항상 표시): 둥근 칸 안에 묶음
        Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const _FavoriteSectionHeader(), ...favWidgets],
          ),
        ),
        // 일반 트리
        ...normalWidgets,
        // 아래 빈 곳에 놓으면 최상위 맨 끝으로
        _RootEndDropTarget(
          lastSortOrder: allItems.isEmpty ? 0.0 : allItems.last.sortOrder,
        ),
      ],
    );
  }

  /// 검색어와 일치하는 메모와 그 조상 폴더를 보여줍니다.
  Widget _buildSearchResult(String searchQuery) {
    // 검색된 메모만 (제목·본문 글자·태그. 본문은 JSON 원문이 아닌 글자로 비교)
    // 새 검색 결과를 읽는 동안 이전 결과가 남아 있어도 현재 검색어로 다시 거름
    final matchedNotes = notes
        .where((n) => noteMatchesQuery(n, searchQuery))
        .toList();

    if (matchedNotes.isEmpty) {
      return const Center(
        child: Text('검색 결과 없음', style: TextStyle(color: Colors.grey)),
      );
    }

    // 검색된 메모의 조상 폴더 id 수집
    final ancestorIds = <int>{};
    for (final note in matchedNotes) {
      if (note.folderId == null) continue;
      _collectAncestors(note.folderId!, ancestorIds);
    }

    // 조상 폴더만 필터
    final visibleFolders = folders
        .where((f) => ancestorIds.contains(f.id))
        .toList();
    final index = _TreeIndex(visibleFolders, matchedNotes);

    return ListView(
      children: [
        // 루트 메모 (folderId == null)
        ...matchedNotes
            .where((n) => n.folderId == null)
            .map((n) => _NoteNode(note: n, depth: 0)),

        // 조상 폴더 트리 (루트만)
        ...visibleFolders
            .where((f) => f.parentId == null)
            .map(
              (f) => _FolderNode(
                folder: f,
                index: index,
                depth: 0,
                forceExpanded: true, // 추가
              ),
            ),
      ],
    );
  }

  void _collectAncestors(int folderId, Set<int> result) {
    final folder = folders.firstWhere(
      (f) => f.id == folderId,
      orElse: () => Folder(id: -1, name: '', createdAt: ''),
    );
    if (folder.id == -1) return;
    result.add(folder.id!);
    if (folder.parentId != null) {
      _collectAncestors(folder.parentId!, result);
    }
  }
}

// 부모 폴더 id → 하위 폴더/메모 (트리를 그릴 때 한 번만 계산)
class _TreeIndex {
  final Map<int?, List<Folder>> foldersByParent = {};
  final Map<int?, List<Note>> notesByFolder = {};

  _TreeIndex(List<Folder> folders, List<Note> notes) {
    for (final f in folders) {
      (foldersByParent[f.parentId] ??= []).add(f);
    }
    for (final n in notes) {
      (notesByFolder[n.folderId] ??= []).add(n);
    }
  }

  List<Folder> childFolders(int? id) => foldersByParent[id] ?? const [];
  List<Note> childNotes(int? id) => notesByFolder[id] ?? const [];
}

// 폴더 노드 (재귀)
class _FolderNode extends ConsumerStatefulWidget {
  final Folder folder;
  final _TreeIndex index;
  final int depth;
  final bool forceExpanded; // 추가
  final double? prevSortOrder;
  final double? nextSortOrder;
  const _FolderNode({
    super.key,
    required this.folder,
    required this.index,
    required this.depth,
    this.forceExpanded = false,
    this.prevSortOrder,
    this.nextSortOrder,
  });

  @override
  ConsumerState<_FolderNode> createState() => _FolderNodeState();
}

class _FolderNodeState extends ConsumerState<_FolderNode> {
  bool _isExpanded = false;

  @override
  void initState() {
    super.initState();
    if (widget.forceExpanded ||
        ref.read(folderRevealProvider).folderIds.contains(widget.folder.id)) {
      _isExpanded = true;
    }
  }

  @override
  void didUpdateWidget(_FolderNode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.forceExpanded && !_isExpanded) {
      setState(() => _isExpanded = true);
    } else if (!widget.forceExpanded && oldWidget.forceExpanded) {
      setState(() => _isExpanded = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 즐겨찾기에서 이 폴더 안의 메모를 열면 펼침 (접지는 않음)
    ref.listen(folderRevealProvider, (_, reveal) {
      if (!_isExpanded && reveal.folderIds.contains(widget.folder.id)) {
        setState(() => _isExpanded = true);
      }
    });
    final childFolders = widget.index.childFolders(widget.folder.id);
    final childNotes = widget.index.childNotes(widget.folder.id);
    // 선택 폴더가 바뀌어도 이 폴더의 선택 여부가 같으면 다시 그리지 않음
    final isSelected = ref.watch(
      selectedFolderProvider.select((f) => f?.id == widget.folder.id),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 폴더 행: 가운데에 놓으면 폴더 안, 위·아래 가장자리면 그 앞·뒤
        _RowDropTarget(
          parentId: widget.folder.parentId,
          sortOrder: widget.folder.sortOrder,
          prevSortOrder: widget.prevSortOrder,
          nextSortOrder: widget.nextSortOrder,
          isFolder: true,
          id: widget.folder.id!,
          intoFolderId: widget.folder.id,
          builder: (isHovered) {
            return Draggable<TreeDragData>(
              dragAnchorStrategy: pointerDragAnchorStrategy,
              data: TreeDragData(
                isFolder: true,
                id: widget.folder.id!,
                parentId: widget.folder.parentId,
                sortOrder: widget.folder.sortOrder,
              ),
              feedback: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  color: context.selectedTint,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.folder, size: 14, color: context.accent),
                      const SizedBox(width: 6),
                      Text(
                        widget.folder.name,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              childWhenDragging: Opacity(
                opacity: 0.3,
                child: _buildFolderRow(
                  isSelected: false,
                  hasChildren: false,
                  isHovered: false,
                ),
              ),
              child: _buildFolderRow(
                isSelected: isSelected,
                hasChildren: childFolders.isNotEmpty || childNotes.isNotEmpty,
                isHovered: isHovered,
              ),
            );
          },
        ),

        // 펼쳐진 상태
        if (_isExpanded) ...[
          // 폴더랑 메모를 sortOrder 기준으로 합쳐서 렌더링
          () {
            final allItems =
                [
                  ...childFolders.map((f) => _TreeItem.folder(f)),
                  ...childNotes.map((n) => _TreeItem.note(n)),
                ]..sort((a, b) {
                  // 핀된 항목 상단
                  if (a.isPinned && !b.isPinned) return -1;
                  if (!a.isPinned && b.isPinned) return 1;
                  return a.sortOrder.compareTo(b.sortOrder);
                });

            final items = <Widget>[];

            items.add(
              _DropIndicator(
                parentId: widget.folder.id,
                beforeSortOrder: allItems.isEmpty
                    ? 0.0
                    : allItems.first.sortOrder - 1.0,
                afterSortOrder: allItems.isEmpty
                    ? 1.0
                    : allItems.first.sortOrder,
              ),
            );

            for (int i = 0; i < allItems.length; i++) {
              final item = allItems[i];
              final prev = i > 0 ? allItems[i - 1].sortOrder : null;
              final next = i < allItems.length - 1
                  ? allItems[i + 1].sortOrder
                  : null;
              if (item.isFolder) {
                items.add(
                  _FolderNode(
                    key: ValueKey('folder-${item.folder!.id}'),
                    folder: item.folder!,
                    index: widget.index,
                    depth: widget.depth + 1,
                    forceExpanded: widget.forceExpanded, // 추가
                    prevSortOrder: prev,
                    nextSortOrder: next,
                  ),
                );
              } else {
                items.add(
                  _NoteNode(
                    key: ValueKey('note-${item.note!.id}'),
                    note: item.note!,
                    depth: widget.depth + 1,
                    prevSortOrder: prev,
                    nextSortOrder: next,
                  ),
                );
              }

              final after = i < allItems.length - 1
                  ? allItems[i + 1].sortOrder
                  : allItems[i].sortOrder + 1.0;

              items.add(
                _DropIndicator(
                  parentId: widget.folder.id,
                  beforeSortOrder: allItems[i].sortOrder,
                  afterSortOrder: after,
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: items,
            );
          }(),
        ],
      ],
    );
  }

  Widget _buildFolderRow({
    required bool isSelected,
    required bool hasChildren,
    required bool isHovered,
  }) {
    return GestureDetector(
      // 누르면 펼치기/접기, 하이라이트는 이 폴더로 (다시 눌러도 하이라이트 유지)
      onTap: () {
        _TreeFocus.request(context);
        setState(() => _isExpanded = !_isExpanded);
        ref.read(selectedFolderProvider.notifier).select(widget.folder);
      },
      onSecondaryTapUp: (details) =>
          _showContextMenu(context, details.globalPosition),
      child: Container(
        height: 30,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        padding: EdgeInsets.only(left: 8.0 + widget.depth * 16.0, right: 6),
        decoration: BoxDecoration(
          color: isHovered
              ? context.accent.withValues(alpha: 0.3)
              : isSelected
              ? context.selectedTint
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              _isExpanded ? Icons.folder_open_outlined : Icons.folder_outlined,
              size: 15,
              color: context.accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.folder.name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (widget.folder.isFavorite)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.star, size: 11, color: Colors.amber),
              ),
            // 펼침 표시는 오른쪽 (펼치면 아래로 회전)
            SizedBox(
              width: 18,
              child: hasChildren
                  ? AnimatedRotation(
                      turns: _isExpanded ? 0.25 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: const Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: Colors.grey,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  void _showContextMenu(BuildContext context, Offset position) async {
    final result = await showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem(
          value: 'favorite',
          child: Row(
            children: [
              Icon(
                widget.folder.isFavorite ? Icons.star : Icons.star_border,
                size: 16,
                color: Colors.amber,
              ),
              const SizedBox(width: 8),
              Text(widget.folder.isFavorite ? '즐겨찾기 해제' : '즐겨찾기'),
            ],
          ),
        ),
        const PopupMenuItem(value: 'new_folder', child: Text('하위 폴더 만들기')),
        const PopupMenuItem(value: 'new_note', child: Text('메모 만들기')),
        const PopupMenuItem(value: 'rename', child: Text('이름 변경')),
        const PopupMenuItem(value: 'delete', child: Text('삭제')),
        // PopupMenuItem(
        //   value: 'pin',
        //   child: Row(
        //     children: [
        //       Icon(
        //         widget.folder.isPinned
        //             ? Icons.push_pin_outlined
        //             : Icons.push_pin,
        //         size: 16,
        //       ),
        //       const SizedBox(width: 8),
        //       Text(widget.folder.isPinned ? '고정 해제' : '상단 고정'),
        //     ],
        //   ),
        // ),
      ],
    );

    if (!context.mounted) return;

    switch (result) {
      case 'favorite':
        ref
            .read(folderListProvider.notifier)
            .toggleFavorite(widget.folder.id!, !widget.folder.isFavorite);
        break;
      case 'new_folder':
        _showCreateFolderDialog(context, widget.folder.id);
        break;
      case 'new_note':
        ref
            .read(noteListProvider.notifier)
            .createNote(folderId: widget.folder.id);
        break;
      case 'rename':
        _showRenameDialog(context);
        break;
      case 'delete':
        _showDeleteDialog(context);
        break;
      case 'pin':
        ref
            .read(folderListProvider.notifier)
            .togglePin(widget.folder.id!, !widget.folder.isPinned);
        break;
    }
  }

  void _showCreateFolderDialog(BuildContext context, int? parentId) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('새 폴더'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '폴더 이름'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                ref
                    .read(folderListProvider.notifier)
                    .createFolder(name: controller.text, parentId: parentId);
                Navigator.pop(context);
              }
            },
            child: const Text('만들기'),
          ),
        ],
      ),
    );
  }

  void _showRenameDialog(BuildContext context) {
    final controller = TextEditingController(text: widget.folder.name);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('이름 변경'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                ref
                    .read(folderListProvider.notifier)
                    .renameFolder(widget.folder.id!, controller.text);
                Navigator.pop(context);
              }
            },
            child: const Text('변경'),
          ),
        ],
      ),
    );
  }

  void _showDeleteDialog(BuildContext context) =>
      _confirmDeleteFolder(context, ref, widget.folder);
}

// 메모 노드
class _NoteNode extends ConsumerWidget {
  final Note note;
  final int depth;
  final double? prevSortOrder;
  final double? nextSortOrder;

  const _NoteNode({
    super.key,
    required this.note,
    required this.depth,
    this.prevSortOrder,
    this.nextSortOrder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 선택이 바뀌어도 이 메모의 선택 여부가 같으면 다시 그리지 않음
    final isSelected =
        ref.watch(selectedNoteProvider.select((n) => n?.id == note.id)) &&
        ref.watch(noteHighlightProvider);
    // 즐겨찾기에서 이 메모를 열었으면 이 줄이 보이게 스크롤 (이미 보이면 그대로)
    if (ref.watch(folderRevealProvider.select((r) => r.noteId == note.id))) {
      final reveal = ref.read(folderRevealProvider.notifier);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (reveal.pendingNoteId != note.id) return;
        reveal.clear();
        if (!context.mounted) return;
        context.findRenderObject()?.showOnScreen(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      });
    }

    final noteRow = GestureDetector(
      onTap: () {
        _TreeFocus.request(context);
        ref.read(selectedNoteProvider.notifier).select(note);
      },
      onSecondaryTapUp: (details) =>
          _showContextMenu(context, ref, details.globalPosition),
      child: Container(
        height: 28,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        padding: EdgeInsets.only(left: 8.0 + depth * 16.0, right: 8),
        decoration: BoxDecoration(
          color: isSelected ? context.selectedTint : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.description_outlined,
              size: 15,
              color: Colors.grey,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                note.title.isEmpty ? '제목 없음' : note.title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (note.isPinned)
              Icon(Icons.push_pin, size: 12, color: context.accent),
            if (note.isFavorite)
              const Icon(Icons.star, size: 10, color: Colors.amber),
          ],
        ),
      ),
    );

    // 메모 줄 위에 놓으면 위쪽 절반은 그 앞, 아래쪽 절반은 그 뒤
    return _RowDropTarget(
      parentId: note.folderId,
      sortOrder: note.sortOrder ?? 0.0,
      prevSortOrder: prevSortOrder,
      nextSortOrder: nextSortOrder,
      isFolder: false,
      id: note.id!,
      builder: (_) => _buildDraggable(context, noteRow),
    );
  }

  Widget _buildDraggable(BuildContext context, Widget noteRow) {
    return Draggable<TreeDragData>(
      dragAnchorStrategy: pointerDragAnchorStrategy,
      data: TreeDragData(
        isFolder: false,
        id: note.id!,
        parentId: note.folderId,
        sortOrder: note.sortOrder ?? 0.0,
      ),
      feedback: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: context.selectedTint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.note, size: 14, color: Colors.grey),
              const SizedBox(width: 6),
              Text(
                note.title.isEmpty ? '제목 없음' : note.title,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: noteRow),
      child: noteRow,
    );
  }

  void _showContextMenu(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) async {
    final result = await showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem(
          value: 'favorite',
          child: Row(
            children: [
              Icon(
                note.isFavorite ? Icons.star : Icons.star_border,
                size: 16,
                color: Colors.amber,
              ),
              const SizedBox(width: 8),
              Text(note.isFavorite ? '즐겨찾기 해제' : '즐겨찾기'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'pin',
          child: Row(
            children: [
              Icon(
                note.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                size: 16,
              ),
              const SizedBox(width: 8),
              Text(note.isPinned ? '고정 해제' : '상단 고정'),
            ],
          ),
        ),
        const PopupMenuItem(value: 'delete', child: Text('삭제')),
        const PopupMenuItem(value: 'duplicate', child: Text('복제')),
      ],
    );

    if (!context.mounted) return;

    switch (result) {
      case 'favorite':
        ref
            .read(noteListProvider.notifier)
            .toggleFavorite(note.id!, !note.isFavorite);
        break;
      case 'delete':
        ref.read(noteListProvider.notifier).deleteNote(note.id!);
        break;
      case 'duplicate':
        final repo = ref.read(noteRepositoryProvider);
        // 목록의 메모는 본문 없이 읽은 것이라 본문을 다시 읽음
        final source = await ref
            .read(noteListProvider.notifier)
            .loadContent(note);
        final newNote = await repo.createNote(folderId: note.folderId);
        await repo.saveNote(
          newNote.copyWith(
            title: '${note.title} (복사)',
            content: source.content,
          ),
        );
        ref.read(noteListProvider.notifier).refresh();
        break;
      case 'pin':
        ref.read(noteListProvider.notifier).togglePin(note.id!, !note.isPinned);
        break;
    }
  }
}

/// 끌어 온 폴더·메모를 [parentId] 안의 [sortOrder] 자리로 옮김
void _moveTreeItem(
  WidgetRef ref,
  TreeDragData data,
  int? parentId,
  double sortOrder,
) {
  if (data.isFolder) {
    ref
        .read(folderListProvider.notifier)
        .moveFolderWithOrder(data.id, parentId, sortOrder);
  } else {
    ref
        .read(noteListProvider.notifier)
        .moveNoteWithOrder(data.id, parentId, sortOrder);
  }
}

enum _DropZone { before, into, after }

/// 트리 한 줄을 놓는 자리로: 위쪽 절반이면 그 줄 앞, 아래쪽 절반이면 뒤.
/// 폴더 줄은 가운데에 놓으면 그 폴더 안 ([intoFolderId]).
/// (줄 사이 얇은 선에 정확히 맞추지 않아도 폴더 밖·원하는 자리로 옮길 수 있게)
class _RowDropTarget extends ConsumerStatefulWidget {
  /// 이 줄이 들어 있는 폴더 (null이면 최상위)
  final int? parentId;
  final double sortOrder;

  /// 바로 앞·뒤 줄의 순서 값 (없으면 null)
  final double? prevSortOrder;
  final double? nextSortOrder;

  /// 이 줄 자체 (자기 위에 놓으면 무시)
  final bool isFolder;
  final int id;

  /// 폴더 줄이면 그 폴더 id (가운데에 놓으면 안으로)
  final int? intoFolderId;
  final Widget Function(bool intoHovered) builder;

  const _RowDropTarget({
    required this.parentId,
    required this.sortOrder,
    required this.prevSortOrder,
    required this.nextSortOrder,
    required this.isFolder,
    required this.id,
    required this.builder,
    this.intoFolderId,
  });

  @override
  ConsumerState<_RowDropTarget> createState() => _RowDropTargetState();
}

class _RowDropTargetState extends ConsumerState<_RowDropTarget> {
  _DropZone? _zone;

  _DropZone _zoneAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return _DropZone.after;
    final dy = box.globalToLocal(global).dy;
    final h = box.size.height;
    if (widget.intoFolderId != null) {
      if (dy < h * 0.25) return _DropZone.before;
      if (dy > h * 0.75) return _DropZone.after;
      return _DropZone.into;
    }
    return dy < h / 2 ? _DropZone.before : _DropZone.after;
  }

  bool _isSelf(TreeDragData data) =>
      data.isFolder == widget.isFolder && data.id == widget.id;

  /// 폴더를 자기 자신이나 그 하위 폴더 안으로 옮기려는지
  bool _wouldNest(TreeDragData data, int? targetParent) {
    if (!data.isFolder || targetParent == null) return false;
    final all = ref.read(folderListProvider).value ?? const <Folder>[];
    return ref
        .read(folderRepositoryProvider)
        .collectDescendantIds(all, data.id)
        .contains(targetParent);
  }

  void _accept(TreeDragData data, _DropZone zone) {
    switch (zone) {
      case _DropZone.into:
        final folderId = widget.intoFolderId!;
        if (_wouldNest(data, folderId)) return;
        // 폴더 안 맨 끝으로
        final index = ref.read(folderListProvider).value ?? const <Folder>[];
        final notes = ref.read(noteListProvider).value ?? const <Note>[];
        final orders = [
          for (final f in index)
            if (f.parentId == folderId) f.sortOrder,
          for (final n in notes)
            if (n.folderId == folderId) n.sortOrder ?? 0.0,
        ];
        final last = orders.isEmpty
            ? 0.0
            : orders.reduce((a, b) => a > b ? a : b);
        _moveTreeItem(ref, data, folderId, last + 1.0);
      case _DropZone.before:
        if (_wouldNest(data, widget.parentId)) return;
        final prev = widget.prevSortOrder ?? widget.sortOrder - 1.0;
        _moveTreeItem(
          ref,
          data,
          widget.parentId,
          (prev + widget.sortOrder) / 2,
        );
      case _DropZone.after:
        if (_wouldNest(data, widget.parentId)) return;
        final next = widget.nextSortOrder ?? widget.sortOrder + 1.0;
        _moveTreeItem(
          ref,
          data,
          widget.parentId,
          (widget.sortOrder + next) / 2,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DragTarget<TreeDragData>(
      onWillAcceptWithDetails: (details) =>
          !details.data.isFavoriteItem && !_isSelf(details.data),
      onMove: (details) {
        final zone = _zoneAt(details.offset);
        if (zone != _zone) setState(() => _zone = zone);
      },
      onLeave: (_) => setState(() => _zone = null),
      onAcceptWithDetails: (details) {
        final zone = _zoneAt(details.offset);
        setState(() => _zone = null);
        _accept(details.data, zone);
      },
      builder: (context, candidates, _) {
        final zone = candidates.isEmpty ? null : _zone;
        final line = Container(height: 2, color: context.accent);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            widget.builder(zone == _DropZone.into),
            if (zone == _DropZone.before)
              Positioned(left: 6, right: 6, top: -1, child: line),
            if (zone == _DropZone.after)
              Positioned(left: 6, right: 6, bottom: -1, child: line),
          ],
        );
      },
    );
  }
}

/// 목록 아래 빈 곳: 여기에 놓으면 최상위 맨 끝으로
class _RootEndDropTarget extends ConsumerWidget {
  final double lastSortOrder;
  const _RootEndDropTarget({required this.lastSortOrder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DragTarget<TreeDragData>(
      onWillAcceptWithDetails: (details) => !details.data.isFavoriteItem,
      onAcceptWithDetails: (details) =>
          _moveTreeItem(ref, details.data, null, lastSortOrder + 1.0),
      builder: (context, candidates, _) => Container(
        key: const ValueKey('memo-tree-root-end'),
        height: 120,
        alignment: Alignment.topCenter,
        child: candidates.isEmpty
            ? null
            : Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: context.accent,
              ),
      ),
    );
  }
}

class _DropIndicator extends ConsumerWidget {
  final int? parentId;
  final double beforeSortOrder;
  final double afterSortOrder;

  const _DropIndicator({
    this.parentId,
    required this.beforeSortOrder,
    required this.afterSortOrder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DragTarget<TreeDragData>(
      onWillAcceptWithDetails: (details) =>
          !details.data.isFavoriteItem, // 즐겨찾기 아이템 막기
      onAcceptWithDetails: (details) {
        final newSortOrder = (beforeSortOrder + afterSortOrder) / 2;
        if (details.data.isFolder) {
          ref
              .read(folderListProvider.notifier)
              .moveFolderWithOrder(details.data.id, parentId, newSortOrder);
        } else {
          ref
              .read(noteListProvider.notifier)
              .moveNoteWithOrder(details.data.id, parentId, newSortOrder);
        }
      },
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: isHovered ? 3 : 2,
          margin: const EdgeInsets.symmetric(vertical: 1),
          color: isHovered ? context.accent : Colors.transparent,
        );
      },
    );
  }
}

class _FavoriteDropIndicator extends ConsumerWidget {
  final double beforeSortOrder;
  final double afterSortOrder;

  const _FavoriteDropIndicator({
    required this.beforeSortOrder,
    required this.afterSortOrder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DragTarget<TreeDragData>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        final newSortOrder = (beforeSortOrder + afterSortOrder) / 2;
        if (details.data.isFavoriteItem) {
          // 즐겨찾기 내 순서 변경
          if (details.data.isFolder) {
            ref
                .read(folderListProvider.notifier)
                .updateFolderFavoriteSortOrder(details.data.id, newSortOrder);
          } else {
            ref
                .read(noteListProvider.notifier)
                .updateFavoriteSortOrder(details.data.id, newSortOrder);
          }
        } else {
          // 일반 아이템 → 즐겨찾기 등록
          if (details.data.isFolder) {
            ref
                .read(folderListProvider.notifier)
                .toggleFavorite(details.data.id, true);
          } else {
            ref
                .read(noteListProvider.notifier)
                .toggleFavorite(details.data.id, true);
          }
        }
      },
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: isHovered ? 3 : 2,
          margin: const EdgeInsets.symmetric(vertical: 1),
          color: isHovered ? Colors.amber : Colors.transparent,
        );
      },
    );
  }
}

class _TreeItem {
  final bool isFolder;
  final Folder? folder;
  final Note? note;
  final double sortOrder;
  final bool isPinned;
  final bool isFavorite;
  final double favoriteSortOrder;

  _TreeItem.folder(Folder f)
    : isFolder = true,
      folder = f,
      note = null,
      sortOrder = f.sortOrder,
      isPinned = f.isPinned,
      isFavorite = f.isFavorite,
      favoriteSortOrder = f.favoriteSortOrder;

  _TreeItem.note(Note n)
    : isFolder = false,
      folder = null,
      note = n,
      sortOrder = n.sortOrder ?? 0.0,
      isPinned = n.isPinned,
      isFavorite = n.isFavorite,
      favoriteSortOrder = n.favoriteSortOrder;
}

class _FavoriteSectionHeader extends ConsumerWidget {
  const _FavoriteSectionHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DragTarget<TreeDragData>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        if (!details.data.isFavoriteItem) {
          if (details.data.isFolder) {
            ref
                .read(folderListProvider.notifier)
                .toggleFavorite(details.data.id, true);
          } else {
            ref
                .read(noteListProvider.notifier)
                .toggleFavorite(details.data.id, true);
          }
        }
      },
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return Container(
          height: 28,
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
          decoration: BoxDecoration(
            color: isHovered
                ? Colors.amber.withValues(alpha: 0.1)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(Icons.star, size: 12, color: Colors.amber),
              const SizedBox(width: 6),
              Text(
                '즐겨찾기',
                style: TextStyle(
                  fontSize: 11,
                  color: isHovered
                      ? Colors.amber
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (isHovered) ...[
                const Spacer(),
                const Icon(Icons.add, size: 12, color: Colors.amber),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 즐겨찾기 칸의 한 줄. 지금 열린 항목은 테마색으로 채움
class _FavoriteRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final bool selected;
  const _FavoriteRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final onAccent = Theme.of(context).colorScheme.onPrimary;
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: selected ? context.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: selected ? onAccent : iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                color: selected ? onAccent : null,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteItem extends ConsumerWidget {
  final Folder folder;
  final List<Folder> allFolders;
  final List<Note> allNotes;

  const _FavoriteItem({
    required this.folder,
    required this.allFolders,
    required this.allNotes,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected = ref.watch(
      selectedFolderProvider.select((f) => f?.id == folder.id),
    );
    final child = GestureDetector(
      onTap: () {
        _TreeFocus.request(context);
        ref.read(selectedFolderProvider.notifier).select(folder);
      },
      onSecondaryTapUp: (details) =>
          _showContextMenu(context, ref, details.globalPosition),
      child: _FavoriteRow(
        icon: Icons.folder_outlined,
        iconColor: context.accent,
        title: folder.name,
        selected: isSelected,
      ),
    );

    return Draggable<TreeDragData>(
      data: TreeDragData(
        isFolder: true,
        id: folder.id!,
        parentId: folder.parentId,
        sortOrder: folder.favoriteSortOrder,
        isFavoriteItem: true,
      ),
      feedback: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: context.selectedTint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder, size: 14, color: context.accent),
              const SizedBox(width: 6),
              Text(folder.name, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: child),
      child: child,
    );
  }

  void _showContextMenu(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) async {
    final result = await showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: const [PopupMenuItem(value: 'unfavorite', child: Text('즐겨찾기 해제'))],
    );
    if (result == 'unfavorite') {
      ref.read(folderListProvider.notifier).toggleFavorite(folder.id!, false);
    }
  }
}

/// 즐겨찾기에서 연 메모의 트리 줄이 보이게 스크롤.
/// 트리 목록은 화면 근처 줄만 만들므로, 그 줄이 아직 없으면 위에서부터
/// 한 화면씩 내려 보며 만들어지기를 기다림. 줄이 만들어지면 그 줄이
/// 스스로 보이게 하고 요청을 비움 ([_NoteNode] 참고).
Future<void> _scrollToRevealed(
  FolderRevealNotifier reveal,
  int noteId,
  ScrollableState? scrollable,
) async {
  // 펼치기 요청은 스크롤이 끝날 때까지 둠 (스크롤하며 새로 만들어지는 폴더도 펼치게)
  await WidgetsBinding.instance.endOfFrame;
  final position = scrollable?.position;
  if (position == null || !position.hasContentDimensions) {
    reveal.clear();
    return;
  }
  var fromTop = false;
  for (var i = 0; i < 100; i++) {
    if (reveal.pendingNoteId != noteId) return; // 줄이 처리함 (또는 다른 요청)
    if (!fromTop) {
      fromTop = true;
      if (position.pixels <= position.minScrollExtent) continue;
      position.jumpTo(position.minScrollExtent);
    } else if (position.pixels >= position.maxScrollExtent) {
      break; // 끝까지 봤는데 없음
    } else {
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.8).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    }
    await WidgetsBinding.instance.endOfFrame;
  }
  if (reveal.pendingNoteId == noteId) reveal.clear();
}

class _FavoriteNoteItem extends ConsumerWidget {
  final Note note;

  const _FavoriteNoteItem({required this.note});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected =
        ref.watch(selectedNoteProvider.select((n) => n?.id == note.id)) &&
        ref.watch(noteHighlightProvider);
    final child = GestureDetector(
      onTap: () {
        _TreeFocus.request(context);
        ref.read(selectedNoteProvider.notifier).select(note);
        // 아래 트리에서 이 메모가 있는 폴더들을 펼쳐 위치를 보여줌
        // (이미 펼친 폴더는 그대로 — 다른 메모를 눌러도 접지 않음)
        final reveal = ref.read(folderRevealProvider.notifier);
        reveal.revealNote(note);
        _scrollToRevealed(reveal, note.id!, Scrollable.maybeOf(context));
      },
      onSecondaryTapUp: (details) =>
          _showContextMenu(context, ref, details.globalPosition),
      child: _FavoriteRow(
        icon: Icons.description_outlined,
        iconColor: Colors.grey,
        title: note.title.isEmpty ? '제목 없음' : note.title,
        selected: isSelected,
      ),
    );

    return Draggable<TreeDragData>(
      data: TreeDragData(
        isFolder: false,
        id: note.id!,
        parentId: note.folderId,
        sortOrder: note.favoriteSortOrder,
        isFavoriteItem: true,
      ),
      feedback: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: context.selectedTint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.note, size: 14, color: Colors.grey),
              const SizedBox(width: 6),
              Text(
                note.title.isEmpty ? '제목 없음' : note.title,
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: child),
      child: child,
    );
  }

  void _showContextMenu(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) async {
    final result = await showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: const [PopupMenuItem(value: 'unfavorite', child: Text('즐겨찾기 해제'))],
    );
    if (result == 'unfavorite') {
      ref.read(noteListProvider.notifier).toggleFavorite(note.id!, false);
    }
  }
}
