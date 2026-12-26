import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/comment_model.dart';
import '../providers/comment_provider.dart';

class EditCommentDialog extends ConsumerStatefulWidget {
  const EditCommentDialog({super.key, required this.comment});
  final CommentModel comment;
  @override
  ConsumerState<EditCommentDialog> createState() => _EditCommentDialogState();
}

class _EditCommentDialogState extends ConsumerState<EditCommentDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _text;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.comment.content);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving ||
        ref.read(currentUserProvider)?.uid != widget.comment.authorId ||
        !_form.currentState!.validate())
      return;
    final repository = ref.read(commentRepositoryProvider);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await repository.editComment(
        commentId: widget.comment.commentId,
        videoId: widget.comment.videoId,
        expectedContent: widget.comment.content,
        content: _text.text,
      );
      if (mounted &&
          ref.read(currentUserProvider)?.uid == widget.comment.authorId)
        Navigator.pop(context);
    } catch (error) {
      if (mounted)
        setState(() {
          _error = error is StateError
              ? error.message.toString()
              : error is FirebaseException
              ? 'Chưa sửa được bình luận (${error.code}).'
              : 'Chưa sửa được bình luận. Kiểm tra kết nối rồi thử lại.';
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(currentUserProvider)?.uid != widget.comment.authorId) {
      return AlertDialog(
        title: const Text('Phiên đăng nhập đã thay đổi'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Sửa bình luận'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _text,
                enabled: !_saving,
                minLines: 2,
                maxLines: 6,
                maxLength: 4000,
                decoration: const InputDecoration(
                  labelText: 'Nội dung bình luận',
                ),
                validator: (value) =>
                    value == null ||
                        value.trim().isEmpty ||
                        value.trim().length > 4000
                    ? 'Nhập từ 1 đến 4000 ký tự.'
                    : null,
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Đang lưu…' : 'Lưu thay đổi'),
        ),
      ],
    );
  }
}
