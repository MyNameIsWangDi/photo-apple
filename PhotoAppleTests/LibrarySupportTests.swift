import Foundation
import Testing
@testable import PhotoApple

@MainActor
struct LibrarySupportTests {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }

    @Test func dayTitleMatchesTodayAndYesterday() throws {
        let calendar = makeCalendar()
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 15)))
        let today = calendar.startOfDay(for: now)
        #expect(PhotoLibraryModel.dayTitle(for: today, relativeTo: now, calendar: calendar) == "今天")

        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        #expect(PhotoLibraryModel.dayTitle(for: yesterday, relativeTo: now, calendar: calendar) == "昨天")
    }

    @Test func dayTitleFormatsSameYearAndOlderDates() throws {
        let calendar = makeCalendar()
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 15)))

        let sameYear = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let sameYearTitle = PhotoLibraryModel.dayTitle(for: sameYear, relativeTo: now, calendar: calendar)
        #expect(sameYearTitle.contains("3月8日"))
        #expect(!sameYearTitle.contains("2026"))

        let older = try #require(calendar.date(from: DateComponents(year: 2025, month: 5, day: 1)))
        let olderTitle = PhotoLibraryModel.dayTitle(for: older, relativeTo: now, calendar: calendar)
        #expect(olderTitle.contains("2025"))
        #expect(olderTitle.contains("5月1日"))
    }

    @Test func selectionStateHelpersWork() {
        let model = PhotoLibraryModel()
        #expect(model.selectedIDs.isEmpty)
        #expect(model.selectionCount == 0)
        #expect(!model.allSelected)

        model.isSelecting = true
        model.toggleSelecting()
        #expect(!model.isSelecting)
        #expect(model.selectedIDs.isEmpty)
    }
}