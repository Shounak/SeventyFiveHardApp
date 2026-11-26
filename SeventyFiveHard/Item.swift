import Foundation
import SwiftData

@Model
final class DayEntry {
    @Attribute(.unique) var date: Date

    var crossfit: Bool = false
    var inBedBy1145: Bool = false
    var reading: Bool = false
    var noCheating: Bool = false

    // Water is derived from HealthKit, progressPhoto is derived from PhotoStore.
    // Legacy checkmarks used when importing old completions.
    var water: Bool = false
    var progressPhoto: Bool = false

    var meal1: Bool = false
    var meal2: Bool = false
    var fishOil: Bool = false
    var fruit1: Bool = false
    var fruit2: Bool = false
    var shake1: Bool = false
    var shake2: Bool = false

    init(date: Date) {
        self.date = date
    }

    var dietComplete: Bool {
        meal1 && meal2 && fruit1 && fruit2 && shake1 && shake2 && fishOil
    }

    var checklistComplete: Bool {
        crossfit && inBedBy1145 && reading && noCheating && dietComplete
    }

    func allComplete(waterMetGoal: Bool, photoTaken: Bool) -> Bool {
        checklistComplete && waterMetGoal && photoTaken
    }
}

@Model
final class ChallengeState {
    var startDate: Date

    /// Saved by older builds that calculated progress by subtracting skipped days.
    var skippedDates: [Date] = []

    /// Photo date keys in the order each day was credited.
    var completedDayKeys: [String] = []

    /// Fixed boundary for filling in fish oil on older records.
    /// Nil only for challenges that haven't yet adopted the fish oil requirement.
    var fishOilRequiredFrom: Date? = nil

    /// Existing stores migrate with false; saved with the historical checklist changes.
    var fishOilHistoryMigrated: Bool = false

    init(startDate: Date) {
        self.startDate = startDate
        self.fishOilRequiredFrom = Calendar.current.startOfDay(for: startDate)
        self.fishOilHistoryMigrated = true
    }
}

extension ChallengeState {
    func migrateFishOilHistory(on date: Date, entries: [DayEntry], calendar: Calendar = .current) {
        guard !fishOilHistoryMigrated else { return }
        let cutoff = fishOilRequiredFrom ?? calendar.startOfDay(for: date)
        if fishOilRequiredFrom == nil {
            fishOilRequiredFrom = cutoff
        }
        for entry in entries where entry.date < cutoff && !entry.fishOil {
            entry.fishOil = true
        }
        fishOilHistoryMigrated = true
    }

    static let goalDays = 75

    @discardableResult
    func recordCompletion(for entry: DayEntry, dayKey: String, waterMetGoal: Bool, photoTaken: Bool) -> Bool {
        guard entry.date >= startDate,
              completedDayKeys.count < Self.goalDays,
              !completedDayKeys.contains(dayKey),
              entry.allComplete(waterMetGoal: waterMetGoal, photoTaken: photoTaken) else { return false }
        completedDayKeys.append(dayKey)
        return true
    }
}

@Model
final class WeeklyPrize {
    @Attribute(.unique) var weekNumber: Int
    var prize: String

    init(weekNumber: Int, prize: String = "") {
        self.weekNumber = weekNumber
        self.prize = prize
    }

    /// 75 Hard breaks into 10 full 7-day weeks (1–10) plus a final 5-day stretch (week 11, days 71–75).
    static let totalWeeks = 11

    static func dayRange(for week: Int) -> ClosedRange<Int> {
        let start = (week - 1) * 7 + 1
        let end = min(week * 7, ChallengeState.goalDays)
        return start...end
    }

    /// The day number on which this week's prize unlocks (the last day of the week).
    static func unlockDay(for week: Int) -> Int {
        dayRange(for: week).upperBound
    }
}
