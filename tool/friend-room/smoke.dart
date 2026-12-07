// Real WSS/protocol acceptance with simulated playback clocks. This does not
// claim that native devices or Bilibili playback have passed user acceptance.
import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/features/friend_room/model.dart';
import 'package:PiliPlus/features/friend_room/session.dart';

class Playback {
  final FriendMedia media;
  int _base = 0;
  int _stamp = DateTime.now().millisecondsSinceEpoch;
  bool playing = false;
  double rate = 1;
  Playback(this.media);
  Duration position() => Duration(
    milliseconds:
        _base +
        (playing
            ? ((DateTime.now().millisecondsSinceEpoch - _stamp) * rate).round()
            : 0),
  );
  void settle() {
    _base = position().inMilliseconds;
    _stamp = DateTime.now().millisecondsSinceEpoch;
  }

  FriendPlayer get player => FriendPlayer(
    identity: media.identity,
    media: media,
    position: position,
    playing: () => playing,
    rate: () => rate,
    ready: () => true,
    play: () async {
      settle();
      playing = true;
    },
    pause: () async {
      settle();
      playing = false;
    },
    seek: (value) async {
      _base = value.inMilliseconds;
      _stamp = DateTime.now().millisecondsSinceEpoch;
    },
    setRate: (value) async {
      settle();
      rate = value;
    },
  );
}

Future<void> until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (!done()) {
    if (DateTime.now().isAfter(end)) {
      throw StateError('Protocol smoke timed out');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> main(List<String> args) async {
  final server = Uri.parse(
    args.isEmpty ? FriendInvite.defaultServer : args.single,
  );
  final sessions = <FriendSession>[];
  final playback = <Playback>[];
  try {
    final host = FriendSession(openMedia: (_) async {});
    sessions.add(host);
    final first = Playback(
      const FriendMedia(
        bvid: 'BV1xx411c7mD',
        cid: 123,
        title: 'protocol smoke fixture',
      ),
    );
    host.bind(first.player);
    await host.create(server, 'Windows模拟');
    await until(() => host.connected && host.invite != null);
    for (final name in ['安卓模拟', 'iPad模拟']) {
      late FriendSession guest;
      guest = FriendSession(
        openMedia: (media) async {
          final value = Playback(media);
          playback.add(value);
          guest.bind(value.player, remoteOpen: true);
        },
      );
      sessions.add(guest);
      await guest.join(host.invite!, name);
    }
    await until(
      () =>
          sessions.every((s) => s.connected && s.snapshot?.members == 3) &&
          playback.length == 2,
    );
    await first.player.seek(const Duration(seconds: 45));
    await first.player.setRate(1.5);
    await first.player.play();
    host.observe();
    await until(
      () => playback.every(
        (p) =>
            p.playing &&
            p.rate == 1.5 &&
            (p.position() - first.position()).abs() <
                const Duration(milliseconds: 1500),
      ),
    );
    stdout.writeln(
      'PASS: 3 WSS clients, playback, seek, speed and drift correction',
    );
    await first.player.pause();
    host.observe();
    await until(() => playback.every((p) => !p.playing));
    stdout.writeln('PASS: host pause propagated');
    final second = Playback(const FriendMedia(bvid: 'BV1xx411c7mD', cid: 456));
    host.bind(second.player);
    await until(() => sessions.skip(1).every((s) => s.playerMedia?.cid == 456));
    stdout.writeln('PASS: CID/part change opens the matching media');
    await host.leave(endRoom: true);
    await until(() => sessions.skip(1).every((s) => !s.active));
    stdout.writeln('PASS: ending room releases members');
  } finally {
    for (final session in sessions) {
      await session.dispose();
    }
  }
}
