import 'package:flutter/material.dart';

/// 탭 화면 전환: 한 번 연 화면은 숨겨 두었다가 다시 보여줌 (다시 만들지 않아 즉시 바뀜)
///
/// - [index]번 화면만 보이고, 나머지 연 적 있는 화면은 그리지도·애니메이션하지도 않고 대기
/// - [dropWhenHidden]에 든 화면(예: 메모리를 많이 쓰는 지도)은 떠나면 버리고 다음에 새로 만듦
/// - 바뀔 때는 [duration] 동안 이전 화면이 사라지며 새 화면이 나타남 (0이면 즉시)
class KeptPanels extends StatefulWidget {
  const KeptPanels({
    super.key,
    required this.index,
    required this.panels,
    this.dropWhenHidden = const {},
    this.duration = const Duration(milliseconds: 250),
  });

  final int index;
  final List<Widget> panels;
  final Set<int> dropWhenHidden;
  final Duration duration;

  @override
  State<KeptPanels> createState() => _KeptPanelsState();
}

class _KeptPanelsState extends State<KeptPanels>
    with SingleTickerProviderStateMixin {
  /// 만들어 둔 화면 (index)
  late final Set<int> _built = {widget.index};

  /// 사라지는 중인 이전 화면
  int? _leaving;

  late final AnimationController _fade;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1,
    )..addStatusListener(_onFadeStatus);
  }

  @override
  void didUpdateWidget(KeptPanels oldWidget) {
    super.didUpdateWidget(oldWidget);
    _fade.duration = widget.duration;
    if (widget.index == oldWidget.index) return;
    // 이전에 사라지던 화면이 있으면 바로 정리
    final stale = _leaving;
    if (stale != null && widget.dropWhenHidden.contains(stale)) {
      _built.remove(stale);
    }
    _built.add(widget.index);
    _leaving = oldWidget.index;
    if (widget.duration == Duration.zero) {
      _finishLeaving();
    } else {
      _fade.forward(from: 0);
    }
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _leaving != null) {
      setState(_finishLeaving);
    }
  }

  void _finishLeaving() {
    final leaving = _leaving;
    _leaving = null;
    if (leaving != null &&
        leaving != widget.index &&
        widget.dropWhenHidden.contains(leaving)) {
      _built.remove(leaving);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 보이는 화면이 맨 위에 오도록: 대기 중 → 사라지는 중 → 보이는 화면 순서
    final order = [
      ..._built.where((i) => i != widget.index && i != _leaving),
      if (_leaving != null && _built.contains(_leaving)) _leaving!,
      widget.index,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [for (final i in order) _panel(i)],
    );
  }

  /// 숨김·보임이 바뀌어도 위젯 구조는 같게 유지해야 화면 상태가 그대로 남음
  Widget _panel(int i) {
    final current = i == widget.index;
    final leaving = i == _leaving;
    final hidden = !current && !leaving;
    final Animation<double> opacity = current
        ? (_leaving == null ? kAlwaysCompleteAnimation : _fade)
        : leaving
        ? ReverseAnimation(_fade)
        : kAlwaysDismissedAnimation;
    return KeyedSubtree(
      key: ValueKey(i),
      child: Offstage(
        offstage: hidden,
        child: TickerMode(
          enabled: !hidden,
          // 숨긴 화면이 키 입력을 가져가지 않게
          child: ExcludeFocus(
            excluding: !current,
            child: IgnorePointer(
              ignoring: !current,
              child: FadeTransition(opacity: opacity, child: widget.panels[i]),
            ),
          ),
        ),
      ),
    );
  }
}
