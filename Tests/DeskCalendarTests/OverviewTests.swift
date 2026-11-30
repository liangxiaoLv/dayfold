import Foundation
import Testing
@testable import DeskCalendar

struct OverviewTests {
    let today = Day(Day.local.date(from: DateComponents(year: 2026, month: 11, day: 30))!)

    @Test func periodsUseScheduledDaysAcrossMonthBoundaries() {
        var task = CalendarTask(on: today.adding(-3))
        task.end = today.adding(3)
        task.due = today.adding(12)
        var deadlineOnly = CalendarTask(on: today.adding(-8))
        deadlineOnly.due = today
        let filter = OverviewFilter()
        let week = OverviewPeriod.week.range(today: today, selected: today)
        #expect(week == today...today.adding(6))
        let groups = filter.groups([task, deadlineOnly], in: week)
        #expect(groups.map(\.day) == [today])
        #expect(groups.flatMap(\.items) == [task])
        for day in [task.start, task.end, task.end.adding(1)] {
            let range = OverviewPeriod.day.range(today: today, selected: day)
            #expect(filter.groups([task], in: range).flatMap(\.items) == (day <= task.end ? [task] : []))
        }
        let december = OverviewPeriod.month.range(today: today.adding(1), selected: today)
        #expect(filter.groups([task], in: december).map(\.day) == [today.adding(1)])
    }

    @Test func combinedFiltersUseWholeTaskCompletion() {
        var task = CalendarTask(on: today)
        task.title = "Design Review"
        task.priority = .high
        task.end = today.adding(1)
        task.checked = [today]
        var other = task
        other.id = UUID()
        other.priority = .low
        let range = today...today
        var filter = OverviewFilter(query: " review ", status: .open, priority: .high)
        #expect(filter.groups([task, other], in: range).flatMap(\.items) == [task])
        filter.status = .done
        #expect(filter.groups([task], in: range).isEmpty)
        task.checked.insert(task.end)
        #expect(filter.groups([task], in: range).flatMap(\.items) == [task])
    }
}
