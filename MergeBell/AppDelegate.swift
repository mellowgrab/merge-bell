import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

struct Todo {
    let id: Int
    let action: String
    let ref: String
    let title: String
    let url: URL
    let isMergeRequest: Bool
}

struct AppError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private let fetchTimeout: TimeInterval = 60
    private let maxSeparateNotifications = 3
    private let seenKey = "seenTodoIDs"
    private let session = URLSession(configuration: .ephemeral)

    private let actions = [
        "review_requested": "Review requested",
        "assigned": "Assigned",
        "mentioned": "Mentioned",
        "directly_addressed": "Mentioned",
        "approval_required": "Approval required",
        "build_failed": "Pipeline failed",
        "unmergeable": "Cannot be merged",
        "marked": "To-do added",
        "review_submitted": "Review submitted",
        "merge_train_removed": "Removed from merge train",
        "member_access_requested": "Access requested",
    ]

    private var config = Config.load()
    private lazy var token = Keychain.read()
    private var settingsVersion = 0
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var draft: SettingsDraft?
    private var timer: Timer?
    private var todos: [Todo] = []
    private var lastError: String?
    private var checkedAt: Date?
    private var isRefreshing = false

    private var todosURL: URL {
        (config.baseURL ?? URL(string: Config.defaultGitLabURL)!).appending(path: "dashboard/todos")
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = menuBarIcon()
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.setAccessibilityLabel(AppInfo.name)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        scheduleTimer()
        render()
        refresh()

        if config.source == .token, token.isEmpty {
            openSettings()
        }
        if CommandLine.arguments.contains("--test-notification") {
            sendTestNotification()
        }
    }

    private func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            strokeMergeRequest(in: NSRect(x: -2, y: -2, width: 22, height: 22), lineWidth: 1.7)

            return true
        }
        image.isTemplate = true

        return image
    }

    // An LSUIElement app has no menu bar, so without these items ⌘V/⌘C/⌘A/⌘W do nothing in the Settings window.
    private func installMainMenu() {
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let mainMenu = NSMenu()
        for submenu in [NSMenu(title: AppInfo.name), editMenu, windowMenu] {
            let item = NSMenuItem()
            item.submenu = submenu
            mainMenu.addItem(item)
        }
        NSApp.mainMenu = mainMenu
    }

    private func scheduleTimer() {
        let interval = TimeInterval(config.refreshMinutes * 60)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = min(60, interval / 10)
    }

    @objc private func didWake() {
        // The network is usually not back yet right at wake.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            self?.scheduleTimer()
            self?.refresh()
        }
    }

    @objc private func refresh() {
        guard !isRefreshing else {
            return
        }

        isRefreshing = true
        render()
        let config = config
        let token = config.source == .token ? token : ""
        let version = settingsVersion
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try self.fetchTodos(config, token: token) }
            DispatchQueue.main.async {
                self.isRefreshing = false
                guard version == self.settingsVersion else {
                    self.refresh()
                    return
                }
                self.apply(result)
            }
        }
    }

    private func fetchTodos(_ config: Config, token: String) throws -> [Todo] {
        guard let base = config.baseURL else {
            throw AppError(message: "The GitLab URL in Settings isn't valid")
        }

        let data: Data
        switch config.source {
        case .token:
            data = try fetchWithToken(base, token: token)
        #if GLAB
        case .glab:
            data = try fetchWithGlab(base, glab: config.glabPath)
        #endif
        }
        guard let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw AppError(message: "Unexpected response from GitLab")
        }

        let fallback = base.appending(path: "dashboard/todos")

        return items.compactMap { describe($0, fallback: fallback) }
    }

    #if GLAB
    private func fetchWithGlab(_ base: URL, glab: String) throws -> Data {
        guard FileManager.default.isExecutableFile(atPath: glab) else {
            throw AppError(message: "glab not found at \(glab)")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: glab)
        process.arguments = [
            "api",
            "--hostname", base.host()! + (base.port.map { ":\($0)" } ?? ""),
            "todos?state=pending&per_page=100",
        ]
        let output = Pipe()
        let errorOutput = Pipe()
        process.standardOutput = output
        process.standardError = errorOutput
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + fetchTimeout) {
            if process.isRunning {
                process.terminate()
            }
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorOutput.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let lines = String(decoding: errorData.isEmpty ? data : errorData, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
            throw AppError(message: lines.last.map(String.init) ?? "glab exited with \(process.terminationStatus)")
        }

        return data
    }
    #endif

    private func fetchWithToken(_ base: URL, token: String) throws -> Data {
        guard !token.isEmpty else {
            throw AppError(message: "Add a GitLab token in Settings")
        }

        let url = base
            .appending(path: "api/v4/todos")
            .appending(queryItems: [URLQueryItem(name: "state", value: "pending"), URLQueryItem(name: "per_page", value: "100")])
        var request = URLRequest(url: url, timeoutInterval: fetchTimeout)
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")

        let done = DispatchSemaphore(value: 0)
        var data: Data?
        var response: URLResponse?
        var failure: Error?
        session.dataTask(with: request) {
            (data, response, failure) = ($0, $1, $2)
            done.signal()
        }.resume()
        done.wait()

        if let failure {
            throw AppError(message: failure.localizedDescription)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            return data ?? Data()
        case 401:
            throw AppError(message: "GitLab rejected the token (401)")
        case 403:
            throw AppError(message: "The token can't read to-dos (403), it needs the read_api scope")
        default:
            throw AppError(message: "GitLab answered with HTTP \(status)")
        }
    }

    private func describe(_ item: [String: Any], fallback: URL) -> Todo? {
        guard let id = item["id"] as? Int else {
            return nil
        }

        let target = item["target"] as? [String: Any] ?? [:]
        let project = (item["project"] as? [String: Any])?["path"] as? String ?? ""
        let targetType = item["target_type"] as? String ?? ""
        let prefix = ["MergeRequest": "!", "Issue": "#"][targetType] ?? ""
        let action = item["action_name"] as? String ?? ""
        let ref = (target["iid"] as? Int).map { "\(project) \(prefix)\($0)" } ?? project
        let title = target["title"] as? String ?? item["body"] as? String ?? ""
        let link = (item["target_url"] as? String).flatMap(URL.init(string:))

        return Todo(
            id: id,
            action: actions[action] ?? action.replacingOccurrences(of: "_", with: " ").capitalized,
            ref: ref,
            title: title.split(whereSeparator: \.isWhitespace).joined(separator: " "),
            url: link ?? fallback,
            isMergeRequest: targetType == "MergeRequest" && link != nil
        )
    }

    private func apply(_ result: Result<[Todo], Error>) {
        switch result {
        case .success(let fetched):
            // The very first check only records what is already pending, so it doesn't send a burst of notifications.
            let seen = UserDefaults.standard.array(forKey: seenKey) as? [Int]
            let new = seen.map { seen in fetched.filter { !seen.contains($0.id) } } ?? []
            UserDefaults.standard.set(fetched.map(\.id), forKey: seenKey)
            todos = fetched
            lastError = nil
            notify(new)
        case .failure(let error):
            lastError = error.localizedDescription
        }
        checkedAt = Date()
        render()
    }

    private func notify(_ new: [Todo]) {
        if new.count > maxSeparateNotifications {
            post(
                id: "summary-\(Int(Date().timeIntervalSince1970))",
                title: "GitLab",
                subtitle: "\(new.count) new to-dos",
                body: new.map(\.ref).joined(separator: ", "),
                url: todosURL
            )
            return
        }

        for todo in new {
            post(id: "todo-\(todo.id)", title: "GitLab: \(todo.action)", subtitle: todo.ref, body: todo.title, url: todo.url)
        }
    }

    private func post(id: String, title: String, subtitle: String, body: String, url: URL) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = .default
        content.userInfo = ["url": url.absoluteString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    @objc private func sendTestNotification() {
        post(
            id: "test-\(Int(Date().timeIntervalSince1970))",
            title: "GitLab: Review requested",
            subtitle: "example-project !1",
            body: "Test notification, click to open the To-Do List",
            url: todosURL
        )
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let link = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        }
        completionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    private func render() {
        statusItem.button?.title = (todos.isEmpty ? "" : " \(todos.count)") + (lastError == nil ? "" : " ⚠️")

        let menu = NSMenu()
        menu.autoenablesItems = false

        if let lastError {
            menu.addItem(info("Last check failed: \(lastError)", color: .systemRed))
        }
        if todos.isEmpty {
            menu.addItem(info("No pending to-dos"))
        }
        #if CLAUDE_REVIEW
        let canReview = NSWorkspace.shared.urlForApplication(toOpen: claudeNewSessionURL) != nil
        #endif
        for todo in todos {
            let item = action(truncated("\(todo.action): \(todo.ref)  \(todo.title)"), #selector(openLink(_:)))
            item.representedObject = todo.url
            item.toolTip = todo.title
            menu.addItem(item)
            #if CLAUDE_REVIEW
            if canReview, todo.isMergeRequest {
                let review = action(truncated("Review with Claude: \(todo.ref)  \(todo.title)"), #selector(reviewWithClaude(_:)))
                review.representedObject = todo.url
                review.toolTip = todo.title
                review.keyEquivalentModifierMask = .option
                review.isAlternate = true
                menu.addItem(review)
            }
            #endif
        }

        menu.addItem(.separator())
        let openList = action("Open To-Do List", #selector(openLink(_:)))
        openList.representedObject = todosURL
        menu.addItem(openList)

        let refreshItem = action(isRefreshing ? "Checking…" : "Refresh Now", #selector(refresh), key: "r")
        refreshItem.isEnabled = !isRefreshing
        menu.addItem(refreshItem)
        let testItem = action("Send Test Notification", #selector(sendTestNotification), key: "r")
        testItem.keyEquivalentModifierMask = [.command, .option]
        testItem.isAlternate = true
        menu.addItem(testItem)

        if let checkedAt {
            menu.addItem(info("Checked at \(checkedAt.formatted(date: .omitted, time: .shortened))"))
        }

        menu.addItem(.separator())
        menu.addItem(action("Settings…", #selector(openSettings), key: ","))
        let loginItem = action("Launch at Login", #selector(toggleLaunchAtLogin))
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(action("Quit \(AppInfo.name)", #selector(quit), key: "q"))

        statusItem.menu = menu
    }

    private func truncated(_ label: String) -> String {
        label.count > 90 ? String(label.prefix(89)) + "…" : label
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self

        return item
    }

    private func info(_ title: String, color: NSColor = .secondaryLabelColor) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: color])
        item.isEnabled = false

        return item
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            NSWorkspace.shared.open(url)
        }
    }

    #if CLAUDE_REVIEW
    // Claude Desktop fills the prompt box from q and never sends it by itself:
    // https://code.claude.com/docs/en/desktop#open-an-ssh-session-from-a-link
    private let claudeNewSessionURL = URL(string: "claude://code/new")!

    @objc private func reviewWithClaude(_ sender: NSMenuItem) {
        guard let mergeRequest = sender.representedObject as? URL else {
            return
        }

        let prompt = config.reviewMessage(for: mergeRequest)
        NSWorkspace.shared.open(claudeNewSessionURL.appending(queryItems: [URLQueryItem(name: "q", value: prompt)]))
    }
    #endif

    @objc private func openSettings() {
        if let window = settingsWindow, window.isVisible {
            bringToFront(window)
            return
        }

        let draft = SettingsDraft(config, token: token)
        self.draft = draft
        let window = settingsWindow ?? NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(AppInfo.name) Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let apply: () -> Void = { [weak self] in self?.applySettings() }
        #if GLAB
        let view = SettingsView(draft: draft, apply: apply, chooseGlab: { [weak self] in self?.chooseGlab() })
        #else
        let view = SettingsView(draft: draft, apply: apply)
        #endif
        let hosting = NSHostingController(rootView: view)
        window.contentViewController = hosting
        window.setContentSize(hosting.view.fittingSize)
        settingsWindow = window
        window.center()
        bringToFront(window)
    }

    // Since macOS 14 the system can decline activation for a menu bar app; orderFrontRegardless still puts the window
    // above other apps.
    private func bringToFront(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    #if GLAB
    private func chooseGlab() {
        guard let window = settingsWindow, let draft else {
            return
        }

        let panel = NSOpenPanel()
        panel.message = "Choose the glab executable"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.directoryURL = URL(fileURLWithPath: draft.glabPath).deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else {
                return
            }

            draft.glabPath = url.path
            self?.applySettings()
        }
    }
    #endif

    private func applySettings() {
        guard let draft else {
            return
        }

        let new = draft.config
        if draft.refreshMinutes != new.refreshMinutes {
            draft.refreshMinutes = new.refreshMinutes
        }
        let newToken = draft.token.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokenChanged = newToken != token
        guard new != config || tokenChanged else {
            return
        }

        if tokenChanged {
            do {
                try Keychain.save(newToken)
                token = newToken
            } catch {
                draft.token = token
                showAlert("Could not save the token", error.localizedDescription)
                return
            }
        }

        if new.baseURL?.host() != config.baseURL?.host() {
            UserDefaults.standard.removeObject(forKey: seenKey)
        }

        let old = config
        var fetchSettings = new
        fetchSettings.refreshMinutes = old.refreshMinutes
        #if CLAUDE_REVIEW
        fetchSettings.reviewPrompt = old.reviewPrompt
        #endif
        config = new
        config.save()
        if new.refreshMinutes != old.refreshMinutes {
            scheduleTimer()
        }
        if tokenChanged || fetchSettings != old {
            settingsVersion += 1
            refresh()
        }
        render()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.makeFirstResponder(nil)

        return true
    }

    func windowWillClose(_ notification: Notification) {
        applySettings()
    }

    func windowDidResignKey(_ notification: Notification) {
        applySettings()
    }

    private func showAlert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert(
                "Could not change Launch at Login",
                "\(error.localizedDescription)\n\nYou can add \(AppInfo.name) in System Settings → General → Login Items."
            )
        }
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        render()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
