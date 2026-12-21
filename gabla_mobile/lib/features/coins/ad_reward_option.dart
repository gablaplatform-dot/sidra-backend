import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/network_providers.dart';
import '../auth/application/session_controller.dart';

const _testUnit = 'ca-app-pub-3940256099942544/5224354917';
const _endpoint = '/payments/coins/ad-rewards';
const _ads = MethodChannel('gabla/rewarded_coins');

class AdCoinOffer {
  const AdCoinOffer(this.unitId, {required this.test});
  final String unitId;
  final bool test;
}

final adCoinOfferProvider = FutureProvider.autoDispose<AdCoinOffer?>((
  ref,
) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  if (!ref.watch(isSignedInProvider)) return null;
  ref.watch(sessionControllerProvider.select((s) => s.valueOrNull?.user.id));
  final client = ref.read(apiClientProvider);
  try {
    final mode = await _ads.invokeMethod<String>('mode');
    if (mode == 'test') return const AdCoinOffer(_testUnit, test: true);
    if (mode != 'live') return null;
    final data = await client.get<Map<String, dynamic>?>(_endpoint);
    if (data?['adUnitId'] is! String ||
        data?['coins'] != 1 ||
        data?['dailyLimit'] != 5) {
      return null;
    }
    return AdCoinOffer(data!['adUnitId'] as String, test: false);
  } on MissingPluginException {
    return null;
  } on ApiException {
    return null;
  } on PlatformException {
    return null;
  }
});

class AdRewardOption extends ConsumerStatefulWidget {
  const AdRewardOption({super.key, required this.onBalanceChanged});
  final VoidCallback onBalanceChanged;

  @override
  ConsumerState<AdRewardOption> createState() => _AdRewardOptionState();
}

class _AdRewardOptionState extends ConsumerState<AdRewardOption> {
  bool _busy = false;
  String? _message;

  String? get _account =>
      ref.read(sessionControllerProvider).valueOrNull?.user.id;

  bool _isCurrent(String account) => mounted && _account == account;
  void _report(String account, String message) {
    if (_isCurrent(account)) setState(() => _message = message);
  }

  Future<void> _watch(AdCoinOffer offer) async {
    final account = _account;
    if (_busy || account == null) return;
    final api = ref.read(apiClientProvider);
    setState(() {
      _busy = true;
      _message = 'Getting an ad ready…';
    });
    try {
      await _ads.invokeMethod<String>('prepare', {'adUnitId': offer.unitId});
      if (!_isCurrent(account)) return;
      String? intent;
      if (!offer.test) {
        final reservation = await api.post<Map<String, dynamic>>(_endpoint);
        if (!_isCurrent(account)) return;
        intent = reservation['intent'] as String?;
        if (intent == null || reservation['coins'] != 1) {
          throw const FormatException('Reward unavailable');
        }
      }
      final result = await _ads.invokeMethod<String>('show', {
        'intent': intent,
      });
      if (!_isCurrent(account)) return;
      if (result != 'earned') {
        _report(account, 'Ad closed. Your coin balance hasn’t changed.');
        return;
      }
      if (offer.test) {
        _report(account, 'Test ad completed. No coins were added.');
        return;
      }
      _report(account, 'Checking your reward…');
      for (var attempt = 0; attempt < 5; attempt++) {
        if (!_isCurrent(account)) return;
        final status = await api.get<Map<String, dynamic>>(
          '$_endpoint/$intent',
        );
        if (!_isCurrent(account)) return;
        if (status['status'] == 'credited') {
          _report(account, '1 coin added.');
          widget.onBalanceChanged();
          return;
        }
        if (attempt < 4) await Future<void>.delayed(const Duration(seconds: 2));
      }
      _report(
        account,
        'Your reward is being verified. Refresh your wallet in a moment.',
      );
      if (_isCurrent(account)) widget.onBalanceChanged();
    } on ApiException catch (e) {
      _report(
        account,
        e.code == 'AD_REWARD_LIMIT'
            ? 'No ad rewards available right now. Try again later.'
            : 'Couldn’t check the reward. Refresh your wallet for any confirmed coins.',
      );
    } on PlatformException catch (e) {
      _report(
        account,
        e.code == 'CONSENT'
            ? 'Ads are unavailable with the current privacy settings.'
            : 'No ad available right now. Try again later.',
      );
    } catch (_) {
      _report(account, 'Couldn’t load an ad. Try again later.');
    } finally {
      try {
        await _ads.invokeMethod<void>('discard');
      } on PlatformException {
        // No reward is granted by the phone, even if cleanup fails.
      } on MissingPluginException {
        // Native support is unavailable.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _privacy() async {
    try {
      await _ads.invokeMethod<void>('privacy');
    } on PlatformException {
      if (mounted) {
        setState(
          () => _message = 'Ad privacy options are unavailable right now.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = ref.watch(adCoinOfferProvider).valueOrNull;
    if (offer == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _watch(offer),
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: Text(
              offer.test ? 'Watch a test ad' : 'Watch an ad · earn 1 coin',
            ),
          ),
          Text(
            offer.test
                ? 'Test ads never add coins.'
                : 'Optional. Finish the ad to earn 1 coin. Up to 5 per day.',
          ),
          if (_message case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy ? null : _privacy,
              child: const Text('Ad privacy options'),
            ),
          ),
        ],
      ),
    );
  }
}
