import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/services/locale_service.dart';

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
  static const String _defaultAddressId = AppSettingsService.defaultAddress;
  static const String _defaultAddressEn =
      'Jl. Kb. Kacang III No.10, RT.10, Kb. Kacang, Tanah Abang District, Central Jakarta City, Special Capital Region of Jakarta 10240';
  static const String _defaultAddressZh =
      '印度尼西亚雅加达首都特区中雅加达市丹那阿邦区 Kb. Kacang III 街 10 号 10240';

  static String defaultAddressFor(String langCode) {
    switch (langCode) {
      case 'zh':
        return _defaultAddressZh;
      case 'en':
        return _defaultAddressEn;
      case 'id':
      default:
        return _defaultAddressId;
    }
  }

  static String defaultCityFor(String langCode) {
    switch (langCode) {
      case 'zh':
        return '中雅加达';
      case 'en':
        return 'Central Jakarta';
      case 'id':
      default:
        return 'Jakarta Pusat';
    }
  }

  /// Translates/normalizes common Indonesian, English, and Mandarin administrative terms
  /// in an address string so the displayed address always matches [langCode] ('id', 'en', 'zh').
  static String localizeAddress(String rawAddress, String langCode) {
    final String trimmed = rawAddress.trim();
    if (trimmed.isEmpty) return defaultAddressFor(langCode);

    if (trimmed == _defaultAddressId ||
        trimmed == _defaultAddressEn ||
        trimmed == _defaultAddressZh) {
      return defaultAddressFor(langCode);
    }

    String result = trimmed;

    if (langCode == 'zh') {
      const Map<String, String> toZh = {
        'Daerah Khusus Ibukota Jakarta': '雅加达首都特区',
        'Special Capital Region of Jakarta': '雅加达首都特区',
        'DKI Jakarta': '雅加达首都特区',
        'Daerah Istimewa Yogyakarta': '日惹特区',
        'Special Region of Yogyakarta': '日惹特区',
        'DI Yogyakarta': '日惹特区',
        'Jakarta Pusat': '中雅加达',
        'Central Jakarta': '中雅加达',
        'Jakarta Selatan': '南雅加达',
        'South Jakarta': '南雅加达',
        'Jakarta Barat': '西雅加达',
        'West Jakarta': '西雅加达',
        'Jakarta Utara': '北雅加达',
        'North Jakarta': '北雅加达',
        'Jakarta Timur': '东雅加达',
        'East Jakarta': '东雅加达',
        'Jawa Barat': '西爪哇省',
        'West Java': '西爪哇省',
        'Jawa Tengah': '中爪哇省',
        'Central Java': '中爪哇省',
        'Jawa Timur': '东爪哇省',
        'East Java': '东爪哇省',
        'Sumatera Utara': '北苏门答腊省',
        'North Sumatra': '北苏门答腊省',
        'Sumatera Selatan': '南苏门答腊省',
        'South Sumatra': '南苏门答腊省',
        'Sumatera Barat': '西苏门答腊省',
        'West Sumatra': '西苏门答腊省',
        'Kalimantan Timur': '东加里曼丹省',
        'East Kalimantan': '东加里曼丹省',
        'Kalimantan Barat': '西加里曼丹省',
        'West Kalimantan': '西加里曼丹省',
        'Sulawesi Selatan': '南苏拉威西省',
        'South Sulawesi': '南苏拉威西省',
        'Banten': '万丹省',
        'Bali': '巴厘岛',
        'Surabaya': '泗水',
        'Bandung': '万隆',
        'Medan': '棉兰',
        'Semarang': '三宝垄',
        'Makassar': '望加锡',
        'Palembang': '巨港',
        'Denpasar': '登巴萨',
        'Tangerang': '唐格朗',
        'Bekasi': '勿加泗',
        'Depok': '德波',
        'Bogor': '茂物',
        'Batam': '巴淡岛',
        'Indonesia': '印度尼西亚',
      };
      toZh.forEach((k, v) {
        result = result.replaceAll(RegExp(RegExp.escape(k), caseSensitive: false), v);
      });

      result = result.replaceAllMapped(
        RegExp(r'\b(?:Kecamatan|Kec\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()}区',
      );
      result = result.replaceAllMapped(
        RegExp(r'\b(?:Kelurahan|Kel\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()}社区',
      );
      result = result.replaceAllMapped(
        RegExp(r'\b(?:Kabupaten|Kab\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()}县',
      );
      result = result.replaceAllMapped(
        RegExp(r'\bKota\s+([^,]+)', caseSensitive: false),
        (m) => m.group(1)!.trim().endsWith('市') ? m.group(1)!.trim() : '${m.group(1)!.trim()}市',
      );
      result = result.replaceAllMapped(
        RegExp(r'\bProvinsi\s+([^,]+)', caseSensitive: false),
        (m) => m.group(1)!.trim().endsWith('省') ? m.group(1)!.trim() : '${m.group(1)!.trim()}省',
      );
      result = result.replaceAllMapped(
        RegExp(r'\b(?:Jalan|Jl\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()}路',
      );
      result = result.replaceAll(RegExp(r'\bDistrict\b', caseSensitive: false), '区');
      result = result.replaceAll(RegExp(r'\bSub-?district\b', caseSensitive: false), '社区');
      result = result.replaceAll(RegExp(r'\bRegency\b', caseSensitive: false), '县');
      result = result.replaceAll(RegExp(r'\bCity\b', caseSensitive: false), '市');
      result = result.replaceAll(RegExp(r'\bProvince\b', caseSensitive: false), '省');
      result = result.replaceAll(RegExp(r'\bStreet\b|\bSt\.', caseSensitive: false), '街');
      return result;
    }

    if (langCode == 'en') {
      const Map<String, String> toEn = {
        '雅加达首都特区': 'Special Capital Region of Jakarta',
        'Daerah Khusus Ibukota Jakarta': 'Special Capital Region of Jakarta',
        'DKI Jakarta': 'Special Capital Region of Jakarta',
        '日惹特区': 'Special Region of Yogyakarta',
        'Daerah Istimewa Yogyakarta': 'Special Region of Yogyakarta',
        '中雅加达市': 'Central Jakarta City',
        '中雅加达': 'Central Jakarta',
        'Jakarta Pusat': 'Central Jakarta',
        '南雅加达': 'South Jakarta',
        'Jakarta Selatan': 'South Jakarta',
        '西雅加达': 'West Jakarta',
        'Jakarta Barat': 'West Jakarta',
        '北雅加达': 'North Jakarta',
        'Jakarta Utara': 'North Jakarta',
        '东雅加达': 'East Jakarta',
        'Jakarta Timur': 'East Jakarta',
        '西爪哇省': 'West Java',
        'Jawa Barat': 'West Java',
        '中爪哇省': 'Central Java',
        'Jawa Tengah': 'Central Java',
        '东爪哇省': 'East Java',
        'Jawa Timur': 'East Java',
        '北苏门答腊省': 'North Sumatra',
        'Sumatera Utara': 'North Sumatra',
        '南苏门答腊省': 'South Sumatra',
        'Sumatera Selatan': 'South Sumatra',
        '西苏门答腊省': 'West Sumatra',
        'Sumatera Barat': 'West Sumatra',
        '东加里曼丹省': 'East Kalimantan',
        'Kalimantan Timur': 'East Kalimantan',
        '西加里曼丹省': 'West Kalimantan',
        'Kalimantan Barat': 'West Kalimantan',
        '南苏拉威西省': 'South Sulawesi',
        'Sulawesi Selatan': 'South Sulawesi',
        '印度尼西亚': 'Indonesia',
        '万丹省': 'Banten',
        '巴厘岛': 'Bali',
        '泗水': 'Surabaya',
        '万隆': 'Bandung',
        '棉兰': 'Medan',
        '三宝垄': 'Semarang',
        '望加锡': 'Makassar',
        '巨港': 'Palembang',
        '登巴萨': 'Denpasar',
        '唐格朗': 'Tangerang',
        '勿加泗': 'Bekasi',
        '德波': 'Depok',
        '茂物': 'Bogor',
        '巴淡岛': 'Batam',
      };
      toEn.forEach((k, v) {
        result = result.replaceAll(RegExp(RegExp.escape(k), caseSensitive: false), v);
      });

      result = result.replaceAllMapped(
        RegExp(r'\b(?:Kecamatan|Kec\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()} District',
      );
      result = result.replaceAllMapped(
        RegExp(r'\b(?:Kelurahan|Kel\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()} Sub-district',
      );
      result = result.replaceAllMapped(
        RegExp(r'\b(?:Kabupaten|Kab\.?)\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()} Regency',
      );
      result = result.replaceAllMapped(
        RegExp(r'\bKota\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()} City',
      );
      result = result.replaceAllMapped(
        RegExp(r'\bProvinsi\s+([^,]+)', caseSensitive: false),
        (m) => '${m.group(1)!.trim()} Province',
      );
      result = result.replaceAll(RegExp(r'\bJalan\b', caseSensitive: false), 'St.');
      return result;
    }

    // langCode == 'id'
    const Map<String, String> toId = {
      '雅加达首都特区': 'Daerah Khusus Ibukota Jakarta',
      'Special Capital Region of Jakarta': 'Daerah Khusus Ibukota Jakarta',
      '日惹特区': 'Daerah Istimewa Yogyakarta',
      'Special Region of Yogyakarta': 'Daerah Istimewa Yogyakarta',
      '中雅加达市': 'Kota Jakarta Pusat',
      'Central Jakarta City': 'Kota Jakarta Pusat',
      '中雅加达': 'Jakarta Pusat',
      'Central Jakarta': 'Jakarta Pusat',
      '南雅加达': 'Jakarta Selatan',
      'South Jakarta': 'Jakarta Selatan',
      '西雅加达': 'Jakarta Barat',
      'West Jakarta': 'Jakarta Barat',
      '北雅加达': 'Jakarta Utara',
      'North Jakarta': 'Jakarta Utara',
      '东雅加达': 'Jakarta Timur',
      'East Jakarta': 'Jakarta Timur',
      '西爪哇省': 'Jawa Barat',
      'West Java': 'Jawa Barat',
      '中爪哇省': 'Jawa Tengah',
      'Central Java': 'Jawa Tengah',
      '东爪哇省': 'Jawa Timur',
      'East Java': 'Jawa Timur',
      '北苏门答腊省': 'Sumatera Utara',
      'North Sumatra': 'Sumatera Utara',
      '南苏门答腊省': 'Sumatera Selatan',
      'South Sumatra': 'Sumatera Selatan',
      '西苏门答腊省': 'Sumatera Barat',
      'West Sumatra': 'Sumatera Barat',
      '东加里曼丹省': 'Kalimantan Timur',
      'East Kalimantan': 'Kalimantan Timur',
      '西加里曼丹省': 'Kalimantan Barat',
      'West Kalimantan': 'Kalimantan Barat',
      '南苏拉威西省': 'Sulawesi Selatan',
      'South Sulawesi': 'Sulawesi Selatan',
      '印度尼西亚': 'Indonesia',
    };
    toId.forEach((k, v) {
      result = result.replaceAll(RegExp(RegExp.escape(k), caseSensitive: false), v);
    });
    result = result.replaceAllMapped(
      RegExp(r'([^,]+?)\s+District\b', caseSensitive: false),
      (m) => 'Kecamatan ${m.group(1)!.trim()}',
    );
    result = result.replaceAllMapped(
      RegExp(r'([^,]+?)\s+Sub-?district\b', caseSensitive: false),
      (m) => 'Kelurahan ${m.group(1)!.trim()}',
    );
    result = result.replaceAllMapped(
      RegExp(r'([^,]+?)\s+Regency\b', caseSensitive: false),
      (m) => 'Kabupaten ${m.group(1)!.trim()}',
    );
    result = result.replaceAllMapped(
      RegExp(r'([^,]+?)\s+City\b', caseSensitive: false),
      (m) => 'Kota ${m.group(1)!.trim()}',
    );
    return result;
  }

  /// Returns a localized copy of [info] immediately for the active UI language.
  static LocationInfo localizeLocationInfo(LocationInfo info, String langCode) {
    return LocationInfo(
      latitude: info.latitude,
      longitude: info.longitude,
      address: localizeAddress(info.address, langCode),
      city: info.city,
      isAccurate: info.isAccurate,
    );
  }

  /// Returns in-memory cached location instantly (0ms) localized to the active language.
  static LocationInfo getCachedLocation() {
    final String lang = LocaleService.languageCode;
    return LocationInfo(
      latitude: AppSettingsService.cachedLat,
      longitude: AppSettingsService.cachedLng,
      address: localizeAddress(AppSettingsService.cachedAddress, lang),
      city: AppSettingsService.cachedCity.isNotEmpty
          ? AppSettingsService.cachedCity
          : defaultCityFor(lang),
      isAccurate: true,
    );
  }

  static String _nominatimAcceptLanguage(String langCode) {
    switch (langCode) {
      case 'zh':
        return 'zh-CN,zh;q=0.9,en;q=0.5';
      case 'en':
        return 'en-US,en;q=0.9';
      case 'id':
      default:
        return 'id-ID,id;q=0.9,en;q=0.5';
    }
  }

  /// Fetches fresh current location with multi-stage fallback, respecting the active app locale.
  static Future<LocationInfo> getCurrentLocation({bool forceRegeocode = false}) async {
    final String langCode = LocaleService.languageCode;
    final String localeIdentifier = LocaleService.currentLocaleCode;

    try {
      bool serviceEnabled = false;
      try {
        serviceEnabled = await Geolocator.isLocationServiceEnabled().timeout(const Duration(seconds: 2));
      } catch (_) {}

      Position? position;
      if (serviceEnabled) {
        LocationPermission permission = LocationPermission.denied;
        try {
          permission = await Geolocator.checkPermission().timeout(const Duration(seconds: 2));
        } catch (_) {}

        if (permission == LocationPermission.denied) {
          try {
            permission = await Geolocator.requestPermission().timeout(const Duration(seconds: 4));
          } catch (_) {}
        }

        if (permission != LocationPermission.denied && permission != LocationPermission.deniedForever) {
          // 1. Grab last known position instantly (0-1s)
          try {
            position = await Geolocator.getLastKnownPosition().timeout(const Duration(seconds: 2));
          } catch (_) {}

          // 2. Fallback to network/cell low-accuracy position if no last known
          if (position == null) {
            try {
              position = await Geolocator.getCurrentPosition(
                desiredAccuracy: LocationAccuracy.low,
                timeLimit: const Duration(seconds: 3),
              );
            } catch (_) {}
          }

          // 3. Fallback to medium accuracy if still null
          if (position == null) {
            try {
              position = await Geolocator.getCurrentPosition(
                desiredAccuracy: LocationAccuracy.medium,
                timeLimit: const Duration(seconds: 3),
              );
            } catch (_) {}
          }
        }
      }

      final double lat = position?.latitude ?? AppSettingsService.cachedLat;
      final double lng = position?.longitude ?? AppSettingsService.cachedLng;

      // If no live GPS position and not forcing a language re-geocode, return localized cache
      if (position == null && !forceRegeocode) {
        return getCachedLocation();
      }

      String address = '';
      String city = '';

      // Stage 1: Native system geocoder using the app's active localeIdentifier
      try {
        // geocoding 4.x sets the locale once instead of per call.
        await setLocaleIdentifier(localeIdentifier);
        final List<Placemark> placemarks = await placemarkFromCoordinates(
          lat,
          lng,
        ).timeout(const Duration(seconds: 3));

        if (placemarks.isNotEmpty) {
          final Placemark place = placemarks.first;
          final List<String> parts = [];
          void addUnique(String? val) {
            if (val != null && val.trim().isNotEmpty) {
              final clean = val.trim();
              if (!parts.any((e) => e.toLowerCase() == clean.toLowerCase())) {
                parts.add(clean);
              }
            }
          }

          if (langCode == 'zh') {
            addUnique(place.country);
            addUnique(place.administrativeArea);
            if (place.subAdministrativeArea != null && place.subAdministrativeArea!.isNotEmpty) {
              city = place.subAdministrativeArea!;
              addUnique(place.subAdministrativeArea);
            }
            if (place.locality != null && place.locality!.isNotEmpty) {
              if (city.isEmpty) city = place.locality!;
              addUnique(place.locality);
            }
            addUnique(place.subLocality);
            addUnique(place.street);
            addUnique(place.postalCode);
            address = parts.join(', ');
          } else {
            addUnique(place.street);
            addUnique(place.subLocality);
            if (place.locality != null && place.locality!.isNotEmpty) {
              city = place.locality!;
              addUnique(place.locality);
            }
            if (place.subAdministrativeArea != null && place.subAdministrativeArea!.isNotEmpty) {
              if (city.isEmpty) city = place.subAdministrativeArea!;
              addUnique(place.subAdministrativeArea);
            }
            addUnique(place.administrativeArea);
            addUnique(place.postalCode);
            if (langCode == 'en') {
              addUnique(place.country);
            }
            address = parts.join(', ');
          }
        }
      } catch (e) {
        debugPrint('Native geocoding error or timeout: $e');
      }

      // Stage 2: Nominatim HTTP reverse geocoding with explicit accept-language
      // Also used if native geocoder gave non-CJK text while user chose 'zh', or if empty
      final bool needsLocalizedNominatim = address.isEmpty ||
          (langCode == 'zh' && !RegExp(r'[\u4e00-\u9fff]').hasMatch(address));

      if (needsLocalizedNominatim) {
        try {
          final acceptLang = _nominatimAcceptLanguage(langCode);
          final uri = Uri.parse(
            'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=18&addressdetails=1&accept-language=${Uri.encodeComponent(acceptLang)}',
          );
          final client = HttpClient();
          client.connectionTimeout = const Duration(seconds: 3);
          final request = await client.getUrl(uri);
          request.headers.set('User-Agent', 'HDL-CAM/1.0');
          request.headers.set('Accept-Language', acceptLang);
          final response = await request.close().timeout(const Duration(seconds: 3));
          if (response.statusCode == 200) {
            final respBody = await response.transform(utf8.decoder).join();
            final Map<String, dynamic> json = jsonDecode(respBody);
            if (json['display_name'] != null) {
              final String nominatimName = (json['display_name'] as String).trim();
              if (nominatimName.isNotEmpty) {
                address = nominatimName;
              }
              final addr = json['address'];
              if (addr is Map) {
                city = addr['city'] ?? addr['town'] ?? addr['county'] ?? addr['state'] ?? city;
              }
            }
          }
          client.close();
        } catch (_) {}
      }

      if (address.isEmpty) {
        if (AppSettingsService.cachedAddress.isNotEmpty) {
          address = AppSettingsService.cachedAddress;
          city = AppSettingsService.cachedCity;
        } else {
          address = 'Lat: ${lat.toStringAsFixed(4)}, Long: ${lng.toStringAsFixed(4)}';
        }
      }

      address = localizeAddress(address, langCode);

      final info = LocationInfo(
        latitude: lat,
        longitude: lng,
        address: address,
        city: city.isNotEmpty ? city : defaultCityFor(langCode),
        isAccurate: position != null,
      );

      await AppSettingsService.saveCachedLocation(
        address: info.address,
        city: info.city,
        lat: info.latitude,
        lng: info.longitude,
        localeCode: langCode,
      );

      return info;
    } catch (e) {
      debugPrint('Error getting current location: $e');
      return getCachedLocation();
    }
  }
}
