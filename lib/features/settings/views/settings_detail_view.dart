import 'package:taskmanager/core/theme/app_colors.dart';
import 'package:taskmanager/core/database/pending_saves.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/settings/settings_category.dart';
import '../../../core/settings/settings_category_provider.dart';
import '../../../core/settings/settings_provider.dart';
import '../../../core/update/update_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import '../../../core/settings/app_settings.dart';
import '../../../core/settings/autostart_service.dart';
import '../../../core/auth/google_account_provider.dart';
import '../../memo/providers/folder_provider.dart';
import '../../memo/providers/note_provider.dart';
import '../../memo/services/note_import_export_service.dart';
import '../../../core/database/database_provider.dart';
import '../views/google_drive_sync_service.dart';
import '../widgets/quick_memo_hotkey_row.dart';

class SettingsDetailView extends ConsumerWidget {
  const SettingsDetailView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(settingsCategoryProvider);

    return switch (category) {
      SettingsCategory.general => _GeneralSettings(),
      SettingsCategory.appearance => _AppearanceSettings(),
      SettingsCategory.notification => _NotificationSettings(),
      // SettingsCategory.productivity => _PlaceholderSettings(label: '생산성'),
      SettingsCategory.security => _SecuritySettings(),
      SettingsCategory.advanced => _AdvancedSettings(),
      SettingsCategory.info => _InfoSettings(),
    };
  }
}

class _AdvancedSettings extends ConsumerStatefulWidget {
  @override
  ConsumerState<_AdvancedSettings> createState() => _AdvancedSettingsState();
}

class _AdvancedSettingsState extends ConsumerState<_AdvancedSettings> {
  bool _isSyncing = false;
  String? _statusMessage;

  @override
  Widget build(BuildContext context) {
    final accountAsync = ref.watch(googleAccountProvider);

    return ListView(
      padding: _pagePadding,
      children: [
        const _PageTitle(title: '고급'),
        const _SectionHeader(title: 'Google 계정'),
        accountAsync.when(
          loading: () => const CircularProgressIndicator(),
          error: (e, _) => const SizedBox(),
          data: (account) =>
              account != null ? _buildConnected(account) : _buildDisconnected(),
        ),
        const SizedBox(height: 24),
        const _SectionHeader(title: 'Google Drive 동기화'),
        if (_statusMessage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_isSyncing)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _isSyncing ? null : _upload,
              icon: const Icon(Icons.cloud_upload, size: 16),
              label: const Text('업로드'),
              style: _filledStyle(context),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _isSyncing ? null : _download,
              icon: const Icon(Icons.cloud_download, size: 16),
              label: const Text('다운로드'),
              style: _outlinedStyle(context),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConnected(GoogleAccount account) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border.all(color: context.lineSubtle),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.account_circle, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '연결됨',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  account.email,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () => ref.read(googleAccountProvider.notifier).signOut(),
            style: _outlinedStyle(context, foreground: Colors.red),
            child: const Text('연결 해제'),
          ),
        ],
      ),
    );
  }

  Widget _buildDisconnected() {
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.icon(
        onPressed: () => ref.read(googleAccountProvider.notifier).signIn(),
        icon: const Icon(Icons.login, size: 16),
        label: const Text('Google 계정 연동'),
        style: _filledStyle(context),
      ),
    );
  }

  // 탭 전환 시 패널이 dispose되므로 mounted 확인 후 갱신
  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _upload() async {
    final account = ref.read(googleAccountProvider).value;
    if (account == null) {
      setState(() => _statusMessage = 'Google 계정 연동이 필요합니다');
      return;
    }
    setState(() {
      _isSyncing = true;
      _statusMessage = '업로드 준비 중...';
    });
    try {
      final db = ref.read(databaseProvider);
      final accessToken = await ref
          .read(googleAccountProvider.notifier)
          .getAccessToken();
      if (accessToken == null) {
        _safeSetState(() => _statusMessage = 'Google 인증이 만료되었습니다. 다시 연동해주세요');
        return;
      }
      final service = GoogleDriveSyncService(accessToken: accessToken);
      // 저장을 기다리던 메모 입력도 이번 업로드에 포함
      await PendingSaves.flushAll();
      await service.upload(
        db,
        onStatus: (s) => _safeSetState(() => _statusMessage = s),
      );
    } catch (e) {
      _safeSetState(() => _statusMessage = '오류: $e');
    } finally {
      _safeSetState(() => _isSyncing = false);
    }
  }

  Future<void> _download() async {
    final account = ref.read(googleAccountProvider).value;
    if (account == null) {
      setState(() => _statusMessage = 'Google 계정 연동이 필요합니다');
      return;
    }
    setState(() {
      _isSyncing = true;
      _statusMessage = '다운로드 준비 중...';
    });
    try {
      final db = ref.read(databaseProvider);
      final accessToken = await ref
          .read(googleAccountProvider.notifier)
          .getAccessToken();
      if (accessToken == null) {
        _safeSetState(() => _statusMessage = 'Google 인증이 만료되었습니다. 다시 연동해주세요');
        return;
      }
      final service = GoogleDriveSyncService(accessToken: accessToken);
      await service.download(
        db,
        onStatus: (s) => _safeSetState(() => _statusMessage = s),
      );
    } catch (e) {
      _safeSetState(() => _statusMessage = '오류: $e');
    } finally {
      _safeSetState(() => _isSyncing = false);
    }
  }
}

// 일반
class _GeneralSettings extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);

    return settingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('오류: $e')),
      data: (settings) => ListView(
        padding: _pagePadding,
        children: [
          const _PageTitle(title: '일반'),
          _SettingsRow(
            title: '트레이 모드',
            subtitle: '창 닫기 시 트레이로 최소화',
            trailing: Switch(
              value: settings.trayModeEnabled,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setTrayMode(v),
            ),
          ),
          const _AutostartRow(),
          const QuickMemoHotKeyRow(),
          _SettingsRow(
            title: '오늘의 브리핑 자동 표시',
            subtitle: '하루 처음 실행할 때 브리핑 띄우기',
            trailing: Switch(
              value: settings.briefingAutoShow,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setBriefingAutoShow(v),
            ),
          ),
          const SizedBox(height: 8),
          const Text('시작 화면', style: TextStyle(fontSize: 14)),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('메모')),
              ButtonSegment(value: 5, label: Text('할 일')), // todoTabIndex
              ButtonSegment(value: 1, label: Text('캘린더')),
              ButtonSegment(value: 2, label: Text('메일')),
              ButtonSegment(value: 3, label: Text('지도')),
            ],
            selected: {settings.startScreen},
            onSelectionChanged: (value) =>
                ref.read(settingsProvider.notifier).setStartScreen(value.first),
          ),
          const SizedBox(height: 16),
          const _SectionHeader(title: '휴지통'),
          const SizedBox(height: 8),
          const Text('자동으로 비우기', style: TextStyle(fontSize: 14)),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 7, label: Text('7일')),
              ButtonSegment(value: 30, label: Text('30일')),
              ButtonSegment(value: 90, label: Text('90일')),
              ButtonSegment(value: 0, label: Text('안 함')),
            ],
            selected: {settings.trashRetentionDays},
            onSelectionChanged: (value) => ref
                .read(settingsProvider.notifier)
                .setTrashRetentionDays(value.first),
          ),
          const SizedBox(height: 8),
          _TrashSection(),
          const SizedBox(height: 16),
          const _SectionHeader(title: '가져오기 / 내보내기'),
          const _ImportExportSection(),
        ],
      ),
    );
  }
}

/// 마크다운·Evernote 가져오기, 전체 메모 마크다운 내보내기
class _ImportExportSection extends ConsumerStatefulWidget {
  const _ImportExportSection();

  @override
  ConsumerState<_ImportExportSection> createState() =>
      _ImportExportSectionState();
}

class _ImportExportSectionState extends ConsumerState<_ImportExportSection> {
  String? _busy; // 진행 중인 작업 이름

  Future<void> _run(String label, Future<String> Function() task) async {
    setState(() => _busy = label);
    String message;
    try {
      message = await task();
    } catch (e) {
      message = '$label 실패: $e';
    }
    if (!mounted) return;
    setState(() => _busy = null);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _importMessage(ImportResult result) {
    ref.invalidate(folderListProvider);
    ref.invalidate(noteListProvider);
    final failed = result.failed.isEmpty
        ? ''
        : ' (실패 ${result.failed.length}개: ${result.failed.take(3).join(', ')})';
    return '메모 ${result.notes}개를 가져왔습니다$failed';
  }

  Future<void> _importFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: '가져올 파일 선택 (마크다운, 텍스트, Evernote .enex)',
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: ['md', 'markdown', 'txt', 'enex'],
    );
    final paths = [
      for (final f in picked?.files ?? <PlatformFile>[])
        if (f.path != null) f.path!,
    ];
    if (paths.isEmpty) return;
    await _run('가져오기', () async {
      final result = await ref
          .read(noteImportExportProvider)
          .importFiles(paths);
      return _importMessage(result);
    });
  }

  Future<void> _importDirectory() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '가져올 폴더 선택 (하위 폴더 포함)',
    );
    if (dir == null) return;
    await _run('가져오기', () async {
      final result = await ref
          .read(noteImportExportProvider)
          .importDirectory(dir);
      return _importMessage(result);
    });
  }

  Future<void> _exportAll() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '내보낼 위치 선택',
    );
    if (dir == null) return;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final target = p.join(
      dir,
      'TaskManager 메모 ${now.year}-${two(now.month)}-${two(now.day)} '
      '${two(now.hour)}${two(now.minute)}',
    );
    await _run('내보내기', () async {
      final count = await ref.read(noteImportExportProvider).exportAll(target);
      return '메모 $count개를 내보냈습니다: $target';
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = _busy != null;
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        OutlinedButton.icon(
          onPressed: busy ? null : onPressed,
          icon: Icon(icon, size: 16),
          label: Text(label),
          style: _outlinedStyle(context),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '마크다운(.md)·텍스트 파일, Evernote(.enex)를 메모로 가져오거나 '
          '모든 메모를 마크다운 파일로 내보냅니다. 그림·첨부파일도 함께 옮겨집니다.',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            button(Icons.file_open_outlined, '파일 가져오기', _importFiles),
            button(Icons.folder_open_outlined, '폴더 가져오기', _importDirectory),
            button(Icons.ios_share, '전체 메모 내보내기', _exportAll),
          ],
        ),
        if (busy) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Text('$_busy 중...', style: const TextStyle(fontSize: 12)),
            ],
          ),
        ],
      ],
    );
  }
}

/// Windows 시작 시 자동 실행 (레지스트리에서 현재 상태를 읽음)
class _AutostartRow extends StatefulWidget {
  const _AutostartRow();

  @override
  State<_AutostartRow> createState() => _AutostartRowState();
}

class _AutostartRowState extends State<_AutostartRow> {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    AutostartService.isEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  Future<void> _toggle(bool value) async {
    setState(() => _enabled = value);
    final ok = await AutostartService.setEnabled(value);
    if (!mounted) return;
    if (!ok) {
      setState(() => _enabled = !value);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('자동 실행 설정을 바꾸지 못했습니다')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      title: 'Windows 시작 시 자동 실행',
      subtitle: '컴퓨터를 켜면 앱이 함께 실행됨',
      trailing: Switch(
        value: _enabled ?? false,
        onChanged: _enabled == null ? null : _toggle,
      ),
    );
  }
}

class _TrashSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_TrashSection> createState() => _TrashSectionState();
}

class _TrashSectionState extends ConsumerState<_TrashSection> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final trashAsync = ref.watch(trashProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TextButton.icon(
              onPressed: () => setState(() => _isExpanded = !_isExpanded),
              icon: Icon(
                _isExpanded ? Icons.expand_less : Icons.expand_more,
                size: 16,
              ),
              label: trashAsync.when(
                loading: () => const Text('불러오는 중...'),
                error: (e, _) => const Text('오류'),
                data: (notes) => Text('삭제된 메모 ${notes.length}개'),
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _confirmEmptyTrash(context),
              icon: const Icon(
                Icons.delete_forever,
                size: 16,
                color: Colors.red,
              ),
              label: const Text('전체 비우기', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
        if (_isExpanded)
          trashAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('오류: $e')),
            data: (notes) => notes.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '휴지통이 비어있습니다',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      ...notes.map(
                        (note) => ListTile(
                          dense: true,
                          title: Text(
                            note.title.isEmpty ? '제목 없음' : note.title,
                            style: const TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            '삭제됨: ${_formatDate(note.deletedAt!)}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.restore,
                                  size: 16,
                                  color: Colors.green,
                                ),
                                tooltip: '복원',
                                onPressed: () => ref
                                    .read(trashProvider.notifier)
                                    .restore(note.id!),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_forever,
                                  size: 16,
                                  color: Colors.red,
                                ),
                                tooltip: '영구 삭제',
                                onPressed: () =>
                                    _confirmDelete(context, note.id!),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (notes.length % 20 == 0)
                        TextButton(
                          onPressed: () =>
                              ref.read(trashProvider.notifier).loadMore(),
                          child: const Text('더 보기'),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }

  String _formatDate(String isoDate) {
    final date = DateTime.parse(isoDate);
    return '${date.year}.${date.month}.${date.day}';
  }

  Future<void> _confirmEmptyTrash(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('휴지통 비우기'),
        content: const Text('휴지통의 모든 메모가 영구 삭제됩니다. 계속할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('비우기'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(trashProvider.notifier).emptyTrash();
    }
  }

  Future<void> _confirmDelete(BuildContext context, int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('영구 삭제'),
        content: const Text('이 메모를 영구 삭제할까요? 복원할 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(trashProvider.notifier).permanentlyDelete(id);
    }
  }
}

// 외관
class _AppearanceSettings extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);

    return settingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('오류: $e')),
      data: (settings) => ListView(
        padding: _pagePadding,
        children: [
          const _PageTitle(title: '외관'),
          _SettingsRow(
            title: '다크 모드',
            subtitle: '어두운 테마 사용',
            trailing: Switch(
              value: settings.themeMode == ThemeMode.dark,
              onChanged: (v) => ref
                  .read(settingsProvider.notifier)
                  .setThemeMode(v ? ThemeMode.dark : ThemeMode.light),
            ),
          ),
          const SizedBox(height: 16),
          const _SectionHeader(title: '테마 색상'),
          const SizedBox(height: 8),
          _ThemeColorPicker(),
          const SizedBox(height: 16),
          const _SectionHeader(title: '글꼴 크기'),
          const SizedBox(height: 8),
          SegmentedButton<AppFontSize>(
            segments: const [
              ButtonSegment(value: AppFontSize.small, label: Text('작게')),
              ButtonSegment(value: AppFontSize.medium, label: Text('보통')),
              ButtonSegment(value: AppFontSize.large, label: Text('크게')),
            ],
            selected: {settings.fontSize},
            onSelectionChanged: (value) =>
                ref.read(settingsProvider.notifier).setFontSize(value.first),
          ),
        ],
      ),
    );
  }
}

class _PlaceholderSettings extends StatelessWidget {
  final String label;
  const _PlaceholderSettings({required this.label});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '$label 설정',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// 설정 페이지 여백 (할 일 화면처럼 왼쪽 36)
const _pagePadding = EdgeInsets.fromLTRB(36, 24, 36, 32);

/// 설정 페이지 큰 제목 (할 일 화면 제목과 같은 모양)
class _PageTitle extends StatelessWidget {
  final String title;
  const _PageTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 테마색으로 채운 버튼 (글자는 onPrimary)
ButtonStyle _filledStyle(BuildContext context) => FilledButton.styleFrom(
  backgroundColor: context.accent,
  foregroundColor: Theme.of(context).colorScheme.onPrimary,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
);

/// 테두리 버튼 (구분선 색 테두리)
ButtonStyle _outlinedStyle(BuildContext context, {Color? foreground}) =>
    OutlinedButton.styleFrom(
      foregroundColor: foreground ?? Theme.of(context).colorScheme.onSurface,
      side: BorderSide(color: context.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );

class _ThemeColorPicker extends ConsumerWidget {
  static const _colors = [
    (Color(0xFF4A90E2), '블루'),
    (Color(0xFF3F51B5), '인디고'),
    (Color(0xFF9C27B0), '퍼플'),
    (Color(0xFF009688), '티엘'),
    (Color(0xFF4CAF50), '그린'),
    (Color(0xFFFF9800), '오렌지'),
    (Color(0xFFF44336), '레드'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: _colors.map((item) {
        final (color, label) = item;
        final isSelected = settings?.themeColor.toARGB32() == color.toARGB32();

        return GestureDetector(
          onTap: () => ref.read(settingsProvider.notifier).setThemeColor(color),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: isSelected
                      ? Border.all(
                          color: Theme.of(context).colorScheme.onSurface,
                          width: 3,
                        )
                      : null,
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.5),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
                child: isSelected
                    ? const Icon(Icons.check, color: Colors.white, size: 18)
                    : null,
              ),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 11)),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _InfoSettings extends StatefulWidget {
  @override
  State<_InfoSettings> createState() => _InfoSettingsState();
}

class _InfoSettingsState extends State<_InfoSettings> {
  final _updateService = UpdateService();
  bool _isChecking = false;
  bool _isDownloading = false;
  double _downloadProgress = 0;
  String? _statusMessage;
  UpdateCheckResult? _checkResult;

  Future<void> _checkUpdate() async {
    setState(() {
      _isChecking = true;
      _statusMessage = null;
      _checkResult = null;
    });

    final result = await _updateService.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _isChecking = false;
      _checkResult = result;
      if (result.error != null) {
        _statusMessage = '오류: ${result.error}';
      } else if (!result.hasUpdate) {
        _statusMessage = '최신 버전입니다 (${result.currentVersion})';
      }
    });
  }

  Future<void> _startUpdate() async {
    if (_checkResult?.downloadUrl == null) return;
    setState(() {
      _isDownloading = true;
      _downloadProgress = 0;
      _statusMessage = '다운로드 중...';
    });

    try {
      await _updateService.downloadAndInstall(
        _checkResult!.downloadUrl!,
        _checkResult!.latestVersion!,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = progress;
            _statusMessage =
                '다운로드 중... ${(progress * 100).toStringAsFixed(0)}%';
          });
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _statusMessage = '오류: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListView(
      padding: _pagePadding,
      children: [
        const _PageTitle(title: '정보'),
        FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (context, snapshot) {
            final version = snapshot.data?.version ?? '-';
            return _SettingsRow(
              title: '버전',
              trailing: Text(version, style: TextStyle(color: muted)),
            );
          },
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: '업데이트'),
        if (_statusMessage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                color: _checkResult?.hasUpdate == true ? Colors.green : muted,
              ),
            ),
          ),
        if (_isDownloading)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(value: _downloadProgress),
          ),
        if (_checkResult?.hasUpdate == true && !_isDownloading)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _startUpdate,
              icon: const Icon(Icons.download, size: 16),
              label: Text('${_checkResult!.latestVersion}으로 업데이트'),
              style: _filledStyle(context),
            ),
          )
        else if (!_isChecking && !_isDownloading)
          OutlinedButton.icon(
            style: _outlinedStyle(context),
            onPressed: _checkUpdate,
            icon: _isChecking
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 16),
            label: const Text('업데이트 확인'),
          ),
      ],
    );
  }
}

class _NotificationSettings extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);

    return settingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('오류: $e')),
      data: (settings) => ListView(
        padding: _pagePadding,
        children: [
          const _PageTitle(title: '알림'),
          _SettingsRow(
            title: '알림 활성화',
            subtitle: '모든 알림을 켜거나 끕니다',
            trailing: Switch(
              value: settings.notificationEnabled,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setNotificationEnabled(v),
            ),
          ),
          const SizedBox(height: 16),
          const _SectionHeader(title: '집중모드'),
          _SettingsRow(
            title: '집중모드',
            subtitle: '설정한 시간대에 알림을 비활성화합니다',
            trailing: Switch(
              value: settings.focusModeEnabled,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setFocusMode(v),
            ),
          ),
          if (settings.focusModeEnabled) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('시작', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 16),
                GestureDetector(
                  onTap: () async {
                    final parts = settings.focusModeStart.split(':');
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: int.parse(parts[0]),
                        minute: int.parse(parts[1]),
                      ),
                    );
                    if (picked == null) return;
                    final timeStr =
                        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                    ref
                        .read(settingsProvider.notifier)
                        .setFocusModeStart(timeStr);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: context.line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      settings.focusModeStart,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  '~',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 16),
                GestureDetector(
                  onTap: () async {
                    final parts = settings.focusModeEnd.split(':');
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: int.parse(parts[0]),
                        minute: int.parse(parts[1]),
                      ),
                    );
                    if (picked == null) return;
                    final timeStr =
                        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                    ref
                        .read(settingsProvider.notifier)
                        .setFocusModeEnd(timeStr);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: context.line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      settings.focusModeEnd,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${settings.focusModeStart} ~ ${settings.focusModeEnd} 동안 알림이 비활성화됩니다',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget trailing;

  const _SettingsRow({
    required this.title,
    this.subtitle,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

class _SecuritySettings extends ConsumerStatefulWidget {
  @override
  ConsumerState<_SecuritySettings> createState() => _SecuritySettingsState();
}

class _SecuritySettingsState extends ConsumerState<_SecuritySettings> {
  Future<bool> _hasPassword() =>
      ref.read(settingsProvider.notifier).hasPassword();

  Future<void> _showPasswordDialog({bool isChange = false}) async {
    await showDialog(
      context: context,
      builder: (context) => _PasswordDialog(isChange: isChange),
    );
    if (mounted) setState(() {}); // 다이얼로그 닫힌 후 UI 갱신
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsProvider);

    return settingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('오류: $e')),
      data: (settings) => ListView(
        padding: _pagePadding,
        children: [
          const _PageTitle(title: '보안'),
          const _SectionHeader(title: '앱 잠금'),
          FutureBuilder<bool>(
            future: _hasPassword(),
            builder: (context, snapshot) {
              final hasPw = snapshot.data ?? false;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SettingsRow(
                    title: '잠금 모드',
                    subtitle: '앱 시작 및 트레이 복귀 시 비밀번호 입력',
                    trailing: Switch(
                      value: settings.lockEnabled,
                      onChanged: (v) async {
                        if (v && !hasPw) {
                          await showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('비밀번호 미등록'),
                              content: const Text('비밀번호 등록 후 이용하세요'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('확인'),
                                ),
                              ],
                            ),
                          );
                          return;
                        }
                        ref.read(settingsProvider.notifier).setLockEnabled(v);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (!hasPw)
                        OutlinedButton.icon(
                          style: _outlinedStyle(context),
                          onPressed: () => _showPasswordDialog(isChange: false),
                          icon: const Icon(Icons.lock_outline, size: 16),
                          label: const Text('비밀번호 등록'),
                        ),
                      if (hasPw)
                        OutlinedButton.icon(
                          style: _outlinedStyle(context),
                          onPressed: () => _showPasswordDialog(isChange: true),
                          icon: const Icon(Icons.edit, size: 16),
                          label: const Text('비밀번호 변경'),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PasswordDialog extends ConsumerStatefulWidget {
  final bool isChange;
  const _PasswordDialog({required this.isChange});

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  String? _error;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pw = _newController.text;
    final confirm = _confirmController.text;

    if (pw.length < 4) {
      setState(() => _error = '비밀번호는 최소 4자리입니다');
      return;
    }
    if (pw.length > 36) {
      setState(() => _error = '비밀번호는 최대 36자리입니다');
      return;
    }
    if (pw != confirm) {
      setState(() => _error = '비밀번호가 일치하지 않습니다');
      return;
    }

    // 변경 시 현재 비밀번호 검증
    if (widget.isChange) {
      final ok = await ref
          .read(settingsProvider.notifier)
          .verifyPassword(_currentController.text);
      if (!ok) {
        setState(() => _error = '현재 비밀번호가 틀렸습니다');
        return;
      }
    }

    await ref.read(settingsProvider.notifier).setPassword(pw);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        width: 360,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isChange ? '비밀번호 변경' : '비밀번호 등록',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 20),
            if (widget.isChange) ...[
              TextField(
                controller: _currentController,
                obscureText: !_showCurrent,
                decoration: InputDecoration(
                  hintText: '현재 비밀번호',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _showCurrent ? Icons.visibility_off : Icons.visibility,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _showCurrent = !_showCurrent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _newController,
              obscureText: !_showNew,
              decoration: InputDecoration(
                hintText: '새 비밀번호 (4~36자)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                isDense: true,
                suffixIcon: IconButton(
                  icon: Icon(
                    _showNew ? Icons.visibility_off : Icons.visibility,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _showNew = !_showNew),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmController,
              obscureText: !_showConfirm,
              decoration: InputDecoration(
                hintText: '비밀번호 확인',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                isDense: true,
                errorText: _error,
                suffixIcon: IconButton(
                  icon: Icon(
                    _showConfirm ? Icons.visibility_off : Icons.visibility,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _showConfirm = !_showConfirm),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: _outlinedStyle(context),
                    child: const Text('취소'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _save,
                    style: _filledStyle(context),
                    child: const Text('저장'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
