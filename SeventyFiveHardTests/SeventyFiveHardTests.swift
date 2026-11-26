//
//  SeventyFiveHardTests.swift
//  SeventyFiveHardTests
//
//  Created by Shounak Kulkarni on 5/20/26.
//

import Foundation
import SwiftData
import Testing
@testable import SeventyFiveHard

@MainActor
struct SeventyFiveHardTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func date(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 9, day: day))!
    }

    private func completedEntry(on day: Int) -> DayEntry {
        let entry = DayEntry(date: date(day))
        entry.crossfit = true
        entry.inBedBy1145 = true
        entry.reading = true
        entry.noCheating = true
        entry.meal1 = true
        entry.meal2 = true
        entry.fruit1 = true
        entry.fruit2 = true
        entry.shake1 = true
        entry.shake2 = true
        return entry
    }

    private func legacyChallenge() -> ChallengeState {
        let state = ChallengeState(startDate: date(1))
        state.fishOilRequiredFrom = date(6)
        state.fishOilHistoryMigrated = false
        return state
    }

    @Test func fishOilIsRequiredFromTheCutoffIncludingToday() {
        let state = legacyChallenge()
        let yesterday = completedEntry(on: 5)
        let today = completedEntry(on: 6)

        state.migrateFishOilHistory(on: date(6), entries: [yesterday, today], calendar: calendar)
        #expect(state.fishOilHistoryMigrated)
        #expect(yesterday.fishOil)
        #expect(yesterday.allComplete(waterMetGoal: true, photoTaken: true))
        #expect(!today.fishOil)
        #expect(!today.allComplete(waterMetGoal: true, photoTaken: true))
        today.fishOil = true
        #expect(today.allComplete(waterMetGoal: true, photoTaken: true))
        #expect(!yesterday.allComplete(waterMetGoal: false, photoTaken: true))
        #expect(!yesterday.allComplete(waterMetGoal: true, photoTaken: false))
    }

    @Test func firstLaunchCutoffDoesNotMoveOnLaterLaunches() {
        let state = legacyChallenge()
        let older = completedEntry(on: 5)
        let missedFishOil = completedEntry(on: 7)
        state.migrateFishOilHistory(on: date(9), entries: [older, missedFishOil], calendar: calendar)
        state.migrateFishOilHistory(on: date(10), entries: [older, missedFishOil], calendar: calendar)
        #expect(state.fishOilRequiredFrom == date(6))
        #expect(older.fishOil)
        #expect(!missedFishOil.fishOil)
        #expect(!missedFishOil.checklistComplete)
    }

    @Test func savedProgressPreservesChecklistValuesPrizesAndRequirementDate() throws {
        let container = try ModelContainer(for: DayEntry.self, ChallengeState.self, WeeklyPrize.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let state = legacyChallenge()
        let entry = completedEntry(on: 1)
        state.skippedDates = [date(2)]
        context.insert(state)
        context.insert(entry)
        context.insert(WeeklyPrize(weekNumber: 1, prize: "A reward"))
        state.migrateFishOilHistory(on: date(6), entries: [entry], calendar: calendar)
        #expect(state.recordCompletion(for: entry, dayKey: "2026-09-01", waterMetGoal: true, photoTaken: true))
        try context.save()
        let fresh = ModelContext(container)
        let savedState = try #require(fresh.fetch(FetchDescriptor<ChallengeState>()).first)
        let savedEntry = try #require(fresh.fetch(FetchDescriptor<DayEntry>()).first)
        #expect(savedState.startDate == date(1))
        #expect(savedState.skippedDates == [date(2)])
        #expect(savedState.completedDayKeys == ["2026-09-01"])
        #expect(savedState.fishOilRequiredFrom == date(6))
        #expect(savedState.fishOilHistoryMigrated)
        #expect(savedEntry.checklistComplete)
        #expect(savedEntry.fishOil)
        #expect(try fresh.fetch(FetchDescriptor<WeeklyPrize>()).first?.prize == "A reward")
    }

    @Test func migrationDoesNotRunAgainAfterReopeningTheDatabase() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Leave cleanup to the temporary directory lifecycle; SwiftData may still hold open file handles.
        let schema = Schema([DayEntry.self, ChallengeState.self, WeeklyPrize.self])
        let configuration = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("test.store"))

        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(container)
            let state = legacyChallenge()
            let entry = completedEntry(on: 5)
            context.insert(state)
            context.insert(entry)
            state.migrateFishOilHistory(on: date(6), entries: [entry], calendar: calendar)
            #expect(state.recordCompletion(for: entry, dayKey: "2026-09-05", waterMetGoal: true, photoTaken: true))
            try context.save()
        }

        let reopened = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(reopened)
        let state = try #require(context.fetch(FetchDescriptor<ChallengeState>()).first)
        let entry = try #require(context.fetch(FetchDescriptor<DayEntry>()).first)
        #expect(state.fishOilHistoryMigrated)
        #expect(entry.fishOil)

        // An old entry changed after migration must not be automatically filled in again.
        entry.fishOil = false
        state.migrateFishOilHistory(on: date(10), entries: [entry], calendar: calendar)
        #expect(!entry.fishOil)
        #expect(state.completedDayKeys == ["2026-09-05"])
        #expect(state.fishOilRequiredFrom == date(6))
        #expect(ChallengeState(startDate: date(10)).fishOilHistoryMigrated)
    }

    @Test func unsavedMigrationRemainsPendingWhenReloaded() throws {
        let container = try ModelContainer(for: DayEntry.self, ChallengeState.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let state = legacyChallenge()
        state.fishOilRequiredFrom = nil
        let entry = completedEntry(on: 5)
        context.insert(state)
        context.insert(entry)
        try context.save()

        state.migrateFishOilHistory(on: date(6), entries: [entry], calendar: calendar)
        #expect(state.fishOilHistoryMigrated)
        #expect(entry.fishOil)
        context.rollback()

        // Check persisted data through a fresh context, as on the next app launch.
        let retryContext = ModelContext(container)
        let pendingState = try #require(retryContext.fetch(FetchDescriptor<ChallengeState>()).first)
        let pendingEntry = try #require(retryContext.fetch(FetchDescriptor<DayEntry>()).first)
        #expect(!pendingState.fishOilHistoryMigrated)
        #expect(pendingState.fishOilRequiredFrom == nil)
        #expect(!pendingEntry.fishOil)
        pendingState.migrateFishOilHistory(on: date(6), entries: [pendingEntry], calendar: calendar)
        try retryContext.save()
        #expect(pendingState.fishOilHistoryMigrated)
        #expect(pendingState.fishOilRequiredFrom == date(6))
        #expect(pendingEntry.fishOil)
    }

    @Test func progressOnlyAdvancesOncePerCompletedDay() {
        let state = ChallengeState(startDate: date(1))
        let first = completedEntry(on: 1)
        let firstKey = "2026-09-01"
        #expect(!state.recordCompletion(for: first, dayKey: firstKey, waterMetGoal: true, photoTaken: true))
        first.fishOil = true
        #expect(!state.recordCompletion(for: first, dayKey: firstKey, waterMetGoal: false, photoTaken: true))
        #expect(!state.recordCompletion(for: first, dayKey: firstKey, waterMetGoal: true, photoTaken: false))
        #expect(state.completedDayKeys.isEmpty)
        #expect(state.recordCompletion(for: first, dayKey: firstKey, waterMetGoal: true, photoTaken: true))
        first.reading = false

        let skipped = DayEntry(date: date(2))
        #expect(!state.recordCompletion(for: skipped, dayKey: "2026-09-02", waterMetGoal: true, photoTaken: true))
        #expect(state.completedDayKeys == [firstKey])
        first.reading = true
        #expect(!state.recordCompletion(for: first, dayKey: firstKey, waterMetGoal: true, photoTaken: true))

        let later = completedEntry(on: 9)
        later.fishOil = true
        #expect(state.recordCompletion(for: later, dayKey: "2026-09-09", waterMetGoal: true, photoTaken: true))
        #expect(state.completedDayKeys == [firstKey, "2026-09-09"])
    }

    @Test func photoNumbersFollowSavedCompletionOrderAcrossGaps() throws {
        let state = ChallengeState(startDate: date(2))
        let beforeChallenge = completedEntry(on: 1)
        beforeChallenge.fishOil = true
        #expect(!state.recordCompletion(for: beforeChallenge, dayKey: "2026-09-01", waterMetGoal: true, photoTaken: true))

        let later = completedEntry(on: 9)
        later.fishOil = true
        state.recordCompletion(for: later, dayKey: "2026-09-09", waterMetGoal: true, photoTaken: true)
        // An older day credited after a late water log keeps the existing photo in its slot.
        let lateCredit = completedEntry(on: 2)
        lateCredit.fishOil = true
        state.recordCompletion(for: lateCredit, dayKey: "2026-09-02", waterMetGoal: true, photoTaken: true)

        let first = try #require(PhotoEntry(dayKey: "2026-09-09", completedDayKeys: state.completedDayKeys))
        let second = try #require(PhotoEntry(dayKey: "2026-09-02", completedDayKeys: state.completedDayKeys))
        let uncredited = try #require(PhotoEntry(dayKey: "2026-09-03", completedDayKeys: state.completedDayKeys))
        #expect(first.title == "Day 1")
        #expect(second.title == "Day 2")
        #expect(uncredited.dayNumber == nil)
        #expect(!uncredited.title.isEmpty)
    }

    @Test func progressStopsAtTheFinalPrizeMilestone() {
        let state = ChallengeState(startDate: date(1))
        for day in 1...76 {
            let entry = completedEntry(on: day)
            entry.fishOil = true
            let credited = state.recordCompletion(
                for: entry, dayKey: PhotoStore.dayKey(for: entry.date), waterMetGoal: true, photoTaken: true
            )
            #expect(credited == (day <= 75))
        }
        #expect(state.completedDayKeys.count == 75)
        #expect(state.completedDayKeys.count == WeeklyPrize.unlockDay(for: WeeklyPrize.totalWeeks))
    }
}
