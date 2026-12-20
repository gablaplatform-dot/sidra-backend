import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/sharing/share_links.dart';
import 'package:gabla_mobile/features/videoFeed/application/video_feed_controller.dart';
import 'package:gabla_mobile/features/videoFeed/data/video_ad_repository.dart';
import 'package:gabla_mobile/features/videoFeed/domain/video_ad.dart';
import 'package:gabla_mobile/features/videoFeed/domain/video_engagement.dart';
import 'package:gabla_mobile/features/videoFeed/presentation/widgets/video_feed_item.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _ad = VideoAd(id: 'fixture', title: 'Video caption', videoUrl: 'fixture');

class _Repo implements VideoAdRepository {
  bool liked = false;
  bool failComments = false;
  bool failPost = false;
  bool failLike = false;
  int likeWrites = 0;
  int detailReads = 0;
  Completer<VideoEngagement>? pendingLike;
  final comments = <VideoComment>[];

  @override
  Future<VideoAd> fetchVideo(String id) async {
    detailReads++;
    return VideoAd(
      id: _ad.id,
      title: _ad.title,
      videoUrl: _ad.videoUrl,
      engagement: VideoEngagement(
        likeCount: liked ? 1 : 0,
        commentCount: comments.length,
        likedByMe: liked,
      ),
    );
  }

  @override
  Future<VideoEngagement> setLiked(String id, bool value) async {
    likeWrites++;
    if (failLike) throw StateError('Unavailable');
    if (pendingLike case final pending?) return pending.future;
    liked = value;
    return (await fetchVideo(id)).engagement;
  }

  @override
  Future<VideoCommentsPage> fetchComments(String id, {int page = 1}) async {
    if (failComments) throw StateError('Unavailable');
    return VideoCommentsPage(
      items: [...comments],
      page: page,
      total: comments.length,
    );
  }

  @override
  Future<VideoComment> postComment(String id, String body) async {
    if (failPost) throw StateError('Unavailable');
    final comment = VideoComment(
      id: 'comment-${comments.length}',
      body: body,
      authorName: 'Test User',
    );
    comments.insert(0, comment);
    return comment;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _viewer = StateProvider<String?>((ref) => 'viewer-a');

Future<void> _render(
  WidgetTester tester,
  _Repo repo, {
  bool signedIn = true,
  Size viewport = const Size(800, 600),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final previousInterval = VisibilityDetectorController.instance.updateInterval;
  VisibilityDetectorController.instance.updateInterval = Duration.zero;
  addTearDown(() {
    VisibilityDetectorController.instance.updateInterval = previousInterval;
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        videoAdRepositoryProvider.overrideWithValue(repo),
        videoViewerIdProvider.overrideWith(
          (ref) => signedIn ? ref.watch(_viewer) : null,
        ),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: viewport,
            padding: EdgeInsets.only(top: 44, right: 20),
          ),
          child: const Scaffold(body: VideoFeedItem(active: true, ad: _ad)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('action rail sits at top right and mute still toggles', (
    tester,
  ) async {
    await _render(tester, _Repo());
    final like = find.byIcon(Icons.favorite_border_rounded);
    final actionBox = tester.getRect(like);
    final feedBox = tester.getRect(find.byType(VideoFeedItem));
    expect(actionBox.top, greaterThanOrEqualTo(feedBox.top + 44 + 56));
    expect(feedBox.right - actionBox.right, inInclusiveRange(36, 48));
    expect(
      actionBox.bottom,
      lessThan(tester.getTopLeft(find.text('Video caption')).dy),
    );
    expect(find.byTooltip('Comments'), findsOneWidget);
    expect(find.byTooltip('Share video'), findsOneWidget);

    await tester.tap(find.byTooltip('Mute video'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Unmute video'), findsOneWidget);
    expect(find.text('Video caption'), findsOneWidget);
  });

  testWidgets(
    'heart saves on server and supports undo without local fake success',
    (tester) async {
      final repo = _Repo();
      await _render(tester, repo);
      await tester.tap(find.byTooltip('Like video'));
      await tester.pumpAndSettle();
      expect(repo.liked, isTrue);
      expect(find.byTooltip('Unlike video'), findsOneWidget);
      await tester.tap(find.byTooltip('Unlike video'));
      await tester.pumpAndSettle();
      expect(repo.liked, isFalse);
      expect(repo.likeWrites, 2);
      repo.failLike = true;
      await tester.tap(find.byTooltip('Like video'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Like video'), findsOneWidget);
      expect(
        find.text('Couldn’t update your like. Try again.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'comments retry, preserve a failed draft and show a saved comment',
    (tester) async {
      final repo = _Repo()..failComments = true;
      await _render(tester, repo);
      await tester.tap(find.byTooltip('Comments'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load comments.'), findsOneWidget);
      repo.failComments = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No comments yet.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('video-comment-draft')),
        'Nice video',
      );
      repo.failPost = true;
      await tester.tap(find.byTooltip('Post comment'));
      await tester.pumpAndSettle();
      expect(find.text('Nice video'), findsOneWidget);
      expect(repo.comments, isEmpty);
      repo.failPost = false;
      await tester.tap(find.byTooltip('Post comment'));
      await tester.pumpAndSettle();
      expect(repo.comments.single.body, 'Nice video');
      expect(find.text('Test User'), findsOneWidget);
      expect(find.text('Nice video'), findsOneWidget);
    },
  );

  testWidgets('guests can read comments and are prompted to sign in to post', (
    tester,
  ) async {
    await _render(tester, _Repo(), signedIn: false);
    await tester.tap(find.byTooltip('Comments'));
    await tester.pumpAndSettle();
    expect(find.text('No comments yet.'), findsOneWidget);
    expect(find.text('Sign in to comment'), findsOneWidget);
    expect(find.byTooltip('Post comment'), findsNothing);
  });

  testWidgets(
    'changing accounts drops in-flight reactions and reloads detail',
    (tester) async {
      final repo = _Repo()..pendingLike = Completer<VideoEngagement>();
      await _render(tester, repo);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(VideoFeedItem)),
      );
      expect(repo.detailReads, 1);
      await tester.tap(find.byTooltip('Like video'));
      await tester.pump();
      expect(repo.likeWrites, 1);
      container.read(_viewer.notifier).state = 'viewer-b';
      await tester.pumpAndSettle();
      expect(repo.detailReads, 2);
      repo.pendingLike!.complete(
        const VideoEngagement(likeCount: 1, commentCount: 0, likedByMe: true),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unlike video'), findsNothing);
      expect(find.byTooltip('Like video'), findsOneWidget);
      container.read(_viewer.notifier).state = null;
      await tester.pumpAndSettle();
      expect(repo.detailReads, 3);
      expect(find.byTooltip('Unlike video'), findsNothing);
    },
  );

  testWidgets(
    'short landscape viewport keeps every action clear of the caption',
    (tester) async {
      await _render(tester, _Repo(), viewport: const Size(640, 300));
      final captionTop = tester.getTopLeft(find.text('Video caption')).dy;
      final buttons = ['Like video', 'Comments', 'Share video', 'Mute video'];
      for (final label in buttons) {
        final box = tester.getRect(find.byTooltip(label));
        expect(box.top, greaterThanOrEqualTo(100));
        expect(box.bottom, lessThan(captionTop));
        expect(box.right, lessThanOrEqualTo(620));
      }
    },
  );

  test('a video share link resolves to the exact video', () {
    final link = gablaShareUrl('video', 'sample-123');
    expect(link.toString(), 'https://gogabla.com/share/video/sample-123');
    expect(sharedDestination(link), '/services/videos/sample-123');
  });
}
