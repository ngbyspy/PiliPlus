import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/common/widgets/ipad_glass_hold.dart';
import 'package:PiliPlus/common/widgets/ipad_glass_tab_bar.dart';
import 'package:PiliPlus/pages/setting/widgets/ipad_glass_settings.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const capability = MethodChannel(IpadGlassFeature.channelName);
  late Directory storage;
  final created = <Map<dynamic, dynamic>>[];
  final updates = <Map<dynamic, dynamic>>[];
  final finishes = <Map<dynamic, dynamic>>[];
  Completer<bool>? finishGate;
  var supported = true;
  var failUpdate = false;
  var capabilityCalls = 0;
  void ipadTest(String name, WidgetTesterCallback body) => testWidgets(
    name,
    body,
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
  Widget app(Widget child) => MaterialApp(
    home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: child),
    ),
  );
  Widget tabs(
    TabController controller, {
    bool? enabled = true,
    ValueChanged<int>? onTap,
    bool scrollable = false,
    List<IpadGlassItem> Function()? items,
    bool reactive = false,
  }) => IpadGlassTabBar(
    enabled: enabled,
    itemsBuilder: items,
    reactiveItems: reactive,
    tabBar: TabBar(
      controller: controller,
      isScrollable: scrollable,
      tabAlignment: scrollable ? TabAlignment.start : null,
      tabs: List.generate(controller.length, (i) => Tab(text: '栏目$i')),
      onTap: onTap,
    ),
  );
  Future<TestGesture> hold(WidgetTester tester, Offset point) async {
    final gesture = await tester.startGesture(point);
    await tester.pump(
      IpadGlassHold.holdDuration + const Duration(milliseconds: 20),
    );
    await tester.pump();
    return gesture;
  }

  Rect getLens() {
    final rect = updates.last['rect'] as List;
    return Rect.fromLTWH(
      (rect[0] as num).toDouble(),
      (rect[1] as num).toDouble(),
      (rect[2] as num).toDouble(),
      (rect[3] as num).toDouble(),
    );
  }

  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp('piliplus-ipad-hold-');
    Hive.init(storage.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  tearDownAll(() async {
    await Hive.close();
    await storage.delete(recursive: true);
  });
  setUp(() async {
    await GStorage.setting.clear();
    created.clear();
    updates.clear();
    finishes.clear();
    finishGate = null;
    supported = true;
    failUpdate = false;
    capabilityCalls = 0;
    messenger.setMockMethodCallHandler(capability, (call) async {
      capabilityCalls++;
      return supported;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final args = call.arguments as Map<dynamic, dynamic>;
        created.add(args);
        messenger.setMockMethodCallHandler(
          MethodChannel('${IpadGlassFeature.channelName}/${args['id']}'),
          (call) async {
            if (failUpdate) throw PlatformException(code: 'unavailable');
            if (call.method == 'finish') {
              final arguments = call.arguments as Map<dynamic, dynamic>;
              finishes.add(arguments);
              final completed =
                  await (finishGate?.future ?? Future.value(true));
              updates.add({...arguments, 'active': false});
              return completed;
            }
            expect(call.method, 'update');
            updates.add(call.arguments as Map<dynamic, dynamic>);
            return null;
          },
        );
      }
      return null;
    });
  });
  tearDown(() {
    for (final view in created) {
      messenger.setMockMethodCallHandler(
        MethodChannel('${IpadGlassFeature.channelName}/${view['id']}'),
        null,
      );
    }
    messenger
      ..setMockMethodCallHandler(capability, null)
      ..setMockMethodCallHandler(SystemChannels.platform_views, null);
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  testWidgets(
    'Android and Windows keep their original tab bar and gestures',
    (tester) async {
      final controller = TabController(length: 3, vsync: tester);
      await tester.pumpWidget(app(tabs(controller)));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byType(IpadGlassHold), findsNothing);
      expect(created, isEmpty);
      expect(capabilityCalls, 0);
      await tester.tap(find.text('栏目2'));
      await tester.pumpAndSettle();
      expect(controller.index, 2);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  ipadTest('unsupported iPad or iPhone keeps original controls', (
    tester,
  ) async {
    supported = false;
    final controller = TabController(length: 2, vsync: tester);
    await tester.pumpWidget(app(tabs(controller)));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(created, isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest('missing bridge safely preserves original controls', (tester) async {
    messenger.setMockMethodCallHandler(capability, null);
    final controller = TabController(length: 2, vsync: tester);
    await tester.pumpWidget(app(tabs(controller)));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(created, isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'idle labels, sizes and original bar stay unchanged; lens starts hidden',
    (tester) async {
      final controller = TabController(length: 3, vsync: tester);
      await tester.pumpWidget(app(tabs(controller, enabled: false)));
      await tester.pumpAndSettle();
      final rects = List.generate(3, (i) => tester.getRect(find.text('栏目$i')));
      final size = tester.getSize(find.byType(TabBar));
      await tester.pumpWidget(app(tabs(controller)));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(tester.getSize(find.byType(TabBar)), size);
      for (var i = 0; i < 3; i++) {
        expect(tester.getRect(find.text('栏目$i')), rects[i]);
      }
      expect(updates, isNotEmpty);
      expect(updates.every((update) => update['active'] == false), isTrue);
      expect(find.byType(TextButton), findsNothing);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'ordinary taps and reselection retain original callback order without showing glass',
    (tester) async {
      final controller = TabController(length: 3, vsync: tester);
      final taps = <(int, bool)>[];
      await tester.pumpWidget(
        app(
          tabs(
            controller,
            onTap: (i) => taps.add((i, controller.indexIsChanging)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('栏目2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('栏目2'));
      await tester.pumpAndSettle();
      expect(taps, [(2, true), (2, false)]);
      expect(updates.every((update) => update['active'] == false), isTrue);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest('hold previews a moving lens; only release commits and hides it', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: tester);
    final taps = <int>[];
    await tester.pumpWidget(app(tabs(controller, onTap: taps.add)));
    await tester.pumpAndSettle();
    final originalState = tester.state(find.byType(TabBar));
    final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
    expect(updates.last['active'], isTrue);
    expect(controller.index, 0);
    expect(taps, isEmpty);
    final first = getLens();
    await gesture.moveTo(tester.getCenter(find.text('栏目2')));
    await tester.pump();
    await tester.pump();
    expect(getLens().center.dx, greaterThan(first.center.dx));
    expect(controller.index, 0);
    expect(taps, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(updates.last['active'], isFalse);
    expect(controller.index, 2);
    expect(taps, [2]);
    expect(identical(tester.state(find.byType(TabBar)), originalState), isTrue);
    expect(created, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'release waits for native glass animation completion before committing once',
    (tester) async {
      finishGate = Completer<bool>();
      final controller = TabController(length: 3, vsync: tester);
      final taps = <int>[];
      await tester.pumpWidget(app(tabs(controller, onTap: taps.add)));
      await tester.pumpAndSettle();
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await gesture.moveTo(tester.getCenter(find.text('栏目2')));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(finishes, hasLength(1));
      final target = finishes.single['rect'] as List;
      expect(
        (target[0] as num) + (target[2] as num) / 2,
        closeTo(tester.getCenter(find.text('栏目2')).dx, 1),
      );
      expect(controller.index, 0);
      expect(taps, isEmpty);
      // A frame/dependency refresh must not abort the native release animation.
      await tester.pump(const Duration(milliseconds: 100));
      expect(updates.last['active'], isTrue);
      finishGate!.complete(true);
      await tester.pumpAndSettle();
      expect(controller.index, 2);
      expect(taps, [2]);
      expect(updates.last['active'], isFalse);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  for (final reason in [
    'background',
    'external selection',
    'new tap',
    'dispose',
  ]) {
    ipadTest('a late native release cannot override $reason', (tester) async {
      finishGate = Completer<bool>();
      final controller = TabController(length: 3, vsync: tester);
      final taps = <int>[];
      await tester.pumpWidget(app(tabs(controller, onTap: taps.add)));
      await tester.pumpAndSettle();
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await gesture.moveTo(tester.getCenter(find.text('栏目2')));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(finishes, hasLength(1));
      switch (reason) {
        case 'background':
          WidgetsBinding.instance.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
        case 'external selection':
          controller.index = 1;
        case 'new tap':
          await tester.tap(find.text('栏目1'));
        case 'dispose':
          await tester.pumpWidget(const SizedBox());
      }
      await tester.pump();
      finishGate!.complete(true);
      await tester.pumpAndSettle();
      expect(
        controller.index,
        reason == 'new tap' || reason == 'external selection' ? 1 : 0,
      );
      expect(taps, reason == 'new tap' ? [1] : isEmpty);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  ipadTest(
    'release bridge timeout falls back without committing a stale page',
    (tester) async {
      finishGate = Completer<bool>();
      final controller = TabController(length: 2, vsync: tester);
      final taps = <int>[];
      await tester.pumpWidget(app(tabs(controller, onTap: taps.add)));
      await tester.pumpAndSettle();
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await gesture.moveTo(tester.getCenter(find.text('栏目1')));
      await tester.pump();
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(controller.index, 0);
      expect(taps, isEmpty);
      expect(find.byType(UiKitView), findsNothing);
      finishGate!.complete(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('栏目1'));
      await tester.pumpAndSettle();
      expect(controller.index, 1);
      expect(taps, [1]);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest('reduce motion is forwarded for a native release without spring', (
    tester,
  ) async {
    final controller = TabController(length: 2, vsync: tester);
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: tabs(controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
    await gesture.moveTo(tester.getCenter(find.text('栏目1')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(finishes.single['reduceMotion'], isTrue);
    expect(controller.index, 1);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'cancel and dragging far outside remove the lens without switching',
    (tester) async {
      final controller = TabController(length: 3, vsync: tester);
      final taps = <int>[];
      await tester.pumpWidget(app(tabs(controller, onTap: taps.add)));
      await tester.pumpAndSettle();
      final canceled = await hold(tester, tester.getCenter(find.text('栏目0')));
      await canceled.moveTo(tester.getCenter(find.text('栏目2')));
      await tester.pump();
      await canceled.cancel();
      await tester.pumpAndSettle();
      expect(updates.last['active'], isFalse);
      expect(controller.index, 0);
      expect(taps, isEmpty);
      final outside = await hold(tester, tester.getCenter(find.text('栏目0')));
      await outside.moveTo(const Offset(400, 250));
      await tester.pump();
      await outside.up();
      await tester.pumpAndSettle();
      expect(updates.last['active'], isFalse);
      expect(controller.index, 0);
      expect(taps, isEmpty);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'external page selection and app backgrounding cancel an active hold',
    (tester) async {
      final controller = TabController(length: 3, vsync: tester);
      final taps = <int>[];
      await tester.pumpWidget(app(tabs(controller, onTap: taps.add)));
      await tester.pumpAndSettle();
      var gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      controller.index = 1;
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(updates.last['active'], isFalse);
      expect(controller.index, 1);
      expect(taps, isEmpty);
      gesture = await hold(tester, tester.getCenter(find.text('栏目1')));
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.inactive,
      );
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(updates.last['active'], isFalse);
      expect(controller.index, 1);
      expect(taps, isEmpty);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest('category reorder during a hold cancels stale selection', (
    tester,
  ) async {
    final controller = TabController(length: 2, vsync: tester);
    final order = ['a', 'b'].obs;
    final taps = <int>[];
    await tester.pumpWidget(
      app(
        tabs(
          controller,
          onTap: taps.add,
          reactive: true,
          items: () =>
              order.map((id) => IpadGlassItem(id: id, label: id)).toList(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
    order.assignAll(['b', 'a']);
    await tester.pump();
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(updates.last['active'], isFalse);
    expect(taps, isEmpty);
    expect(controller.index, 0);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'fast horizontal scrolling stays a scroll, while edge holds scroll without early commit',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 768);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = TabController(length: 7, vsync: tester);
      final taps = <int>[];
      await tester.pumpWidget(
        app(tabs(controller, scrollable: true, onTap: taps.add)),
      );
      await tester.pumpAndSettle();
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(TabBar),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      await tester.drag(find.byType(TabBar), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(scroll.pixels, greaterThan(0));
      expect(updates.every((update) => update['active'] == false), isTrue);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await gesture.moveTo(const Offset(315, 24));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(scroll.pixels, greaterThan(0));
      expect(controller.index, 0);
      expect(taps, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(updates.last['active'], isFalse);
      expect(taps, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'original sidebar layout and header taps remain; vertical hold commits only on release',
    (tester) async {
      final keys = List.generate(3, (_) => GlobalKey());
      final selected = <String>[];
      var headerTaps = 0;
      final original = DrawerTheme(
        data: const DrawerThemeData(width: 130),
        child: NavigationDrawer(
          header: TextButton(
            onPressed: () => headerTaps++,
            child: const Text('搜索'),
          ),
          onDestinationSelected: (i) => selected.add('$i'),
          selectedIndex: 0,
          children: List.generate(
            3,
            (i) => NavigationDrawerDestination(
              key: keys[i],
              icon: const Icon(Icons.home),
              label: Text('侧栏$i'),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        app(
          SizedBox(
            height: 400,
            child: IpadGlassHold(
              axis: Axis.vertical,
              items: List.generate(
                3,
                (i) => IpadGlassItem(id: '$i', label: '侧栏$i'),
              ),
              selectedId: '0',
              geometry: (root) => IpadGlassGeometry.measure(
                root,
                keys.map((key) => key.currentContext).toList(),
                Axis.vertical,
              ),
              onSelected: selected.add,
              child: original,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(NavigationDrawer)).width, 130);
      await tester.tap(find.text('搜索'));
      await tester.pumpAndSettle();
      expect(headerTaps, 1);
      final headerHold = await hold(tester, tester.getCenter(find.text('搜索')));
      expect(updates.last['active'], isFalse);
      await headerHold.up();
      await tester.pumpAndSettle();
      selected.clear();
      final gesture = await hold(tester, tester.getCenter(find.text('侧栏0')));
      expect(updates.last['active'], isTrue);
      final first = getLens();
      await gesture.moveTo(tester.getCenter(find.text('侧栏2')));
      await tester.pump();
      await tester.pump();
      expect(getLens().center.dy, greaterThan(first.center.dy));
      expect(selected, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(selected, ['2']);
      expect(updates.last['active'], isFalse);
    },
  );

  ipadTest('group management stays available through its existing menu icon', (
    tester,
  ) async {
    await tester.runAsync(
      () => GStorage.setting.put(SettingBoxKey.ipadGlassTabs, true),
    );
    final controller = TabController(length: 2, vsync: tester);
    var menus = 0;
    final taps = <int>[];
    await tester.pumpWidget(
      app(
        IpadGlassTabBar(
          enabled: true,
          itemsBuilder: () => const [
            IpadGlassItem(id: 'group', label: '分组'),
            IpadGlassItem(id: 'all', label: '全部'),
          ],
          tabBar: TabBar(
            controller: controller,
            onTap: taps.add,
            tabs: [
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('分组'),
                    IpadGlassMenuButton(
                      onPressed: () => menus++,
                      child: const Icon(Icons.menu),
                    ),
                  ],
                ),
              ),
              const Tab(text: '全部'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(menus, 1);
    expect(taps, isEmpty);
    final gesture = await hold(tester, tester.getCenter(find.text('分组')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(menus, 1);
    expect(updates.last['active'], isTrue);
    await gesture.moveTo(tester.getCenter(find.text('全部')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(taps, [1]);
    expect(menus, 1);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'live switches are independent and disabling during a hold cancels it',
    (tester) async {
      final controller = TabController(length: 2, vsync: tester);
      await tester.pumpWidget(
        app(
          Column(
            children: [
              tabs(controller, enabled: null),
              IpadGlassFeature(
                sidebar: true,
                fallback: const Text('原侧栏'),
                builder: (_) => const Text('侧栏功能已开'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(created, isEmpty);
      await tester.runAsync(
        () => GStorage.setting.put(SettingBoxKey.ipadGlassTabs, true),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byType(UiKitView), findsOneWidget);
      expect(find.text('原侧栏'), findsOneWidget);
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await tester.runAsync(
        () => GStorage.setting.put(SettingBoxKey.ipadGlassTabs, false),
      );
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsNothing);
      expect(controller.index, 0);
      await tester.runAsync(
        () => GStorage.setting.put(SettingBoxKey.ipadGlassSidebar, true),
      );
      await tester.pumpAndSettle();
      expect(find.text('侧栏功能已开'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'bridge failure removes the enhancement, leaving functional original tabs',
    (tester) async {
      failUpdate = true;
      final controller = TabController(length: 2, vsync: tester);
      await tester.pumpWidget(app(tabs(controller)));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byType(UiKitView), findsNothing);
      await tester.tap(find.text('栏目1'));
      await tester.pumpAndSettle();
      expect(controller.index, 1);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'the original compact NavigationRail supports vertical hold without rebuilding its destinations',
    (tester) async {
      final keys = List.generate(3, (_) => GlobalKey());
      final commits = <String>[];
      await tester.pumpWidget(
        app(
          SizedBox(
            height: 500,
            child: IpadGlassHold(
              items: List.generate(
                3,
                (i) => IpadGlassItem(id: '$i', label: 'Rail$i'),
              ),
              selectedId: '0',
              axis: Axis.vertical,
              onSelected: commits.add,
              geometry: (root) => IpadGlassGeometry.measure(
                root,
                keys.map((key) => key.currentContext).toList(),
                Axis.vertical,
              ),
              child: NavigationRail(
                selectedIndex: 0,
                groupAlignment: .5,
                labelType: NavigationRailLabelType.selected,
                onDestinationSelected: (i) => commits.add('$i'),
                destinations: List.generate(
                  3,
                  (i) => NavigationRailDestination(
                    icon: KeyedSubtree(
                      key: keys[i],
                      child: const Icon(Icons.home),
                    ),
                    label: Text('Rail$i'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final width = tester.getSize(find.byType(NavigationRail)).width;
      final gesture = await hold(tester, tester.getCenter(find.byKey(keys[0])));
      expect(updates.last['active'], isTrue);
      await gesture.moveTo(tester.getCenter(find.byKey(keys[2])));
      await tester.pump();
      expect(commits, isEmpty);
      expect(tester.getSize(find.byType(NavigationRail)).width, width);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(commits, ['2']);
      expect(updates.last['active'], isFalse);
    },
  );

  ipadTest('RTL uses measured physical tab positions when committing a hold', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: tester);
    await tester.pumpWidget(
      app(
        Directionality(
          textDirection: TextDirection.rtl,
          child: tabs(controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
    final start = getLens();
    await gesture.moveTo(tester.getCenter(find.text('栏目2')));
    await tester.pump();
    await tester.pump();
    expect(getLens().center.dx, lessThan(start.center.dx));
    expect(controller.index, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.index, 2);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'label count updates remeasure the active lens instead of retaining stale widths',
    (tester) async {
      final controller = TabController(length: 2, vsync: tester);
      final count = 1.obs;
      await tester.pumpWidget(
        app(
          IpadGlassTabBar(
            enabled: true,
            reactiveItems: true,
            itemsBuilder: () => [
              IpadGlassItem(id: 'a', label: 'A${count.value}'),
              const IpadGlassItem(id: 'b', label: 'B'),
            ],
            tabBar: TabBar(
              controller: controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Obx(() => Tab(text: 'A${count.value}')),
                const Tab(text: 'B'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await hold(tester, tester.getCenter(find.text('A1')));
      final first = getLens();
      count.value = 12345678;
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(updates.last['active'], isTrue);
      expect(getLens().width, greaterThan(first.width));
      expect(controller.index, 0);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(updates.last['active'], isFalse);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'opening a dialog cancels the lens and prevents a late release from switching pages',
    (tester) async {
      final controller = TabController(length: 3, vsync: tester);
      await tester.pumpWidget(app(tabs(controller)));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(TabBar));
      final navigator = Navigator.of(context);
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await gesture.moveTo(tester.getCenter(find.text('栏目2')));
      await tester.pump();
      final dialog = showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('对话框')),
      );
      await tester.pumpAndSettle();
      expect(updates.last['active'], isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.index, 0);
      navigator.pop();
      await dialog;
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'resizing the iPad window cancels a hold rather than committing old coordinates',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = TabController(length: 3, vsync: tester);
      await tester.pumpWidget(app(tabs(controller)));
      await tester.pumpAndSettle();
      final gesture = await hold(tester, tester.getCenter(find.text('栏目0')));
      await gesture.moveTo(tester.getCenter(find.text('栏目2')));
      await tester.pump();
      tester.view.physicalSize = const Size(500, 700);
      await tester.pump();
      await tester.pump();
      expect(updates.last['active'], isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.index, 0);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'settings describe hold interaction and are hidden on unsupported devices',
    (tester) async {
      supported = false;
      await tester.pumpWidget(app(const IpadGlassSettings()));
      await tester.pumpAndSettle();
      expect(find.text('iPad 顶栏按住拖动切换'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      supported = true;
      await tester.pumpWidget(app(const IpadGlassSettings()));
      await tester.pumpAndSettle();
      expect(find.text('iPad 顶栏按住拖动切换'), findsOneWidget);
      expect(find.text('iPad 侧栏按住拖动切换'), findsOneWidget);
    },
  );
}
