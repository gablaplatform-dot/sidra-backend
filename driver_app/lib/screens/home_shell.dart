import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme.dart';
import '../services/api_client.dart';
import '../services/upload_service.dart';
import 'dashboard_tab.dart';
import 'trips_history_tab.dart';
import 'wallet_tab.dart';
import 'profile_tab.dart';

class HomeShell extends StatefulWidget {
  final ApiClient api;
  final Map<String, dynamic> driver;
  final String? userName;
  final VoidCallback onLogout;
  final VoidCallback onRefresh;
  const HomeShell({
    super.key,
    required this.api,
    required this.driver,
    required this.userName,
    required this.onLogout,
    required this.onRefresh,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // Drivers approved before the profile-photo requirement existed have no avatar yet - nag
    // them to add one every time they open the app (instead of hard-blocking the whole app)
    // until they do.
    if (widget.driver['userAvatarUrl'] == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showMissingPhotoNag());
    }
  }

  Future<void> _showMissingPhotoNag() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add your profile photo'),
        content: const Text(
          "Riders see your photo when they're matched with you. Take a quick selfie to finish your driver profile.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _captureAndSaveSelfie();
            },
            child: const Text('Take selfie'),
          ),
        ],
      ),
    );
  }

  Future<void> _captureAndSaveSelfie() async {
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 85,
        maxWidth: 1200,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the camera. Please check camera permission and try again.')),
        );
      }
      return;
    }
    if (picked == null || !mounted) return;
    try {
      final url = await UploadService(widget.api).uploadFile(File(picked.path), folder: 'driver-selfies');
      await widget.api.request('/auth/me', method: 'PATCH', body: {'avatarUrl': url});
      widget.onRefresh();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      DashboardTab(api: widget.api, driver: widget.driver),
      TripsHistoryTab(api: widget.api),
      WalletTab(api: widget.api),
      ProfileTab(api: widget.api, driver: widget.driver, userName: widget.userName, onLogout: widget.onLogout),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        backgroundColor: Colors.white,
        indicatorColor: GablaColors.gold.withValues(alpha: 0.25),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map_rounded), label: 'Drive'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long_rounded), label: 'Trips'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet_rounded), label: 'Wallet'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Profile'),
        ],
      ),
    );
  }
}
