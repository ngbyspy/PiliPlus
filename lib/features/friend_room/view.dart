import 'dart:async';

import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

import 'package:PiliPlus/features/friend_room/adapter.dart';

class FriendRoomPage extends StatelessWidget {
  final String? invitation;
  final bool joinOnOpen;
  const FriendRoomPage({super.key, this.invitation, this.joinOnOpen = false});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('好友房间（测试）')),
    body: FriendRoomPanel(invitation: invitation, joinOnOpen: joinOnOpen),
  );
}

/// The entry page and the player's room tab show the same session controls.
/// Embedded controls own neither a route nor an extra Scaffold/AppBar.
class FriendRoomPanel extends StatefulWidget {
  final String? invitation;
  final bool embedded;
  final bool joinOnOpen;
  const FriendRoomPanel({
    super.key,
    this.invitation,
    this.embedded = false,
    this.joinOnOpen = false,
  });
  @override
  State<FriendRoomPanel> createState() => _FriendRoomPanelState();
}

class _FriendRoomPanelState extends State<FriendRoomPanel> {
  final adapter = FriendRoomAdapter.instance;
  final _name = TextEditingController(), _invite = TextEditingController();
  final _server = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.text =
        GStorage.setting.get('friendRoomName', defaultValue: '好友') as String;
    _server.text = GStorage.setting.get(
      'friendRoomServer',
      defaultValue: FriendInvite.defaultServer,
    ) as String;
    _invite.text = widget.invitation ?? '';
    adapter.addListener(_changed);
    if (widget.joinOnOpen && widget.invitation != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(false);
      });
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    adapter.removeListener(_changed);
    _name.dispose();
    _invite.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start(bool create) => _run(() async {
    final server = Uri.parse(_server.text.trim());
    FriendInvite.validateServer(server);
    final invite = create
        ? null
        : FriendInvite.parse(_invite.text, server: server.toString());
    await GStorage.setting.put('friendRoomServer', server.toString());
    await GStorage.setting.put('friendRoomName', _name.text.trim());
    await adapter.start(server: server, name: _name.text, invite: invite);
  });

  Future<void> _leave() => _run(() async {
    final host = adapter.session.isHost;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(host ? '结束好友房间？' : '退出好友房间？'),
        content: Text(host ? '所有成员将离开这个房间。' : '退出后可通过邀请重新加入。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed == true) await adapter.session.leave(endRoom: host);
  });

  @override
  Widget build(BuildContext context) {
    final session = adapter.session, state = adapter.session.snapshot;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Windows、安卓、iPad 可以加入同一个房间。每人使用自己的 B 站播放权限，画质可分别选择。'),
            const SizedBox(height: 16),
            if (session.active) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.status,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (session.invite != null)
                        SelectableText(
                          '房间号：${session.invite!.room}\n口令：${session.invite!.key}',
                        ),
                      const SizedBox(height: 8),
                      Text(
                        '在线 ${state?.members ?? 1} 人 · ${state?.hostOnline == true ? '房主在线' : '等待房主连接'}',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        state?.media?.title.isNotEmpty == true
                            ? state!.media!.title
                            : '等待房主选择视频',
                      ),
                      if (state?.media != null)
                        Text(
                          '${state!.playing ? '播放中' : '已暂停'} · ${state.rate}x',
                        ),
                    ],
                  ),
                ),
              ),
              if (!session.isHost)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('跟随房主'),
                  subtitle: const Text('暂时独立播放时可关闭；重新开启会返回房间视频。'),
                  value: session.follow,
                  onChanged: (value) => unawaited(session.setFollow(value)),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (!widget.embedded)
                    FilledButton.icon(
                      onPressed: adapter.returnToVideo,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('返回房间视频 / 重新跟随'),
                    ),
                  OutlinedButton.icon(
                    onPressed:
                        _busy ||
                            adapter.inviting ||
                            session.invite == null ||
                            !session.connected
                        ? null
                        : () => _run(() => adapter.inviteFriend(context)),
                    icon: const Icon(Icons.mail_outline),
                    label: const Text('私信邀请好友'),
                  ),
                  OutlinedButton.icon(
                    onPressed: session.invite == null
                        ? null
                        : () async {
                            final invite = session.invite!;
                            await Clipboard.setData(
                              ClipboardData(
                                text:
                                    'PiliPlus 好友房间\n${invite.code}\n${invite.uri}\n打开测试版的“好友房间”，粘贴即可加入。',
                              ),
                            );
                            SmartDialog.showToast('邀请已复制，请只发给要加入的朋友');
                          },
                    icon: const Icon(Icons.copy),
                    label: const Text('复制邀请'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _leave,
                    child: Text(session.isHost ? '结束房间' : '退出房间'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (session.isHost)
                const Text('现在去打开想看的 B 站视频即可。切换视频或分 P 后，成员会自动跟随。'),
            ] else ...[
              TextField(
                controller: _name,
                maxLength: 24,
                decoration: const InputDecoration(labelText: '房间昵称'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : () => _start(true),
                icon: const Icon(Icons.add),
                label: const Text('创建好友房间'),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Divider(),
              ),
              TextField(
                controller: _invite,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '粘贴完整邀请或房间号-口令'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _start(false),
                icon: const Icon(Icons.login),
                label: const Text('加入好友房间'),
              ),
              const SizedBox(height: 16),
              ExpansionTile(
                title: const Text('服务设置'),
                children: [
                  TextField(
                    controller: _server,
                    decoration: const InputDecoration(labelText: '房间服务地址'),
                  ),
                ],
              ),
            ],
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(16),
                child: LinearProgressIndicator(),
              ),
            if ((_error ?? session.error).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error ?? session.error,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 24),
            const Text(
              '测试版支持普通投稿、多 P 与可播放的番剧/电影。直播、互动视频分支和课堂课程暂不支持。双方无需使用同一网络。',
            ),
          ],
        ),
      ),
    );
  }
}
