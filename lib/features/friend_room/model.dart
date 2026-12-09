import 'dart:math' as math;

int friendInt(Object? value) => value is num ? value.toInt() : 0;

/// Only identifiers cross the room service. Playback URLs and account cookies
/// remain on each participant's device.
class FriendMedia {
  final String kind, bvid, title;
  final int cid, epId, seasonId;
  const FriendMedia({
    this.kind = 'ugc',
    this.bvid = '',
    this.cid = 0,
    this.epId = 0,
    this.seasonId = 0,
    this.title = '',
  });

  factory FriendMedia.fromJson(Map<String, dynamic> json) {
    final value = FriendMedia(
      kind: '${json['kind']}',
      bvid: '${json['bvid'] ?? ''}',
      cid: friendInt(json['cid']),
      epId: friendInt(json['epId']),
      seasonId: friendInt(json['seasonId']),
      title: '${json['title'] ?? ''}',
    );
    if (!value.valid) throw const FormatException('房间视频信息无效');
    return value;
  }

  bool get valid =>
      title.length <= 200 &&
      ((kind == 'ugc' &&
              RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(bvid) &&
              cid > 0) ||
          (kind == 'pgc' && epId > 0));
  String get identity => kind == 'pgc' ? 'ep:$epId' : '$bvid:$cid';
  Map<String, dynamic> toJson() => {
    'kind': kind,
    'bvid': bvid,
    'cid': cid,
    'epId': epId,
    'seasonId': seasonId,
    'title': title,
  };
}

class FriendSnapshot {
  final int seq, serverTime, positionMs, members;
  final bool playing, hostOnline;
  final double rate;
  final FriendMedia? media;
  const FriendSnapshot({
    required this.seq,
    required this.serverTime,
    required this.positionMs,
    required this.playing,
    required this.rate,
    required this.hostOnline,
    required this.members,
    this.media,
  });

  factory FriendSnapshot.fromJson(Map<String, dynamic> json) {
    final rate = (json['rate'] as num?)?.toDouble() ?? 1;
    if (!rate.isFinite || rate < 0.25 || rate > 4) {
      throw const FormatException('房间倍速无效');
    }
    return FriendSnapshot(
      seq: friendInt(json['seq']),
      serverTime: friendInt(json['serverTime']),
      positionMs: math.max(0, friendInt(json['positionMs'])),
      playing: json['playing'] == true,
      rate: rate,
      hostOnline: json['hostOnline'] == true,
      members: friendInt(json['members']),
      media: json['media'] is Map
          ? FriendMedia.fromJson(
              Map<String, dynamic>.from(json['media'] as Map),
            )
          : null,
    );
  }

  Duration targetAt(int serverNow) => Duration(
    milliseconds:
        positionMs +
        (playing && hostOnline
            ? (math.max(0, serverNow - serverTime) * rate).round()
            : 0),
  );
}

class FriendInvite {
  final Uri server;
  final String room, key;
  FriendInvite(this.server, this.room, this.key) {
    if (!RegExp(r'^\d{8}$').hasMatch(room) ||
        !RegExp(r'^[a-f0-9]{12}$').hasMatch(key)) {
      throw const FormatException('请粘贴完整的好友房间邀请');
    }
    validateServer(server);
  }

  static const defaultServer = 'https://ngby.top/friend-room';
  static void validateServer(Uri server) {
    final local =
        server.host == 'localhost' ||
        server.host == '127.0.0.1' ||
        server.host == '::1';
    if ((server.scheme != 'https' && !(server.scheme == 'http' && local)) ||
        server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        server.hasQuery ||
        server.hasFragment) {
      throw const FormatException('房间服务需要 HTTPS 地址');
    }
  }

  factory FriendInvite.parse(String text, {String server = defaultServer}) {
    final match = RegExp(r'piliplus://friend-room[^\s<>]+').firstMatch(text);
    if (match != null) {
      final uri = Uri.parse(
        match.group(0)!.replaceFirst(RegExp(r'[，。；！,;!]+$'), ''),
      );
      if (uri.scheme != 'piliplus' ||
          uri.host != 'friend-room' ||
          uri.hasPort ||
          !{'', '/'}.contains(uri.path) ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          uri.queryParametersAll.keys.any(
            (key) => !{'server', 'room', 'key'}.contains(key),
          ) ||
          uri.queryParametersAll.values.any((values) => values.length != 1)) {
        throw const FormatException('不是有效的好友房间邀请');
      }
      return FriendInvite(
        Uri.parse(uri.queryParameters['server'] ?? defaultServer),
        uri.queryParameters['room'] ?? '',
        uri.queryParameters['key'] ?? '',
      );
    }
    final code = RegExp(r'(\d{8})[\s-]+([a-f0-9]{12})').firstMatch(text.trim());
    if (code == null) throw const FormatException('请粘贴邀请链接或房间号与口令');
    return FriendInvite(Uri.parse(server), code.group(1)!, code.group(2)!);
  }

  Uri get uri => Uri(
    scheme: 'piliplus',
    host: 'friend-room',
    queryParameters: {
      'server': server.toString(),
      'room': room,
      'key': key,
    },
  );
  String get code => '$room-$key';

  String get messageText =>
      'PiliPlus 好友房间邀请\n$code\n$uri\n使用支持好友房间的 PiliPlus，点击消息中的“加入好友房间”即可。';

  /// Also recognizes invitations copied by older versions. Rendering a message
  /// only parses it; joining always requires an explicit tap.
  static FriendInvite? fromMessage(String text) {
    if (text.length > 4096 ||
        (!text.contains('piliplus://friend-room') &&
            !text.contains('PiliPlus 好友房间'))) {
      return null;
    }
    try {
      return FriendInvite.parse(text);
    } on FormatException {
      return null;
    }
  }
}
