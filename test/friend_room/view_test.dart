import 'dart:io';

import 'package:PiliPlus/features/friend_room/view.dart';
import 'package:PiliPlus/features/friend_room/adapter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

void main() {
  testWidgets(
    'embedded room controls change follow without adding a page or app bar',
    (tester) async {
      final session = FriendRoomAdapter.instance.session;
      session.active = true;
      session.connected = true;
      session.isHost = false;
      session.invite = FriendInvite(
        Uri.parse(FriendInvite.defaultServer),
        '12345678',
        '012345abcdef',
      );
      addTearDown(session.leave);
      tester.view.physicalSize = const Size(390, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('播放页')),
            body: const FriendRoomPanel(embedded: true),
          ),
        ),
      );
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('私信邀请好友'), findsOneWidget);
      expect(find.text('复制邀请'), findsOneWidget);
      expect(find.text('返回房间视频 / 重新跟随'), findsNothing);
      await tester.ensureVisible(find.text('跟随房主'));
      await tester.tap(find.text('跟随房主'));
      await tester.pumpAndSettle();
      expect(session.follow, isFalse);
      expect(find.text('创建好友房间'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'first room entry is replaced by playback; header room page can return to it',
    (tester) async {
      Get.testMode = true;
      final adapter = FriendRoomAdapter.instance;
      final session = adapter.session;
      session.active = true;
      session.connected = true;
      session.isHost = false;
      session.invite = FriendInvite(
        Uri.parse(FriendInvite.defaultServer),
        '12345678',
        '012345abcdef',
      );
      session.snapshot = FriendSnapshot(
        seq: 1,
        serverTime: DateTime.now().millisecondsSinceEpoch,
        positionMs: 0,
        playing: true,
        rate: 1,
        hostOnline: true,
        members: 2,
        media: const FriendMedia(bvid: 'BV1xx411c7mD', cid: 123),
      );
      addTearDown(() async {
        await session.leave();
        Get.reset();
      });
      await tester.pumpWidget(
        GetMaterialApp(
          initialRoute: '/',
          getPages: [
            GetPage(
              name: '/',
              page: () => const Scaffold(body: Text('我的页面')),
            ),
            GetPage(
              name: '/videoV',
              page: () => Scaffold(
                appBar: AppBar(title: const Text('视频页面')),
                body: TextButton(
                  onPressed: adapter.open,
                  child: const Text('视频上方房间按钮'),
                ),
              ),
            ),
          ],
        ),
      );
      adapter.open();
      await tester.pumpAndSettle();
      expect(find.text('好友房间（测试）'), findsOneWidget);
      adapter.returnToVideo();
      await tester.pumpAndSettle();
      expect(find.text('视频页面'), findsOneWidget);
      await tester.tap(find.text('视频上方房间按钮'));
      await tester.pumpAndSettle();
      expect(find.text('好友房间（测试）'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('视频页面'), findsOneWidget);
      await session.setFollow(false);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('我的页面'), findsOneWidget);
      expect(find.byType(FriendRoomPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
