import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/features/friend_room/adapter.dart';
import 'package:PiliPlus/features/friend_room/invitation_widgets.dart';
import 'package:PiliPlus/features/friend_room/view.dart';
import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/chat_item.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart' show FakeRoom, until;

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  final invite = FriendInvite(
    Uri.parse(FriendInvite.defaultServer),
    '12345678',
    '012345abcdef',
  );
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('friend-invitation-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('friend-invitation-setting');
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Widget card({bool revoked = false, Future<void> Function()? join}) =>
      MaterialApp(
        home: Scaffold(
          body: FriendInvitationCard(
            invite: invite,
            revoked: revoked,
            onJoin: (_, _) async => join?.call(),
          ),
        ),
      );

  testWidgets('preview never joins; explicit join cannot run twice', (
    tester,
  ) async {
    var calls = 0;
    final pending = Completer<void>();
    await tester.pumpWidget(
      card(
        join: () {
          calls++;
          return pending.future;
        },
      ),
    );
    expect(calls, 0);
    await tester.tap(find.text('加入好友房间'));
    await tester.tap(find.text('加入好友房间'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('正在打开'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('加入好友房间'), findsOneWidget);
  });

  testWidgets('revoked invitation cannot join', (tester) async {
    var calls = 0;
    await tester.pumpWidget(card(revoked: true, join: () async => calls++));
    await tester.tap(find.text('邀请已撤回'));
    expect(calls, 0);
  });

  testWidgets('failed join stays visible and can be retried', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      card(
        join: () async {
          if (++calls == 1) throw StateError('房间已过期');
        },
      ),
    );
    await tester.tap(find.text('加入好友房间'));
    await tester.pumpAndSettle();
    expect(find.textContaining('房间已过期'), findsOneWidget);
    await tester.tap(find.text('加入好友房间'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.textContaining('房间已过期'), findsNothing);
  });

  for (final revoked in [false, true]) {
    testWidgets('chat renders legacy invitation as card, revoked=$revoked', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatItem(
              item: Msg(
                msgType: MsgType.EN_MSG_TYPE_TEXT.value,
                msgStatus: revoked ? 1 : 0,
                content: jsonEncode({
                  'content': 'PiliPlus 好友房间\n${invite.code}\n${invite.uri}',
                }),
              ),
              eInfos: null,
              onLongPress: () {},
              onSecondaryTapUp: null,
              isOwner: false,
            ),
          ),
        ),
      );
      expect(find.byType(FriendInvitationCard), findsOneWidget);
      expect(find.text(revoked ? '邀请已撤回' : '加入好友房间'), findsOneWidget);
      expect(FriendRoomAdapter.instance.session.active, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ordinary private messages retain text rendering', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatItem(
            item: Msg(
              msgType: MsgType.EN_MSG_TYPE_TEXT.value,
              content: jsonEncode({'content': '今天一起看视频吗'}),
            ),
            eInfos: null,
            onLongPress: () {},
            onSecondaryTapUp: null,
            isOwner: true,
          ),
        ),
      ),
    );
    expect(find.byType(FriendInvitationCard), findsNothing);
    expect(find.text('今天一起看视频吗'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> showSend(
    WidgetTester tester,
    Future<void> Function() send,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => FriendInvitationSendDialog(
                  recipientName: '测试好友',
                  invite: invite,
                  send: send,
                ),
              ),
              child: const Text('打开确认'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开确认'));
    await tester.pumpAndSettle();
  }

  testWidgets('selecting or canceling does not send a message', (tester) async {
    var calls = 0;
    await showSend(tester, () async => calls++);
    expect(calls, 0);
    expect(find.textContaining('测试好友'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.byType(FriendInvitationSendDialog), findsNothing);
  });

  testWidgets('confirmed send runs once and closes on success', (tester) async {
    var calls = 0;
    final pending = Completer<void>();
    await showSend(tester, () {
      calls++;
      return pending.future;
    });
    await tester.tap(find.text('发送邀请'));
    await tester.tap(find.text('发送邀请'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('正在发送'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(FriendInvitationSendDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed send displays error and explicit retry succeeds', (
    tester,
  ) async {
    var calls = 0;
    await showSend(tester, () async {
      if (++calls == 1) throw StateError('对方拒收私信');
    });
    await tester.tap(find.text('发送邀请'));
    await tester.pumpAndSettle();
    expect(find.textContaining('对方拒收私信'), findsOneWidget);
    await tester.tap(find.text('发送邀请'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(FriendInvitationSendDialog), findsNothing);
  });

  testWidgets('same-room invitation preserves host identity', (tester) async {
    Get.testMode = true;
    final adapter = FriendRoomAdapter.instance;
    adapter.session.active = true;
    adapter.session.connected = true;
    adapter.session.isHost = true;
    adapter.session.invite = invite;
    addTearDown(() async {
      await adapter.session.leave();
      Get.reset();
    });
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(body: FriendInvitationCard(invite: invite)),
      ),
    );
    await tester.tap(find.text('加入好友房间'));
    await tester.pumpAndSettle();
    expect(adapter.session.isHost, isTrue);
    expect(adapter.session.connected, isTrue);
    expect(find.byType(FriendRoomPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel switching rooms keeps the current host room', (
    tester,
  ) async {
    final adapter = FriendRoomAdapter.instance;
    adapter.session.active = true;
    adapter.session.connected = true;
    adapter.session.isHost = true;
    adapter.session.invite = invite;
    addTearDown(adapter.session.leave);
    final other = FriendInvite(invite.server, '87654321', invite.key);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FriendInvitationCard(invite: other)),
      ),
    );
    await tester.tap(find.text('加入好友房间'));
    await tester.pumpAndSettle();
    expect(find.textContaining('将退出当前房间'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(adapter.session.invite?.uri, invite.uri);
    expect(adapter.session.isHost, isTrue);
    expect(adapter.session.connected, isTrue);
  });

  testWidgets(
    'clicking an invitation joins without pasting or a second room action',
    (tester) async {
      Get.testMode = true;
      final adapter = FriendRoomAdapter.instance;
      final room = FakeRoom();
      await tester.runAsync(room.start);
      addTearDown(() async {
        await tester.runAsync(() async {
          await adapter.session.leave();
          await room.close();
        });
        Get.reset();
      });
      final localInvite = FriendInvite(room.uri, invite.room, invite.key);
      await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          await tester.pumpWidget(
            GetMaterialApp(
              home: Scaffold(body: FriendInvitationCard(invite: localInvite)),
            ),
          );
          expect(adapter.session.active, isFalse);
          await tester.tap(find.text('加入好友房间'));
          await tester.pumpAndSettle();
          // A non-default service is shown before it is contacted.
          expect(find.textContaining(room.uri.toString()), findsWidgets);
          expect(room.messages, isEmpty);
          await tester.tap(find.widgetWithText(FilledButton, '加入'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await until(() => adapter.session.connected);
          await tester.pumpAndSettle();
          expect(adapter.session.invite?.uri, localInvite.uri);
          expect(adapter.session.isHost, isFalse);
          expect(find.text('成员 · 已连接'), findsOneWidget);
          final hello = room.messages.firstWhere(
            (data) => data['type'] == 'hello',
          );
          expect(hello['room'], invite.room);
          expect(hello['key'], invite.key);
          expect(tester.takeException(), isNull);
          await adapter.session.leave();
          await tester.pumpAndSettle();
        }, _RealHttpOverrides()),
      );
    },
  );
}
