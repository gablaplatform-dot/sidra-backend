import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../application/video_feed_controller.dart';
import 'widgets/video_feed_item.dart';

/// Opens the exact video in a shared link, rather than the first item in the feed.
class VideoDetailScreen extends ConsumerWidget {
  const VideoDetailScreen({super.key, required this.videoId});

  final String videoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (id: videoId, viewerId: ref.watch(videoViewerIdProvider));
    final video = ref.watch(videoDetailProvider(key));
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          video.when(
            data: (ad) => VideoFeedItem(ad: ad, active: true),
            loading: () => const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
            error: (error, stack) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'This video couldn’t be opened.',
                    style: TextStyle(color: Colors.white),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(videoDetailProvider(key)),
                    child: const Text('Try again'),
                  ),
                  TextButton(
                    onPressed: () => context.go('/services/videos'),
                    child: const Text('Browse videos'),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton(
                  tooltip: 'Back to videos',
                  color: Colors.white,
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/services/videos');
                    }
                  },
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
