import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:dartz/dartz.dart';
import 'package:geofencing_api/geofencing_api.dart';
import 'package:sampada/data/repositories/i_geofence_repository.dart';
import 'package:sampada/core/network/geofence_failure.dart';

class GeofenceRepositoryImpl implements IGeofenceRepository {
  final _eventController = StreamController<GeofenceEvent>.broadcast();

  GeofenceRepositoryImpl() {
    debugPrint('GeofenceRepositoryImpl: constructor');
    Geofencing.instance.addGeofenceStatusChangedListener((region, status, location) async {
      final type = switch (status) {
        GeofenceStatus.enter => GeofenceEventType.enter,
        GeofenceStatus.exit => GeofenceEventType.exit,
        GeofenceStatus.dwell => GeofenceEventType.dwell,
      };
      _eventController.add(GeofenceEvent(region.id, type));
    });
  }

  @override
  Future<Either<GeofenceFailure, Unit>> addGeofence({
    required String id,
    required double latitude,
    required double longitude,
    required double radiusMetres,
  }) async {
    try {
      debugPrint('GeofenceRepositoryImpl.addGeofence: id=$id lat=$latitude lng=$longitude radius=$radiusMetres');
      final region = GeofenceCircularRegion(
        id: id,
        center: LatLng(latitude, longitude),
        radius: radiusMetres,
      );
      Geofencing.instance.addRegion(region);
      debugPrint('GeofenceRepositoryImpl: region added to plugin: $id');
      if (!Geofencing.instance.isRunningService) {
        debugPrint('GeofenceRepositoryImpl: geofencing service not running, starting');
        await Geofencing.instance.start();
        debugPrint('GeofenceRepositoryImpl: geofencing service start() returned');
      } else {
        debugPrint('GeofenceRepositoryImpl: geofencing service already running');
      }
      return right(unit);
    } catch (e) {
      return left(GeofenceFailure.setupFailed(e.toString()));
    }
  }

  @override
  Future<Either<GeofenceFailure, Unit>> removeGeofence(String id) async {
    try {
      debugPrint('GeofenceRepositoryImpl.removeGeofence: id=$id');
      Geofencing.instance.removeRegionById(id);
      debugPrint('GeofenceRepositoryImpl: region removed: $id');
      return right(unit);
    } catch (e) {
      return left(GeofenceFailure.setupFailed(e.toString()));
    }
  }

  @override
  Stream<GeofenceEvent> geofenceEvents() {
    return _eventController.stream;
  }
}







