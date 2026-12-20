import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../../core/sharing/share_links.dart';
import '../../application/video_feed_controller.dart';
import '../../domain/video_ad.dart';
import 'video_comments_sheet.dart';

/// One full-bleed page of the vertical feed. Plays only while it is the active page, actually
/// visible on screen (not scrolled mid-transition) and the app is foregrounded - the same
/// visibility-gated pattern as the Shop hero's ad video (see shop_hero.dart's `_AdVideo`), except
/// this one plays with sound by default (a TikTok-style feed is watched with sound; the Shop
/// hero's ad loop is muted background motion) and shows a mute toggle instead.
class VideoFeedItem extends ConsumerStatefulWidget {
  const VideoFeedItem({super.key, required this.ad, required this.active});

  final VideoAd ad;
  final bool active;

  @override
  ConsumerState<VideoFeedItem> createState() => _VideoFeedItemState();
}

class _VideoFeedItemState extends ConsumerState<VideoFeedItem> with WidgetsBindingObserver {
  VideoPlayerController? _video;
  bool _visible = false;
  bool _muted = false;
  String? _error;
  bool _changingLike = false;
  int _likeGeneration = 0;
  ({bool liked, int count})? _likeResult;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    final uri = Uri.tryParse(widget.ad.videoUrl);
    if (uri == null || !['https', 'http'].contains(uri.scheme)) {
      if (mounted) setState(() => _error = 'This video is unavailable.');
      return;
    }
    final video = VideoPlayerController.networkUrl(uri);
    _video = video;
    try {
      await video.initialize();
      if (!mounted) return;
      await video.setLooping(true);
      await video.setVolume(_muted ? 0 : 1);
      setState(() {});
      _sync();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load this video.');
    }
  }

  void _sync() {
    final video = _video;
    if (!mounted || video == null || !video.value.isInitialized) return;
    final shouldPlay =
        _visible &&
        widget.active &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;
    shouldPlay ? video.play() : video.pause();
  }

  @override
  void didUpdateWidget(covariant VideoFeedItem old) {
    super.didUpdateWidget(old);
    if (old.ad.id != widget.ad.id) {
      _error = null;
      _resetLike();
      final previous = _video;
      _video = null;
      previous?.pause();
      previous?.dispose();
      _init();
    } else {
      _sync();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _video?.dispose();
    super.dispose();
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _video?.setVolume(_muted ? 0 : 1);
  }

  Future<void> _openProvider(BuildContext context) async {
    final ad = widget.ad;
    if (ad.providerId != null) {
      context.push('/provider/${ad.providerId}');
      return;
    }
    final href = ad.ctaHref;
    if (href == null) return;
    final uri = Uri.tryParse(href);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _signIn() {
    if (!mounted) return;
    context.push(
      Uri(
        path: '/login',
        queryParameters: {'next': '/services/videos/${widget.ad.id}'},
      ).toString(),
    );
  }

  void _resetLike() {
    _likeGeneration++;
    _changingLike = false;
    _likeResult = null;
  }

  Future<void> _toggleLike(bool wasLiked, VideoDetailKey key) async {
    if (key.viewerId == null) {
      _signIn();
      return;
    }
    if (_changingLike) return;
    final generation = ++_likeGeneration;
    bool stillCurrent() =>
        mounted &&
        _likeGeneration == generation &&
        widget.ad.id == key.id &&
        ref.read(videoViewerIdProvider) == key.viewerId;

    setState(() => _changingLike = true);
    try {
      final changed = await ref.read(videoAdRepositoryProvider).setLiked(key.id, !wasLiked);
      if (!stillCurrent()) return;
      setState(() => _likeResult = (liked: changed.likedByMe, count: changed.likeCount));
      ref.invalidate(videoDetailProvider(key));
    } catch (_) {
      if (!stillCurrent()) return;
      ref.invalidate(videoDetailProvider(key));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t update your like. Try again.')),
      );
    } finally {
      if (stillCurrent()) setState(() => _changingLike = false);
    }
  }

  Future<void> _openComments(bool signedIn) async {
    final id = widget.ad.id;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => VideoCommentsSheet(
        videoId: id,
        repository: ref.read(videoAdRepositoryProvider),
        signedIn: signedIn,
        onSignIn: _signIn,
        onCommentPosted: () {
          if (mounted) {
            ref.invalidate(videoDetailProvider((id: id, viewerId: ref.read(videoViewerIdProvider))));
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final ad = widget.ad;
    final viewerId = ref.watch(videoViewerIdProvider);
    ref.listen(videoViewerIdProvider, (_, _) => _resetLike());
    final signedIn = viewerId != null;
    final key = (id: ad.id, viewerId: viewerId);
    final detail = widget.active ? ref.watch(videoDetailProvider(key)) : null;
    final fresh = detail?.valueOrNull;
    final retryLikeStatus = signedIn && detail?.hasError == true && fresh == null && _likeResult == null;
    final engagement = fresh?.engagement ?? ad.engagement;
    // Feed totals are public fallbacks, but the feed's likedByMe flag may
    // belong to a previous viewer. Only use the scoped detail or write reply.
    final liked = signedIn && (_likeResult?.liked ?? fresh?.engagement.likedByMe ?? false);
    final likeCount = _likeResult?.count ?? engagement.likeCount;
    final shortViewport = MediaQuery.sizeOf(context).height < 440;
    return VisibilityDetector(
      key: ValueKey('video-feed-${ad.id}'),
      onVisibilityChanged: (info) {
        _visible = info.visibleFraction > .6;
        _sync();
      },
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (video?.value.isInitialized == true)
              FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: video!.value.size.width,
                  height: video.value.size.height,
                  child: VideoPlayer(video),
                ),
              )
            else if (ad.imageUrl != null)
              Image.network(ad.imageUrl!, fit: BoxFit.cover)
            else if (_error == null)
              const Center(child: CircularProgressIndicator(color: Colors.white)),
            if (_error != null)
              Center(
                child: Text(_error!, style: const TextStyle(color: Colors.white)),
              ),
            // Tap anywhere to play/pause, like the real app.
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                final v = _video;
                if (v == null || !v.value.isInitialized) return;
                v.value.isPlaying ? v.pause() : v.play();
              },
            ),
            // Bottom caption: provider identity, title/subtitle, and a CTA into their profile.
            Positioned(
              left: 16,
              right: 72,
              bottom: 28,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (ad.providerName != null)
                    GestureDetector(
                      onTap: () => _openProvider(context),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: Colors.white24,
                            backgroundImage: ad.providerAvatarUrl != null
                                ? NetworkImage(ad.providerAvatarUrl!)
                                : null,
                            child: ad.providerAvatarUrl == null
                                ? Text(
                                    ad.providerName!.isNotEmpty ? ad.providerName![0] : 'G',
                                    style: const TextStyle(color: Colors.white),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            ad.providerName!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              shadows: [Shadow(blurRadius: 6, color: Colors.black54)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    ad.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(blurRadius: 6, color: Colors.black54)],
                    ),
                  ),
                  if (ad.subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      ad.subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        shadows: [Shadow(blurRadius: 6, color: Colors.black54)],
                      ),
                    ),
                  ],
                  if (ad.providerId != null || ad.ctaHref != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => _openProvider(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white70),
                        backgroundColor: Colors.white.withValues(alpha: .08),
                      ),
                      child: Text(ad.ctaLabel ?? 'View business'),
                    ),
                  ],
                ],
              ),
            ),
            // Under the feed search/filter, never over the system insets.
            Positioned(
              top: MediaQuery.paddingOf(context).top + 56,
              right: MediaQuery.paddingOf(context).right + 16,
              child: Wrap(
                direction: shortViewport ? Axis.horizontal : Axis.vertical,
                spacing: 8,
                children: [
                  _RoundIconButton(
                    key: const ValueKey('video-like'),
                    label: retryLikeStatus ? 'Retry like status' : (liked ? 'Unlike video' : 'Like video'),
                    count: likeCount,
                    icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    iconColor: liked ? const Color(0xFFFF627D) : Colors.white,
                    onTap: retryLikeStatus
                        ? () => ref.invalidate(videoDetailProvider(key))
                        : _changingLike || (signedIn && fresh == null && _likeResult == null)
                            ? null
                            : () => _toggleLike(liked, key),
                  ),
                  _RoundIconButton(
                    label: 'Comments',
                    count: engagement.commentCount,
                    icon: Icons.chat_bubble_outline_rounded,
                    onTap: () => _openComments(signedIn),
                  ),
                  Builder(
                    builder: (buttonContext) => _RoundIconButton(
                      label: 'Share video',
                      icon: Icons.share_outlined,
                      onTap: () => shareGablaItem(
                        buttonContext,
                        type: 'video',
                        id: ad.id,
                        title: ad.title,
                      ),
                    ),
                  ),
                  _RoundIconButton(
                    label: _muted ? 'Unmute video' : 'Mute video',
                    icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    onTap: _toggleMute,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final int? count;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: iconColor, size: 23),
                if (count != null)
                  Text(
                    count! >= 1000 ? '${(count! / 1000).toStringAsFixed(1)}k' : '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
