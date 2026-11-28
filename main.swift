import SwiftUI
import AppKit
import UserNotifications

// MARK: - Model & storage

struct TaskItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var done = false
    var created = Date()
}

final class Store: ObservableObject {
    @Published var tasks: [TaskItem] = [] {
        didSet { save(); onChange?() }
    }
    var onChange: (() -> Void)?
    private let url: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MenuTasks")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("tasks.json")
        if let d = try? Data(contentsOf: url),
           let t = try? JSONDecoder().decode([TaskItem].self, from: d) {
            tasks = t
        }
    }

    var pending: [TaskItem] { tasks.filter { !$0.done } }

    private func save() {
        if let d = try? JSONEncoder().encode(tasks) { try? d.write(to: url, options: .atomic) }
    }
}

// MARK: - UI

struct TaskView: View {
    @ObservedObject var store: Store
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Add a task…", text: $text).onSubmit(add)
                Button("Add", action: add)
            }
            if store.tasks.isEmpty {
                Text("Nothing pending 🎉").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(store.tasks) { t in
                        HStack {
                            Button { toggle(t) } label: {
                                Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                            }.buttonStyle(.plain)
                            Text(t.title)
                                .strikethrough(t.done)
                                .foregroundStyle(t.done ? .secondary : .primary)
                            Spacer()
                            Button { store.tasks.removeAll { $0.id == t.id } } label: {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                }
            }.frame(maxHeight: 300)
            Divider()
            HStack {
                Button("Clear completed") { store.tasks.removeAll { $0.done } }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding()
        .frame(width: 320)
    }

    func add() {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        store.tasks.append(TaskItem(title: s))
        text = ""
    }

    func toggle(_ t: TaskItem) {
        if let i = store.tasks.firstIndex(where: { $0.id == t.id }) { store.tasks[i].done.toggle() }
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
