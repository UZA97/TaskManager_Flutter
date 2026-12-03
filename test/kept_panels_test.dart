import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskmanager/core/widgets/kept_panels.dart';

/// 만들어진 횟수를 세는 화면 (상태: 누른 횟수)
class _Counter extends StatefulWidget {
  const _Counter(this.name, this.created);
  final String name;
  final Map<String, int> created;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;

  @override
  void initState() {
    super.initState();
    widget.created.update(widget.name, (v) => v + 1, ifAbsent: () => 1);
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => setState(() => taps++),
      child: Text('${widget.name} $taps'),
    ),
  );
}

void main() {
  testWidgets('탭 화면: 연 화면은 유지, 지정한 화면은 떠나면 버림', (tester) async {
    final created = <String, int>{};
    final panels = [
      _Counter('A', created),
      _Counter('B', created),
      _Counter('M', created), // 떠나면 버림
    ];
    Future<void> show(int i) async {
      await tester.pumpWidget(
        MaterialApp(
          home: KeptPanels(index: i, panels: panels, dropWhenHidden: {2}),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(0);
    await tester.tap(find.text('A 0'));
    await tester.pump();
    expect(find.text('A 1'), findsOneWidget);

    // B로 갔다가 A로 돌아와도 A 상태 유지, 새로 만들지 않음
    await show(1);
    expect(find.text('A 1'), findsNothing); // 숨김
    expect(find.text('B 0'), findsOneWidget);
    await show(0);
    expect(find.text('A 1'), findsOneWidget);
    expect(created['A'], 1);
    expect(created['B'], 1);

    // 지도(M)는 떠나면 버리고 다시 오면 새로 만듦
    await show(2);
    await show(0);
    await show(2);
    expect(created['M'], 2);

    // 전환 중에는 이전 화면이 사라지며 남아 있음
    await tester.pumpWidget(
      MaterialApp(
        home: KeptPanels(index: 1, panels: panels, dropWhenHidden: {2}),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('M 0'), findsOneWidget);
    expect(find.text('B 0'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('M 0', skipOffstage: false), findsNothing);
    expect(find.text('A 1', skipOffstage: false), findsOneWidget);
  });
}
