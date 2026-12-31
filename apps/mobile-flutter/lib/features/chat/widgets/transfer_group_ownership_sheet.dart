import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../repositories/group_chat_repository.dart';
import '../models/group_ownership.dart';
import '../../profile/providers/profile_provider.dart';

class TransferGroupOwnershipSheet extends ConsumerStatefulWidget {
  const TransferGroupOwnershipSheet({
    super.key,
    required this.groupId,
    required this.ownerId,
    required this.memberIds,
    this.revision = 0,
  });

  final String groupId;
  final String ownerId;
  final List<String> memberIds;
  final int revision;

  @override
  ConsumerState<TransferGroupOwnershipSheet> createState() =>
      _TransferGroupOwnershipSheetState();
}

class _TransferGroupOwnershipSheetState
    extends ConsumerState<TransferGroupOwnershipSheet> {
  String? _recipient;
  String? _error;
  bool _saving = false;

  Future<void> _submit() async {
    final recipient = _recipient;
    if (_saving ||
        recipient == null ||
        !GroupChatRepository.ownershipTransferEnabled ||
        ref.read(currentUserProvider)?.uid != widget.ownerId)
      return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await GroupChatRepository(FirebaseFirestore.instance).transferOwnership(
        widget.groupId,
        expectedOwnerId: widget.ownerId,
        recipientId: recipient,
        expectedMemberIds: widget.memberIds,
        expectedRevision: widget.revision,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted)
        setState(() {
          _error = error is StateError
              ? error.message.toString()
              : error is FirebaseException
              ? 'Chưa chuyển được quyền (${error.code}). Hãy tải lại thông tin nhóm.'
              : 'Chưa chuyển được quyền. Kiểm tra kết nối rồi thử lại.';
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(currentUserProvider)?.uid;
    final group = ref.watch(groupDetailsProvider(widget.groupId));
    final data = group.valueOrNull;
    final liveMembers = data?['memberIds'];
    final unchanged =
        !group.isLoading &&
        !group.hasError &&
        uid == widget.ownerId &&
        groupOwnerId(data) == widget.ownerId &&
        groupOwnershipRevision(data) == widget.revision &&
        data?['closed'] != true &&
        liveMembers is List &&
        const SetEquality<Object?>().equals(
          liveMembers.toSet(),
          widget.memberIds.toSet(),
        );
    final enabled = GroupChatRepository.ownershipTransferEnabled;
    return SafeArea(
      child: SizedBox(
        height: 460,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Chuyển quyền chủ nhóm',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Chủ cũ sẽ trở thành thành viên. Thành viên và lịch sử tin nhắn được giữ nguyên.',
              ),
              if (!enabled)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Chuyển quyền chưa được bật: cần triển khai chính sách quyền đã được phê duyệt.',
                  ),
                ),
              if (group.isLoading) const LinearProgressIndicator(),
              if (!group.isLoading && !unchanged)
                const Text(
                  'Thông tin hoặc phiên đã thay đổi. Hãy đóng và mở lại màn hình này.',
                ),
              Expanded(
                child: ListView(
                  children: [
                    for (final id in widget.memberIds.where(
                      (id) => id != widget.ownerId,
                    ))
                      ref
                          .watch(userProfileStreamProvider(id))
                          .when(
                            data: (profile) => ListTile(
                              title: Text(
                                profile?.fullname.isNotEmpty == true
                                    ? profile!.fullname
                                    : profile?.username ??
                                          'Tài khoản không còn tồn tại',
                              ),
                              subtitle: profile?.username.isNotEmpty == true
                                  ? Text('@${profile!.username}')
                                  : null,
                              trailing: Icon(
                                _recipient == id
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                              ),
                              enabled: unchanged && !_saving && profile != null,
                              onTap: unchanged && !_saving && profile != null
                                  ? () => setState(() => _recipient = id)
                                  : null,
                            ),
                            loading: () => const ListTile(
                              title: Text('Đang tải thành viên…'),
                            ),
                            error: (_, _) => const ListTile(
                              title: Text(
                                'Không tải được thành viên. Hãy mở lại để thử lại.',
                              ),
                            ),
                          ),
                  ],
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(
                onPressed:
                    enabled && unchanged && !_saving && _recipient != null
                    ? _submit
                    : null,
                child: Text(
                  _saving ? 'Đang chuyển quyền…' : 'Xác nhận chuyển quyền',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
