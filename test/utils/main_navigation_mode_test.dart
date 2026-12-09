import 'dart:io';
import 'dart:ui' show Size;

import 'package:PiliPlus/models/common/main_navigation_mode.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory storage;

  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp('piliplus-navigation-');
    Hive.init(storage.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  setUp(() => GStorage.setting.clear());
  tearDownAll(() async {
    await Hive.close();
    await storage.delete(recursive: true);
  });

  test(
    'existing sidebar switch retains its meaning without a new preference',
    () async {
      expect(Pref.mainNavigationMode, MainNavigationMode.automatic);
      await GStorage.setting.put(SettingBoxKey.useSideBar, true);
      expect(Pref.mainNavigationMode, MainNavigationMode.sideBar);
      expect(Pref.useSideBar, isTrue);
      await GStorage.setting.put(SettingBoxKey.useSideBar, false);
      expect(Pref.mainNavigationMode, MainNavigationMode.automatic);
    },
  );

  test(
    'explicit bottom mode survives reopening and overrides the legacy switch',
    () async {
      await GStorage.setting.putAll({
        SettingBoxKey.useSideBar: true,
        SettingBoxKey.mainNavigationMode: 'bottomBar',
      });
      expect(Pref.mainNavigationMode, MainNavigationMode.bottomBar);
      expect(Pref.useSideBar, isFalse);
      var reopened = await Hive.openBox('navigation-restart');
      await reopened.putAll(GStorage.setting.toMap());
      await reopened.close();
      reopened = await Hive.openBox('navigation-restart');
      expect(
        MainNavigationMode.fromPreferences(
          reopened.get(SettingBoxKey.mainNavigationMode),
          reopened.get(SettingBoxKey.useSideBar) == true,
        ),
        MainNavigationMode.bottomBar,
      );
      await reopened.close();
    },
  );

  test('invalid mode falls back to the existing sidebar preference', () async {
    for (final value in ['unknown', 99, true]) {
      await GStorage.setting.putAll({
        SettingBoxKey.mainNavigationMode: value,
        SettingBoxKey.useSideBar: true,
      });
      expect(Pref.mainNavigationMode, MainNavigationMode.sideBar);
    }
  });

  test(
    'bottom mode keeps navigation through tablet and split-window resizing',
    () {
      const windows = [
        Size(1024, 1366),
        Size(1366, 1024),
        Size(800, 801),
        Size(801, 800),
        Size(600, 599),
        Size(599, 400),
        Size(320, 768),
      ];
      for (final window in windows) {
        expect(MainNavigationMode.bottomBar.useBottomBar(window), isTrue);
        expect(MainNavigationMode.sideBar.useBottomBar(window), isFalse);
      }
      expect(MainNavigationMode.automatic.useBottomBar(windows[0]), isTrue);
      expect(MainNavigationMode.automatic.useBottomBar(windows[1]), isFalse);
      expect(MainNavigationMode.automatic.useBottomBar(windows[2]), isTrue);
      expect(MainNavigationMode.automatic.useBottomBar(windows[3]), isFalse);
      expect(MainNavigationMode.automatic.useBottomBar(windows[4]), isFalse);
      expect(MainNavigationMode.automatic.useBottomBar(windows[5]), isTrue);
    },
  );
}
