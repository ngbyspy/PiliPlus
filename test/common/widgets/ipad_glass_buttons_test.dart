import 'dart:io';

import 'package:PiliPlus/common/widgets/ipad_glass_buttons.dart';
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
  var supported = true;
  var failUpdate = false;
  var capabilityCalls = 0;

  void ipadTest(String name, WidgetTesterCallback test) => testWidgets(
    name,
    test,
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  Widget tabs(
    TabController controller, {
    bool? enabled = true,
    ValueChanged<int>? onTap,
    List<IpadGlassButton> Function()? itemsBuilder,
    ValueChanged<String>? onMenu,
    bool reactive = false,
    bool scrollable = false,
  }) => IpadGlassTabBar(
    enabled: enabled,
    itemsBuilder: itemsBuilder,
    reactiveItems: reactive,
    onMenu: onMenu,
    tabBar: TabBar(
      controller: controller,
      isScrollable: scrollable,
      tabs: List.generate(controller.length, (i) => Tab(text: '栏目$i')),
      onTap: onTap,
    ),
  );

  Future<void> event(String method, String item, {int? viewId}) async {
    await messenger.handlePlatformMessage(
      '${IpadGlassFeature.channelName}/${viewId ?? created.last['id']}',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, {'id': item}),
      ),
      (_) {},
    );
  }

  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp('piliplus-ipad-buttons-');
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
    supported = true;
    failUpdate = false;
    capabilityCalls = 0;
    messenger.setMockMethodCallHandler(capability, (call) async {
      expect(call.method, 'isSupported');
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
  });

  testWidgets(
    'Android and Windows retain the original bar even when enabled',
    (tester) async {
      final controller = TabController(length: 2, vsync: tester);
      await tester.pumpWidget(app(tabs(controller)));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(created, isEmpty);
      expect(capabilityCalls, 0);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  ipadTest('non-iPad or older OS support response keeps the original bar', (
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

  ipadTest('missing plugin retains the original bar', (tester) async {
    messenger.setMockMethodCallHandler(capability, null);
    final controller = TabController(length: 2, vsync: tester);
    await tester.pumpWidget(app(tabs(controller)));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(created, isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest('reselection and changed-index callbacks preserve TabBar ordering', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: tester);
    final taps = <(int, bool)>[];
    await tester.pumpWidget(
      app(
        tabs(
          controller,
          onTap: (index) => taps.add((index, controller.indexIsChanging)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await event('selected', '0');
    await event('selected', '2');
    expect(taps, [(0, false), (2, true)]);
    await tester.pumpAndSettle();
    await event('selected', '2');
    await event('selected', 'deleted');
    expect(taps, [(0, false), (2, true), (2, false)]);
    expect(updates.last['selectedId'], '2');
    expect(created, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest('page-driven selection updates the existing native view', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: tester);
    await tester.pumpWidget(app(tabs(controller)));
    await tester.pumpAndSettle();
    controller.index = 1;
    await tester.pumpAndSettle();
    expect(updates.last['selectedId'], '1');
    expect(created, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest(
    'reactive counts, category reordering and menus use current stable IDs',
    (tester) async {
      final controller = TabController(length: 2, vsync: tester);
      final order = ['group-a', 'group-b'].obs;
      final count = 12.obs;
      final menus = <String>[];
      await tester.pumpWidget(
        app(
          tabs(
            controller,
            reactive: true,
            onMenu: menus.add,
            itemsBuilder: () => order
                .map(
                  (id) => IpadGlassButton(
                    id: id,
                    label: '$id(${count.value})',
                    hasMenu: id == 'group-a',
                  ),
                )
                .toList(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      count.value = 99;
      order.assignAll(['group-b', 'group-a']);
      await tester.pumpAndSettle();
      expect((updates.last['items'] as List).first['label'], 'group-b(99)');
      await event('menu', 'group-a');
      await event('menu', 'group-b');
      expect(menus, ['group-a']);
      expect(controller.index, 0);
      await event('selected', 'group-a');
      await tester.pumpAndSettle();
      expect(controller.index, 1);
      expect(created, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest(
    'mismatched dynamic categories use fallback until controller catches up',
    (tester) async {
      final controller = TabController(length: 2, vsync: tester);
      await tester.pumpWidget(
        app(
          tabs(
            controller,
            itemsBuilder: () => const [
              IpadGlassButton(id: 'only', label: '一项'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(created, isEmpty);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  ipadTest('replacing a page controller detaches the old listener', (
    tester,
  ) async {
    final first = TabController(length: 2, vsync: tester);
    final second = TabController(length: 3, vsync: tester, initialIndex: 2);
    await tester.pumpWidget(app(tabs(first)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(tabs(second)));
    await tester.pumpAndSettle();
    first.dispose();
    await event('selected', '1');
    await tester.pumpAndSettle();
    expect(second.index, 1);
    expect((updates.last['items'] as List), hasLength(3));
    expect(created, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    second.dispose();
  });

  ipadTest('tabs and sidebar switches are independent and apply live', (
    tester,
  ) async {
    final controller = TabController(length: 2, vsync: tester);
    Widget content() => app(
      Column(
        children: [
          tabs(controller, enabled: null),
          SizedBox(
            width: 130,
            height: 220,
            child: IpadGlassFeature(
              sidebar: true,
              fallback: const Text('original sidebar'),
              builder: (_) => IpadGlassButtonGroup(
                vertical: true,
                items: const [
                  IpadGlassButton(
                    id: 'home',
                    label: '首页',
                    symbol: 'house',
                    badge: '99',
                  ),
                ],
                selectedId: 'home',
                onSelected: (_) {},
                fallback: const Text('sidebar unavailable'),
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(content());
    await tester.pumpAndSettle();
    expect(created, isEmpty);
    await tester.runAsync(
      () => GStorage.setting.put(SettingBoxKey.ipadGlassTabs, true),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsOneWidget);
    expect(find.text('original sidebar'), findsOneWidget);
    await tester.runAsync(
      () => GStorage.setting.put(SettingBoxKey.ipadGlassSidebar, true),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNWidgets(2));
    expect(updates.last['vertical'], isTrue);
    expect((updates.last['items'] as List).single['badge'], '99');
    await tester.runAsync(
      () => GStorage.setting.put(SettingBoxKey.ipadGlassTabs, false),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(UiKitView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest('bridge failure restores functional Flutter navigation', (
    tester,
  ) async {
    failUpdate = true;
    final controller = TabController(length: 2, vsync: tester);
    await tester.pumpWidget(app(tabs(controller)));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    await tester.tap(find.text('栏目1'));
    await tester.pumpAndSettle();
    expect(controller.index, 1);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  ipadTest('settings appear only after native iPad support is confirmed', (
    tester,
  ) async {
    supported = false;
    await tester.pumpWidget(app(const IpadGlassSettings()));
    await tester.pumpAndSettle();
    expect(find.text('iPad 顶部分页栏玻璃按钮'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    supported = true;
    await tester.pumpWidget(app(const IpadGlassSettings()));
    await tester.pumpAndSettle();
    expect(find.text('iPad 顶部分页栏玻璃按钮'), findsOneWidget);
    expect(find.text('iPad 侧栏玻璃按钮'), findsOneWidget);
  });

  ipadTest(
    'RTL, scaled labels and narrow split windows keep an in-place native row',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 768);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = TabController(length: 7, vsync: tester);
      await tester.pumpWidget(
        app(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: tabs(controller, scrollable: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(updates.last['rtl'], isTrue);
      expect(updates.last['fontSize'], 21);
      expect(updates.last['scrollable'], isTrue);
      expect((updates.last['items'] as List), hasLength(7));
      expect(tester.getSize(find.byType(UiKitView)).width, 320);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
