import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/features/watchroom/piliplus_adapter.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/pages/contact/view.dart';
import 'package:PiliPlus/pages/share/view.dart' show UserModel;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'package:PiliPlus/features/friend_room/model.dart';
import 'package:PiliPlus/features/friend_room/session.dart';
import 'package:PiliPlus/features/friend_room/view.dart';
import 'package:PiliPlus/features/friend_room/invitation_widgets.dart';

export 'model.dart';

class FriendRoomAdapter extends ChangeNotifier {
  static final instance = FriendRoomAdapter._();
  static const entryRoute = '/friend-room';
  late final FriendSession session;
  PlPlayerController? _player;
  String? _identity, _remoteTarget;
  int _navigation = 0;
  bool _inviting = false;
  bool get inviting => _inviting;
  FriendRoomAdapter._() {
    session = FriendSession(openMedia: _openRemote);
    session.changes.listen((_) => notifyListeners());
  }

  static FriendMedia? mediaFor({
    required String bvid,
    required int cid,
    required VideoType type,
    int? epId,
    int? seasonId,
    String? title,
  }) {
    if (type == VideoType.pugv) return null;
    final media = FriendMedia(
      kind: type == VideoType.ugc ? 'ugc' : 'pgc',
      bvid: bvid,
      cid: cid,
      epId: epId ?? 0,
      seasonId: seasonId ?? 0,
      title: String.fromCharCodes((title ?? bvid).runes.take(200)),
    );
    return media.valid ? media : null;
  }

  Future<void> start({
    required Uri server,
    required String name,
    FriendInvite? invite,
  }) async {
    if (WatchroomAdapter.instance.session?.active == true) {
      throw StateError('请先退出 B 站官方放映室，再使用好友房间');
    }
    if (invite == null) {
      await session.create(server, name);
    } else {
      await session.join(invite, name);
    }
  }

  void open({String? invitation, bool joinOnOpen = false}) {
    Get.to<void>(
      () => FriendRoomPage(invitation: invitation, joinOnOpen: joinOnOpen),
      routeName: entryRoute,
      preventDuplicates: true,
    );
  }

  Future<void> inviteFriend(BuildContext context) async {
    if (_inviting) return;
    final invite = session.invite;
    final account = Accounts.main;
    if (!session.active || !session.connected || invite == null) {
      throw StateError('请先连接好友房间');
    }
    if (!account.isLogin) throw StateError('请先登录 B 站主账号');
    _inviting = true;
    notifyListeners();
    try {
      final recipient = await Navigator.of(context)
          .push<UserModel>(GetPageRoute(page: () => const ContactPage()));
      if (recipient == null || !context.mounted) return;
      if (recipient.mid == account.mid) throw StateError('请选择要邀请的好友');
      void validate() {
        if (!identical(account, Accounts.main) || !account.isLogin) {
          throw StateError('账号已切换，请重新选择好友');
        }
        if (!session.active ||
            !session.connected ||
            session.invite?.uri != invite.uri) {
          throw StateError('房间已变化，请重新邀请');
        }
      }

      validate();
      final sent = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FriendInvitationSendDialog(
          recipientName: recipient.name,
          invite: invite,
          send: () async {
            validate();
            final result = await ImGrpc.sendMsg(
              senderUid: account.mid,
              receiverId: recipient.mid,
              content: jsonEncode({'content': invite.messageText}),
            );
            if (!result.isSuccess) throw StateError('邀请发送失败：$result');
          },
        ),
      );
      if (sent == true) SmartDialog.showToast('邀请已发送，对方可在新版 PiliPlus 私信中点击加入');
    } finally {
      _inviting = false;
      notifyListeners();
    }
  }

  Future<void> acceptInvitation(
    BuildContext context,
    FriendInvite invite,
  ) async {
    if (session.active && session.invite?.uri == invite.uri) {
      if (session.snapshot?.media != null) {
        returnToVideo();
      } else {
        open();
      }
      return;
    }
    if (WatchroomAdapter.instance.session?.active == true) {
      throw StateError('请先退出 B 站官方放映室，再加入好友房间');
    }
    final switching = session.active;
    final room = session.invite?.uri;
    if (switching || invite.server.toString() != FriendInvite.defaultServer) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('加入好友房间'),
          content: Text(
            '${switching ? '将退出当前房间，加入房间 ${invite.room}。\n' : ''}房间服务：${invite.server}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('加入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      if (session.invite?.uri != room) throw StateError('当前房间已变化，请重新点击邀请');
      if (switching) await session.leave(endRoom: session.isHost);
    }
    if (context.mounted) {
      open(invitation: invite.uri.toString(), joinOnOpen: true);
    }
  }

  Widget entryButton({bool player = false}) => AnimatedBuilder(
    animation: this,
    builder: (context, _) => IconButton(
      tooltip: session.active ? '好友房间 · ${session.status}' : '好友房间（测试）',
      color: player ? Colors.white : null,
      onPressed: open,
      icon: Badge(
        isLabelVisible: session.active,
        child: const Icon(Icons.group_add_outlined),
      ),
    ),
  );

  bool shouldInitialize(FriendMedia? media) => session.shouldInitialize(media);

  ({Duration? position, bool playing})? initialState(FriendMedia? media) =>
      session.playbackFor(media);

  Widget panel() => const FriendRoomPanel(embedded: true);

  void bind({
    required String identity,
    required FriendMedia? media,
    required PlPlayerController player,
  }) {
    if (media == null || player.isFileSource || player.isLive) return;
    _identity = identity;
    _player = player;
    session.bind(
      FriendPlayer(
        identity: identity,
        media: media,
        position: () => Duration(milliseconds: player.positionInMilliseconds),
        playing: () =>
            !player.playerStatus.isCompleted &&
            (player.videoPlayerController?.state.playing ?? false),
        rate: () => player.playbackSpeed,
        ready: () => !player.processing && player.videoPlayerController != null,
        play: () => player.play(),
        pause: () => player.pause(),
        seek: player.seekTo,
        setRate: (rate) => player.setPlaybackSpeed(rate),
      ),
      remoteOpen: _remoteTarget == media.identity,
    );
    if (_remoteTarget == media.identity) _remoteTarget = null;
  }

  void suspend(String identity) {
    if (_identity != identity) return;
    session.unbind(identity);
    _identity = null;
    _player = null;
  }

  void onPlayerExit(PlPlayerController player) {
    if (identical(_player, player) && _identity != null) suspend(_identity!);
  }

  void observe(PlPlayerController player) {
    if (identical(_player, player) && !player.processing) session.observe();
  }

  bool followsPlayer(PlPlayerController? player) =>
      identical(_player, player) &&
      session.active &&
      !session.isHost &&
      session.follow;

  Future<void> _openRemote(FriendMedia media) async {
    final request = ++_navigation;
    final room = session.invite?.code;
    bool current() =>
        request == _navigation &&
        session.active &&
        session.invite?.code == room &&
        (session.isHost || session.follow) &&
        session.snapshot?.media?.identity == media.identity;
    _remoteTarget = media.identity;
    final progress = session.snapshot
        ?.targetAt(session.serverNow)
        .inMilliseconds;
    // The first room entry is replaced by its player, so Back does not reveal
    // another copy of the room beneath the embedded room tab.
    final off = Get.currentRoute == '/videoV' || Get.currentRoute == entryRoute;
    // Navigation Futures complete when a route is popped, not when it is ready.
    // Binding and media identity, rather than route completion, drive sync.
    if (media.kind == 'pgc') {
      final response = (await SearchHttp.pgcInfo(epId: media.epId)).dataOrNull;
      if (!current()) return;
      final found = response?.findEpisode(media.epId);
      final episode = found?.$1;
      if (episode == null || episode.bvid == null || episode.cid == null) {
        throw StateError('当前账号无法打开房间剧集');
      }
      unawaited(
        PageUtils.toVideoPage(
          videoType: VideoType.pgc,
          bvid: episode.bvid,
          cid: episode.cid!,
          seasonId: response!.seasonId,
          epId: episode.epId,
          cover: episode.cover,
          title: episode.title,
          progress: progress,
          off: off,
          extraArguments: {'pgcItem': response, 'sectionIndex': found?.$2},
        ),
      );
    } else {
      if (!current()) return;
      unawaited(
        PageUtils.toVideoPage(
          bvid: media.bvid,
          cid: media.cid,
          title: media.title,
          progress: progress,
          off: off,
        ),
      );
    }
  }

  void returnToVideo() {
    final media = session.snapshot?.media;
    if (media == null) {
      SmartDialog.showToast('等待房主选择视频');
      return;
    }
    if (!session.isHost) {
      final alreadyBound = session.playerMedia?.identity == media.identity;
      unawaited(session.setFollow(true));
      if (alreadyBound) unawaited(_openRemote(media));
    } else {
      unawaited(_openRemote(media));
    }
  }
}
