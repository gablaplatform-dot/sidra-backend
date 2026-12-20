import 'package:flutter/material.dart';

import '../../data/video_ad_repository.dart';
import '../../domain/video_engagement.dart';

class VideoCommentsSheet extends StatefulWidget {
  const VideoCommentsSheet({
    super.key,
    required this.videoId,
    required this.repository,
    required this.signedIn,
    required this.onSignIn,
    required this.onCommentPosted,
  });

  final String videoId;
  final VideoAdRepository repository;
  final bool signedIn;
  final VoidCallback onSignIn;
  final VoidCallback onCommentPosted;

  @override
  State<VideoCommentsSheet> createState() => _VideoCommentsSheetState();
}

class _VideoCommentsSheetState extends State<VideoCommentsSheet> {
  final _text = TextEditingController();
  List<VideoComment> _comments = [];
  bool _loading = true;
  bool _submitting = false;
  bool _failed = false;
  bool _postFailed = false;
  int _page = 0;
  int _total = 0;
  static const _bodyLimit = 500;

  @override
  void initState() {
    super.initState();
    _load(1);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load(int page) async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await widget.repository.fetchComments(
        widget.videoId,
        page: page,
      );
      if (!mounted) return;
      setState(() {
        _comments = {
          if (page != 1)
            for (final row in _comments) row.id: row,
          for (final row in result.items) row.id: row,
        }.values.toList();
        _page = result.page;
        _total = result.total;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _post() async {
    final draft = _text.text.trim();
    if (_submitting ||
        draft.isEmpty ||
        _loading ||
        draft.length > _bodyLimit ||
        !widget.signedIn) {
      return;
    }
    setState(() {
      _submitting = true;
      _postFailed = false;
    });
    try {
      final saved = await widget.repository.postComment(widget.videoId, draft);
      widget.onCommentPosted();
      if (!mounted) return;
      _text.clear();
      setState(() {
        _comments = [
          saved,
          ..._comments.where((comment) => comment.id != saved.id),
        ];
        _total++;
        _submitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _postFailed = true;
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasMore = _comments.length < _total;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: .82,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Comments',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close comments',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _comments.isEmpty
                    ? Center(
                        child: _loading
                            ? const CircularProgressIndicator()
                            : _failed
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('Couldn’t load comments.'),
                                  TextButton(
                                    onPressed: () => _load(1),
                                    child: const Text('Try again'),
                                  ),
                                ],
                              )
                            : const Text('No comments yet.'),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        children: [
                          for (final comment in _comments)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    comment.authorName,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(comment.body),
                                ],
                              ),
                            ),
                          if (_loading)
                            const Center(child: CircularProgressIndicator()),
                          if (!_loading && (hasMore || _failed))
                            TextButton(
                              onPressed: _submitting
                                  ? null
                                  : () => _load(_page + 1),
                              child: Text(
                                _failed ? 'Try again' : 'Load more comments',
                              ),
                            ),
                        ],
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: widget.signedIn
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_postFailed)
                            Text(
                              'Couldn’t send your comment. Your draft is still here.',
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('video-comment-draft'),
                                  controller: _text,
                                  enabled: !_submitting,
                                  minLines: 1,
                                  maxLines: 3,
                                  maxLength: _bodyLimit,
                                  decoration: const InputDecoration(
                                    hintText: 'Add a comment…',
                                  ),
                                ),
                              ),
                              ValueListenableBuilder(
                                valueListenable: _text,
                                builder: (context, value, child) => IconButton(
                                  tooltip: 'Post comment',
                                  onPressed:
                                      _submitting || value.text.trim().isEmpty
                                      ? null
                                      : _post,
                                  icon: _submitting
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.send_rounded),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onSignIn();
                        },
                        child: const Text('Sign in to comment'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
