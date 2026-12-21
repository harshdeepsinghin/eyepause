import Foundation

final class StatsStore {
    struct DailyStats: Codable {
        var day: String
        var completed: Int = 0
        var skipped: Int = 0
        var snoozed: Int = 0
    }

    private let defaults: UserDefaults
    private let key = "dailyStats"
    private var stats: DailyStats

    init() {
        defaults = AppDefaults.shared
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(DailyStats.self, from: data) {
            stats = decoded
        } else {
            stats = DailyStats(day: Self.todayKey())
        }
        rolloverIfNeeded()
    }

    var completedToday: Int { stats.completed }
    var skippedToday: Int { stats.skipped }
    var snoozedToday: Int { stats.snoozed }

    var summary: String {
        rolloverIfNeeded()
        let rests = completedToday == 1 ? "1 rest" : "\(completedToday) rests"
        var parts = [rests]
        if skippedToday > 0 { parts.append("\(skippedToday) skipped") }
        if snoozedToday > 0 { parts.append("\(snoozedToday) snoozed") }
        return "Today: " + parts.joined(separator: " · ")
    }

    func recordCompleted() {
        rolloverIfNeeded()
        stats.completed += 1
        save()
    }

    func recordSkipped() {
        rolloverIfNeeded()
        stats.skipped += 1
        save()
    }

    func recordSnoozed() {
        rolloverIfNeeded()
        stats.snoozed += 1
        save()
    }

    private func rolloverIfNeeded() {
        let today = Self.todayKey()
        if stats.day != today {
            stats = DailyStats(day: today)
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stats) {
            defaults.set(data, forKey: key)
        }
    }

    private static func todayKey() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
