import 'package:flutter/material.dart';

class ContentShimmer extends StatefulWidget {
  const ContentShimmer({super.key, required this.child});
  final Widget child;
  @override
  State<ContentShimmer> createState() => _ContentShimmerState();
}

class _ContentShimmerState extends State<ContentShimmer>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _clock.stop();
    } else {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _clock,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment(-3 + _clock.value * 6, -.3),
          end: Alignment(-1 + _clock.value * 6, .3),
          colors: const [
            Colors.transparent,
            Color(0x55FFFFFF),
            Colors.transparent,
          ],
          stops: const [.1, .5, .9],
        ).createShader(bounds),
        child: child,
      ),
    );
  }
}
