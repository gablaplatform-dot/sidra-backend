import '../../../core/network/api_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/directory_widgets.dart';
import '../../../core/media/media_upload_button.dart';
import '../../../core/motion/design_transitions.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/theme/font_group.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/page_band.dart';
import '../../workspace/application/workspace_providers.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/application/session_controller.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../../coins/coin_wallet.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).valueOrNull?.user;
    if (user?.roles.contains('provider') == true) {
      return const _ProviderProfile();
    }
    return const Scaffold(
      appBar: CommerceAppBar(title: 'Your space'),
      body: _AccountProfile(),
    );
  }
}

class _AccountProfile extends ConsumerWidget {
  const _AccountProfile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).valueOrNull?.user,
        c = Theme.of(context).colorScheme;
    final coins = ref.watch(coinWalletProvider).valueOrNull?['balance'];
    final operator = user?.roles.contains('bus_operator') == true;
    final entries = [
      (
        'Account details',
        'Your name, photo, phone and district',
        '/welcome',
        Icons.manage_accounts_outlined,
      ),
      (
        'My orders',
        'Purchases and delivery updates',
        '/orders',
        Icons.shopping_bag_outlined,
      ),
      (
        'Bus tickets',
        'Your next journey and boarding passes',
        '/bus/tickets',
        Icons.confirmation_number_outlined,
      ),
      (
        'Saved businesses',
        'Your trusted people, together',
        '/profile/saved',
        Icons.favorite_border,
      ),
      if (operator)
        (
          'Operator workspace',
          'Routes, trips and passengers',
          '/bus/operator/dashboard',
          Icons.directions_bus_outlined,
        ),
      (
        'Design Studio',
        'Five designs, colors, fonts and motion',
        '/settings/appearance',
        Icons.tune,
      ),
    ];
    final radius = BorderRadius.circular(commerceRadius(commerceStyle(ref)));
    Widget group(String heading, Iterable<Widget> rows, {int index = 1}) =>
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: DesignEntrance(
            index: index,
            child: DirectoryPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                    child: Text(
                      heading,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        color: directoryInk,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ...rows,
                ],
              ),
            ),
          ),
        );
    Widget tile((String, String, String, IconData) entry) => DirectoryListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(entry.$4, size: 19),
      title: Text(entry.$1),
      subtitle: Text(entry.$2),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(entry.$3),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        DesignEntrance(
          child: PageBand(
            color: c.primaryContainer,
            elevation: 4,
            borderRadius: radius,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    child: Text(
                      user?.name.isNotEmpty == true
                          ? user!.name.characters.first.toUpperCase()
                          : 'G',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? 'Welcome to Gabla',
                          style: AppTypography.of(
                            context,
                          ).display(size: 26, color: c.onPrimaryContainer),
                        ),
                        if (user?.email.isNotEmpty == true)
                          Text(
                            user!.email,
                            style: TextStyle(color: c.onPrimaryContainer),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        group('Activity', [
          DirectoryListTile(
            leading: const CoinArt(),
            title: const Text('Coin wallet'),
            subtitle: Text(
              coins == null
                  ? 'Balance and mobile-money top-ups'
                  : '$coins coins available',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(coinWalletPath),
          ),
          ...entries.skip(1).take(4).map(tile),
        ]),
        group('Preferences', [
          tile(entries.first),
          ...entries.skip(5).map(tile),
        ], index: 2),
        group('Account access', [
          TextButton.icon(
            onPressed: () => context.push('/account/delete'),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete account'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).signOut();
              if (context.mounted) context.go('/home');
            },
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ], index: 3),
      ],
    );
  }
}

class _ProviderProfile extends ConsumerStatefulWidget {
  const _ProviderProfile();

  @override
  ConsumerState<_ProviderProfile> createState() => _ProviderProfileState();
}

class _ProviderProfileState extends ConsumerState<_ProviderProfile> {
  static const _endpoint = '/providers/me';
  static const _menu = [
    ('My Products', '/profile/products', Icons.inventory_2_rounded),
    ('My Services', '/profile/services', Icons.home_work_rounded),
    ('Orders', '/profile/seller-orders', Icons.local_shipping_rounded),
    ('Inquiries', '/profile/inquiries', Icons.forum_rounded),
    ('Wallet', '/profile/wallet', Icons.account_balance_wallet_rounded),
    ('Coin wallet', coinWalletPath, Icons.toll_rounded),
    ('Promotions', '/profile/ads', Icons.campaign_rounded),
    ('Insights', '/profile/analytics', Icons.insights_rounded),
    ('Shop categories', '/profile/categories', Icons.category_rounded),
    ('Documents', '/profile/documents', Icons.description_rounded),
    ('Gallery', '/profile/gallery', Icons.photo_library_rounded),
    ('About', '/profile/business', Icons.storefront_rounded),
    ('Account & settings', '', Icons.manage_accounts_rounded),
  ];
  bool _savingPhoto = false;

  Future<void> _savePhoto(String field, String url) async {
    if (_savingPhoto) return;
    setState(() => _savingPhoto = true);
    try {
      final api = ref.read(apiClientProvider);
      final latest = await api.get<Map<String, dynamic>>(_endpoint);
      await api.put(
        _endpoint,
        body: {
          'media': {...?latest['media'] as Map?, field: url},
        },
      );
      if (mounted) ref.invalidate(workspaceDataProvider(_endpoint));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _savingPhoto = false);
    }
  }

  void _openAccount() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const Scaffold(
        appBar: CommerceAppBar(title: 'Your account'),
        body: _AccountProfile(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final provider = ref.watch(workspaceDataProvider(_endpoint));
    return Scaffold(
      appBar: const CommerceAppBar(title: 'Business profile'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            children: [
              AsyncValueView(
                value: provider,
                onRetry: () => ref.invalidate(workspaceDataProvider(_endpoint)),
                loading: const PageLoadingPlaceholder(rows: 1, rowHeight: 200),
                data: (context, data) =>
                    _identity(Map<String, dynamic>.from(data as Map)),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _menu.length; i += 2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _menuTile(i)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: i + 1 < _menu.length
                              ? _menuTile(i + 1)
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuTile(int index) {
    final (label, route, icon) = _menu[index];
    final (fill, ink) = switch (index % 4) {
      0 => (const Color(0xFFDDEAFF), const Color(0xFF25569A)),
      1 => (const Color(0xFFD9F4EE), const Color(0xFF006C58)),
      2 => (const Color(0xFFFFEBCB), const Color(0xFF80500C)),
      _ => (const Color(0xFFE5DEFF), const Color(0xFF5037A3)),
    };
    return Material(
      color: Colors.white,
      shape: directoryRowShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: route.isEmpty ? _openAccount : () => context.push(route),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 112),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(9),
                        child: Icon(icon, size: 20, color: ink),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: directoryMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    color: directoryInk,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _identity(Map<String, dynamic> provider) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final media = provider['media'] as Map?;
    final name = '${provider['businessName'] ?? 'Your business'}';
    final cover = media?['coverUrl'] as String?;
    final avatar = media?['avatarUrl'] as String?;
    Widget editPhoto(
      String field,
      String label,
      String folder, {
      bool iconOnly = false,
    }) => MediaUploadButton(
      folder: folder,
      video: false,
      label: label,
      iconOnly: iconOnly,
      onUploaded: (url) => _savePhoto(field, url),
    );
    return Material(
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(commerceRadius(commerceStyle(ref))),
      child: Stack(
        children: [
          Positioned.fill(
            child: cover?.isNotEmpty == true
                ? CommerceImage(cover)
                : ColoredBox(
                    color: Color.lerp(
                      const Color(0xFF0B2046),
                      colors.primary,
                      .3,
                    )!,
                  ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xD8040B1A)],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _savingPhoto
                      ? const LinearProgressIndicator()
                      : Material(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(22),
                          child: editPhoto(
                            'coverUrl',
                            'Change cover',
                            'provider-cover',
                          ),
                        ),
                ),
                const SizedBox(height: 64),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox.square(
                      dimension: 84,
                      child: Stack(
                        children: [
                          DecoratedBox(
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: SizedBox.square(
                                dimension: 76,
                                child: ClipOval(
                                  child: avatar?.isNotEmpty == true
                                      ? CommerceImage(avatar)
                                      : ColoredBox(
                                          color: const Color(0xFF0B2046),
                                          child: Center(
                                            child: Text(
                                              name.trim().isEmpty
                                                  ? 'G'
                                                  : name
                                                        .trim()
                                                        .characters
                                                        .first
                                                        .toUpperCase(),
                                              style: const TextStyle(
                                                color: Color(0xFFFACC15),
                                                fontSize: 30,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                          if (!_savingPhoto)
                            PositionedDirectional(
                              bottom: 0,
                              end: 0,
                              child: editPhoto(
                                'avatarUrl',
                                'Change profile photo',
                                'provider-avatar',
                                iconOnly: true,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (provider['id'] case final String id)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFFACC15),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => context.push('/provider/$id'),
                              child: const Text(
                                'View public profile',
                                textAlign: TextAlign.start,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
