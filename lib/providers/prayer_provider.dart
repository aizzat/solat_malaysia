import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:home_widget/home_widget.dart';
import 'package:hijri/hijri_calendar.dart';
import '../l10n/app_strings.dart';
import 'locale_provider.dart';
import '../models/prayer_time.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';

class PrayerProvider with ChangeNotifier {
  List<PrayerTime> _prayerTimes = [];
  bool _isLoading = false;
  String _errorMessage = '';
  LocationResult? _locationResult;
  bool _useAutoDetect = true;
  bool _use24HourFormat = false;
  String _manualJakimZone = 'WLY01'; // Default manual zone
  double? _manualLat;
  double? _manualLng;
  String? _manualCity;

  List<PrayerTime> get prayerTimes => _prayerTimes;
  bool get isLoading => _isLoading;
  String get errorMessage => _errorMessage;
  LocationResult? get locationResult => _locationResult;
  bool get useAutoDetect => _useAutoDetect;
  bool get use24HourFormat => _use24HourFormat;

  PrayerProvider();

  double? _quickLat;
  double? _quickLng;
  bool _resolvingCoords = false;

  /// Best-known coordinates for the Qibla compass, available even in manual-zone mode.
  double? get userLatitude => _locationResult?.latitude ?? _manualLat ?? _quickLat;
  double? get userLongitude => _locationResult?.longitude ?? _manualLng ?? _quickLng;

  /// Resolve coordinates quickly (cached fix / low-accuracy GPS) without waiting
  /// for the prayer-time fetch and reverse geocoding.
  Future<void> ensureCoordinates() async {
    if (userLatitude != null || _resolvingCoords) return;
    _resolvingCoords = true;
    try {
      final pos = await LocationService.tryQuickPosition();
      if (pos != null) {
        _quickLat = pos.latitude;
        _quickLng = pos.longitude;
        notifyListeners();
      }
    } finally {
      _resolvingCoords = false;
    }
  }

  /// Re-render everything that carries text outside the Flutter UI after a language change.
  Future<void> refreshLocalizedOutputs() async {
    await _updateHomeWidget();
    await rescheduleNotifications();
  }

  Future<void> init({bool isBackground = false}) async {
    await _loadPreferences(isBackground: isBackground);
  }

  Future<void> _loadPreferences({bool isBackground = false}) async {
    final prefs = await SharedPreferences.getInstance();
    _useAutoDetect = prefs.getBool('useAutoDetect') ?? true;
    _use24HourFormat = prefs.getBool('use24HourFormat') ?? false;
    _manualJakimZone = prefs.getString('manualJakimZone') ?? 'WLY01';
    
    final lat = prefs.getDouble('manualLat');
    final lng = prefs.getDouble('manualLng');
    final city = prefs.getString('manualCity');
    
    if (lat != null && lng != null) {
      _manualLat = lat;
      _manualLng = lng;
      _manualCity = city;
    }

    // Restore cached location for instant offline display & background tasks
    final cachedCity = prefs.getString('cached_location_city');
    final cachedZone = prefs.getString('cached_location_zone');
    final cachedLat = prefs.getDouble('cached_location_lat');
    final cachedLng = prefs.getDouble('cached_location_lng');
    final cachedIsMalaysia = prefs.getBool('cached_location_is_malaysia') ?? true;
    final cachedCountry = prefs.getString('cached_location_country') ?? 'Malaysia';
    if (cachedCity != null || cachedZone != null) {
      _locationResult = LocationResult(
        isMalaysia: cachedIsMalaysia,
        jakimZoneCode: cachedZone,
        city: cachedCity,
        country: cachedCountry,
        latitude: cachedLat,
        longitude: cachedLng,
      );
    }

    // Restore cached monthly prayer times for offline startup
    final cachedTimesJson = prefs.getString('cached_prayer_times');
    if (cachedTimesJson != null && cachedTimesJson.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(cachedTimesJson);
        _prayerTimes = decoded
            .map((item) => PrayerTime.fromJson(item as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('Error restoring cached prayer times: $e');
      }
    }

    // Notify listeners immediately so cached prayer times render instantly on startup without waiting for network
    if (_prayerTimes.isNotEmpty) {
      notifyListeners();
    }

    if (isBackground && _prayerTimes.isNotEmpty) {
      // In background, refresh the widget from cache right away
      await _updateHomeWidget();
    }
    
    await fetchData(isBackground: isBackground);
  }

  Future<void> setUseAutoDetect(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('useAutoDetect', value);
    _useAutoDetect = value;
    notifyListeners();
    fetchData();
  }

  /// Re-create the scheduled notifications from cached times, e.g. after the
  /// notification sound changed (the sound is baked into each scheduled alarm).
  Future<void> rescheduleNotifications() async {
    if (_prayerTimes.isNotEmpty) {
      await NotificationService.schedulePrayerNotifications(_prayerTimes);
    }
  }

  Future<void> setUse24HourFormat(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('use24HourFormat', value);
    _use24HourFormat = value;
    notifyListeners();
    _updateHomeWidget();
  }

  Future<void> setManualZone(String zoneCode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('manualJakimZone', zoneCode);
    _manualJakimZone = zoneCode;
    // Clear manual coordinates if setting JAKIM zone
    await prefs.remove('manualLat');
    await prefs.remove('manualLng');
    _manualLat = null;
    _manualLng = null;
    notifyListeners();
    if (!_useAutoDetect) fetchData();
  }

  Future<void> setManualCoordinates(double lat, double lng, String city) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('manualLat', lat);
    await prefs.setDouble('manualLng', lng);
    await prefs.setString('manualCity', city);
    _manualLat = lat;
    _manualLng = lng;
    _manualCity = city;
    notifyListeners();
    if (!_useAutoDetect) fetchData();
  }

  Future<void> fetchData({bool isBackground = false}) async {
    _isLoading = true;
    _errorMessage = '';
    notifyListeners();

    try {
      if (_useAutoDetect) {
        if (isBackground) {
          // Background workers cannot safely request GPS permissions without UI.
          // Use the cached zone/location or fallback zone.
          final zone = _locationResult?.jakimZoneCode ?? _manualJakimZone;
          if (_locationResult?.isMalaysia != false && zone.isNotEmpty) {
            _prayerTimes = await ApiService.getJakimPrayerTimes(zone);
          } else if (_locationResult?.latitude != null && _locationResult?.longitude != null) {
            _prayerTimes = await ApiService.getAladhanPrayerTimes(
              _locationResult!.latitude!,
              _locationResult!.longitude!,
            );
          }
        } else {
          // Foreground app: determine location via GPS
          try {
            final locationService = LocationService();
            _locationResult = await locationService.determinePosition();

            // Geocoding can fail offline: keep Malaysians on their saved JAKIM zone.
            if (_locationResult!.isMalaysia && _locationResult!.jakimZoneCode == null) {
              final p = await SharedPreferences.getInstance();
              _locationResult = LocationResult(
                isMalaysia: true,
                jakimZoneCode: p.getString('cached_location_zone') ?? _manualJakimZone,
                country: 'Malaysia',
                city: p.getString('cached_location_city'),
                latitude: _locationResult!.latitude,
                longitude: _locationResult!.longitude,
              );
            }

            // Cache the location result for offline/background use
            final prefs = await SharedPreferences.getInstance();
            if (_locationResult?.city != null) {
              await prefs.setString('cached_location_city', _locationResult!.city!);
            }
            if (_locationResult?.jakimZoneCode != null) {
              await prefs.setString('cached_location_zone', _locationResult!.jakimZoneCode!);
            }
            if (_locationResult?.country != null) {
              await prefs.setString('cached_location_country', _locationResult!.country!);
            }
            if (_locationResult?.latitude != null) {
              await prefs.setDouble('cached_location_lat', _locationResult!.latitude!);
            }
            if (_locationResult?.longitude != null) {
              await prefs.setDouble('cached_location_lng', _locationResult!.longitude!);
            }
            await prefs.setBool('cached_location_is_malaysia', _locationResult?.isMalaysia ?? true);
          } catch (locErr) {
            debugPrint('Location determination error: $locErr');
            // If GPS failed, fall back to cached location or manual zone
            if (_locationResult == null) {
              final prefs = await SharedPreferences.getInstance();
              final cachedZone = prefs.getString('cached_location_zone') ?? _manualJakimZone;
              final cachedCity = prefs.getString('cached_location_city') ?? 'Zone: $cachedZone';
              _locationResult = LocationResult(
                isMalaysia: true,
                jakimZoneCode: cachedZone,
                city: cachedCity,
                country: 'Malaysia',
              );
            }
          }

          if (_locationResult != null && _locationResult!.isMalaysia && _locationResult!.jakimZoneCode != null) {
            _prayerTimes = await ApiService.getJakimPrayerTimes(_locationResult!.jakimZoneCode!);
          } else if (_locationResult != null && _locationResult!.latitude != null && _locationResult!.longitude != null) {
            _prayerTimes = await ApiService.getAladhanPrayerTimes(
              _locationResult!.latitude!, 
              _locationResult!.longitude!,
            );
          }
        }
      } else {
        if (_manualLat != null && _manualLng != null) {
          // Manual override for International
          _prayerTimes = await ApiService.getAladhanPrayerTimes(_manualLat!, _manualLng!);
          _locationResult = LocationResult(
            isMalaysia: false,
            city: _manualCity ?? 'Manual Location',
            country: 'Manual',
            latitude: _manualLat,
            longitude: _manualLng,
          );
        } else {
          // Manual override for Malaysia
          _prayerTimes = await ApiService.getJakimPrayerTimes(_manualJakimZone);
          _locationResult = LocationResult(
            isMalaysia: true, 
            jakimZoneCode: _manualJakimZone,
            city: 'Manual Zone: $_manualJakimZone',
            country: 'Malaysia',
          );
        }
      }

      // If fetch succeeded, cache the 30-day prayer times to disk
      if (_prayerTimes.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'cached_prayer_times',
          jsonEncode(_prayerTimes.map((p) => p.toJson()).toList()),
        );
      }
    } catch (e) {
      _errorMessage = e.toString();
      debugPrint('Error fetching prayer times: $e');
    } finally {
      _isLoading = false;
      if (_prayerTimes.isNotEmpty) {
        await NotificationService.schedulePrayerNotifications(_prayerTimes);
        await _updateHomeWidget();
      }
      notifyListeners();
    }
  }

  String _lang = AppStrings.defaultLanguage;

  String _formatTime(DateTime t) {
    if (_use24HourFormat) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    } else {
      int h = t.hour;
      final int hour12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
      final String amPm = AppStrings.get(_lang, h >= 12 ? 'widget.pm' : 'widget.am');
      return '${hour12.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} $amPm';
    }
  }

  Future<void> _updateHomeWidget() async {
    try {
      if (!kIsWeb && Platform.isIOS) {
        await HomeWidget.setAppGroupId('group.my.i906.solat.solatMalaysia');
      }
      _lang = await LocaleProvider.savedLanguage();
      final todayPrayer = getTodayPrayer();
      if (todayPrayer == null) return;

      final now = DateTime.now();
      final hijriDate = HijriCalendar.fromDate(now);
      final hijriString = '${hijriDate.hDay} ${hijriDate.longMonthName} ${hijriDate.hYear}H';

      // Fallback location name: never leave blank or "Unknown Location" if we have any info
      String locationName = _locationResult?.city ?? _locationResult?.jakimZoneCode ?? _manualCity ?? _manualJakimZone;
      if (locationName.trim().isEmpty || locationName == 'Unknown Location') {
        locationName = 'Malaysia';
      }

      // Serialize 30-day schedule so the native Android widget can update autonomously
      final scheduleList = _prayerTimes.map((pt) {
        final dateKey = '${pt.date.year.toString().padLeft(4, '0')}-${pt.date.month.toString().padLeft(2, '0')}-${pt.date.day.toString().padLeft(2, '0')}';
        final dayHijri = HijriCalendar.fromDate(pt.date);
        final dayHijriStr = '${dayHijri.hDay} ${dayHijri.longMonthName} ${dayHijri.hYear}H';
        return {
          'date': dateKey,
          'hijri': dayHijriStr,
          'fajr': _formatTime(pt.fajr),
          'fajr_ts': pt.fajr.millisecondsSinceEpoch,
          'sunrise': _formatTime(pt.sunrise),
          'sunrise_ts': pt.sunrise.millisecondsSinceEpoch,
          'dhuhr': _formatTime(pt.dhuhr),
          'dhuhr_ts': pt.dhuhr.millisecondsSinceEpoch,
          'asr': _formatTime(pt.asr),
          'asr_ts': pt.asr.millisecondsSinceEpoch,
          'maghrib': _formatTime(pt.maghrib),
          'maghrib_ts': pt.maghrib.millisecondsSinceEpoch,
          'isha': _formatTime(pt.isha),
          'isha_ts': pt.isha.millisecondsSinceEpoch,
        };
      }).toList();

      // Localised static labels for the native widget
      for (final e in {
        'lbl_next': 'widget.next',
        'lbl_updating': 'widget.updating',
        'lbl_fajr': 'widget.fajrLabel',
        'lbl_dhuhr': 'widget.dhuhrLabel',
        'lbl_asr': 'widget.asrLabel',
        'lbl_maghrib': 'widget.maghribLabel',
        'lbl_isha': 'widget.ishaLabel',
        'name_Fajr': 'prayer.Fajr',
        'name_Sunrise': 'prayer.Sunrise',
        'name_Dhuhr': 'prayer.Dhuhr',
        'name_Asr': 'prayer.Asr',
        'name_Maghrib': 'prayer.Maghrib',
        'name_Isha': 'prayer.Isha',
      }.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, AppStrings.get(_lang, e.value));
      }

      await HomeWidget.saveWidgetData<String>('location', locationName);
      await HomeWidget.saveWidgetData<String>('hijri_date', hijriString);
      await HomeWidget.saveWidgetData<String>('prayer_schedule', jsonEncode(scheduleList));
      
      // Individual keys for today (backward compatibility and direct read)
      await HomeWidget.saveWidgetData<int>('fajr_ts', todayPrayer.fajr.millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<int>('sunrise_ts', todayPrayer.sunrise.millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<int>('dhuhr_ts', todayPrayer.dhuhr.millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<int>('asr_ts', todayPrayer.asr.millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<int>('maghrib_ts', todayPrayer.maghrib.millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<int>('isha_ts', todayPrayer.isha.millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<int>('next_fajr_ts', todayPrayer.fajr.add(const Duration(days: 1)).millisecondsSinceEpoch);
      
      await HomeWidget.saveWidgetData<String>('fajr', _formatTime(todayPrayer.fajr));
      await HomeWidget.saveWidgetData<String>('dhuhr', _formatTime(todayPrayer.dhuhr));
      await HomeWidget.saveWidgetData<String>('asr', _formatTime(todayPrayer.asr));
      await HomeWidget.saveWidgetData<String>('maghrib', _formatTime(todayPrayer.maghrib));
      await HomeWidget.saveWidgetData<String>('isha', _formatTime(todayPrayer.isha));
      
      await HomeWidget.updateWidget(
        name: 'SolatWidgetProvider',
        androidName: 'SolatWidgetProvider',
        iOSName: 'SolatWidget',
      );
    } catch (e) {
      debugPrint('Error updating home widget: $e');
    }
  }

  PrayerTime? getTodayPrayer() {
    if (_prayerTimes.isEmpty) return null;
    final today = DateTime.now();
    for (var pt in _prayerTimes) {
      if (pt.date.year == today.year && pt.date.month == today.month && pt.date.day == today.day) {
        return pt;
      }
    }
    // If exact match not found (timezone diff), return the closest one
    return _prayerTimes.first; 
  }
}

