import '../../features/education/education_browse.dart';
import '../../features/education/education_data.dart';
import '../../features/education/education_manage.dart';
import '../../features/professionals/professional_data.dart';
import '../../features/professionals/professional_discovery.dart';
import '../../features/professionals/professional_manage.dart';
import '../../features/professionals/professional_profile.dart';
import '../../features/guest_houses/domain/guest_house.dart';
import '../../features/guest_houses/presentation/guest_house_booking_screen.dart';
import '../../features/guest_houses/presentation/guest_house_browse_screen.dart';
import '../../features/guest_houses/presentation/guest_house_host_screen.dart';
import '../../features/renting/presentation/provider_rentals_screen.dart';
import '../theme/form_style.dart';
import '../widgets/recovery_notice.dart';
import '../../features/community/presentation/event_ticket_screens.dart';
import '../sharing/share_links.dart';
import '../../features/community/presentation/community_screens.dart';
import '../../features/community/presentation/community_editor_screen.dart';
import '../../features/workspace/presentation/workspace_screen.dart';
import '../../features/workspace/presentation/document_design_screen.dart';
import '../../features/shop/domain/product_navigation.dart';
import '../../features/settings/application/theme_controller.dart';
import '../theme/app_theme_style.dart';
import 'package:flutter/material.dart';
import '../../features/nearby/presentation/nearby_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../network/network_providers.dart';
import '../../features/auth/application/session_controller.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/coins/coin_wallet.dart';
import '../../features/auth/presentation/welcome_screen.dart';
import '../../features/bus/application/bus_providers.dart';
import '../../features/bus/presentation/bus_home_screen.dart';
import '../../features/bus/presentation/bus_onboarding_screen.dart';
import '../../features/bus/presentation/bus_operator_login_screen.dart';
import '../../features/bus/presentation/bus_operator_portal_screen.dart';
import '../../features/bus/presentation/bus_park_screen.dart';
import '../../features/bus/presentation/bus_parks_screen.dart';
import '../../features/bus/presentation/bus_search_screen.dart';
import '../../features/bus/presentation/bus_ticket_screen.dart';
import '../../features/bus/presentation/bus_tickets_screen.dart';
import '../../features/bus/presentation/bus_trip_screen.dart';
import '../../features/cart/presentation/cart_screen.dart';
import '../../features/cart/presentation/checkout_screen.dart';
import '../../features/categories/presentation/category_detail_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/orders/presentation/my_orders_screen.dart';
import '../../features/orders/presentation/provider_order_view_screen.dart';
import '../../features/profile/presentation/delete_account_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/provider/presentation/listing_form_screen.dart';
import '../../features/provider/presentation/provider_detail_screen.dart';
import '../../features/provider/presentation/provider_onboarding_screen.dart';
import '../../features/ride/presentation/payment_methods_screen.dart';
import '../../features/ride/presentation/ride_about_screen.dart';
import '../../features/ride/presentation/ride_history_screen.dart';
import '../../features/ride/presentation/ride_profile_screen.dart';
import '../../features/ride/presentation/ride_screen.dart';
import '../../features/ride/presentation/saved_locations_screen.dart';
import '../../features/search/presentation/search_results_screen.dart';
import '../../features/settings/presentation/appearance_screen.dart';
import '../../features/renting/presentation/renting_home_screen.dart';
import '../../features/renting/presentation/renting_map_screen.dart';
import '../../features/services/presentation/services_screen.dart';
import '../../features/venues/venue_bookings.dart';
import '../../features/venues/venue_browse.dart';
import '../../features/venues/venue_data.dart';
import '../../features/venues/venue_detail.dart';
import '../../features/venues/venue_host.dart';
import '../../features/videoFeed/presentation/video_feed_screen.dart';
import '../../features/videoFeed/presentation/video_detail_screen.dart';
import '../../features/shop/presentation/product_detail_screen.dart';
import '../../features/shop/presentation/shop_categories_screen.dart';
import '../../features/shop/presentation/shop_collection_screen.dart';
import '../../features/shop/presentation/shop_screen.dart';

/// Pages that only make sense signed in - mirrors `SIGNED_IN_ONLY` in
/// `public_app/src/App.jsx`. Anything under these paths bounces to
/// `/login?next=<path>` when there is no session.
const _signedInOnly = [
  '/profile',
  '$stayRoot/bookings',
  '$venueRoot/bookings',
  '/orders',
  '/welcome',
  '/events/tickets',
  '/ride/profile',
];

/// Path prefix -> the admin "Module Control" flag that gates it (see
/// `GET /settings/modules`, mirrored by `public_app/src/lib/modules.js`).
/// A disabled module bounces to `/home` instead of opening.
const _modulePrefixes = {
  '/shop': 'shop',
  '/services': 'services',
  '/bus': 'bus',
  '/ride': 'ride',
  '/jobs': 'jobs',
  '/events': 'events',
};

/// Rebuilds the router (and so re-evaluates `redirect`) whenever sign-in
/// state flips, same effect as the web app's `SessionGuard` listening for
/// `gabla-session-expired`.
final appRouterProvider = Provider<GoRouter>((ref) {
  final authChange = ValueNotifier(ref.read(isSignedInProvider));
  ref.listen(isSignedInProvider, (_, value) => authChange.value = value);
  ref.onDispose(authChange.dispose);

  // Defaults to everything on so nothing is blocked before the fetch resolves (or if it fails) -
  // a missed admin toggle staying reachable for a moment is harmless; wrongly blocking one isn't.
  final modulesChange = ValueNotifier<Map<String, bool>>(
    const {
      'shop': true,
      'services': true,
      'bus': true,
      'ride': true,
      'jobs': true,
      'events': true,
    },
  );
  ref.onDispose(modulesChange.dispose);
  ref
      .read(apiClientProvider)
      .get<Map<String, dynamic>>('/settings/modules')
      .then((flags) {
        modulesChange.value = {
          ...modulesChange.value,
          ...flags.map((key, value) => MapEntry(key, value == true)),
        };
      })
      .catchError((_) {});

  return GoRouter(
    initialLocation: '/home',
    refreshListenable: Listenable.merge([authChange, modulesChange]),
    redirect: (context, state) {
      final path = state.uri.path;
      final needsAuth = _signedInOnly.any(
        (p) => path == p || path.startsWith('$p/'),
      );
      if (needsAuth && !authChange.value) {
        return Uri(path: '/login', queryParameters: {'next': path}).toString();
      }
      final disabledModule = _modulePrefixes.entries.firstWhere(
        (e) =>
            (path == e.key || path.startsWith('${e.key}/')) &&
            modulesChange.value[e.value] == false,
        orElse: () => const MapEntry('', ''),
      );
      if (disabledModule.key.isNotEmpty) return '/home';
      return null;
    },
    routes: [
      GoRoute(
        path: '/share/:type/:id',
        redirect: (context, state) => sharedDestination(state.uri) ?? '/home',
      ),
      for (final kind in ['jobs', 'events']) ...[
        GoRoute(
          path: '/$kind',
          builder: (c, s) => CommunityHubScreen(kind: kind),
        ),
        GoRoute(
          path: '/$kind/mine',
          builder: (c, s) => CommunityHubScreen(
            kind: kind,
            scope: 'mine',
            showWorkers:
                kind == 'jobs' && s.uri.queryParameters['view'] == 'workers',
          ),
        ),
        GoRoute(
          path: '/$kind/saved',
          builder: (c, s) => CommunityHubScreen(
            kind: kind,
            scope: 'saved',
            showWorkers:
                kind == 'jobs' && s.uri.queryParameters['view'] == 'workers',
          ),
        ),
        GoRoute(
          path: '/$kind/new',
          builder: (c, s) => GablaFormSurface(child: CommunityEditorScreen(
            kind: kind,
            workerPost:
                kind == 'jobs' &&
                s.uri.queryParameters['type'] == 'seeking_work',
          )),
        ),
        GoRoute(
          path: '/$kind/edit/:id',
          builder: (c, s) => GablaFormSurface(child: CommunityEditorScreen(kind: kind, id: s.pathParameters['id']!)),
        ),
        GoRoute(
          path: '/$kind/p/:id',
          builder: (c, s) =>
              CommunityDetailScreen(kind: kind, id: s.pathParameters['id']!),
        ),
      ],
      GoRoute(
        path: '/events/tickets',
        builder: (c, s) => const EventTicketListScreen(),
      ),
      GoRoute(
        path: '/events/tickets/:id',
        builder: (c, s) => EventTicketOrderScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/events/p/:id/buy',
        redirect: (c, s) => ref.read(isSignedInProvider)
            ? null
            : '/login?next=${Uri.encodeComponent(s.uri.toString())}',
        builder: (c, s) => GablaFormSurface(child: EventTicketCheckout(
          eventId: s.pathParameters['id']!,
          price: int.tryParse(s.uri.queryParameters['price'] ?? '') ?? 0,
        )),
      ),
      GoRoute(
        path: '/events/p/:id/door',
        redirect: (c, s) => ref.read(isSignedInProvider)
            ? null
            : '/login?next=${Uri.encodeComponent(s.uri.toString())}',
        builder: (c, s) => GablaFormSurface(child: EventDoorScreen(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/jobs/applications',
        builder: (c, s) => const CommunityApplicationsScreen(),
      ),
      GoRoute(
        path: '/jobs/applicants/:id',
        builder: (c, s) =>
            CommunityApplicationsScreen(postId: s.pathParameters['id']),
      ),
      GoRoute(
        path: '/nearby',
        pageBuilder: (context, state) {
          final style = ref.read(themeControllerProvider).style;
          final reduced = MediaQuery.disableAnimationsOf(context);
          return CustomTransitionPage(
            key: state.pageKey,
            child: const NearbyScreen(),
            transitionDuration: Duration(milliseconds: reduced ? 0 : 480),
            reverseTransitionDuration: Duration(
              milliseconds: reduced ? 0 : 350,
            ),
            transitionsBuilder: (context, animation, secondary, child) {
              if (reduced) return child;
              final eased = CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              );
              return FadeTransition(
                opacity: eased,
                child: switch (style) {
                  AppThemeStyle.gabla => SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .13),
                      end: Offset.zero,
                    ).animate(eased),
                    child: child,
                  ),
                  AppThemeStyle.editorial => SlideTransition(
                    position: Tween(
                      begin: const Offset(.18, 0),
                      end: Offset.zero,
                    ).animate(eased),
                    child: child,
                  ),
                  AppThemeStyle.discover => ScaleTransition(
                    scale: Tween(begin: .93, end: 1.0).animate(eased),
                    child: child,
                  ),
                  AppThemeStyle.cinematic => ScaleTransition(
                    scale: Tween(begin: 1.04, end: 1.0).animate(eased),
                    child: child,
                  ),
                  AppThemeStyle.orbit => ClipOval(
                    clipper: _NearbyCircleClipper(eased.value),
                    child: child,
                  ),
                },
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/provider/onboarding',
        builder: (c, s) => GablaFormSurface(child: ProviderOnboardingScreen(token: s.uri.queryParameters['token'])),
      ),
      GoRoute(
        path: '/login',
        builder: (c, s) => LoginScreen(next: s.uri.queryParameters['next']),
      ),
      GoRoute(
        path: '/welcome',
        builder: (c, s) => GablaFormSurface(child: WelcomeScreen(next: s.uri.queryParameters['next'])),
      ),
      GoRoute(path: '/home', builder: (c, s) => const HomeScreen()),
      GoRoute(
        path: '/category/:categoryId',
        builder: (c, s) =>
            CategoryDetailScreen(categoryId: s.pathParameters['categoryId']!),
      ),
      GoRoute(
        path: '/provider/:providerId',
        builder: (c, s) => ProviderDetailScreen(
          providerId: s.pathParameters['providerId']!,
          parameters: s.uri.queryParameters,
        ),
      ),
      GoRoute(path: '/profile', builder: (c, s) => const ProfileScreen()),
      GoRoute(
        path: '/profile/inquiries',
        builder: (c, s) => const WorkspaceScreen(section: 'inquiries'),
      ),
      GoRoute(
        path: '/profile/document-design',
        builder: (c, s) => const DocumentDesignScreen(),
      ),
      GoRoute(
        path: '/profile/promotion-new',
        builder: (c, s) => GablaFormSurface(child: const PromotionCreateScreen()),
      ),
      GoRoute(
        path: coinWalletPath,
        builder: (c, s) => const CoinWalletScreen(),
      ),
      GoRoute(
        path: '/profile/products',
        builder: (c, s) => const WorkspaceScreen(section: 'products'),
      ),
      GoRoute(
        path: '/profile/services',
        builder: (c, s) => const ProviderServicesScreen(),
      ),
      GoRoute(
        path: educationManageRoot,
        builder: (_, _) => const EducationManageScreen(),
      ),
      GoRoute(
        path: '$educationManageRoot/:id',
        builder: (_, state) =>
            EducationManageDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: professionalManageRoot,
        builder: (context, state) => const ProfessionalManageScreen(),
      ),
      GoRoute(
        path: '$professionalManageRoot/:id',
        builder: (context, state) =>
            ManageProfessionalScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: venueHostRoot,
        builder: (context, state) => const VenueHostScreen(),
      ),
      GoRoute(
        path: '$venueHostRoot/bookings',
        builder: (context, state) => const VenueBookingsScreen(host: true),
      ),
      GoRoute(
        path: stayHostRoot,
        builder: (context, state) => const GuestHouseHostScreen(),
      ),
      GoRoute(
        path: '$stayHostRoot/bookings',
        builder: (context, state) => const GuestHouseBookingsScreen(host: true),
      ),
      GoRoute(
        path: '/profile/services/rentals',
        builder: (c, s) => const ProviderRentalsScreen(),
      ),
      GoRoute(
        path: '/profile/services/rentals/new',
        builder: (c, s) => const GablaFormSurface(
          child: ListingFormScreen(rentalOnly: true),
        ),
      ),
      GoRoute(
        path: '/profile/services/rentals/:listingId/edit',
        builder: (c, s) => GablaFormSurface(
          child: ListingFormScreen(
            rentalOnly: true,
            listingId: s.pathParameters['listingId'],
          ),
        ),
      ),
      GoRoute(
        path: '/profile/listings',
        builder: (c, s) => const WorkspaceScreen(section: 'listings'),
      ),
      GoRoute(
        path: '/profile/business',
        builder: (c, s) => const WorkspaceScreen(section: 'business'),
      ),
      GoRoute(
        path: '/profile/gallery',
        builder: (c, s) => const WorkspaceScreen(section: 'gallery'),
      ),
      GoRoute(
        path: '/profile/wallet',
        builder: (c, s) => const WorkspaceScreen(section: 'wallet'),
      ),
      GoRoute(
        path: '/profile/documents',
        builder: (c, s) => const WorkspaceScreen(section: 'documents'),
      ),
      GoRoute(
        path: '/profile/seller-orders',
        builder: (c, s) => const WorkspaceScreen(section: 'orders'),
      ),
      GoRoute(
        path: '/profile/categories',
        builder: (c, s) => const WorkspaceScreen(section: 'categories'),
      ),
      GoRoute(
        path: '/profile/analytics',
        builder: (c, s) => const WorkspaceScreen(section: 'analytics'),
      ),
      GoRoute(
        path: '/profile/ads',
        builder: (c, s) => const WorkspaceScreen(section: 'ads'),
      ),
      GoRoute(
        path: '/profile/saved',
        builder: (c, s) => const WorkspaceScreen(section: 'saved'),
      ),

      GoRoute(
        path: '/profile/orders/:orderId',
        builder: (c, s) =>
            ProviderOrderViewScreen(orderId: s.pathParameters['orderId']!),
      ),
      GoRoute(
        path: '/settings/appearance',
        builder: (c, s) => const AppearanceScreen(),
      ),
      GoRoute(
        path: '/account/delete',
        builder: (c, s) => const DeleteAccountScreen(),
      ),
      GoRoute(
        path: '/profile/listings/new',
        builder: (c, s) => GablaFormSurface(child: ListingFormScreen(
          initialType: switch (s.uri.queryParameters['type']) {
            'product' => 'product',
            'service' => 'service',
            _ => null,
          },
          initialCategoryId: s.uri.queryParameters['categoryId'],
        )),
      ),
      GoRoute(
        path: '/profile/listings/:listingId/edit',
        builder: (c, s) => GablaFormSurface(child: ListingFormScreen(listingId: s.pathParameters['listingId'], initialType: s.uri.queryParameters['type'] == 'product' ? 'product' : null)),
      ),
      GoRoute(
        path: '/search',
        builder: (c, s) =>
            SearchResultsScreen(initialQuery: s.uri.queryParameters['q']),
      ),
      GoRoute(path: '/cart', builder: (c, s) => const CartScreen()),
      GoRoute(
        path: '/checkout',
        builder: (c, s) => GablaFormSurface(child: CheckoutScreen(
          quickBuyId: s.uri.queryParameters['buy'],
          initialPaymentMethod: s.uri.queryParameters['payment'] == 'online'
              ? 'online'
              : 'cash',
        )),
      ),
      GoRoute(path: '/orders', builder: (c, s) => const MyOrdersScreen()),
      GoRoute(path: '/services', builder: (c, s) => const ServicesScreen()),
      GoRoute(
        path: educationRoot,
        builder: (_, _) => const EducationBrowseScreen(),
      ),
      GoRoute(
        path: '$educationRoot/institution/:id',
        builder: (_, state) =>
            EducationDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '$educationRoot/institution/:id/contact',
        redirect: (_, state) => ref.read(isSignedInProvider)
            ? null
            : Uri(
                path: '/login',
                queryParameters: {'next': state.uri.path},
              ).toString(),
        builder: (_, state) =>
            EducationContactScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: venueRoot,
        builder: (context, state) => const VenueBrowseScreen(),
      ),
      GoRoute(
        path: '$venueRoot/site/:id',
        builder: (context, state) => VenueDetailScreen(
          id: state.pathParameters['id']!,
          initialWindow: readVenueWindow(state.uri.queryParameters),
        ),
      ),
      GoRoute(
        path: '$venueRoot/site/:id/contact',
        redirect: (context, state) => ref.read(isSignedInProvider)
            ? null
            : Uri(
                path: '/login',
                queryParameters: {'next': state.uri.path},
              ).toString(),
        builder: (context, state) =>
            VenueContactScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '$venueRoot/bookings',
        builder: (context, state) => const VenueBookingsScreen(),
      ),
      GoRoute(
        path: professionalRoot,
        builder: (context, state) => const ProfessionalsScreen(),
      ),
      GoRoute(
        path: '$professionalRoot/directory',
        builder: (context, state) => ProfessionalDirectoryScreen(
          profession: state.uri.queryParameters['key'] ?? '',
          title: state.uri.queryParameters['name'] ?? 'Professionals',
        ),
      ),
      GoRoute(
        path: '$professionalRoot/profile/:id',
        builder: (context, state) => ProfessionalProfileScreen(
          id: state.pathParameters['id']!,
          serviceId: state.uri.queryParameters['service'],
        ),
      ),
      GoRoute(
        path: '$professionalRoot/profile/:id/contact',
        redirect: (context, state) => ref.read(isSignedInProvider)
            ? null
            : Uri(
                path: '/login',
                queryParameters: {'next': state.uri.path},
              ).toString(),
        builder: (context, state) =>
            ProfessionalContactScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: stayRoot,
        builder: (context, state) => const GuestHouseBrowseScreen(),
      ),
      GoRoute(
        path: '$stayRoot/bookings',
        builder: (context, state) => const GuestHouseBookingsScreen(),
      ),
      GoRoute(
        path: '$stayRoot/site/:id',
        builder: (context, state) =>
            GuestHouseDetailScreen(siteId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '$stayRoot/site/:id/book',
        redirect: (context, state) => ref.read(isSignedInProvider)
            ? null
            : Uri(path: '/login', queryParameters: {'next': state.uri.path}).toString(),
        builder: (context, state) =>
            GuestHouseBookingScreen(siteId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/services/renting',
        builder: (c, s) => const RentingMapScreen(),
      ),
      GoRoute(
        path: '/services/renting/list',
        builder: (c, s) => const RentingHomeScreen(),
      ),
      GoRoute(
        path: '/services/videos',
        builder: (c, s) => const VideoFeedScreen(),
      ),
      GoRoute(
        path: '/services/videos/:id',
        builder: (c, s) => VideoDetailScreen(videoId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/ride', builder: (c, s) => const RideScreen()),
      GoRoute(
        path: '/ride/profile',
        builder: (c, s) => const RideProfileScreen(),
      ),
      GoRoute(
        path: '/ride/profile/saved-locations',
        builder: (c, s) => const SavedLocationsScreen(),
      ),
      GoRoute(
        path: '/ride/profile/history',
        builder: (c, s) => const RideHistoryScreen(),
      ),
      GoRoute(
        path: '/ride/profile/payment-methods',
        builder: (c, s) => const PaymentMethodsScreen(),
      ),
      GoRoute(
        path: '/ride/profile/about',
        builder: (c, s) => const RideAboutScreen(),
      ),
      GoRoute(path: '/shop', builder: (c, s) => const ShopScreen()),
      GoRoute(
        path: '/shop/categories',
        builder: (c, s) => const ShopCategoriesScreen(),
      ),
      GoRoute(
        path: '/shop/new-arrivals',
        builder: (c, s) => ShopCollectionScreen(
          collection: 'new',
          parameters: s.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/shop/best-sellers',
        builder: (c, s) => ShopCollectionScreen(
          collection: 'bestsellers',
          parameters: s.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/shop/all',
        builder: (c, s) => ShopCollectionScreen(
          collection: 'all',
          parameters: s.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/shop/product/:listingId',
        builder: (c, s) {
          final navigation = s.extra is ProductNavigation
              ? s.extra as ProductNavigation
              : null;
          return ProductDetailScreen(
            listingId: s.pathParameters['listingId']!,
            heroTag: navigation?.heroTag,
            previewProduct: navigation?.product,
          );
        },
      ),
      GoRoute(
        path: '/shop/:categoryId',
        builder: (c, s) => ShopScreen(
          categoryId: s.pathParameters['categoryId'],
          parameters: s.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/provider/:providerId/catalog',
        builder: (c, s) => ProviderDetailScreen(
          providerId: s.pathParameters['providerId']!,
          parameters: s.uri.queryParameters,
        ),
      ),
      GoRoute(path: '/bus', builder: (c, s) => const BusHomeScreen()),
      GoRoute(
        path: '/bus/search',
        builder: (c, s) => BusSearchScreen(query: s.extra as BusSearchQuery?),
      ),
      GoRoute(path: '/bus/parks', builder: (c, s) => const BusParksScreen()),
      GoRoute(
        path: '/bus/parks/:slug',
        builder: (c, s) => BusParkScreen(slug: s.pathParameters['slug']!),
      ),
      GoRoute(
        path: '/bus/trip/:tripId',
        builder: (c, s) => GablaFormSurface(child: BusTripScreen(tripId: s.pathParameters['tripId']!)),
      ),
      GoRoute(
        path: '/bus/tickets',
        builder: (c, s) => const BusTicketsScreen(),
      ),
      GoRoute(
        path: '/bus/tickets/:ticketNumber',
        builder: (c, s) =>
            BusTicketScreen(ticketNumber: s.pathParameters['ticketNumber']!),
      ),
      GoRoute(
        path: '/bus/onboarding',
        builder: (c, s) => GablaFormSurface(child: BusOnboardingScreen(token: s.uri.queryParameters['token'])),
      ),
      GoRoute(
        path: '/bus/operator/login',
        builder: (c, s) => GablaFormSurface(child: const BusOperatorLoginScreen()),
      ),
      GoRoute(
        path: '/bus/operator',
        builder: (c, s) => const BusOperatorPortalScreen(),
      ),
      GoRoute(
        path: '/bus/operator/trips/:tripId',
        builder: (c, s) => BusOperatorPortalScreen(
          section: 'trips',
          tripId: s.pathParameters['tripId'],
        ),
      ),
      // The web app matches `/bus/operator/*` (any depth) for its portal SPA;
      // go_router routes are flat, so only depth-1 sub-paths are covered here.
      GoRoute(
        path: '/bus/operator/:section',
        builder: (c, s) => BusOperatorPortalScreen(
          section: s.pathParameters['section'] ?? 'dashboard',
        ),
      ),
      GoRoute(path: '/', redirect: (c, s) => '/home'),
    ],
    errorBuilder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Page unavailable')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: RecoveryNotice(
              title: 'This link couldn’t open',
              message: 'It may be out of date or incomplete. You can return to Home and keep browsing.',
              icon: Icons.link_off_rounded,
              actionLabel: 'Go to Home',
              onRetry: () => context.go('/home'),
            ),
          ),
        ),
      ),
    ),
  );
});

class _NearbyCircleClipper extends CustomClipper<Rect> {
  const _NearbyCircleClipper(this.progress);
  final double progress;
  @override
  Rect getClip(Size size) {
    final diameter = size.longestSide * 2 * progress;
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height * .3),
      width: diameter,
      height: diameter,
    );
  }

  @override
  bool shouldReclip(covariant _NearbyCircleClipper oldClipper) =>
      oldClipper.progress != progress;
}
