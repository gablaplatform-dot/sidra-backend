import 'dart:async';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import '../../features/nearby/presentation/nearby_map.dart';
import '../../features/ride/domain/nearby_driver.dart';
import '../../features/ride/domain/ride_location.dart';
import 'google_location_service.dart';
import 'google_route_map.dart';
import 'map_mode.dart';

/// Injectable only at the platform-view boundary; production always uses Google.
final journeyNativeMapProvider = Provider<Widget Function(gm.GoogleMap)>(
  (ref) =>
      (map) => map,
);

class JourneyMap extends ConsumerStatefulWidget {
  const JourneyMap({
    super.key,
    this.pickup,
    this.dropoff,
    this.driver,
    this.polyline,
    this.bottomPadding = 300,
    this.onTap,
    this.nearbyDrivers = const [],
    this.onNearbyDriverTap,
  });
  final RideLocation? pickup, dropoff, driver;
  final String? polyline;
  final double bottomPadding;
  final ValueChanged<gm.LatLng>? onTap;
  /// Drivers the rider can browse and pick from (the choosing screen's
  /// "available around you" view) - distinct from [driver], which is the one
  /// already-assigned driver shown once a trip is confirmed/live.
  final List<NearbyDriver> nearbyDrivers;
  final ValueChanged<String>? onNearbyDriverTap;
  @override
  ConsumerState<JourneyMap> createState() => _JourneyMapState();
}

class _JourneyMapState extends ConsumerState<JourneyMap> {
  gm.GoogleMapController? _controller;
  List<gm.LatLng> _route = [];
  int _revision = 0;
  String? _notice;
  final Map<String, gm.BitmapDescriptor> _avatarIcons = {};
  @override
  void initState() {
    super.initState();
    _route = decodeGooglePolyline(widget.polyline ?? '');
    Future.microtask(_loadRoute);
    _loadAvatarIcons(widget.nearbyDrivers);
  }

  @override
  void didUpdateWidget(covariant JourneyMap old) {
    super.didUpdateWidget(old);
    if (old.pickup != widget.pickup ||
        old.dropoff != widget.dropoff ||
        old.polyline != widget.polyline) {
      _loadRoute();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
    }
    if (old.nearbyDrivers != widget.nearbyDrivers) {
      _loadAvatarIcons(widget.nearbyDrivers);
    }
  }

  Future<void> _loadAvatarIcons(List<NearbyDriver> drivers) async {
    for (final d in drivers) {
      final url = d.avatarUrl;
      if (url == null || _avatarIcons.containsKey(d.id)) continue;
      try {
        final response = await Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
          ),
        ).get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
        final bytes = response.data;
        if (bytes == null || bytes.isEmpty) continue;
        final icon = await _circularMarkerIcon(Uint8List.fromList(bytes));
        if (mounted) setState(() => _avatarIcons[d.id] = icon);
      } catch (_) {
        // Falls back to the default pin for this one driver - not worth
        // surfacing an error for a marker icon.
      }
    }
  }

  Future<gm.BitmapDescriptor> _circularMarkerIcon(
    Uint8List pngOrJpegBytes, {
    double size = 112,
  }) async {
    final codec = await ui.instantiateImageCodec(
      pngOrJpegBytes,
      targetWidth: size.toInt(),
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, size, size),
    );
    canvas.clipPath(Path()..addOval(Rect.fromLTWH(0, 0, size, size)));
    final srcSize = image.width.toDouble() < image.height.toDouble()
        ? image.width.toDouble()
        : image.height.toDouble();
    canvas.drawImageRect(
      image,
      Rect.fromCenter(
        center: Offset(image.width / 2, image.height / 2),
        width: srcSize,
        height: srcSize,
      ),
      Rect.fromLTWH(0, 0, size, size),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.drawCircle(
      Offset(size / 2, size / 2),
      size / 2 - 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.white,
    );
    final rendered = await recorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
    return gm.BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      width: 44,
      height: 44,
    );
  }

  Future<void> _loadRoute() async {
    final revision = ++_revision;
    final start = widget.pickup, end = widget.dropoff;
    final given = decodeGooglePolyline(widget.polyline ?? '');
    if (mounted)
      setState(() {
        _route = given;
        _notice = null;
      });
    if (start == null || end == null || given.isNotEmpty) return;
    try {
      final route = await ref
          .read(googleLocationServiceProvider)
          .route(start, end);
      if (mounted && revision == _revision)
        setState(() => _route = decodeGooglePolyline(route.polyline));
    } catch (_) {
      if (mounted && revision == _revision)
        setState(
          () => _notice = 'Road preview unavailable. Your locations are saved.',
        );
    }
  }

  void _fit() {
    final c = _controller, a = widget.pickup, b = widget.dropoff;
    if (c == null) return;
    gm.CameraUpdate? update;
    if (a != null &&
        b != null &&
        (a.lat - b.lat).abs() + (a.lng - b.lng).abs() > .00001) {
      update = gm.CameraUpdate.newLatLngBounds(
        gm.LatLngBounds(
          southwest: gm.LatLng(
            a.lat < b.lat ? a.lat : b.lat,
            a.lng < b.lng ? a.lng : b.lng,
          ),
          northeast: gm.LatLng(
            a.lat > b.lat ? a.lat : b.lat,
            a.lng > b.lng ? a.lng : b.lng,
          ),
        ),
        50,
      );
    } else if (a != null) {
      update = gm.CameraUpdate.newLatLngZoom(gm.LatLng(a.lat, a.lng), 15);
    }
    if (update != null) {
      final future = MediaQuery.disableAnimationsOf(context)
          ? c.moveCamera(update)
          : c.animateCamera(update);
      unawaited(future.catchError((_) {}));
    }
  }

  @override
  void dispose() {
    _revision++;
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(googleMapsConfiguredProvider);
    if (configured.isLoading)
      return const ColoredBox(
        color: Color(0xff172c35),
        child: Center(child: CircularProgressIndicator()),
      );
    if (configured.valueOrNull != true)
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Google Maps could not initialize. Reopen this screen to retry.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    final markers = <String, RideLocation>{
      if (widget.pickup != null) 'Pickup': widget.pickup!,
      if (widget.dropoff != null) 'Destination': widget.dropoff!,
      if (widget.driver != null) 'Driver': widget.driver!,
    };
    final map = gm.GoogleMap(
      initialCameraPosition: gm.CameraPosition(
        target: gm.LatLng(
          widget.pickup?.lat ?? .3476,
          widget.pickup?.lng ?? 32.5825,
        ),
        zoom: widget.pickup == null ? 12 : 15,
      ),
      mapType: ref.watch(mapModeProvider),
      padding: EdgeInsets.only(
        top: 100,
        bottom: widget.bottomPadding.clamp(
          0,
          MediaQuery.sizeOf(context).height * .78,
        ),
      ),
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      myLocationButtonEnabled: false,
      compassEnabled: true,
      onTap: widget.onTap,
      gestureRecognizers: {
        Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
      },
      onMapCreated: (c) {
        _controller = c;
        _fit();
      },
      markers: {
        for (final e in markers.entries)
          gm.Marker(
            markerId: gm.MarkerId(e.key),
            position: gm.LatLng(e.value.lat, e.value.lng),
            infoWindow: gm.InfoWindow(title: e.key, snippet: e.value.address),
            icon: gm.BitmapDescriptor.defaultMarkerWithHue(
              e.key == 'Driver'
                  ? gm.BitmapDescriptor.hueAzure
                  : e.key == 'Pickup'
                  ? gm.BitmapDescriptor.hueGreen
                  : gm.BitmapDescriptor.hueOrange,
            ),
          ),
        for (final d in widget.nearbyDrivers)
          gm.Marker(
            markerId: gm.MarkerId('nearby-${d.id}'),
            position: gm.LatLng(d.lat, d.lng),
            infoWindow: gm.InfoWindow(
              title: d.name ?? 'Driver',
              snippet: d.vehicleModel,
            ),
            // A distinctly different hue from the "Driver" marker above
            // (hueAzure, your already-matched driver) - this one is still
            // just a pick from the list, never "already selected", whether
            // or not its photo finished loading.
            icon:
                _avatarIcons[d.id] ??
                gm.BitmapDescriptor.defaultMarkerWithHue(
                  gm.BitmapDescriptor.hueViolet,
                ),
            onTap: widget.onNearbyDriverTap == null
                ? null
                : () => widget.onNearbyDriverTap!(d.id),
          ),
      },
      polylines: {
        if (_route.isNotEmpty)
          gm.Polyline(
            polylineId: const gm.PolylineId('journey'),
            points: _route,
            color: const Color(0xff62e5fb),
            width: 6,
          ),
      },
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ref.watch(journeyNativeMapProvider)(map),
        if (_notice != null)
          Positioned(
            top: 110,
            left: 20,
            right: 20,
            child: IgnorePointer(
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_notice!, style: const TextStyle(fontSize: 11)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
