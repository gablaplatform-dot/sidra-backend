import '../../../core/network/api_exception.dart';
import '../payment_attempt.dart';
import 'dart:convert';
import '../../../core/theme/form_style.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/utils/money.dart';
import '../../auth/application/session_controller.dart';
import '../../shop/presentation/commerce_widgets.dart';

Future<bool?> showCommercePayment(
  BuildContext context, {
  required String endpoint,
  required double amount,
  required String title,
  String? providerId,
  Map<String, Object?> extraBody = const {},
  String? waitingCloseLabel,
  bool persistAttemptRecovery = true,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: GablaFormSurface.paper,
  shape: GablaFormSurface.sheetShape,
  builder: (_) => GablaFormSurface(
    child: PaymentSheet(
      endpoint: endpoint,
      amount: amount,
      title: title,
      providerId: providerId,
      extraBody: extraBody,
      waitingCloseLabel: waitingCloseLabel,
      persistAttemptRecovery: persistAttemptRecovery,
    ),
  ),
);

class PaymentSheet extends ConsumerStatefulWidget {
  const PaymentSheet({
    super.key,
    required this.endpoint,
    required this.amount,
    required this.title,
    this.providerId,
    this.extraBody = const {},
    this.waitingCloseLabel,
    this.persistAttemptRecovery = true,
  });
  final String endpoint, title;
  final double amount;
  final String? providerId;
  final Map<String, Object?> extraBody;
  final String? waitingCloseLabel;
  final bool persistAttemptRecovery;
  @override
  ConsumerState<PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<PaymentSheet> {
  final _phone = TextEditingController();
  String _stage = 'restoring';
  static const _unconfirmed = 'unconfirmed';
  String? _attemptKey;
  String? _error, _transaction, _unlock;
  int _polls = 0;
  Timer? _timer;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final session = await ref.read(sessionControllerProvider.future);
      if (!mounted) return;
      final user = session?.user;
      if (user == null) throw StateError('A signed-in account is required.');
      if (_phone.text.isEmpty) _phone.text = user.phone ?? '';
      if (!widget.persistAttemptRecovery) {
        setState(() => _stage = 'form');
        return;
      }
      final key = _attemptKey =
          'gabla.payment.attempt.${jsonEncode([user.id, widget.endpoint, widget.providerId])}';
      final saved = await const FlutterSecureStorage().read(key: key);
      final decoded = saved == null || saved == _unconfirmed
          ? null
          : jsonDecode(saved) as List;
      if (!mounted) return;
      _transaction = decoded?.first as String?;
      _unlock = decoded?.last as String?;
      setState(
        () => _stage = saved == null
            ? 'form'
            : _transaction == null
            ? _unconfirmed
            : 'waiting',
      );
      if (_transaction != null) unawaited(_poll());
    } catch (_) {
      if (mounted) setState(() => _stage = 'restore_error');
    }
  }

  Future<void> _save(String? value) async {
    if (!widget.persistAttemptRecovery) return;
    final key = _attemptKey;
    if (key == null) throw StateError('A signed-in account is required.');
    if (value == null) {
      await const FlutterSecureStorage().delete(key: key);
    } else {
      await const FlutterSecureStorage().write(key: key, value: value);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _stage != 'form') return;
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length < 9) {
      setState(() => _error = 'Enter a valid mobile money number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    var started = false;
    try {
      final api = ref.read(apiClientProvider);
      await _save(_unconfirmed);
      if (!mounted) {
        await _save(null);
        return;
      }
      started = true;
      final data = await api.post<Map<String, dynamic>>(
        widget.endpoint,
        body: {
          ...widget.extraBody,
          'phone': _phone.text.trim(),
          if (widget.providerId != null) 'providerId': widget.providerId,
        },
      );
      _transaction = data['transactionId']?.toString();
      _unlock = data['contactUnlockId']?.toString();
      if (_transaction == null || _transaction!.isEmpty) {
        throw StateError('Payment request did not return a reference.');
      }
      try {
        await _save(jsonEncode([_transaction, _unlock]));
      } catch (_) {
        // If recovery is enabled, the uncertainty marker prevents a repeat.
      }
      if (!mounted) return;
      setState(() => _stage = 'waiting');
      _polls = 0;
      _schedule();
    } catch (e) {
      if (started && isExplicitCheckoutRejection(e)) {
        try {
          await _save(null);
          if (mounted) setState(() => _error = friendlyErrorMessage(e));
        } catch (_) {
          if (mounted) setState(() => _stage = _unconfirmed);
        }
      } else if (mounted) {
        setState(() {
          _stage = started ? _unconfirmed : 'restore_error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), _poll);
  }

  Future<void> _poll() async {
    if (!mounted || _transaction == null) return;
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>(
            '/payments/transactions/${Uri.encodeComponent(_transaction!)}/status',
          );
      if (!mounted) return;
      if (data['status'] == 'succeeded') {
        if (widget.providerId != null && _unlock != null)
          await const FlutterSecureStorage().write(
            key: 'gabla_unlock_${widget.providerId}',
            value: _unlock,
          );
        await _save(null);
        if (mounted) setState(() => _stage = 'succeeded');
        return;
      }
      if (data['status'] == 'review') {
        setState(() => _stage = 'review');
        return;
      }
      if (data['status'] == 'failed' || data['status'] == 'refunded') {
        setState(
          () => _stage = data['status'] == 'refunded' ? 'refunded' : 'failed',
        );
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    _polls++;
    if (_polls >= 20) {
      setState(() => _stage = 'timeout');
    } else {
      _schedule();
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      24,
      8,
      24,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CommerceTitle(switch (_stage) {
          'waiting' => 'Check your phone',
          'succeeded' => 'Payment confirmed',
          'failed' => 'Payment not confirmed',
          'refunded' => 'Payment refunded',
          'review' => 'Payment under review',
          'timeout' => 'Still waiting for confirmation',
          _unconfirmed => 'Payment status unknown',
          'restore_error' => 'Couldn’t load payment status',
          _ => widget.title,
        }),
        Text(
          formatUgx(widget.amount),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 16),
        if (_stage == 'restoring') ...[
          const LinearProgressIndicator(),
        ] else if (_stage == 'restore_error') ...[
          const Text(
            'Payment can’t start until we check for a previous attempt.',
          ),
          TextButton(onPressed: _restore, child: const Text('Check again')),
        ] else if (_stage == _unconfirmed) ...[
          const Text(uncertainPaymentMessage),
        ] else if (_stage == 'form') ...[
          const Text(
            'A mobile money approval prompt will be sent to your number.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Mobile money number'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Starting…' : 'Pay with mobile money'),
          ),
        ] else if (_stage == 'waiting') ...[
          Text(
            'Approve the prompt on ${_phone.text}. We’ll check the payment automatically.',
          ),
          const SizedBox(height: 20),
          const LinearProgressIndicator(),
        ] else if (_stage == 'succeeded') ...[
          const Text('The payment has been confirmed by the server.'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Done'),
          ),
        ] else if (_stage == 'timeout') ...[
          const Text(
            'The payment has not been confirmed yet. Check its status before starting another payment.',
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              setState(() => _stage = 'waiting');
              _polls = 0;
              _poll();
            },
            child: const Text('Check payment again'),
          ),
        ] else if (_stage == 'review') ...[
          const Text(
            'Check the transaction in your wallet before making another payment.',
          ),
        ] else ...[
          Text(
            _stage == 'refunded'
                ? 'This payment was refunded.'
                : 'The payment provider reported a failure. Check your mobile money history before starting another payment.',
          ),
          if (_stage == 'failed')
            TextButton(
              onPressed: () {
                setState(() => _stage = 'waiting');
                _polls = 0;
                unawaited(_poll());
              },
              child: const Text('Check payment again'),
            ),
          if (_stage == 'refunded')
            TextButton(
              onPressed: () async {
                try {
                  await _save(null);
                  if (mounted) setState(() => _stage = 'form');
                } catch (_) {
                  if (mounted) setState(() => _stage = 'restore_error');
                }
              },
              child: const Text('Start a new payment'),
            ),
        ],
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => Navigator.pop(context, _stage == 'succeeded'),
          child: Text(
            _stage == 'waiting'
                ? widget.waitingCloseLabel ?? 'Close · check again later'
                : 'Close',
          ),
        ),
      ],
    ),
  );
}
