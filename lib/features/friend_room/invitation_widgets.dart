import 'package:PiliPlus/features/friend_room/adapter.dart';
import 'package:material_ui/material_ui.dart';

class FriendInvitationCard extends StatefulWidget {
  final FriendInvite invite;
  final bool revoked;
  final Future<void> Function(BuildContext, FriendInvite)? onJoin;
  const FriendInvitationCard({
    super.key,
    required this.invite,
    this.revoked = false,
    this.onJoin,
  });
  @override
  State<FriendInvitationCard> createState() => _FriendInvitationCardState();
}

class _FriendInvitationCardState extends State<FriendInvitationCard> {
  bool _busy = false;
  String? _error;
  Future<void> _join() async {
    if (_busy || widget.revoked) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (widget.onJoin ?? FriendRoomAdapter.instance.acceptInvitation)(
        context,
        widget.invite,
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.group_add_outlined, size: 20),
          SizedBox(width: 8),
          Text('好友房间邀请'),
        ],
      ),
      const SizedBox(height: 8),
      Text('房间 ${widget.invite.room}'),
      if (widget.invite.server.toString() != FriendInvite.defaultServer)
        Text(
          widget.invite.server.toString(),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: _busy || widget.revoked ? null : _join,
        icon: const Icon(Icons.login),
        label: Text(
          widget.revoked
              ? '邀请已撤回'
              : _busy
              ? '正在打开'
              : '加入好友房间',
        ),
      ),
      if (_error != null)
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}

/// Sending happens only after choosing a recipient and pressing this dialog's
/// action. Failed requests remain visible, and double taps cannot send twice.
class FriendInvitationSendDialog extends StatefulWidget {
  final String recipientName;
  final FriendInvite invite;
  final Future<void> Function() send;
  const FriendInvitationSendDialog({
    super.key,
    required this.recipientName,
    required this.invite,
    required this.send,
  });
  @override
  State<FriendInvitationSendDialog> createState() =>
      _FriendInvitationSendDialogState();
}

class _FriendInvitationSendDialogState
    extends State<FriendInvitationSendDialog> {
  bool _sending = false;
  String? _error;
  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.send();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: AlertDialog(
      title: const Text('发送房间邀请'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '通过 B 站私信邀请 ${widget.recipientName} 加入房间 ${widget.invite.room}。',
          ),
          const SizedBox(height: 8),
          const Text('对方使用支持好友房间的 PiliPlus，点击邀请即可加入。'),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: Text(_sending ? '正在发送' : '发送邀请'),
        ),
      ],
    ),
  );
}
