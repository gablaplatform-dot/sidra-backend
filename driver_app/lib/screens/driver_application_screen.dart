import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme.dart';
import '../services/api_client.dart';
import '../services/upload_service.dart';
import 'vehicle_model_picker.dart';

class DriverApplicationScreen extends StatefulWidget {
  final ApiClient api;
  final VoidCallback onSubmitted;
  final VoidCallback onLogout;
  const DriverApplicationScreen({super.key, required this.api, required this.onSubmitted, required this.onLogout});

  @override
  State<DriverApplicationScreen> createState() => _DriverApplicationScreenState();
}

class _DriverApplicationScreenState extends State<DriverApplicationScreen> {
  static const _vehicleType = 'car';
  final _nameCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  File? _photo;
  File? _selfie;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadName();
  }

  Future<void> _loadName() async {
    try {
      final me = await widget.api.request('/auth/me') as Map<String, dynamic>;
      if (mounted) _nameCtrl.text = me['name'] as String? ?? '';
    } catch (_) {
      // Non-fatal - the field just starts blank and the driver types it in.
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 80, maxWidth: 1600);
      if (picked != null) {
        setState(() => _photo = File(picked.path));
      }
    } catch (e) {
      // image_picker can throw (camera permission denied, another picker already open, etc)
      // instead of just returning null - without this, that failure was silent: the field stayed
      // empty with no explanation, which looked like "the app ignored the photo I just took".
      if (mounted) setState(() => _error = 'Could not open the camera/gallery. Please try again.');
    }
  }

  Future<void> _pickSelfie() async {
    try {
      final picker = ImagePicker();
      // Front camera only - never the gallery, so this is always an actual selfie taken now.
      final picked = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 85,
        maxWidth: 1200,
      );
      if (picked != null) {
        setState(() => _selfie = File(picked.path));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not open the camera. Please check camera permission and try again.');
    }
  }

  Future<void> _pickModel() async {
    final picked = await pickVehicleModel(context, widget.api, initial: _modelCtrl.text);
    if (picked != null) setState(() => _modelCtrl.text = picked);
  }

  void _showPhotoOptions() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take a photo'),
              onTap: () {
                Navigator.pop(ctx);
                _pickPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(ctx);
                _pickPhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Enter your full name.');
      return;
    }
    if (_selfie == null) {
      setState(() => _error = 'Take a selfie for your driver profile photo.');
      return;
    }
    if (_photo == null) {
      setState(() => _error = 'Add a photo of your permit or license.');
      return;
    }
    if (_plateCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Enter your vehicle\'s number plate.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final licensePhotoUrl = await UploadService(widget.api).uploadFile(_photo!);
      final selfieUrl = await UploadService(widget.api).uploadFile(_selfie!, folder: 'driver-selfies');
      final result = await widget.api.request(
        '/rides/drivers/register',
        method: 'POST',
        body: {
          'vehicleType': _vehicleType,
          'vehicleModel': _modelCtrl.text.trim().isEmpty ? null : _modelCtrl.text.trim(),
          'licensePlate': _plateCtrl.text.trim(),
          'licensePhotoUrl': licensePhotoUrl,
          'contact': {
            if (_phoneCtrl.text.trim().isNotEmpty) 'phone': _phoneCtrl.text.trim(),
          },
        },
      ) as Map<String, dynamic>;
      // The account's role just flipped from "user" to "driver" server-side - swap in the fresh
      // token the backend hands back, or the very next request (checking driver status) would
      // get rejected by every driver-only endpoint for still carrying the old role.
      final newToken = result['accessToken'] as String?;
      if (newToken != null) {
        await widget.api.session.updateToken(newToken);
      }
      await widget.api.request(
        '/auth/me',
        method: 'PATCH',
        body: {'name': _nameCtrl.text.trim(), 'avatarUrl': selfieUrl},
      );
      widget.onSubmitted();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Become a driver'),
        actions: [IconButton(onPressed: widget.onLogout, icon: const Icon(Icons.logout))],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: BoxDecoration(
                color: GablaColors.navy,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Row(
                children: [
                  Icon(Icons.directions_car_filled_rounded, color: GablaColors.gold, size: 26),
                  SizedBox(width: 12),
                  Text('Driving a car for Gabla Ride', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
                ],
              ),
            ),
            const SizedBox(height: 22),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: GablaColors.dangerBg, borderRadius: BorderRadius.circular(10)),
                child: Text(_error!, style: const TextStyle(color: GablaColors.danger, fontSize: 13)),
              ),
              const SizedBox(height: 16),
            ],
            Center(
              child: GestureDetector(
                onTap: _pickSelfie,
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: Colors.white,
                      foregroundImage: _selfie != null ? FileImage(_selfie!) : null,
                      child: _selfie == null
                          ? const Icon(Icons.person_outline, size: 44, color: GablaColors.textMuted)
                          : null,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(color: GablaColors.navy, shape: BoxShape.circle),
                        child: const Icon(Icons.camera_alt, color: Colors.white, size: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                _selfie == null ? 'Take a selfie for your driver profile' : 'Tap to retake',
                style: const TextStyle(color: GablaColors.textMuted, fontSize: 12),
              ),
            ),
            const SizedBox(height: 20),
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Full name')),
            const SizedBox(height: 14),
            TextField(
              controller: _modelCtrl,
              readOnly: true,
              onTap: _pickModel,
              decoration: const InputDecoration(
                labelText: 'Vehicle model (optional)',
                hintText: 'Tap to search or add yours',
                suffixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 14),
            TextField(controller: _plateCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Number plate', hintText: 'e.g. UBG 214K')),
            const SizedBox(height: 14),
            TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Contact phone (optional)')),
            const SizedBox(height: 22),
            const Text('Permit / license photo', style: TextStyle(fontWeight: FontWeight.w800, color: GablaColors.navy)),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: _showPhotoOptions,
              child: Container(
                height: 180,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: GablaColors.border),
                ),
                child: _photo == null
                    ? const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo_outlined, color: GablaColors.textMuted, size: 30),
                          SizedBox(height: 8),
                          Text('Tap to add a photo', style: TextStyle(color: GablaColors.textMuted)),
                        ],
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.file(_photo!, fit: BoxFit.cover, width: double.infinity, height: double.infinity),
                      ),
              ),
            ),
            const SizedBox(height: 28),
            ElevatedButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : const Text('Submit application'),
            ),
          ],
        ),
      ),
    );
  }
}
