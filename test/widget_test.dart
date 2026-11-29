import 'package:flutter_test/flutter_test.dart';
import 'package:solat_malaysia/models/prayer_time.dart';
import 'package:solat_malaysia/utils/jakim_zones.dart';

void main() {
  group('JakimZones.guessZoneForStateAndCity', () {
    test('detects Federal Territories', () {
      expect(JakimZones.guessZoneForStateAndCity('Kuala Lumpur', ''), 'WLY01');
      expect(JakimZones.guessZoneForStateAndCity('Putrajaya', ''), 'WLY01');
      expect(JakimZones.guessZoneForStateAndCity('Labuan', ''), 'WLY02');
    });

    test('matches state and city aliases', () {
      expect(JakimZones.guessZoneForStateAndCity('Penang', 'George Town'), 'PNG01');
      expect(JakimZones.guessZoneForStateAndCity('Malacca', 'Melaka'), 'MLK01');
      expect(JakimZones.guessZoneForStateAndCity('Selangor', 'Petaling Jaya'), 'SGR01');
    });
  });

  group('PrayerTime', () {
    test('parses Aladhan payload and round-trips JSON', () {
      final pt = PrayerTime.fromAladhan(
        {
          'Fajr': '05:43 (MYT)',
          'Sunrise': '07:01 (MYT)',
          'Dhuhr': '13:10 (MYT)',
          'Asr': '16:28 (MYT)',
          'Maghrib': '19:15 (MYT)',
          'Isha': '20:26 (MYT)',
        },
        '29-11-2026',
      );

      expect(pt.fajr, DateTime(2026, 11, 29, 5, 43));
      expect(pt.isha, DateTime(2026, 11, 29, 20, 26));

      final roundTripped = PrayerTime.fromJson(pt.toJson());
      expect(roundTripped.dhuhr, pt.dhuhr);
      expect(roundTripped.maghrib, pt.maghrib);
    });
  });
}
