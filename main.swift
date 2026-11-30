import SwiftUI
import AppKit
import UserNotifications

// MARK: - Model & storage

struct SubTask: Identifiable, Codable {
    var id = UUID()
    var title: String
    var done = false
}

struct TaskItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var done = false
    var created = Date()
    var subtasks: [SubTask] = []

    init(title: String) { self.title = title }

    // Backward compatible with tasks saved before subtasks existed
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        subtasks = try c.decodeIfPresent([SubTask].self, forKey: .subtasks) ?? []
    }
}

struct HistoryItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var created = Date()
    var clearedAt = Date()
    var subtasks: [SubTask] = []
}

final class Store: ObservableObject {
    static let historyRetentionDays = 30

    @Published var tasks: [TaskItem] = [] {
        didSet { saveTasks(); onChange?() }
    }
    @Published var history: [HistoryItem] = [] {
        didSet { saveHistory() }
    }
    var onChange: (() -> Void)?
    private let url: URL
    private let historyURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MenuTasks")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("tasks.json")
        historyURL = dir.appendingPathComponent("history.json")
        if let d = try? Data(contentsOf: url),
           let t = try? JSONDecoder().decode([TaskItem].self, from: d) {
            tasks = t
        }
        if let d = try? Data(contentsOf: historyURL),
           let h = try? JSONDecoder().decode([HistoryItem].self, from: d) {
            history = h
        }
        pruneHistory()
    }

    var pending: [TaskItem] { tasks.filter { !$0.done } }
    var recentHistory: [HistoryItem] {
        history.sorted { $0.clearedAt > $1.clearedAt }
    }

    /// Checked tasks leave the list and are kept in history for 30 days.
    func clearCompleted() {
        let now = Date()
        let archived = tasks.filter(\.done).map {
            HistoryItem(title: $0.title, created: $0.created, clearedAt: now, subtasks: $0.subtasks)
        }
        guard !archived.isEmpty else { return }
        history.append(contentsOf: archived)
        tasks.removeAll { $0.done }
        pruneHistory()
    }

    /// Drops history older than 30 days. Safe to call on launch and while the app stays open.
    func pruneHistory() {
        let cutoff = Calendar.current.date(
            byAdding: .day, value: -Self.historyRetentionDays, to: Date()
        ) ?? .distantPast
        let kept = history.filter { $0.clearedAt >= cutoff }
        if kept.count != history.count { history = kept }
    }

    private func saveTasks() {
        if let d = try? JSONEncoder().encode(tasks) { try? d.write(to: url, options: .atomic) }
    }

    private func saveHistory() {
        if let d = try? JSONEncoder().encode(history) { try? d.write(to: historyURL, options: .atomic) }
    }
}

// MARK: - UI

struct TaskView: View {
    @ObservedObject var store: Store
    @State private var text = ""
    @State private var expanded: Set<UUID> = []
    @State private var addingTo: UUID? = nil
    @State private var subText = ""
    @State private var showHistory = false

    var body: some View {
        Group {
            if showHistory {
                HistoryView(store: store) { showHistory = false }
            } else {
                taskList
            }
        }
    }

    var taskList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Add a task…", text: $text).onSubmit(add)
                Button("Add", action: add)
            }
            if store.tasks.isEmpty {
                Text("Nothing pending 🎉").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.tasks) { t in taskRow(t) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 360)
            Divider()
            HStack {
                Button("Clear completed") { store.clearCompleted() }
                Spacer()
                Button("History") { showHistory = true }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding()
        .frame(width: 340)
    }

    @ViewBuilder
    func taskRow(_ t: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button { toggle(t.id) } label: {
                    Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                }.buttonStyle(.plain)
                Text(t.title)
                    .strikethrough(t.done)
                    .foregroundStyle(t.done ? .secondary : .primary)
                if !t.subtasks.isEmpty {
                    Text("\(t.subtasks.filter { $0.done }.count)/\(t.subtasks.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    expanded.insert(t.id)
                    addingTo = (addingTo == t.id) ? nil : t.id
                    subText = ""
                } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain).help("Add subtask")
                if !t.subtasks.isEmpty {
                    Button {
                        if expanded.contains(t.id) { expanded.remove(t.id) } else { expanded.insert(t.id) }
                    } label: {
                        Image(systemName: expanded.contains(t.id) ? "chevron.up" : "chevron.down")
                    }.buttonStyle(.plain)
                }
                Button { store.tasks.removeAll { $0.id == t.id } } label: {
                    Image(systemName: "trash")
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if expanded.contains(t.id) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(t.subtasks) { s in
                        HStack {
                            Button { toggleSub(t.id, s.id) } label: {
                                Image(systemName: s.done ? "checkmark.square.fill" : "square")
                            }.buttonStyle(.plain)
                            Text(s.title)
                                .strikethrough(s.done)
                                .foregroundStyle(s.done ? .secondary : .primary)
                                .font(.callout)
                            Spacer()
                            Button { deleteSub(t.id, s.id) } label: {
                                Image(systemName: "xmark")
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    if addingTo == t.id {
                        TextField("Add subtask…", text: $subText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addSub(t.id) }
                    }
                }.padding(.leading, 24)
            }
        }
    }

    func add() {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        store.tasks.append(TaskItem(title: s))
        text = ""
    }

    func idx(_ id: UUID) -> Int? { store.tasks.firstIndex { $0.id == id } }

    // Completing a task completes all its subtasks (and vice versa)
    func toggle(_ id: UUID) {
        guard let i = idx(id) else { return }
        let newValue = !store.tasks[i].done
        store.tasks[i].done = newValue
        for j in store.tasks[i].subtasks.indices { store.tasks[i].subtasks[j].done = newValue }
    }

    // Task auto-completes when its last subtask is checked
    func toggleSub(_ id: UUID, _ sid: UUID) {
        guard let i = idx(id), let j = store.tasks[i].subtasks.firstIndex(where: { $0.id == sid }) else { return }
        store.tasks[i].subtasks[j].done.toggle()
        store.tasks[i].done = store.tasks[i].subtasks.allSatisfy { $0.done }
    }

    func deleteSub(_ id: UUID, _ sid: UUID) {
        guard let i = idx(id) else { return }
        store.tasks[i].subtasks.removeAll { $0.id == sid }
        if !store.tasks[i].subtasks.isEmpty {
            store.tasks[i].done = store.tasks[i].subtasks.allSatisfy { $0.done }
        }
    }

    func addSub(_ id: UUID) {
        let s = subText.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, let i = idx(id) else { return }
        store.tasks[i].subtasks.append(SubTask(title: s))
        store.tasks[i].done = false
        subText = ""
    }
}

struct HistoryView: View {
    @ObservedObject var store: Store
    var onBack: () -> Void

    private static let clearedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("d MMM, h:mm a")
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                    Text("Tasks")
                }
                .buttonStyle(.plain)
                Spacer()
                Text("History").font(.headline)
            }
            if store.recentHistory.isEmpty {
                Text("Nothing cleared in the last \(Store.historyRetentionDays) days")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.recentHistory) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(Self.clearedFormatter.string(from: item.clearedAt))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if !item.subtasks.isEmpty {
                                ForEach(item.subtasks) { s in
                                    Text(s.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 8)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 360)
            Text("Kept for \(Store.historyRetentionDays) days")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 340)
        .onAppear { store.pruneHistory() }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var item: NSStatusItem!
    let popover = NSPopover()
    var timer: Timer?
    let lateHour = 18  // 6 PM

    var isLate: Bool { Calendar.current.component(.hour, from: Date()) >= lateHour }

    func applicationDidFinishLaunching(_ n: Notification) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.action = #selector(toggle)
        item.button?.target = self
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: TaskView(store: store))
        store.onChange = { [weak self] in self?.refresh() }
        refresh()

        // Re-check every minute; nag every 15 min after 6 PM
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.refresh()
            self.store.pruneHistory()
            let m = Calendar.current.component(.minute, from: Date())
            if self.isLate, !self.store.pending.isEmpty, m % 15 == 0 { self.notify("Reminder") }
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.notifyIfLate("Before you go")
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.showIfPending()
        }
        ws.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            self?.blockingAlert()
        }
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.notifyIfLate("Before you go")
        }
        dn.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.showIfPending()
        }
    }

    func refresh() {
        let n = store.pending.count
        guard let b = item.button else { return }
        b.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Tasks")
        let color: NSColor = (isLate && n > 0) ? .systemRed : .labelColor
        b.attributedTitle = NSAttributedString(
            string: n > 0 ? " \(n)" : "",
            attributes: [.foregroundColor: color])
        b.contentTintColor = (isLate && n > 0) ? .systemRed : nil
    }

    @objc func toggle() {
        if popover.isShown { popover.performClose(nil) } else { show() }
    }

    func show() {
        guard let b = item.button else { return }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showIfPending() {
        refresh()
        guard isLate, !store.pending.isEmpty else { return }
        notify("Still pending")
        show()
    }

    func notifyIfLate(_ title: String) {
        guard isLate, !store.pending.isEmpty else { return }
        notify(title)
    }

    func notify(_ title: String) {
        let list = store.pending.prefix(5).map { "• \($0.title)" }.joined(separator: "\n")
        let c = UNMutableNotificationContent()
        c.title = "\(title): \(store.pending.count) pending"
        c.body = list
        c.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    // Shutdown / restart / log out: macOS lets apps show a dialog that delays it
    func blockingAlert() {
        guard isLate, !store.pending.isEmpty else { return }
        let a = NSAlert()
        a.messageText = "\(store.pending.count) task(s) still pending"
        a.informativeText = store.pending.map { "• \($0.title)" }.joined(separator: "\n")
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
