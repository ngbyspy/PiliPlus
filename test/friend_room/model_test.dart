import 'package:PiliPlus/features/friend_room/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('invitation preserves service, room and key without account data', () {
    final invite = FriendInvite(
      Uri.parse(FriendInvite.defaultServer),
      '12345678',
      '012345abcdef',
    );
    expect(FriendInvite.parse('邀请\n${invite.uri}').code, invite.code);
    expect(FriendInvite.parse(invite.code).server, invite.server);
    for (final url in [
      'http://ngby.top/friend-room',
      'https://user:pass@ngby.top/friend-room',
      'https://ngby.top/?token=x',
      'https://ngby.top/#x',
    ]) {
      expect(
        () => FriendInvite.validateServer(Uri.parse(url)),
        throwsFormatException,
      );
    }
    expect(() => FriendInvite.parse('12345678'), throwsFormatException);
  });
  test('room media permits exact BV plus CID and PGC episode identifiers', () {
    expect(const FriendMedia(bvid: 'BV1xx411c7mD', cid: 123).valid, isTrue);
    expect(const FriendMedia(kind: 'pgc', epId: 123).valid, isTrue);
    expect(
      const FriendMedia(bvid: 'https://example.com/a.mp4', cid: 123).valid,
      isFalse,
    );
    expect(const FriendMedia(bvid: 'BV1xx411c7mD').valid, isFalse);
    expect(
      const FriendMedia(bvid: 'BV1xx411c7mD', cid: 123).identity,
      isNot(const FriendMedia(bvid: 'BV1xx411c7mD', cid: 456).identity),
    );
  });
  test('target uses host speed and freezes when paused or host is offline', () {
    FriendSnapshot state({bool playing = true, bool online = true}) =>
        FriendSnapshot(
          seq: 1,
          serverTime: 1000,
          positionMs: 10000,
          playing: playing,
          rate: 1.5,
          hostOnline: online,
          members: 3,
        );
    expect(state().targetAt(3000).inMilliseconds, 13000);
    expect(state(playing: false).targetAt(3000).inMilliseconds, 10000);
    expect(state(online: false).targetAt(3000).inMilliseconds, 10000);
    expect(state().targetAt(0).inMilliseconds, 10000);
  });
}
