import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_exception.dart';
import '../../core/widgets/async_value_view.dart';
import '../auth/application/session_controller.dart';
import 'coin_wallet.dart';
import 'contact_quote.dart';

class CoinContactScreen extends ConsumerWidget {
  const CoinContactScreen({
    super.key,
    required this.title,
    required this.heading,
    required this.quote,
    required this.reveal,
    this.contactDetails = false,
  });

  final String title, heading;
  final bool contactDetails;
  final AutoDisposeFutureProvider<ContactQuote> quote;
  final Future<RevealedContact> Function(WidgetRef, int) reveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(
      sessionControllerProvider.select(
        (session) => session.valueOrNull?.user.id,
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: const [CoinBalance()]),
      body: user == null
          ? const PageLoadingPlaceholder()
          : _ContactBody(
              key: ValueKey((quote, user)),
              user: user,
              heading: heading,
              quote: quote,
              reveal: reveal,
              contactDetails: contactDetails,
            ),
    );
  }
}

class _ContactBody extends ConsumerStatefulWidget {
  const _ContactBody({
    super.key,
    required this.user,
    required this.contactDetails,
    required this.heading,
    required this.quote,
    required this.reveal,
  });
  final String user, heading;
  final bool contactDetails;
  final AutoDisposeFutureProvider<ContactQuote> quote;
  final Future<RevealedContact> Function(WidgetRef, int) reveal;

  @override
  ConsumerState<_ContactBody> createState() => _ContactBodyState();
}

class _ContactBodyState extends ConsumerState<_ContactBody> {
  RevealedContact? _revealed;
  String? _error;
  bool _busy = false;

  Future<void> _reveal(int cost) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.reveal(ref, cost);
      if (!mounted ||
          ref.read(sessionControllerProvider).valueOrNull?.user.id !=
              widget.user) {
        return;
      }
      ref.invalidate(coinWalletProvider);
      setState(() => _revealed = result);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is ApiException
            ? error.message
            : 'Could not reveal the contact details. Try again.',
      );
      ref.invalidate(widget.quote);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Uri uri, String error) async {
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {
      // A device can lack an app for this link.
    }
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final provider = widget.quote;
    final quote = ref.watch(provider);
    final revealed = _revealed;
    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: CoinArt(size: 42),
                ),
                const SizedBox(height: 12),
                Text(
                  widget.heading,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (revealed != null) ...[
                  if (revealed.spent > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '1 coin used',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  if (revealed.phone case final number?) ...[
                    SelectableText(number, style: theme.textTheme.titleLarge),
                    FilledButton.icon(
                      onPressed: () => _open(
                        Uri(
                          scheme: 'tel',
                          path: number.replaceAll(RegExp(r'[^+0-9]'), ''),
                        ),
                        'The dialer could not be opened.',
                      ),
                      icon: const Icon(Icons.call_rounded),
                      label: const Text('Call now'),
                    ),
                  ],
                  if (revealed.email case final email?) ...[
                    const SizedBox(height: 12),
                    SelectableText(email, style: theme.textTheme.titleMedium),
                    FilledButton.tonalIcon(
                      onPressed: () => _open(
                        Uri(scheme: 'mailto', path: email),
                        'An email app could not be opened.',
                      ),
                      icon: const Icon(Icons.mail_outline),
                      label: const Text('Send email'),
                    ),
                  ],
                ] else
                  AsyncValueView(
                    value: quote,
                    onRetry: () => ref.invalidate(provider),
                    loading: const PageLoadingPlaceholder(
                      rows: 1,
                      rowHeight: 50,
                    ),
                    data: (context, data) {
                      final needsCoins = data.balance < data.cost;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (data.cost > 0)
                            Text(
                              widget.contactDetails
                                  ? 'Unlock contact details for 1 coin. You can reopen them for free.'
                                  : 'Reveal the phone number once for 1 coin. You can reopen it for free.',
                            ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : needsCoins
                                ? () async {
                                    await context.push(coinWalletPath);
                                    if (mounted) ref.invalidate(provider);
                                  }
                                : () => _reveal(data.cost),
                            child: Text(
                              _busy
                                  ? 'Revealing…'
                                  : needsCoins
                                  ? 'Top up coins'
                                  : data.cost == 0
                                  ? (widget.contactDetails
                                        ? 'Show contacts'
                                        : 'Show number')
                                  : (widget.contactDetails
                                        ? 'Unlock contacts · 1 coin'
                                        : 'Reveal number · 1 coin'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: colors.error)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
