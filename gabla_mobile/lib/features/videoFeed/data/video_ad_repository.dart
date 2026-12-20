import '../../../core/network/api_client.dart';
import '../domain/video_ad.dart';
import '../domain/video_engagement.dart';

class VideoAdPage {
  const VideoAdPage({required this.items, required this.total});
  final List<VideoAd> items;
  final int total;
}

class VideoAdRepository {
  VideoAdRepository(this._client);
  final ApiClient _client;

  String _videoPath(String id) =>
      '/promotions/ads/videos/${Uri.encodeComponent(id)}';

  Future<VideoAd> fetchVideo(String id) async => VideoAd.fromJson(
    await _client.get<Map<String, dynamic>>(_videoPath(id)),
  );

  Future<VideoEngagement> setLiked(String id, bool liked) async =>
      VideoEngagement.fromJson(
        await _client.put<Map<String, dynamic>>(
          '${_videoPath(id)}/like',
          body: {'liked': liked},
        ),
      );

  Future<VideoCommentsPage> fetchComments(String id, {int page = 1}) async {
    final raw = await _client.get<Map<String, dynamic>>(
      '${_videoPath(id)}/comments',
      query: {'page': page, 'limit': 20},
    );
    return VideoCommentsPage(
      items: (raw['items'] as List? ?? [])
          .map((item) => VideoComment.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      page: (raw['page'] as num?)?.toInt() ?? page,
      total: (raw['total'] as num?)?.toInt() ?? 0,
    );
  }

  Future<VideoComment> postComment(String id, String body) async =>
      VideoComment.fromJson(
        await _client.post<Map<String, dynamic>>(
          '${_videoPath(id)}/comments',
          body: {'body': body},
        ),
      );

  Future<VideoAdPage> fetchPage({
    String? q,
    String? categoryId,
    int page = 1,
    int limit = 8,
  }) async {
    final raw = await _client.get<Map<String, dynamic>>(
      '/promotions/ads/videos',
      query: {
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        if (categoryId != null) 'categoryId': categoryId,
        'page': page,
        'limit': limit,
      },
    );
    final items = (raw['items'] as List? ?? [])
        .map((v) => VideoAd.fromJson(Map<String, dynamic>.from(v as Map)))
        .toList();
    return VideoAdPage(items: items, total: raw['total'] as int? ?? items.length);
  }
}
