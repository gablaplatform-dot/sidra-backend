import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_exception.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../auth/application/session_controller.dart';
import '../coins/coin_wallet.dart';
import '../shop/presentation/commerce_widgets.dart';
import '../shop/presentation/listing_detail_shimmer.dart';
import 'professional_data.dart';

class ProfessionalProfileScreen extends ConsumerWidget {
  const ProfessionalProfileScreen({
    super.key,
    required this.id,
    this.serviceId,
  });

  final String id;
  final String? serviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = professionalProfileProvider(id);
    final profile = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(title: const Text('Professional profile')),
      body: SafeArea(
        top: false,
        child: AsyncValueView(
          value: profile,
          onRetry: () => ref.invalidate(provider),
          loading: const ListingDetailShimmer(),
          data: (context, professional) =>
              _ProfileBody(profile: professional, serviceId: serviceId),
        ),
      ),
      bottomNavigationBar: profile.hasValue
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton.icon(
                  onPressed: () =>
                      context.push('${professionalPath(id)}/contact'),
                  icon: const Icon(Icons.call_outlined),
                  label: const Text('Contact'),
                ),
              ),
            )
          : null,
    );
  }
}

class _ProfileBody extends StatefulWidget {
  const _ProfileBody({required this.profile, this.serviceId});
  final Professional profile;
  final String? serviceId;

  @override
  State<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends State<_ProfileBody> {
  late int _tab = widget.serviceId == null ? 0 : 1;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selectedTab = !profile.showGallery && _tab == 2 ? 0 : _tab;
    final selectedService = profile.services
        .where((offer) => offer.id == widget.serviceId)
        .firstOrNull;
    return DefaultTabController(
      key: ValueKey(profile.showGallery),
      length: profile.showGallery ? 3 : 2,
      initialIndex: selectedTab,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              children: [
                ClipOval(
                  child: SizedBox.square(
                    dimension: 104,
                    child: CommerceImage(profile.photo),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  profile.name,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  profile.profession,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  profile.location,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TabBar(
            onTap: (index) => setState(() => _tab = index),
            tabs: [
              const Tab(text: 'Info'),
              const Tab(text: 'Services'),
              if (profile.showGallery) const Tab(text: 'Gallery'),
            ],
          ),
          const SizedBox(height: 18),
          if (selectedTab == 0)
            Text(
              profile.bio,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
          if (selectedTab == 1) ...[
            if (profile.services.isEmpty) const Text('No services listed yet.'),
            if (selectedService != null)
              ProfessionalOfferCard(offer: selectedService),
            for (final offer in profile.services)
              if (offer.id != selectedService?.id)
                ProfessionalOfferCard(offer: offer),
          ],
          if (selectedTab == 2)
            if (profile.gallery.isEmpty)
              const Text('No gallery photos yet.')
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                ),
                itemCount: profile.gallery.length,
                itemBuilder: (context, index) =>
                    _GalleryPhoto(url: profile.gallery[index]),
              ),
        ],
      ),
    );
  }
}

class ProfessionalOfferCard extends StatelessWidget {
  const ProfessionalOfferCard({super.key, required this.offer});
  final ProfessionalOffer offer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              offer.name,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              formatUgx(offer.priceUgx),
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (offer.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(offer.description),
            ],
            if (offer.photos.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 102,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: offer.photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => SizedBox(
                    width: 134,
                    child: _GalleryPhoto(url: offer.photos[i]),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GalleryPhoto extends StatelessWidget {
  const _GalleryPhoto({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) => Material(
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(13),
    child: InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: InteractiveViewer(
                  child: CommerceImage(url, fit: BoxFit.contain),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Close photo',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
      child: CommerceImage(url),
    ),
  );
}

class ProfessionalContactScreen extends ConsumerWidget {
  const ProfessionalContactScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(
      sessionControllerProvider.select((s) => s.valueOrNull?.user.id),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contact'),
        actions: const [CoinBalance()],
      ),
      body: user == null
          ? const PageLoadingPlaceholder()
          : _ContactBody(key: ValueKey((id, user)), id: id, user: user),
    );
  }
}

class _ContactBody extends ConsumerStatefulWidget {
  const _ContactBody({super.key, required this.id, required this.user});
  final String id, user;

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
      final result = await ref
          .read(professionalRepositoryProvider)
          .reveal(widget.id, cost);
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
            : 'Could not reveal the number. Try again.',
      );
      ref.invalidate(professionalContactProvider(widget.id));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _call(String number) async {
    final uri = Uri(
      scheme: 'tel',
      path: number.replaceAll(RegExp(r'[^+0-9]'), ''),
    );
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {
      // The device may not have a dialer.
    }
    if (mounted) setState(() => _error = 'The dialer could not be opened.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final provider = professionalContactProvider(widget.id);
    final quote = ref.watch(provider);
    final name = ref
        .watch(professionalProfileProvider(widget.id))
        .valueOrNull
        ?.name;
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
                  name == null ? 'Call this professional' : 'Call $name',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (revealed != null) ...[
                  SelectableText(
                    revealed.phone,
                    style: theme.textTheme.titleLarge,
                  ),
                  if (revealed.spent > 0)
                    Text(
                      '1 coin used',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => _call(revealed.phone),
                    icon: const Icon(Icons.call_rounded),
                    label: const Text('Call now'),
                  ),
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
                            const Text(
                              'Reveal the phone number once for 1 coin. You can reopen it for free.',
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
                                  ? 'Show number'
                                  : 'Reveal number · 1 coin',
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
