import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/features/friend_room/model.dart';

class FriendPlayer {
  final String identity;
  final FriendMedia media;
  final Duration Function() position;
  final bool Function() playing;
  final double Function() rate;
  final bool Function() ready;
  final Future<void> Function() play, pause;
  final Future<void> Function(Duration) seek;
  final Future<void> Function(double) setRate;
  const FriendPlayer({
    required this.identity,
    required this.media,
    required this.position,
    required this.playing,
    required this.rate,
    required this.ready,
    required this.play,
    required this.pause,
    required this.seek,
    required this.setRate,
  });
}

/// Shared by native Windows, Android and iPadOS. All sockets are outbound WSS.
class FriendSession {
  final Future<void> Function(FriendMedia) openMedia;
  final DateTime Function() now;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _tick, _retry, _handshake;
  FriendPlayer? _player;
  FriendInvite? invite;
  FriendSnapshot? snapshot;
  Uri? _server;
  String _name = '', _resume = '';
  String status = '尚未加入', error = '';
  bool active = false, connected = false, isHost = false, follow = true;
  bool _applying = false, _applyAgain = false, _opening = false;
  int _generation = 0, _attempt = 0, _publishSeq = 0, _clockOffset = 0;
  int _connection = 0;
  int _ticks = 0, _lastPong = 0;
  String? _requestedMedia;
  Future<void>? _applyFuture;
  FriendSession({required this.openMedia, this.now = DateTime.now});

  int get serverNow => now().millisecondsSinceEpoch + _clockOffset;
  bool get controlsPlayer => active && connected && isHost;
  bool get applying => _applying;
  FriendMedia? get playerMedia => _player?.media;
  bool matches(FriendMedia media) =>
      active && snapshot?.media?.identity == media.identity;

  bool shouldInitialize(FriendMedia? media) => active && media != null;

  ({Duration? position, bool playing})? playbackFor(FriendMedia? media) {
    if (!shouldInitialize(media)) return null;
    if (!isHost && follow && matches(media!)) {
      final state = snapshot!;
      return (
        position: connected
            ? state.targetAt(serverNow)
            : Duration(milliseconds: state.positionMs),
        playing: connected && state.playing && state.hostOnline,
      );
    }
    // A host entering a different video must initialize and play regardless of
    // the ordinary autoplay preference. Reinitializing its current player (for
    // example, changing quality) preserves an intentional pause.
    final current = _player;
    return (
      position: null,
      playing: current?.media.identity == media!.identity
          ? current!.playing()
          : true,
    );
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> create(Uri server, String name) => _start(server, name, null);
  Future<void> join(FriendInvite value, String name) =>
      _start(value.server, name, value);

  Future<void> _start(Uri server, String name, FriendInvite? value) async {
    FriendInvite.validateServer(server);
    await leave();
    _server = server;
    invite = value;
    _name = name.trim().isEmpty ? '好友' : name.trim();
    if (_name.length > 24) _name = _name.substring(0, 24);
    active = true;
    follow = true;
    _attempt = 0;
    final generation = ++_generation;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    await _connect(generation);
  }

  Future<void> _connect(int generation) async {
    if (!active || generation != _generation) return;
    final connection = ++_connection;
    var accepting = true;
    status = _attempt == 0 ? '正在连接' : '正在重连';
    _notify();
    try {
      final base = _server!;
      final socket =
          await WebSocket.connect(
                base
                    .replace(
                      scheme: base.scheme == 'https' ? 'wss' : 'ws',
                      path:
                          '${base.path.replaceFirst(RegExp(r'/$'), '')}/v1/ws',
                    )
                    .toString(),
              )
              .then((socket) {
                if (!accepting ||
                    !active ||
                    generation != _generation ||
                    connection != _connection) {
                  unawaited(socket.close());
                  throw StateError('stale connection');
                }
                return socket;
              })
              .timeout(const Duration(seconds: 10));
      if (!active || generation != _generation) {
        await socket.close();
        return;
      }
      _socket = socket;
      socket.pingInterval = const Duration(seconds: 20);
      _subscription = socket.listen(
        (dynamic raw) => _receive(raw, generation, connection),
        onDone: () => _disconnected(generation, connection),
        onError: (Object _) => _disconnected(generation, connection),
        cancelOnError: true,
      );
      _send({
        'type': 'hello',
        'v': 1,
        'name': _name,
        if (invite != null) 'room': invite!.room,
        if (invite != null) 'key': invite!.key,
        if (_resume.isNotEmpty) 'resume': _resume,
      });
      // A WebSocket upgrade alone is not a successful room join.
      _handshake?.cancel();
      _handshake = Timer(const Duration(seconds: 10), () {
        if (active &&
            generation == _generation &&
            !connected &&
            identical(_socket, socket)) {
          unawaited(socket.close());
        }
      });
    } catch (_) {
      accepting = false;
      _disconnected(generation, connection);
    }
  }

  void _receive(dynamic raw, int generation, int connection) {
    if (!active ||
        generation != _generation ||
        connection != _connection ||
        raw is! String ||
        raw.length > 16384) {
      return;
    }
    try {
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (data['v'] != 1) throw const FormatException('房间服务版本不兼容');
      switch (data['type']) {
        case 'welcome':
          _handshake?.cancel();
          invite = FriendInvite(_server!, '${data['room']}', '${data['key']}');
          isHost = data['host'] == true;
          _resume = '${data['resume'] ?? ''}';
          connected = true;
          _attempt = 0;
          _publishSeq = 0;
          _clockOffset =
              friendInt(data['serverTime']) - now().millisecondsSinceEpoch;
          _lastPong = now().millisecondsSinceEpoch;
          status = isHost ? '房主 · 已连接' : '成员 · 已连接';
          error = '';
          _sendPing();
          _notify();
          if (isHost) publish();
        case 'state':
          final next = FriendSnapshot.fromJson(data);
          if (snapshot != null && next.seq < snapshot!.seq) return;
          snapshot = next;
          if (next.hostOnline) error = '';
          _notify();
          if (!isHost) unawaited(_apply());
        case 'pong':
          final localNow = now().millisecondsSinceEpoch;
          final sent = friendInt(data['clientTime']);
          final rtt = localNow - sent;
          if (rtt >= 0 && rtt < 5000) {
            _clockOffset = friendInt(data['serverTime']) - (sent + rtt ~/ 2);
          }
          _lastPong = localNow;
        case 'error':
          error = '${data['message'] ?? '房间请求失败'}';
          _notify();
          if (data['fatal'] == true) {
            unawaited(leave(keepError: true));
          }
        case 'closed':
          error = '房间已结束';
          unawaited(leave(keepError: true));
      }
    } catch (_) {
      error = '房间消息无效，请检查服务版本';
      _notify();
    }
  }

  void _send(Map<String, dynamic> value) {
    if (_socket?.readyState == WebSocket.open) _socket!.add(jsonEncode(value));
  }

  void _sendPing() =>
      _send({'type': 'ping', 'clientTime': now().millisecondsSinceEpoch});

  void _onTick() {
    if (!active || !connected) return;
    if (++_ticks % 10 == 0) _sendPing();
    if (now().millisecondsSinceEpoch - _lastPong > 35000) {
      unawaited(_socket?.close());
      return;
    }
    if (isHost) {
      publish();
    } else {
      unawaited(_apply());
    }
  }

  void _disconnected(int generation, int connection) {
    if (!active ||
        generation != _generation ||
        connection != _connection ||
        _retry?.isActive == true) {
      return;
    }
    connected = false;
    _handshake?.cancel();
    status = '连接中断，正在重连';
    _notify();
    final socket = _socket;
    _socket = null;
    unawaited(socket?.close());
    // Stop an unobserved local host from running ahead while everyone else freezes.
    if (isHost && _player != null) unawaited(_player!.pause());
    _retry = Timer(
      Duration(seconds: [1, 2, 4, 8, 10][(_attempt++).clamp(0, 4)]),
      () {
        _retry = null;
        unawaited(_connect(generation));
      },
    );
  }

  void bind(FriendPlayer player, {bool remoteOpen = false}) {
    _player = player;
    if (!active) return;
    if (isHost) {
      publish();
    } else if (snapshot?.media != null &&
        !matches(player.media) &&
        !remoteOpen &&
        !_opening) {
      follow = false;
      status = '已暂离跟随 · 可返回房间视频';
      _notify();
    } else {
      unawaited(_apply());
    }
  }

  void unbind(String identity) {
    if (_player?.identity != identity) return;
    if (controlsPlayer) publish(forcePause: true);
    _player = null;
  }

  void observe() {
    if (!_applying && controlsPlayer) publish();
  }

  void publish({bool forcePause = false}) {
    final player = _player;
    if (!controlsPlayer || player == null || !player.ready()) return;
    final rate = player.rate();
    if (!rate.isFinite || rate < 0.25 || rate > 4) {
      error = '好友房间支持 0.25～4 倍速，请调整房主倍速';
      _notify();
      return;
    }
    _send({
      'type': 'publish',
      'n': ++_publishSeq,
      'media': player.media.toJson(),
      'positionMs': player.position().inMilliseconds,
      'playing': !forcePause && player.playing(),
      'rate': rate,
    });
  }

  Future<void> setFollow(bool value) async {
    follow = value;
    if (connected) {
      status = isHost
          ? '房主 · 已连接'
          : value
          ? '成员 · 已连接'
          : '已暂离跟随';
    }
    _requestedMedia = null;
    _notify();
    if (value) await _apply();
  }

  Future<void> _apply() {
    if (_applying) {
      _applyAgain = true;
      return _applyFuture ?? Future<void>.value();
    }
    final future = _applyImpl();
    _applyFuture = future;
    return future;
  }

  Future<void> _applyImpl() async {
    if (!active || !connected || isHost || !follow || snapshot?.media == null) {
      return;
    }
    _applying = true;
    final generation = _generation;
    try {
      do {
        _applyAgain = false;
        final state = snapshot!, media = state.media!, player = _player;
        bool current() =>
            active &&
            generation == _generation &&
            connected &&
            follow &&
            !isHost &&
            snapshot?.media?.identity == media.identity;
        if (!current()) break;
        if (player == null || player.media.identity != media.identity) {
          if (_requestedMedia != media.identity) {
            _requestedMedia = media.identity;
            _opening = true;
            try {
              await openMedia(media);
            } catch (_) {
              error = '打开视频失败，请确认自己的账号有播放权限后点重试';
              _notify();
            } finally {
              _opening = false;
            }
          }
          break;
        }
        _requestedMedia = null;
        if (!player.ready()) break;
        if (!state.playing && player.playing()) await player.pause();
        if (!current() || !identical(player, _player)) break;
        if ((player.rate() - state.rate).abs() > 0.01) {
          await player.setRate(state.rate);
        }
        if (!current() || !identical(player, _player)) break;
        final target = state.targetAt(serverNow);
        if ((player.position() - target).abs() >
            const Duration(milliseconds: 1000)) {
          await player.seek(target);
        }
        if (!current() || !identical(player, _player)) break;
        if (state.playing && state.hostOnline && !player.playing()) {
          await player.play();
        }
      } while (_applyAgain);
    } catch (_) {
      error = '播放同步失败，可点重新跟随';
      _notify();
    } finally {
      _applying = false;
    }
  }

  Future<void> leave({bool endRoom = false, bool keepError = false}) async {
    active = false;
    connected = false;
    ++_generation;
    ++_connection;
    _tick?.cancel();
    _handshake?.cancel();
    _retry?.cancel();
    _retry = null;
    final socket = _socket;
    _socket = null;
    if (endRoom && isHost && socket?.readyState == WebSocket.open) {
      socket!.add(jsonEncode({'type': 'close'}));
    }
    await _subscription?.cancel();
    _subscription = null;
    if (socket != null) {
      try {
        await socket.close().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    invite = null;
    snapshot = null;
    _resume = '';
    isHost = false;
    _requestedMedia = null;
    _clockOffset = 0;
    _lastPong = 0;
    status = '尚未加入';
    if (!keepError) error = '';
    _notify();
  }

  Future<void> dispose() async {
    await leave();
    await _changes.close();
  }
}
