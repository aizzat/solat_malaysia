import SwiftUI
import WidgetKit

private let appGroupId = "group.my.i906.solat.solatMalaysia"

struct PrayerDaySchedule: Decodable {
  let date: String
  let hijri: String
  let fajr: String
  let fajrTs: Int64
  let sunrise: String
  let sunriseTs: Int64
  let dhuhr: String
  let dhuhrTs: Int64
  let asr: String
  let asrTs: Int64
  let maghrib: String
  let maghribTs: Int64
  let isha: String
  let ishaTs: Int64

  enum CodingKeys: String, CodingKey {
    case date
    case hijri
    case fajr
    case fajrTs = "fajr_ts"
    case sunrise
    case sunriseTs = "sunrise_ts"
    case dhuhr
    case dhuhrTs = "dhuhr_ts"
    case asr
    case asrTs = "asr_ts"
    case maghrib
    case maghribTs = "maghrib_ts"
    case isha
    case ishaTs = "isha_ts"
  }
}

struct SolatTileItem: Identifiable {
  let id: String
  let label: String
  let time: String
  let isNext: Bool
}

struct SolatEntry: TimelineEntry {
  let date: Date
  let location: String
  let hijriDate: String
  let nextLabel: String
  let nextPrayerName: String
  let nextPrayerDate: Date?
  let tiles: [SolatTileItem]
  let hasData: Bool
}

struct SolatProvider: TimelineProvider {
  func placeholder(in context: Context) -> SolatEntry {
    SolatEntry(
      date: Date(),
      location: "Kuala Lumpur",
      hijriDate: "18 Jamadilakhir 1448H",
      nextLabel: "NEXT PRAYER",
      nextPrayerName: "Asar",
      nextPrayerDate: Date().addingTimeInterval(3600),
      tiles: [
        SolatTileItem(id: "Fajr", label: "SUBUH", time: "05:56", isNext: false),
        SolatTileItem(id: "Dhuhr", label: "ZOHOR", time: "13:08", isNext: false),
        SolatTileItem(id: "Asr", label: "ASAR", time: "16:28", isNext: true),
        SolatTileItem(id: "Maghrib", label: "MAGHRIB", time: "19:05", isNext: false),
        SolatTileItem(id: "Isha", label: "ISYAK", time: "20:19", isNext: false),
      ],
      hasData: true
    )
  }

  func getSnapshot(in context: Context, completion: @escaping (SolatEntry) -> Void) {
    completion(buildEntry(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SolatEntry>) -> Void) {
    let now = Date()
    var entries: [SolatEntry] = [buildEntry(at: now)]

    let defaults = UserDefaults(suiteName: appGroupId)
    let schedule = loadSchedule(from: defaults)
    let futureTransitions = collectTransitionDates(from: schedule, defaults: defaults, after: now)

    for transitionDate in futureTransitions.prefix(12) {
      entries.append(buildEntry(at: transitionDate))
    }

    let refreshDate = Calendar.current.date(byAdding: .hour, value: 4, to: now) ?? now.addingTimeInterval(14400)
    completion(Timeline(entries: entries, policy: .after(refreshDate)))
  }

  private func loadSchedule(from defaults: UserDefaults?) -> [PrayerDaySchedule] {
    guard let json = defaults?.string(forKey: "prayer_schedule"),
          let data = json.data(using: .utf8),
          let decoded = try? JSONDecoder().decode([PrayerDaySchedule].self, from: data) else {
      return []
    }
    return decoded
  }

  private func collectTransitionDates(
    from schedule: [PrayerDaySchedule],
    defaults: UserDefaults?,
    after now: Date
  ) -> [Date] {
    var dates: [Date] = []
    if !schedule.isEmpty {
      for day in schedule {
        for ts in [day.fajrTs, day.sunriseTs, day.dhuhrTs, day.asrTs, day.maghribTs, day.ishaTs] {
          let date = Date(timeIntervalSince1970: TimeInterval(ts) / 1000.0)
          if date > now {
            dates.append(date)
          }
        }
      }
    } else if let defaults = defaults {
      for key in ["fajr_ts", "sunrise_ts", "dhuhr_ts", "asr_ts", "maghrib_ts", "isha_ts", "next_fajr_ts"] {
        let ts = defaults.integer(forKey: key)
        if ts > 0 {
          let date = Date(timeIntervalSince1970: TimeInterval(ts) / 1000.0)
          if date > now {
            dates.append(date)
          }
        }
      }
    }
    return dates.sorted()
  }

  private func buildEntry(at referenceDate: Date) -> SolatEntry {
    let defaults = UserDefaults(suiteName: appGroupId)
    let location = defaults?.string(forKey: "location") ?? "Solat Malaysia"
    let fallbackHijri = defaults?.string(forKey: "hijri_date") ?? "--"
    let nextLabel = (defaults?.string(forKey: "lbl_next") ?? "NEXT PRAYER").uppercased()

    let labels: [String: String] = [
      "Fajr": (defaults?.string(forKey: "lbl_fajr") ?? "SUBUH").uppercased(),
      "Dhuhr": (defaults?.string(forKey: "lbl_dhuhr") ?? "ZOHOR").uppercased(),
      "Asr": (defaults?.string(forKey: "lbl_asr") ?? "ASAR").uppercased(),
      "Maghrib": (defaults?.string(forKey: "lbl_maghrib") ?? "MAGHRIB").uppercased(),
      "Isha": (defaults?.string(forKey: "lbl_isha") ?? "ISYAK").uppercased(),
    ]

    let names: [String: String] = [
      "Fajr": defaults?.string(forKey: "name_Fajr") ?? "Subuh",
      "Sunrise": defaults?.string(forKey: "name_Sunrise") ?? "Syuruk",
      "Dhuhr": defaults?.string(forKey: "name_Dhuhr") ?? "Zohor",
      "Asr": defaults?.string(forKey: "name_Asr") ?? "Asar",
      "Maghrib": defaults?.string(forKey: "name_Maghrib") ?? "Maghrib",
      "Isha": defaults?.string(forKey: "name_Isha") ?? "Isyak",
    ]

    let schedule = loadSchedule(from: defaults)
    if let dayEntry = resolveFromSchedule(schedule, at: referenceDate, labels: labels, names: names, location: location, nextLabel: nextLabel) {
      return dayEntry
    }

    // Fallback to today's individual keys saved by home_widget
    let fajr = defaults?.string(forKey: "fajr") ?? "--:--"
    let dhuhr = defaults?.string(forKey: "dhuhr") ?? "--:--"
    let asr = defaults?.string(forKey: "asr") ?? "--:--"
    let maghrib = defaults?.string(forKey: "maghrib") ?? "--:--"
    let isha = defaults?.string(forKey: "isha") ?? "--:--"

    let fajrTs = Int64(defaults?.integer(forKey: "fajr_ts") ?? 0)
    let sunriseTs = Int64(defaults?.integer(forKey: "sunrise_ts") ?? 0)
    let dhuhrTs = Int64(defaults?.integer(forKey: "dhuhr_ts") ?? 0)
    let asrTs = Int64(defaults?.integer(forKey: "asr_ts") ?? 0)
    let maghribTs = Int64(defaults?.integer(forKey: "maghrib_ts") ?? 0)
    let ishaTs = Int64(defaults?.integer(forKey: "isha_ts") ?? 0)
    let nextFajrTs = Int64(defaults?.integer(forKey: "next_fajr_ts") ?? 0)

    let hasData = fajr != "--:--" || fajrTs > 0
    let nowMs = Int64(referenceDate.timeIntervalSince1970 * 1000)

    let candidates: [(key: String, ts: Int64)] = [
      ("Fajr", fajrTs),
      ("Sunrise", sunriseTs),
      ("Dhuhr", dhuhrTs),
      ("Asr", asrTs),
      ("Maghrib", maghribTs),
      ("Isha", ishaTs),
      ("Fajr", nextFajrTs),
    ]

    let nextCandidate = candidates.first { $0.ts > nowMs }
    let nextKey = nextCandidate?.key
    let nextDate = nextCandidate.map { Date(timeIntervalSince1970: TimeInterval($0.ts) / 1000.0) }

    let tiles = [
      SolatTileItem(id: "Fajr", label: labels["Fajr"]!, time: fajr, isNext: nextKey == "Fajr"),
      SolatTileItem(id: "Dhuhr", label: labels["Dhuhr"]!, time: dhuhr, isNext: nextKey == "Dhuhr"),
      SolatTileItem(id: "Asr", label: labels["Asr"]!, time: asr, isNext: nextKey == "Asr"),
      SolatTileItem(id: "Maghrib", label: labels["Maghrib"]!, time: maghrib, isNext: nextKey == "Maghrib"),
      SolatTileItem(id: "Isha", label: labels["Isha"]!, time: isha, isNext: nextKey == "Isha"),
    ]

    return SolatEntry(
      date: referenceDate,
      location: location,
      hijriDate: fallbackHijri,
      nextLabel: nextLabel,
      nextPrayerName: nextKey.flatMap { names[$0] } ?? "--",
      nextPrayerDate: nextDate,
      tiles: tiles,
      hasData: hasData
    )
  }

  private func resolveFromSchedule(
    _ schedule: [PrayerDaySchedule],
    at referenceDate: Date,
    labels: [String: String],
    names: [String: String],
    location: String,
    nextLabel: String
  ) -> SolatEntry? {
    guard !schedule.isEmpty else { return nil }

    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let dateKey = formatter.string(from: referenceDate)

    guard let dayIndex = schedule.firstIndex(where: { $0.date == dateKey }) else {
      return nil
    }

    let day = schedule[dayIndex]
    let nowMs = Int64(referenceDate.timeIntervalSince1970 * 1000)

    var candidates: [(key: String, ts: Int64)] = [
      ("Fajr", day.fajrTs),
      ("Sunrise", day.sunriseTs),
      ("Dhuhr", day.dhuhrTs),
      ("Asr", day.asrTs),
      ("Maghrib", day.maghribTs),
      ("Isha", day.ishaTs),
    ]
    if dayIndex + 1 < schedule.count {
      candidates.append(("Fajr", schedule[dayIndex + 1].fajrTs))
    }

    let nextCandidate = candidates.first { $0.ts > nowMs }
    let nextKey = nextCandidate?.key
    let nextDate = nextCandidate.map { Date(timeIntervalSince1970: TimeInterval($0.ts) / 1000.0) }

    let tiles = [
      SolatTileItem(id: "Fajr", label: labels["Fajr"]!, time: day.fajr, isNext: nextKey == "Fajr"),
      SolatTileItem(id: "Dhuhr", label: labels["Dhuhr"]!, time: day.dhuhr, isNext: nextKey == "Dhuhr"),
      SolatTileItem(id: "Asr", label: labels["Asr"]!, time: day.asr, isNext: nextKey == "Asr"),
      SolatTileItem(id: "Maghrib", label: labels["Maghrib"]!, time: day.maghrib, isNext: nextKey == "Maghrib"),
      SolatTileItem(id: "Isha", label: labels["Isha"]!, time: day.isha, isNext: nextKey == "Isha"),
    ]

    return SolatEntry(
      date: referenceDate,
      location: location,
      hijriDate: day.hijri,
      nextLabel: nextLabel,
      nextPrayerName: nextKey.flatMap { names[$0] } ?? "--",
      nextPrayerDate: nextDate,
      tiles: tiles,
      hasData: true
    )
  }
}

struct SolatWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: SolatEntry

  private let bgColor = Color(red: 11 / 255, green: 22 / 255, blue: 34 / 255)
  private let tileBg = Color(red: 16 / 255, green: 34 / 255, blue: 52 / 255)
  private let teal = Color(red: 0 / 255, green: 161 / 255, blue: 156 / 255)
  private let tealLight = Color(red: 92 / 255, green: 225 / 255, blue: 220 / 255)
  private let gold = Color(red: 255 / 255, green: 209 / 255, blue: 0 / 255)

  var body: some View {
    Group {
      if family == .systemSmall {
        smallView
      } else {
        mediumView
      }
    }
    .containerBackground(for: .widget) {
      bgColor
    }
  }

  private var smallView: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("● SOLAT")
          .font(.system(size: 9, weight: .bold))
          .foregroundColor(teal)
        Spacer()
        Text(entry.location)
          .font(.system(size: 9, weight: .semibold))
          .foregroundColor(.white)
          .lineLimit(1)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(teal.opacity(0.25))
          .clipShape(Capsule())
      }

      Spacer(minLength: 2)

      Text(entry.nextLabel)
        .font(.system(size: 8, weight: .bold))
        .tracking(1.2)
        .foregroundColor(tealLight)

      Text(entry.nextPrayerName)
        .font(.system(size: 20, weight: .bold))
        .foregroundColor(gold)
        .lineLimit(1)

      if let targetDate = entry.nextPrayerDate {
        Text(targetDate, style: .timer)
          .font(.system(size: 22, weight: .bold))
          .monospacedDigit()
          .foregroundColor(.white)
          .lineLimit(1)
      } else {
        Text(entry.hasData ? "--:--" : "Open app")
          .font(.system(size: 16, weight: .semibold))
          .foregroundColor(.white.opacity(0.7))
      }

      Spacer(minLength: 2)

      Text(entry.hijriDate)
        .font(.system(size: 9))
        .foregroundColor(.white.opacity(0.6))
        .lineLimit(1)
    }
    .padding(2)
  }

  private var mediumView: some View {
    VStack(spacing: 8) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 1) {
          Text("● SM by Dr. Aizzat")
            .font(.system(size: 9, weight: .bold))
            .tracking(1.1)
            .foregroundColor(teal)
          Text(entry.hijriDate)
            .font(.system(size: 10))
            .foregroundColor(.white.opacity(0.65))
            .lineLimit(1)
        }
        Spacer()
        Text(entry.location)
          .font(.system(size: 10, weight: .bold))
          .foregroundColor(.white)
          .lineLimit(1)
          .padding(.horizontal, 9)
          .padding(.vertical, 3)
          .background(teal.opacity(0.25))
          .clipShape(Capsule())
      }

      Rectangle()
        .fill(teal.opacity(0.35))
        .frame(height: 1)

      VStack(spacing: 1) {
        Text(entry.nextLabel)
          .font(.system(size: 8, weight: .bold))
          .tracking(1.5)
          .foregroundColor(tealLight)
        HStack(spacing: 6) {
          Text(entry.nextPrayerName)
            .font(.system(size: 20, weight: .bold))
            .foregroundColor(gold)
          Text("›")
            .font(.system(size: 18))
            .foregroundColor(teal.opacity(0.6))
          if let targetDate = entry.nextPrayerDate {
            Text(targetDate, style: .timer)
              .font(.system(size: 22, weight: .bold))
              .monospacedDigit()
              .foregroundColor(.white)
          } else {
            Text("--:--")
              .font(.system(size: 22, weight: .bold))
              .foregroundColor(.white.opacity(0.6))
          }
        }
      }

      HStack(spacing: 5) {
        ForEach(entry.tiles) { tile in
          VStack(spacing: 2) {
            Text(tile.label)
              .font(.system(size: 8, weight: .bold))
              .foregroundColor(tile.isNext ? gold : tealLight.opacity(0.85))
              .lineLimit(1)
            Text(tile.time)
              .font(.system(size: 11, weight: .bold))
              .monospacedDigit()
              .foregroundColor(tile.isNext ? gold : .white)
              .lineLimit(1)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 5)
          .background(tile.isNext ? teal.opacity(0.28) : tileBg)
          .overlay(
            RoundedRectangle(cornerRadius: 8)
              .stroke(tile.isNext ? gold.opacity(0.75) : teal.opacity(0.18), lineWidth: 1)
          )
          .cornerRadius(8)
        }
      }
    }
    .padding(2)
  }
}

@main
struct SolatWidget: Widget {
  let kind: String = "SolatWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SolatProvider()) { entry in
      SolatWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Solat Malaysia")
    .description("Shows Malaysian prayer times and a live countdown to the next prayer.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}
