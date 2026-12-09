import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/features/friend_room/model.dart';
import 'package:PiliPlus/features/friend_room/session.dart';
import 'package:flutter_test/flutter_test.dart';

const media = FriendMedia(bvid: 'BV1xx411c7mD', cid: 123);

Future<void> until(bool Function() condition) async {
  final end = DateTime.now().add(const Duration(seconds: 4));
  while (!condition()) {
    if (DateTime.now().isAfter(end)) throw StateError('condition timed out');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class FakeRoom {
  late HttpServer server;
  final sockets = <WebSocket>[];
  final messages = <Map<String, dynamic>>[];
  bool _closing = false;
  late Uri uri;
  Future<void> start({bool host = false}) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    uri = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      if (_closing) {
        await socket.close();
        return;
      }
      sockets.add(socket);
      socket.listen((dynamic raw) {
        final data = Map<String, dynamic>.from(
          jsonDecode(raw as String) as Map,
        );
        messages.add(data);
        if (data['type'] == 'hello') {
          _send(socket, {
            'type': 'welcome',
            'host': host,
            'room': '12345678',
            'key': '012345abcdef',
            if (host) 'resume': 'host-secret',
          });
        } else if (data['type'] == 'ping') {
          _send(socket, {'type': 'pong', 'clientTime': data['clientTime']});
        }
      });
    });
  }

  void _send(WebSocket socket, Map<String, dynamic> data) {
    // A final queued ping may be delivered after close() starts. Reply on the
    // originating connection, never on a newer reconnect or a closing sink.
    if (_closing || socket.readyState != WebSocket.open) return;
    socket.add(
      jsonEncode({
        'v': 1,
        'serverTime': DateTime.now().millisecondsSinceEpoch,
        ...data,
      }),
    );
  }

  void send(Map<String, dynamic> data) => _send(sockets.last, data);
  void state({
    int seq = 1,
    FriendMedia video = media,
    int position = 12000,
    bool playing = true,
    bool online = true,
    double rate = 1.5,
  }) => send({
    'type': 'state',
    'seq': seq,
    'media': video.toJson(),
    'positionMs': position,
    'playing': playing,
    'hostOnline': online,
    'rate': rate,
    'members': 3,
  });
  Future<void> close() async {
    _closing = true;
    for (final socket in sockets) {
      await socket.close();
    }
    await server.close(force: true);
  }
}

class FakePlayer {
  Duration position = Duration.zero;
  bool playing = false;
  double rate = 1;
  int plays = 0;
  Completer<void>? seekGate;
  FriendPlayer get value => FriendPlayer(
    identity: 'page',
    media: media,
    position: () => position,
    playing: () => playing,
    rate: () => rate,
    ready: () => true,
    play: () async {
      playing = true;
      plays++;
    },
    pause: () async {
      playing = false;
    },
    setRate: (v) async {
      rate = v;
    },
    seek: (v) async {
      position = v;
      await seekGate?.future;
    },
  );
}

void main() {
  test('room entry initializes new host videos while current pause survives quality reload', () async {
    final room = FakeRoom();
    await room.start(host: true);
    final host = FriendSession(openMedia: (_) async {});
    addTearDown(() async {
      await host.dispose();
      await room.close();
    });
    expect(host.shouldInitialize(media), isFalse);
    expect(host.playbackFor(media), isNull);
    await host.create(room.uri, '房主');
    await until(() => host.connected);
    expect(host.shouldInitialize(media), isTrue);
    expect(host.playbackFor(media)!.playing, isTrue);
    expect(host.playbackFor(media)!.position, isNull);
    final player = FakePlayer();
    host.bind(player.value);
    expect(host.playbackFor(media)!.playing, isFalse);
    expect(
      host
          .playbackFor(const FriendMedia(bvid: 'BV1xx411c7mD', cid: 456))!
          .playing,
      isTrue,
    );
    await host.leave();
    expect(host.shouldInitialize(media), isFalse);
    expect(host.playbackFor(media), isNull);
  });

  test('member initializes even a paused host video and uses the authoritative play state', () async {
    final room = FakeRoom();
    await room.start();
    final guest = FriendSession(openMedia: (_) async {});
    addTearDown(() async {
      await guest.dispose();
      await room.close();
    });
    await guest.join(FriendInvite(room.uri, '12345678', '012345abcdef'), '成员');
    await until(() => guest.connected);
    room.state(playing: false, position: 45000);
    await until(() => guest.snapshot != null);
    expect(guest.shouldInitialize(media), isTrue);
    expect(guest.playbackFor(media)!.playing, isFalse);
    expect(guest.playbackFor(media)!.position, const Duration(seconds: 45));
    room.state(seq: 2, playing: true, position: 60000);
    await until(() => guest.snapshot?.seq == 2);
    expect(guest.playbackFor(media)!.playing, isTrue);
    expect(
      guest.playbackFor(media)!.position!.inMilliseconds,
      greaterThanOrEqualTo(60000),
    );
    await guest.setFollow(false);
    expect(
      guest
          .playbackFor(const FriendMedia(bvid: 'BV1xx411c7mD', cid: 456))!
          .playing,
      isTrue,
    );
    expect(guest.shouldInitialize(null), isFalse);
  });

  test(
    'guest follows seek, speed and pause without publishing an echo',
    () async {
      final room = FakeRoom();
      await room.start();
      final player = FakePlayer();
      final session = FriendSession(openMedia: (_) async {});
      addTearDown(() async {
        await session.dispose();
        await room.close();
      });
      session.bind(player.value);
      await session.join(
        FriendInvite(room.uri, '12345678', '012345abcdef'),
        '安卓',
      );
      await until(() => session.connected);
      room.state();
      await until(() => player.playing);
      expect(player.rate, 1.5);
      expect(player.position.inMilliseconds, inInclusiveRange(12000, 12500));
      room.state(seq: 2, playing: false, position: 24000);
      await until(
        () => !player.playing && player.position.inMilliseconds == 24000,
      );
      session.observe();
      expect(room.messages.where((m) => m['type'] == 'publish'), isEmpty);
    },
  );
  test(
    'old revisions are ignored and leaving cancels an in-flight seek',
    () async {
      final room = FakeRoom();
      await room.start();
      final player = FakePlayer()..seekGate = Completer<void>();
      final session = FriendSession(openMedia: (_) async {});
      addTearDown(() async {
        await session.dispose();
        await room.close();
      });
      session.bind(player.value);
      await session.join(
        FriendInvite(room.uri, '12345678', '012345abcdef'),
        'iPad',
      );
      await until(() => session.connected);
      room.state(seq: 3);
      await until(() => player.position.inMilliseconds > 0);
      room.state(seq: 2, position: 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(session.snapshot!.seq, 3);
      await session.leave();
      player.seekGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(player.plays, 0);
      expect(session.active, isFalse);
    },
  );
  test(
    'host sends the current media and guests open a changed CID once',
    () async {
      final room = FakeRoom();
      await room.start(host: true);
      final player = FakePlayer()..position = const Duration(seconds: 30);
      final host = FriendSession(openMedia: (_) async {});
      addTearDown(() async {
        await host.dispose();
        await room.close();
      });
      host.bind(player.value);
      await host.create(room.uri, 'Windows');
      await until(() => room.messages.any((m) => m['type'] == 'publish'));
      final sent = room.messages.firstWhere((m) => m['type'] == 'publish');
      expect((sent['media'] as Map)['cid'], 123);
      expect(sent['positionMs'], 30000);
      expect(sent.keys.any((k) => k.toLowerCase().contains('cookie')), isFalse);
      player.rate = 16;
      host.observe();
      expect(host.error, contains('0.25～4'));
      expect(host.connected, isTrue);
      player.rate = 2;
      host.observe();
      await until(
        () =>
            room.messages.any((m) => m['type'] == 'publish' && m['rate'] == 2),
      );
    },
  );
  test('guest reconnects and resets follow for retry, with one navigation per media', () async {
    final room = FakeRoom();
    await room.start();
    final opened = <String>[];
    final session = FriendSession(
      openMedia: (m) async => opened.add(m.identity),
    );
    addTearDown(() async {
      await session.dispose();
      await room.close();
    });
    await session.join(
      FriendInvite(room.uri, '12345678', '012345abcdef'),
      '好友',
    );
    await until(() => session.connected);
    room.state();
    await until(() => opened.length == 1);
    room.state(seq: 2);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(opened.length, 1);
    await session.setFollow(false);
    room.state(
      seq: 3,
      video: const FriendMedia(bvid: 'BV1xx411c7mD', cid: 456),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(opened.length, 1);
    await session.setFollow(true);
    expect(opened.last, 'BV1xx411c7mD:456');
    await room.sockets.last.close();
    await until(() => !session.connected);
    await until(() => session.connected && room.sockets.length == 2);
    expect(session.active, isTrue);
  });
}
