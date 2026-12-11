import 'package:PiliPlus/pages/common/fab_mixin.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Host extends StatefulWidget {
  const _Host({super.key, this.reduce = false, this.nested = false});
  final bool reduce;
  final bool nested;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host>
    with SingleTickerProviderStateMixin, BaseFabMixin, FabMixin {
  late BuildContext sender;
  int taps = 0;
  int childBuilds = 0;
  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: widget.reduce),
    child: Builder(
      builder: (context) => Scaffold(
        body: fabAnimWrapper(
          child: widget.nested
              ? NestedScrollView(
                  headerSliverBuilder: (_, _) => const [
                    SliverAppBar(expandedHeight: 120, title: Text('页面标题')),
                  ],
                  body: ListView.builder(
                    itemExtent: 80,
                    itemCount: 100,
                    itemBuilder: (_, i) => Text('内容 $i'),
                  ),
                )
              : Builder(
                  builder: (context) {
                    sender = context;
                    return const SizedBox.expand();
                  },
                ),
        ),
        floatingActionButton: fabTransition(
          child: Builder(
            builder: (context) {
              childBuilds++;
              return FloatingActionButton(
                onPressed: () => taps++,
                child: const Text('回复'),
              );
            },
          ),
        ),
      ),
    ),
  );
  void update(
    double delta, {
    AxisDirection axis = AxisDirection.down,
    bool user = true,
    double pixels = 100,
  }) {
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        pixels: pixels,
        viewportDimension: 500,
        axisDirection: axis,
        devicePixelRatio: 1,
      ),
      context: sender,
      scrollDelta: delta,
      dragDetails: user
          ? DragUpdateDetails(
              globalPosition: Offset.zero,
              delta: Offset(0, -delta),
              primaryDelta: -delta,
            )
          : null,
    ).dispatch(sender);
  }

  void direction(ScrollDirection direction) => UserScrollNotification(
    metrics: FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      pixels: 100,
      viewportDimension: 500,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 1,
    ),
    context: sender,
    direction: direction,
  ).dispatch(sender);

  void end({double pixels = 100}) => ScrollEndNotification(
    metrics: FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      pixels: pixels,
      viewportDimension: 500,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 1,
    ),
    context: sender,
  ).dispatch(sender);
}

void main() {
  late GlobalKey<_HostState> key;
  setUp(() => key = GlobalKey<_HostState>());
  Future<void> start(
    WidgetTester tester, {
    bool reduce = false,
    bool nested = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: _Host(key: key, reduce: reduce, nested: nested),
      ),
    ),
  );

  testWidgets(
    'nested scrolling restores the original small-reversal response',
    (
      tester,
    ) async {
      await start(tester, nested: true);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(key.currentState!.fabAnimationCtr.value, 1);
      await tester.drag(find.byType(ListView), const Offset(0, 20));
      await tester.pumpAndSettle();
      expect(key.currentState!.fabAnimationCtr.value, 0);
    },
  );

  testWidgets('direction notifications need no accumulated distance', (
    tester,
  ) async {
    await start(tester);
    key.currentState!.direction(ScrollDirection.reverse);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 1);
    key.currentState!.direction(ScrollDirection.forward);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 0);
  });

  testWidgets('updates and scroll-end events do not force visibility', (
    tester,
  ) async {
    await start(tester);
    key.currentState!
      ..update(160)
      ..update(160, user: false);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 0);
    key.currentState!.direction(ScrollDirection.reverse);
    await tester.pumpAndSettle();
    key.currentState!
      ..update(-160)
      ..end(pixels: 0)
      ..direction(ScrollDirection.idle);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 1);
  });

  testWidgets('cached page and app resume do not automatically show actions', (
    tester,
  ) async {
    final enabled = ValueNotifier(true);
    await tester.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: enabled,
        child: MaterialApp(home: _Host(key: key)),
        builder: (_, value, child) => TickerMode(enabled: value, child: child!),
      ),
    );
    key.currentState!.hideFab();
    await tester.pumpAndSettle();
    enabled.value = false;
    await tester.pump();
    enabled.value = true;
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    enabled.dispose();
  });

  testWidgets('ordinary SlideTransition keeps the visible action clickable', (
    tester,
  ) async {
    await start(tester);
    final builds = key.currentState!.childBuilds;
    final transition = find
        .ancestor(of: find.text('回复'), matching: find.byType(SlideTransition))
        .first;
    expect(
      tester.widget<SlideTransition>(transition).position,
      same(key.currentState!.fabAnimation),
    );
    key.currentState!.hideFab();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final screen = Offset.zero & tester.getSize(find.byType(Scaffold));
    final visible = tester
        .getRect(find.byType(FloatingActionButton))
        .intersect(screen);
    expect(visible.isEmpty, isFalse);
    await tester.tapAt(visible.center);
    expect(key.currentState!.taps, 1);
    await tester.pumpAndSettle();
    expect(key.currentState!.childBuilds, builds);
  });

  testWidgets('original 100ms animation has no extra reduced-motion override', (
    tester,
  ) async {
    await start(tester, reduce: true);
    expect(
      key.currentState!.fabAnimationCtr.duration,
      const Duration(milliseconds: 100),
    );
    key.currentState!.hideFab();
    expect(key.currentState!.fabAnimationCtr.value, 0);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 1);
    key.currentState!.showFab();
    expect(key.currentState!.fabAnimationCtr.value, 1);
    await tester.pumpAndSettle();
    expect(key.currentState!.fabAnimationCtr.value, 0);
  });
}
