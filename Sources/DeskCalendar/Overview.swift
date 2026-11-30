import SwiftUI

enum OverviewPeriod: String, CaseIterable {
    case all = "全部任务", today = "今天", week = "本周", month = "本月", day = "指定日期"

    var symbol: String {
        switch self {
        case .all: return "tray.full"
        case .today: return "sun.max"
        case .week: return "calendar.day.timeline.left"
        case .month: return "calendar"
        case .day: return "calendar.badge.clock"
        }
    }

    func range(today: Day, selected: Day) -> ClosedRange<Day>? {
        switch self {
        case .all: return nil
        case .today: return today...today
        case .week: return today.weekStart...today.weekStart.adding(6)
        case .month: return today.monthStart...today.monthStart.adding(today.monthLength - 1)
        case .day: return selected...selected
        }
    }
}

enum OverviewStatus: String, CaseIterable {
    case all = "全部状态", open = "未完成", done = "已完成"
}

struct OverviewFilter: Equatable {
    var query = ""
    var status = OverviewStatus.all
    var priority: Priority?

    func groups(_ tasks: [CalendarTask], in range: ClosedRange<Day>?) -> [(day: Day, items: [CalendarTask])] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = tasks.filter { item in
            if let range, item.start > range.upperBound || item.end < range.lowerBound { return false }
            if let priority, item.priority != priority { return false }
            if status == .done && !item.finished || status == .open && item.finished { return false }
            return needle.isEmpty || item.title.localizedCaseInsensitiveContains(needle)
        }
        let grouped = Dictionary(grouping: matching) { max($0.start, range?.lowerBound ?? $0.start) }
        return grouped.keys.sorted().map { day in
            (day, grouped[day, default: []].sorted { lhs, rhs in
                if lhs.finished != rhs.finished { return !lhs.finished }
                if lhs.priority != rhs.priority { return lhs.priority.rawValue > rhs.priority.rawValue }
                if lhs.due != rhs.due { return lhs.due < rhs.due }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            })
        }
    }
}

struct Overview: View {
    @ObservedObject var space: Workspace
    @ObservedObject var store: TaskStore
    @ViewState private var period = OverviewPeriod.all
    @ViewState private var selectedDate = Date()
    @ViewState private var filter = OverviewFilter()

    var body: some View {
        GeometryReader { bounds in
            let narrow = bounds.size.width < 640
            HStack(spacing: 0) {
                if !narrow {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("日期目录").font(.caption.bold()).foregroundStyle(.secondary).padding(.leading, 8)
                        ForEach(OverviewPeriod.allCases, id: \.self) { value in
                            Button { period = value } label: {
                                Label(value.rawValue, systemImage: value.symbol)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(period == value ? Color.accentColor.opacity(0.15) : .clear,
                                        in: RoundedRectangle(cornerRadius: 7))
                            .accessibilityAddTraits(period == value ? .isSelected : [])
                        }
                        Spacer()
                        updatesButton
                    }.padding(12).frame(width: 142).background(.bar)
                    Divider()
                }
                content(narrow: narrow)
            }
        }
    }

    private var updatesButton: some View {
        Button("检查更新") { space.checkForUpdates() }.controlSize(.small)
    }

    private func content(narrow: Bool) -> some View {
        let range = period.range(today: space.today, selected: Day(selectedDate))
        let groups = filter.groups(store.tasks, in: range)
        let singleDay = range.flatMap { $0.lowerBound == $0.upperBound ? $0.lowerBound : nil }
        let count = groups.reduce(0) { $0 + $1.items.count }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                if narrow {
                    Picker("日期目录", selection: $period) {
                        ForEach(OverviewPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().fixedSize()
                } else {
                    Text(period.rawValue).font(.title2.bold())
                }
                Spacer()
                if narrow { updatesButton }
                Button { space.edit(CalendarTask(on: singleDay ?? space.today)) } label: {
                    Label("新增待办", systemImage: "plus")
                }
            }
            HStack {
                if period == .day {
                    DatePicker("日期", selection: $selectedDate, displayedComponents: .date).labelsHidden().fixedSize()
                } else if let range {
                    Text(dateSpan(range.lowerBound, range.upperBound)).foregroundStyle(.secondary)
                }
                Spacer()
                if let singleDay {
                    let done = groups.flatMap(\.items).filter { $0.checked.contains(singleDay) }.count
                    Text("当日已完成 \(done)/\(count) 项").foregroundStyle(.secondary)
                } else {
                    Text("\(count) 项任务").foregroundStyle(.secondary)
                }
            }.font(.callout)
            HStack(spacing: 8) {
                TextField("搜索任务标题", text: $filter.query).textFieldStyle(.roundedBorder)
                Picker("任务状态", selection: $filter.status) {
                    ForEach(OverviewStatus.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().fixedSize()
                Picker("优先级", selection: $filter.priority) {
                    Text("全部优先级").tag(nil as Priority?)
                    ForEach(Priority.allCases.reversed()) { Text("\($0.label)优先级").tag(Optional($0)) }
                }.labelsHidden().fixedSize()
            }
            Divider()
            if groups.isEmpty {
                VStack(spacing: 10) {
                    Text(store.tasks.isEmpty ? "还没有待办" : "没有符合条件的待办").font(.headline)
                    if filter != OverviewFilter() {
                        Button("清除筛选") { filter = OverviewFilter() }
                    } else if period != .all && !store.tasks.isEmpty {
                        Button("查看全部任务") { period = .all }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups, id: \.day) { group in
                            Text(group.day.label("yyyy年M月d日 EEEE"))
                                .font(.headline).padding(.top, 10).padding(.bottom, 5)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(group.items) { item in
                                Button { space.edit(item) } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(item.title).font(.body.weight(.semibold)).lineLimit(2)
                                            Spacer(minLength: 8)
                                            Text("\(item.priority.label)优先级").font(.caption)
                                                .foregroundStyle(.secondary)
                                            Circle().fill(item.priority.color).frame(width: 7, height: 7)
                                        }
                                        Label(dateSpan(item.start, item.end), systemImage: "calendar")
                                            .font(.callout)
                                        HStack {
                                            Text("截止 \(item.due.label("yyyy/M/d"))")
                                            Spacer()
                                            if let singleDay {
                                                Text(item.checked.contains(singleDay) ? "当日已完成" : "当日待办")
                                            }
                                            Text("已完成 \(item.checked.count)/\(item.total) 天")
                                        }.font(.caption).foregroundStyle(.secondary)
                                    }.padding(.vertical, 9).padding(.horizontal, 4).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Divider()
                            }
                        }
                    }
                }
            }
        }.padding(narrow ? 14 : 20)
    }

    private func dateSpan(_ start: Day, _ end: Day) -> String {
        if start == end { return start.label("yyyy年M月d日 EEE") }
        let endFormat = start.label("yyyy") == end.label("yyyy") ? "M月d日 EEE" : "yyyy年M月d日 EEE"
        return "\(start.label("yyyy年M月d日 EEE")) – \(end.label(endFormat))"
    }
}
