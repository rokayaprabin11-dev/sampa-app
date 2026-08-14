import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sampada/core/network/api_client.dart';
import 'package:sampada/core/network/api_endpoints.dart';
import 'package:sampada/core/services/device_id.dart';
import 'package:sampada/core/services/location_service.dart';
import 'package:sampada/data/repositories/geofence_repository_impl.dart';
import 'package:sampada/data/repositories/i_geofence_repository.dart';

/// Orchestrates the client half of the nearby-notification system:
///   1. fetch the nearest heritage regions from the backend,
///   2. register them as OS-native geofences (battery-cheap; fire even when the
///      app is backgrounded/killed),
///   3. on region ENTER, post a validated location fix so the server does the
///      authoritative check + dedup + push,
///   4. report the visit into the analytics funnel.
///
/// The server is the source of truth for whether/what to notify — the client
/// only supplies trustworthy fixes (accuracy + mock flag) and the entry signal.
class NearbyService {
  NearbyService({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;
  final IGeofenceRepository _geo = GeofenceRepositoryImpl();

  StreamSubscription<GeofenceEvent>? _sub;
  bool _started = false;
  DateTime? _lastRefresh;

  // Regions currently registered with the OS, so `stop()` can hand them all
  // back — cancelling the Dart subscription alone would leave the native
  // geofences armed and burning battery.
  final Set<String> _registered = {};

  bool get isRunning => _started;

  // iOS caps native regions at 20; register only the nearest.
  static const int _maxRegions = 20;
  static const double _regionRadiusKm = 10;

  Future<void> start() async {
    debugPrint('NearbyService: start() requested');
    if (_started) {
      debugPrint('NearbyService: already started, ignoring start()');
      return;
    }
    final ok = await _ensurePermission();
    debugPrint('NearbyService: permission check -> $ok');
    if (!ok) return;
    _started = true;
    _sub = _geo.geofenceEvents().listen(_onGeofence);
    debugPrint('NearbyService: listening to geofence events');
    await refreshRegions();
    debugPrint('NearbyService: refreshRegions completed, registered=${_registered.length}');
  }

  /// Tears down the client half entirely: no listener, no native regions. This
  /// is what the "Nearby Site Alerts" switch turns off.
  Future<void> stop() async {
    debugPrint('NearbyService: stop() requested');
    await _sub?.cancel();
    _sub = null;
    for (final id in _registered) {
      debugPrint('NearbyService: removing registered region $id');
      await _geo.removeGeofence(id);
    }
    debugPrint('NearbyService: stopped, ${_registered.length} regions removed');
    _registered.clear();
    _lastRefresh = null;
    _started = false;
  }

  Future<void> dispose() => stop();

  Future<bool> _ensurePermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      return perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// Coarse fix for region selection (10 km radius): reuse the shared
  /// accuracy-gated cache when fresh, else fall back to one raw fix.
  Future<Position?> _fix() async {
    final svc = LocationService();
    return await svc.getAccurateFix(timeout: const Duration(seconds: 5)) ??
        await svc.getCurrentPosition();
  }

  /// Pull the nearest regions and (re)register them. Throttled to once/2 min so
  /// repeated calls (app resume, entry events) don't hammer the endpoint.
  Future<void> refreshRegions() async {
    final now = DateTime.now();
    if (_lastRefresh != null && now.difference(_lastRefresh!).inSeconds < 120) {
      return;
    }
    final pos = await _fix();
    if (pos == null) return;
    _lastRefresh = now;

    try {
      final data = await _apiClient.get(
        ApiEndpoints.locationGeofences,
        queryParameters: {
          'lat': pos.latitude,
          'lng': pos.longitude,
          'radius_km': _regionRadiusKm,
        },
      );
      final list = (data is Map ? data['results'] : data) as List? ?? [];
      for (final r in list.take(_maxRegions)) {
        if (r is! Map) continue;
        final lat = (r['lat'] as num?)?.toDouble();
        final lng = (r['lng'] as num?)?.toDouble();
        final slug = r['slug'] as String?;
        final radius = (r['geofence_radius_m'] as num?)?.toDouble() ?? 100;
        if (lat == null || lng == null || slug == null) continue;
        await _geo.addGeofence(
          id: slug, latitude: lat, longitude: lng, radiusMetres: radius);
        _registered.add(slug);
      }
    } catch (e) {
      debugPrint('NearbyService.refreshRegions failed: $e');
    }
  }

  Future<void> _onGeofence(GeofenceEvent e) async {
    debugPrint('NearbyService: geofence event -> id=${e.geofenceId} type=${e.type}');
    if (e.type != GeofenceEventType.enter) return;
    // Server decides whether to notify (cooldown/prefs/ranking) from the fix.
    await _postLocation();
    await reportEvent('heritage_visited', siteSlug: e.geofenceId);
  }

  Future<void> _postLocation() async {
    // Accuracy-gated + Kalman-smoothed fix — reject a poor/jittery reading and
    // wait for a good one rather than fire a false "you are near".
    final pos = await LocationService().getAccurateFix(maxAccuracyM: 30);
    if (pos == null) return;
    try {
      await _apiClient.post(ApiEndpoints.locationUpdate, data: {
        'lat': pos.latitude,
        'lng': pos.longitude,
        'accuracy_m': pos.accuracy,
        'is_mocked': pos.isMocked,
        'device_id': await DeviceId.get(),
      });
    } catch (e) {
      debugPrint('NearbyService.postLocation failed: $e');
    }
  }

  /// Report a funnel event (heritage_visited / notification_opened). Works for
  /// guests (device_id) and authed users (JWT header added by ApiClient).
  Future<void> reportEvent(String eventType, {String? siteSlug}) async {
    try {
      await _apiClient.post(ApiEndpoints.notificationEvents, data: {
        'event_type': eventType,
        'device_id': await DeviceId.get(),
        if (siteSlug != null) 'metadata': {'site_slug': siteSlug},
      });
    } catch (_) {/* analytics is best-effort */}
  }
}
