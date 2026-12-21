import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../core/widgets/directory_widgets.dart';

import '../../core/network/network_providers.dart';
import '../../core/utils/money.dart';
import '../auth/application/session_controller.dart';
import '../payments/presentation/payment_sheet.dart';
import 'ad_reward_option.dart';

const coinWalletPath = '/profile/coins';

final coinWalletProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((
  ref,
) async {
  if (!ref.watch(isSignedInProvider)) return null;
  ref.watch(sessionControllerProvider.select((s) => s.valueOrNull?.user.id));
  return ref
      .read(apiClientProvider)
      .get<Map<String, dynamic>>('/payments/coins');
});

class CoinArt extends StatelessWidget {
  const CoinArt({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Image.asset(
      'assets/artwork/rental_coin.png',
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => Icon(Icons.toll_outlined, size: size),
    ),
  );
}

class CoinBalance extends ConsumerWidget {
  const CoinBalance({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balance = ref.watch(coinWalletProvider).valueOrNull?['balance'];
    return TextButton.icon(
      onPressed: () => context.push(coinWalletPath),
      icon: const CoinArt(),
      label: Text(balance == null ? 'Coins' : '$balance coins'),
    );
  }
}

class CoinWalletScreen extends ConsumerWidget {
  const CoinWalletScreen({super.key});

  Future<void> _buy(BuildContext context, WidgetRef ref, int rate) async {
    const packs = [10, 25, 50, 100];
    final coins = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Text('Top up coins', style: Theme.of(context).textTheme.titleLarge),
            for (final pack in packs)
              DirectoryListTile(
                leading: const CoinArt(),
                title: Text('$pack coins'),
                trailing: Text(formatUgx((pack * rate).toDouble())),
                onTap: () => Navigator.pop(context, pack),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || coins == null) return;
    await showCommercePayment(
      context,
      endpoint: '/payments/coins/topups',
      amount: (coins * rate).toDouble(),
      title: 'Buy $coins coins',
      waitingCloseLabel: 'Close · check again in your coin wallet',
      // A new pack selection creates a fresh idempotent attempt. The wallet
      // history retains any previous payment without blocking this one.
      persistAttemptRecovery: false,
      extraBody: {
        'coins': coins,
        'expectedRateUgx': rate,
        'requestId': const Uuid().v4(),
      },
    );
    if (context.mounted) ref.invalidate(coinWalletProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = ref.watch(coinWalletProvider);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Coin wallet'),
        actions: [
          IconButton(
            tooltip: 'Refresh balance',
            onPressed: () => ref.invalidate(coinWalletProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: wallet.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(coinWalletProvider),
            child: const Text('Wallet unavailable · try again'),
          ),
        ),
        data: (data) {
          if (data == null) {
            return const Center(child: Text('Sign in to see your coins.'));
          }
          final rate = data['rateUgx'] as int;
          final previewCost = data['previewCost'] as int;
          final topups = (data['topups'] as List? ?? []).whereType<Map>();
          final hasPending = topups.any(
            (payment) => ['pending', 'review'].contains(payment['status']),
          );
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(coinWalletProvider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                Card.filled(
                  color: colors.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        const CoinArt(size: 76),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Available balance',
                                style: TextStyle(
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                              Text(
                                '${data['balance']} coins',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(
                                      color: colors.onPrimaryContainer,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  previewCost == 0
                      ? 'Rental and guest house previews are free.'
                      : 'New rental and guest house previews cost $previewCost ${previewCost == 1 ? 'coin' : 'coins'}. Reopening a listing is free.',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: rate > 0 ? () => _buy(context, ref, rate) : null,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Top up with mobile money'),
                ),
                if (rate <= 0)
                  const Text('Mobile-money top-ups are currently unavailable.')
                else
                  Text('1 coin = ${formatUgx(rate.toDouble())}'),
                if (hasPending) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Coins are added only when payment is confirmed. If you '
                    'cancelled or didn’t pay, you can start a new top-up. '
                    'If you already paid, refresh before paying again.',
                  ),
                ],
                AdRewardOption(
                  key: ValueKey(
                    ref.watch(
                      sessionControllerProvider.select(
                        (s) => s.valueOrNull?.user.id,
                      ),
                    ),
                  ),
                  onBalanceChanged: () => ref.invalidate(coinWalletProvider),
                ),
                if (topups.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Recent top-ups',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final payment in topups)
                    DirectoryListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CoinArt(),
                      title: Text('${payment['coins']} coins'),
                      subtitle: Text(
                        formatUgx((payment['amount'] as num).toDouble()),
                      ),
                      trailing: Text(switch (payment['status']) {
                        'succeeded' => 'Confirmed',
                        'pending' => 'Pending',
                        'review' => 'In review',
                        'refunded' => 'Refunded',
                        _ => 'Failed',
                      }),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
