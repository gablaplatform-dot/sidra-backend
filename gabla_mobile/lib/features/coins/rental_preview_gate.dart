import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/network_providers.dart';
import '../auth/application/session_controller.dart';
import 'coin_wallet.dart';

final _quoteProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, listingId) async {
      final userId = ref.watch(
        sessionControllerProvider.select((s) => s.valueOrNull?.user.id),
      );
      if (userId == null) return null;
      return ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>(
            '/payments/coins/rentals/${Uri.encodeComponent(listingId)}',
          );
    });

class RentalPreviewGate extends ConsumerStatefulWidget {
  const RentalPreviewGate({
    super.key,
    required this.listingId,
    required this.name,
    required this.child,
    required this.onOpened,
  });
  final String listingId, name;
  final Widget child;
  final VoidCallback onOpened;

  @override
  ConsumerState<RentalPreviewGate> createState() => _RentalPreviewGateState();
}

class _RentalPreviewGateState extends ConsumerState<RentalPreviewGate> {
  String? _openedBy, _error;
  bool _busy = false;
  int _spent = 0;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  Future<void> _open(String userId, int cost) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(apiClientProvider)
          .post<Map<String, dynamic>>(
            '/payments/coins/rentals/${Uri.encodeComponent(widget.listingId)}',
            body: {'expectedCost': cost},
          );
      if (!mounted) return;
      final spent = result['spent'] as int;
      widget.onOpened();
      setState(() {
        _openedBy = userId;
        _spent = spent;
      });
      if (spent > 0) {
        _hide?.cancel();
        _hide = Timer(const Duration(milliseconds: 1550), () {
          if (mounted) setState(() => _spent = 0);
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Couldn’t open this rental. Try again.');
      }
    } finally {
      if (mounted) {
        ref.invalidate(coinWalletProvider);
        ref.invalidate(_quoteProvider(widget.listingId));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionControllerProvider).valueOrNull?.user;
    final quote = ref.watch(_quoteProvider(widget.listingId));
    final data = quote.valueOrNull;
    final opened =
        user != null && (_openedBy == user.id || data?['unlocked'] == true);
    final showSpend = opened && _openedBy == user.id && _spent > 0;
    final colors = Theme.of(context).colorScheme;
    if (opened) {
      return Stack(
        children: [
          widget.child,
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: .88,
                        end: 1,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: showSpend
                      ? Material(
                          key: ValueKey(_spent),
                          color: colors.inverseSurface,
                          borderRadius: BorderRadius.circular(24),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CoinArt(),
                                const SizedBox(width: 5),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    '−$_spent ${_spent == 1 ? 'coin' : 'coins'}',
                                    style: TextStyle(
                                      color: colors.onInverseSurface,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ],
      );
    }

    final cost = data?['cost'] as int?;
    final balance = data?['balance'] as int?;
    return Scaffold(
      appBar: AppBar(title: const Text('Rental preview')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: CoinArt(size: 72),
          ),
          Text(widget.name, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          if (user == null) ...[
            const Text(
              'Sign in to use your starter coins and open this listing.',
            ),
            FilledButton(
              onPressed: () => context.push(
                Uri(
                  path: '/login',
                  queryParameters: {
                    'next':
                        '/shop/product/${Uri.encodeComponent(widget.listingId)}',
                  },
                ).toString(),
              ),
              child: const Text('Sign in'),
            ),
          ] else if (cost == null || balance == null) ...[
            if (quote.isLoading)
              const LinearProgressIndicator()
            else
              TextButton(
                onPressed: () =>
                    ref.invalidate(_quoteProvider(widget.listingId)),
                child: const Text('Couldn’t load preview cost · try again'),
              ),
          ] else ...[
            Text('$balance coins available. Reopening this listing is free.'),
            if (_error != null)
              Text(_error!, style: TextStyle(color: colors.error)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy
                  ? null
                  : balance < cost
                  ? () async {
                      await context.push(coinWalletPath);
                      if (mounted) {
                        ref.invalidate(_quoteProvider(widget.listingId));
                      }
                    }
                  : () => _open(user.id, cost),
              child: Text(
                balance < cost
                    ? 'Top up to open · $cost ${cost == 1 ? 'coin' : 'coins'}'
                    : 'Open listing · $cost ${cost == 1 ? 'coin' : 'coins'}',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
