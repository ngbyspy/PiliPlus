import 'dart:io';

import 'package:PiliPlus/features/friend_room/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('friend-room-view-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('friend-room-test-setting');
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  for (final width in [390.0, 1024.0]) {
    testWidgets('invitation and controls fit a $width wide screen', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: FriendRoomPage(invitation: '12345678-012345abcdef'),
        ),
      );
      expect(find.text('创建好友房间'), findsOneWidget);
      expect(find.text('加入好友房间'), findsOneWidget);
      expect(find.text('12345678-012345abcdef'), findsOneWidget);
      await tester.tap(find.text('服务设置'));
      await tester.pumpAndSettle();
      expect(find.text('房间服务地址'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
