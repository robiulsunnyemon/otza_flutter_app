import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import '../../../core/utils/geo_parse.dart';
import '../../../data/services/storage_service.dart';
import '../../sync_engine/controllers/sync_engine_controller.dart';

enum MapLayerFilter { all, myScans, africanMines }

class MapPin {
  final String id;
  final String name;
  final String formula;
  final int colorHex;
  final int conf;
  final double latitude;
  final double longitude;
  final double xRatio; // 0.0 to 1.0 (Projected relative map coordinate)
  final double yRatio; // 0.0 to 1.0
  final String elevation;
  final String date;
  final String locationName;
  final String? photoPath;
  final bool isUserDiscovery;

  const MapPin({
    required this.id,
    required this.name,
    required this.formula,
    required this.colorHex,
    required this.conf,
    required this.latitude,
    required this.longitude,
    required this.xRatio,
    required this.yRatio,
    required this.elevation,
    required this.date,
    required this.locationName,
    this.photoPath,
    this.isUserDiscovery = false,
  });
}

class GisMapController extends GetxController {
  final StorageService _storage = Get.find<StorageService>();

  final selectedPin = Rxn<MapPin>();
  final isDrawerOpen = true.obs;
  final isHeatmapActive = true.obs;
  final currentFilter = MapLayerFilter.all.obs;

  // Real device live GPS telemetry
  final userLat = 0.0.obs;
  final userLon = 0.0.obs;
  final userAltitude = '0m ASL'.obs;
  final userGpsFormatted = 'SEARCHING GPS...'.obs;

  // Dynamic Pins list
  final allPins = <MapPin>[].obs;

  List<MapPin> get filteredPins {
    switch (currentFilter.value) {
      case MapLayerFilter.myScans:
        return allPins.where((p) => p.isUserDiscovery).toList();
      case MapLayerFilter.africanMines:
        return allPins.where((p) => !p.isUserDiscovery).toList();
      case MapLayerFilter.all:
        return allPins;
    }
  }

  @override
  void onInit() {
    super.onInit();
    _initDeviceGps();
    loadAllMapPins();
    if (Get.isRegistered<SyncEngineController>()) {
      Get.find<SyncEngineController>().fetchCloudSpecimens();
    }
  }

  /// Initialize real device GPS location
  Future<void> _initDeviceGps() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
        );

        userLat.value = pos.latitude;
        userLon.value = pos.longitude;
        userAltitude.value = '${pos.altitude.round()}m ASL';

        final latDir = pos.latitude >= 0 ? 'N' : 'S';
        final lonDir = pos.longitude >= 0 ? 'E' : 'W';
        userGpsFormatted.value =
            '${pos.latitude.abs().toStringAsFixed(4)}°$latDir · ${pos.longitude.abs().toStringAsFixed(4)}°$lonDir';

        // Re-project pins relative to current position or regional focus
        loadAllMapPins();
      }
    } catch (e) {
      if (kDebugMode) {
        print('GPS location init error: $e');
      }
      userGpsFormatted.value = '-12.9783°S · 028.6234°E';
    }
  }

  /// Load real pins from user's storage discoveries exclusively
  void loadAllMapPins() {
    final List<MapPin> loaded = [];

    // 1. User's Scanned and Logged Discoveries from StorageService
    final userLogs = _storage.getDiscoveryLogs();
    for (int i = 0; i < userLogs.length; i++) {
      final log = userLogs[i];
      final name = log['name'] as String? ?? 'Mineral Specimen';
      final formula = log['formula'] as String? ?? '';
      final conf = (log['conf'] as num?)?.toInt() ?? 92;
      final date = log['date'] as String? ?? 'Today';
      final loc = log['loc'] as String? ?? 'Vein Discovery';
      final tag = log['tag'] as String? ?? '#SC-${100 + i}';

      final photos = log['photos'] as List<dynamic>?;
      final photoPath = (photos != null && photos.isNotEmpty) ? photos.first.toString() : null;

      final parsedLat = parseCoordinate(log['lat_decimal'] ?? log['lat']);
      final parsedLon = parseCoordinate(log['lon_decimal'] ?? log['lon']);
      if (parsedLat == null || parsedLon == null) {
        continue;
      }
      loaded.add(MapPin(
        id: tag,
        name: name,
        formula: formula,
        colorHex: _getMineralColorHex(name),
        conf: conf,
        latitude: parsedLat,
        longitude: parsedLon,
        xRatio: 0.5,
        yRatio: 0.5,
        elevation: log['altitude'] as String? ?? 'N/A',
        date: date,
        locationName: loc,
        photoPath: photoPath,
        isUserDiscovery: true,
      ));
    }

    allPins.assignAll(_projectPins(loaded));

    if (allPins.isNotEmpty) {
      if (selectedPin.value == null || !allPins.any((p) => p.id == selectedPin.value?.id)) {
        selectedPin.value = allPins.first;
      }
    } else {
      selectedPin.value = null;
    }
  }

  /// Calculate real distance in meters/km from current user location to selected pin
  String calculateDistanceTo(MapPin pin) {
    if (userLat.value == 0.0 || userLon.value == 0.0) {
      return 'GPS unavailable';
    }

    final double meters = Geolocator.distanceBetween(
      userLat.value,
      userLon.value,
      pin.latitude,
      pin.longitude,
    );

    if (meters < 1000) {
      return '${meters.round()}m';
    } else if (meters < 100000) {
      return '${(meters / 1000).toStringAsFixed(1)}km';
    } else {
      return '${(meters / 1000).round()}km';
    }
  }

  /// Calculate compass bearing angle from current user location to selected pin
  String calculateBearingTo(MapPin pin) {
    if (userLat.value == 0.0 || userLon.value == 0.0) {
      return '—';
    }

    final double dLon = (pin.longitude - userLon.value) * (pi / 180.0);
    final double lat1 = userLat.value * (pi / 180.0);
    final double lat2 = pin.latitude * (pi / 180.0);

    final double y = sin(dLon) * cos(lat2);
    final double x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
    final double radians = atan2(y, x);
    final double degrees = (radians * (180.0 / pi) + 360.0) % 360.0;
    final int deg = degrees.round();

    String dir = 'N';
    if (deg >= 23 && deg < 68) {
      dir = 'NE';
    } else if (deg >= 68 && deg < 113) {
      dir = 'E';
    } else if (deg >= 113 && deg < 158) {
      dir = 'SE';
    } else if (deg >= 158 && deg < 203) {
      dir = 'S';
    } else if (deg >= 203 && deg < 248) {
      dir = 'SW';
    } else if (deg >= 248 && deg < 293) {
      dir = 'W';
    } else if (deg >= 293 && deg < 338) {
      dir = 'NW';
    }

    return '$dir ${deg.toString().padLeft(3, '0')}°';
  }

  List<MapPin> _projectPins(List<MapPin> pins) {
    if (pins.isEmpty) return pins;

    var minLat = pins.first.latitude;
    var maxLat = pins.first.latitude;
    var minLon = pins.first.longitude;
    var maxLon = pins.first.longitude;
    for (final pin in pins) {
      minLat = min(minLat, pin.latitude);
      maxLat = max(maxLat, pin.latitude);
      minLon = min(minLon, pin.longitude);
      maxLon = max(maxLon, pin.longitude);
    }
    if (userLat.value != 0.0 && userLon.value != 0.0) {
      minLat = min(minLat, userLat.value);
      maxLat = max(maxLat, userLat.value);
      minLon = min(minLon, userLon.value);
      maxLon = max(maxLon, userLon.value);
    }

    final latSpan = (maxLat - minLat).abs() < 0.0001 ? 0.01 : (maxLat - minLat);
    final lonSpan = (maxLon - minLon).abs() < 0.0001 ? 0.01 : (maxLon - minLon);

    return pins.map((pin) {
      final x = 0.18 + ((pin.longitude - minLon) / lonSpan) * 0.64;
      final y = 0.78 - ((pin.latitude - minLat) / latSpan) * 0.56;
      return MapPin(
        id: pin.id,
        name: pin.name,
        formula: pin.formula,
        colorHex: pin.colorHex,
        conf: pin.conf,
        latitude: pin.latitude,
        longitude: pin.longitude,
        xRatio: x.clamp(0.15, 0.85),
        yRatio: y.clamp(0.20, 0.78),
        elevation: pin.elevation,
        date: pin.date,
        locationName: pin.locationName,
        photoPath: pin.photoPath,
        isUserDiscovery: pin.isUserDiscovery,
      );
    }).toList();
  }

  void selectPin(MapPin pin) {
    HapticFeedback.selectionClick();
    selectedPin.value = pin;
    isDrawerOpen.value = true;
  }

  void toggleDrawer() {
    isDrawerOpen.value = !isDrawerOpen.value;
  }

  void toggleHeatmap() {
    HapticFeedback.lightImpact();
    isHeatmapActive.value = !isHeatmapActive.value;
  }

  void setFilter(MapLayerFilter filter) {
    HapticFeedback.selectionClick();
    currentFilter.value = filter;
  }

  int _getMineralColorHex(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('malachite')) return 0xFF00C853;
    if (lower.contains('tanzanite') || lower.contains('azurite')) return 0xFF6366F1;
    if (lower.contains('gold') || lower.contains('pyrite') || lower.contains('coltan')) return 0xFFD4AF37;
    if (lower.contains('bornite') || lower.contains('copper')) return 0xFFFF9100;
    if (lower.contains('chrysocolla') || lower.contains('tourmaline') || lower.contains('quartz')) return 0xFF00E5FF;
    if (lower.contains('biotite') || lower.contains('emerald')) return 0xFF10B981;
    return 0xFFD4AF37;
  }
}
