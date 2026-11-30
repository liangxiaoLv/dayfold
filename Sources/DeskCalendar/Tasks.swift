import SwiftUI

struct TaskEditor: View {
    let space: Workspace
    let close: () -> Void
    @ViewState private var draft: CalendarTask
    @ViewState private var clock: Date
    @ViewState private var problem: String?
    @ViewState private var saving = false
    @ViewState private var deleting = false
    @FocusState private var titleFocused: Bool
    private let existing: Bool

    init(space: Workspace, item: CalendarTask, close: @escaping () -> Void) {
        self.space = space
        self.close = close
        existing = space.store.tasks.contains { $0.id == item.id }
        _draft = State(initialValue: item)
        let minute = item.reminderMinute ?? 540
        _clock = State(initialValue: Day.local.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: item.due.date) ?? item.due.date)
    }
    private var minute: Int { Day.local.component(.hour, from: clock) * 60 + Day.local.component(.minute, from: clock) }
    private func date(_ path: WritableKeyPath<CalendarTask, Day>) -> Binding<Date> {
        Binding(get: { draft[keyPath: path].date }, set: {
            let value = Day($0)
            if path == \CalendarTask.start && draft.end < value { draft.end = value }
            draft[keyPath: path] = value
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("任务标题", text: $draft.title).textFieldStyle(.roundedBorder)
                .font(.title3).focused($titleFocused).accessibilityLabel("任务标题")
            Form {
                Picker("优先级", selection: $draft.priority) {
                    ForEach(Priority.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented)
                Section {
                    DatePicker("开始日期", selection: date(\.start), displayedComponents: .date)
                    DatePicker("结束日期", selection: date(\.end), in: draft.start.date..., displayedComponents: .date)
                }
                Section {
                    DatePicker("截止日期", selection: date(\.due), displayedComponents: .date)
                    Toggle("截止日提醒", isOn: Binding(get: { draft.reminderMinute != nil }, set: { draft.reminderMinute = $0 ? minute : nil }))
                    if draft.reminderMinute != nil {
                        DatePicker("提醒时间", selection: $clock, displayedComponents: .hourAndMinute)
                    }
                }
            }.formStyle(.grouped)
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if existing {
                    Button(role: .destructive) { deleting = true } label: { Image(systemName: "trash") }.help("删除整项任务")
                }
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction)
                Button("保存") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving)
            }
        }.padding(18).disabled(saving)
            .onAppear { titleFocused = true }
            .alert("删除整项任务？", isPresented: $deleting) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    do { try space.store.delete(draft.id); close() } catch { problem = error.localizedDescription }
                }
            } message: { Text("此任务和每天的完成记录将一起移除。") }
    }
    @MainActor private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            if draft.reminderMinute != nil {
                draft.reminderMinute = minute
                let old = space.store.tasks.first { $0.id == draft.id }
                if old?.due != draft.due || old?.reminderMinute != draft.reminderMinute {
                    var pending = draft
                    pending.checked = []
                    guard let when = pending.reminderDate, when > Date() else {
                        problem = "请选择将来的提醒时间，或关闭截止日提醒。"; return
                    }
                    guard try await space.reminders.authorize() else {
                        problem = "请在系统设置的「通知」中允许折历发送通知，或关闭此任务的提醒后保存。"; return
                    }
                }
            }
            try space.store.save(draft)
            close()
        } catch { problem = error.localizedDescription }
    }
}
