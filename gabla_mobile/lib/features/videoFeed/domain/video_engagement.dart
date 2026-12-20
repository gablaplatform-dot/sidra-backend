class VideoEngagement {
  const VideoEngagement({
    required this.likeCount,
    required this.commentCount,
    required this.likedByMe,
  });

  factory VideoEngagement.fromJson(Map<String, dynamic> json) =>
      VideoEngagement(
        likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
        commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
        likedByMe: json['likedByMe'] == true,
      );

  final int likeCount;
  final int commentCount;
  final bool likedByMe;
}

class VideoComment {
  const VideoComment({
    required this.id,
    required this.body,
    required this.authorName,
  });

  factory VideoComment.fromJson(Map<String, dynamic> json) => VideoComment(
    id: json['id'] as String,
    body: json['body'] as String,
    authorName: (json['authorName'] as String?) ?? 'Gabla member',
  );

  final String id;
  final String body;
  final String authorName;
}

class VideoCommentsPage {
  const VideoCommentsPage({
    required this.items,
    required this.page,
    required this.total,
  });
  final List<VideoComment> items;
  final int page;
  final int total;
}
