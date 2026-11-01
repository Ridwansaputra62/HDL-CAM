import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';

class LocationInfo {
  final double latitude;
  final double longitude;
  final String address;
  final String city;
  final bool isAccurate;

  LocationInfo({
    required this.latitude,
    required this.longitude,
    required this.address,
    required this.city,
    this.isAccurate = true,
  });

  String get fullLocationString {
    if (address.isNotEmpty) {
      return '$address ($latitude, $longitude)';
    }
    return '$latitude, $longitude';
  }
}

class LocationService {
  /// Returns in-memory cached location instantly (0ms) so camera screen never waits or spins.
  static LocationInfo getCachedLocation() {
    return LocationInfo(
      latitude: AppSettingsService.cachedLat,
      longitude: AppSettingsService.cachedLng,
      address: AppSettingsService.cachedAddress,
      city: AppSettingsService.cachedCity,
      isAccurate: true,
    );
  }

  /// Fetches fresh current location with multi-stage fallback and strict timeouts.
  static Future<LocationInfo> getCurrentLocation() async {
    try {
      bool serviceEnabled = false;
      try {
        serviceEnabled = await Geolocator.isLocationServiceEnabled().timeout(const Duration(seconds: 2));
      } catch (_) {}

      if (!serviceEnabled) {
        return getCachedLocation();
      }

      LocationPermission permission = LocationPermission.denied;
      try {
        permission = await Geolocator.checkPermission().timeout(const Duration(seconds: 2));
      } catch (_) {}

      if (permission == LocationPermission.denied) {
        try {
          permission = await Geolocator.requestPermission().timeout(const Duration(seconds: 4));
        } catch (_) {}
      }

      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return getCachedLocation();
      }

      Position? position;
      // 1. Ambil last known position secara instan (0-1 detik)
      try {
        position = await Geolocator.getLastKnownPosition().timeout(const Duration(seconds: 2));
      } catch (_) {}

      // 2. Jika belum ada last known, fetch dengan low accuracy (Network / Cell Tower / Wi-Fi)
      // Jauh lebih cepat dari high accuracy GPS yang butuh 10+ detik untuk cold start
      if (position == null) {
        try {
          position = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.low,
            timeLimit: const Duration(seconds: 3),
          );
        } catch (_) {}
      }

      // 3. Fallback jika masih null
      if (position == null) {
        try {
          position = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.medium,
            timeLimit: const Duration(seconds: 3),
          );
        } catch (_) {}
      }

      if (position == null) {
        return getCachedLocation();
      }

      String address = '';
      String city = '';

      // Geocoding Tahap 1: Gunakan geocoder native sistem (timeout 3 detik)
      try {
        final List<Placemark> placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        ).timeout(const Duration(seconds: 3));

        if (placemarks.isNotEmpty) {
          final Placemark place = placemarks.first;
          final List<String> parts = [];
          if (place.street != null && place.street!.isNotEmpty) parts.add(place.street!);
          if (place.subLocality != null && place.subLocality!.isNotEmpty && place.subLocality != place.street) {
            parts.add(place.subLocality!);
          }
          if (place.locality != null && place.locality!.isNotEmpty) {
            parts.add(place.locality!);
            city = place.locality!;
          }
          if (place.subAdministrativeArea != null && place.subAdministrativeArea!.isNotEmpty) {
            if (city.isEmpty) city = place.subAdministrativeArea!;
            parts.add(place.subAdministrativeArea!);
          }
          if (place.administrativeArea != null && place.administrativeArea!.isNotEmpty) {
            parts.add(place.administrativeArea!);
          }
          if (place.postalCode != null && place.postalCode!.isNotEmpty) {
            parts.add(place.postalCode!);
          }
          address = parts.join(', ');
        }
      } catch (e) {
        debugPrint('Native geocoding error or timeout: $e');
      }

      // Geocoding Tahap 2: Fallback reverse geocoding via HTTP jika native geocoder gagal/hang
      if (address.isEmpty) {
        try {
          final uri = Uri.parse(
            'https://nominatim.openstreetmap.org/reverse?format=json&lat=${position.latitude}&lon=${position.longitude}&zoom=18&addressdetails=1',
          );
          final client = HttpClient();
          client.connectionTimeout = const Duration(seconds: 3);
          final request = await client.getUrl(uri);
          request.headers.set('User-Agent', 'HDL-CAM/1.0');
          final response = await request.close().timeout(const Duration(seconds: 3));
          if (response.statusCode == 200) {
            final respBody = await response.transform(utf8.decoder).join();
            final Map<String, dynamic> json = jsonDecode(respBody);
            if (json['display_name'] != null) {
              address = json['display_name'] as String;
              final addr = json['address'];
              if (addr is Map) {
                city = addr['city'] ?? addr['town'] ?? addr['county'] ?? addr['state'] ?? '';
              }
            }
          }
          client.close();
        } catch (_) {}
      }

      // Jika alamat masih belum ter-resolve, pertahankan cached address atau format koordinat
      if (address.isEmpty) {
        if (AppSettingsService.cachedAddress.isNotEmpty) {
          address = AppSettingsService.cachedAddress;
          city = AppSettingsService.cachedCity;
        } else {
          address = 'Lat: ${position.latitude.toStringAsFixed(4)}, Long: ${position.longitude.toStringAsFixed(4)}';
        }
      }

      final info = LocationInfo(
        latitude: position.latitude,
        longitude: position.longitude,
        address: address,
        city: city.isNotEmpty ? city : 'Jakarta Pusat',
        isAccurate: true,
      );

      // Simpan ke cache instan agar pembukaan berikutnya langsung 0ms
      await AppSettingsService.saveCachedLocation(
        address: info.address,
        city: info.city,
        lat: info.latitude,
        lng: info.longitude,
      );

      return info;
    } catch (e) {
      debugPrint('Error getting current location: $e');
      return getCachedLocation();
    }
  }
}
