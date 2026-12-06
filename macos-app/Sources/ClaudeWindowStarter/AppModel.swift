import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: ClientSettings
    @Published var statusText = "Ready"
    @Published var busy = false
    @Published var lastError: String?
    @Published var telegramToken = ""
    @Published var networkOnline = false
    @Published var powerAssertion = false
    @Published var pendingAutomatic = false
    @Published var automationBlocked = false
    @Published var nextRunText = "Waiting for first check"
    @Published var usageWindowText = "Not verified yet"
    @Published var claudeInstalled = true
    @Published var claudeAuthStatus = "unknown"
    @Published var claudeLoginCommand = "claude auth login"
    @Published var claudeAuthHint = ""
    @Published var telegramPairCode = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).uppercased()
    @Published var telegramBotRunning = false
    @Published var telegramWorkerRunning = false
    @Published var telegramTokenConfigured = false
    @Published var telegramTokenAvailable: Bool? = nil
    @Published var telegramUserList: [Int64] = []
    @Published var telegramChatList: [Int64] = []
    @Published var newTelegramUserID = ""
    @Published var newTelegramChatID = ""

    // Window countdown and calibration
    @Published var fiveHourCountdown = "—"
    @Published var fiveHourNextRunText = "Not scheduled"
    @Published var fiveHourLastResultText: String? = nil
    @Published var fiveHourCalibrationNeeded = false
    @Published var fiveHourCalibrationError = ""
    @Published var weeklyCountdown = "—"
    @Published var weeklyNextRunText = "Not scheduled"
    @Published var weeklyLastResultText: String? = nil
    @Published var weeklyCalibrationNeeded = false
    @Published var weeklyCalibrationError = ""
    @Published var fiveHourRemainingHours = 0
    @Published var fiveHourRemainingMinutes = 0
    @Published var weeklyAnchorDate = Date()
    @Published var fiveHourIsCalibrated = false
    @Published var weeklyIsCalibrated = false
    @Published var observedResetText = "Not yet observed"
    @Published var usageSourceText = "No usage data"
    @Published var todayAnchorPreview = "No anchors today"
    @Published var adaptiveConfidence = "planned"

    // Rich toolbar status fields
    @Published var hasLoadedBackend = false
    @Published var lastUpdatedAt: Date? = nil
    @Published var todayActions: [ScheduledActionItem] = []
    @Published var nextActionDate: Date? = nil
    @Published var fiveHourNextRunDate: Date? = nil
    @Published var weeklyNextRunDate: Date? = nil
    @Published var scheduleStatus = "unknown"
    @Published var fiveHourUsagePercent: Double? = nil
    @Published var fiveHourResetDate: Date? = nil
    @Published var weeklyUsagePercent: Double? = nil
    @Published var weeklyResetDate: Date? = nil
    @Published var usageCapturedAt: Date? = nil
    @Published var usageIsStale = false
    @Published var menuBarText: String? = nil

    private(set) var isSavingBackground = false
    private(set) var isApplyingBackendState = false
    private var activeOperations = 0
    private var isRefreshingStatus = false
    private let backend = BackendClient()

    init(settings: ClientSettings = SettingsStore.load(), checkKeychain: Bool? = nil) {
        self.settings = settings
        let isRunningTests = NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let shouldCheckKeychain = checkKeychain ?? !isRunningTests
        self.telegramTokenConfigured = shouldCheckKeychain
            ? (KeychainStore.load(account: "telegram_token") != nil)
            : false
    }

    var statusIcon: String {
        if lastError != nil || automationBlocked { return "exclamationmark.triangle" }
        if busy { return "clock" }
        return settings.backgroundEnabled ? "moon.stars.fill" : "rectangle.and.sparkles"
    }

    // MARK: – Lifecycle & Loading

    func bootstrap() {
        if !hasLoadedBackend {
            loadFromBackend()
        } else {
            Task { await refreshStatus(silent: true) }
        }
    }

    func loadFromBackend() {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let config = try await backend.command(arguments: ["config", "get"])
                parseConfig(config.data)
                await refreshStatus(silent: true)
                hasLoadedBackend = true
                statusText = "Synced"
            } catch {
                lastError = error.localizedDescription
                statusText = error.localizedDescription
            }
        }
    }

    func perform(_ arguments: [String]) {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.command(arguments: arguments)
                statusText = renderResult(arguments: arguments, result: result)
                if arguments.first == "status" {
                    parseStatus(result.data)
                    hasLoadedBackend = true
                } else if arguments.first == "config", arguments.dropFirst().first == "get" {
                    parseConfig(result.data)
                    hasLoadedBackend = true
                } else if arguments.first == "run" {
                    parseRunResult(result.data)
                    await refreshStatus(silent: true)
                } else if arguments.first == "service", arguments.dropFirst().first == "telegram" {
                    await refreshTelegramServiceStatus()
                    await refreshStatus(silent: true)
                } else if arguments.first == "calibrate" {
                    await refreshStatus(silent: true)
                }
            } catch {
                lastError = error.localizedDescription
                statusText = error.localizedDescription
            }
        }
    }

    func refreshStatus(silent: Bool) async {
        guard !isRefreshingStatus else { return }
        isRefreshingStatus = true
        defer { isRefreshingStatus = false }
        do {
            let result = try await backend.command(arguments: ["status"])
            parseStatus(result.data)
            hasLoadedBackend = true
            if !silent {
                statusText = renderResult(arguments: ["status"], result: result)
            }
        } catch {
            if !silent {
                lastError = error.localizedDescription
                statusText = error.localizedDescription
            }
        }
    }

    // MARK: – User Intent Actions (no feedback-loop auto-saves)

    func setAutomationEnabled(_ enabled: Bool) {
        guard settings.enabled != enabled else { return }
        settings.enabled = enabled
        saveConfiguration()
    }

    func setBackgroundEnabled(_ enabled: Bool) {
        guard settings.backgroundEnabled != enabled else { return }
        settings.backgroundEnabled = enabled
        saveBackgroundImmediately()
    }

    func setFiveHourEnabled(_ enabled: Bool) {
        guard settings.fiveHourEnabled != enabled else { return }
        settings.fiveHourEnabled = enabled
        saveConfiguration()
    }

    func setFiveHourMode(_ mode: String) {
        guard settings.fiveHourMode != mode else { return }
        settings.fiveHourMode = mode
        saveConfiguration()
    }

    func setWeeklyEnabled(_ enabled: Bool) {
        guard settings.weeklyEnabled != enabled else { return }
        settings.weeklyEnabled = enabled
        saveConfiguration()
    }

    func setTelegramEnabled(_ enabled: Bool) {
        guard settings.telegramEnabled != enabled else { return }
        settings.telegramEnabled = enabled
        saveConfiguration()
    }

    func setModel(_ modelName: String) {
        guard settings.model != modelName else { return }
        settings.model = modelName
        saveConfiguration()
    }

    func setShowMenuBarCountdown(_ show: Bool) {
        settings.showMenuBarCountdown = show
        try? SettingsStore.save(settings)
        updateMenuBarText()
    }

    func updateMenuBarText(now: Date = Date()) {
        menuBarText = menuBarCountdownText(now: now)
    }

    func toggleWeekday(_ day: Int) {
        var days = Set(settings.activeWeekdays)
        if days.contains(day) {
            guard days.count > 1 else {
                lastError = "At least one active weekday is required."
                return
            }
            days.remove(day)
        } else {
            days.insert(day)
        }
        settings.activeWeekdays = days.sorted()
        saveConfiguration()
    }

    func saveConfiguration() {
        if let validationError = validateSettingsForSave() {
            lastError = validationError
            return
        }
        let trimmedNotificationID = settings.notificationID.trimmingCharacters(in: .whitespacesAndNewlines)
        let notificationID = Int64(trimmedNotificationID)

        beginOperation()
        lastError = nil

        // Do NOT send allowed_user_ids / allowed_chat_ids here; those are managed via
        // dedicated `telegram-user` and `telegram-pair` commands so stale UI state never wipes allowlists.
        let document: [String: Any] = [
            "enabled": settings.enabled,
            "background_enabled": settings.backgroundEnabled,
            "timezone": settings.timezone.trimmingCharacters(in: .whitespacesAndNewlines),
            "model": settings.model,
            "prompt": settings.prompt,
            "timeout_seconds": settings.timeout,
            "windows": [
                "five_hour": [
                    "enabled": settings.fiveHourEnabled,
                    "mode": settings.fiveHourMode,
                    "busy_start_local": settings.busyStartLocal.trimmingCharacters(in: .whitespacesAndNewlines),
                    "busy_end_local": settings.busyEndLocal.trimmingCharacters(in: .whitespacesAndNewlines),
                    "active_weekdays": settings.activeWeekdays,
                    "strategy": settings.fiveHourStrategy,
                    "reset_grace_seconds": settings.resetGraceSeconds,
                ],
                "weekly": ["enabled": settings.weeklyEnabled],
            ],
            "telegram": [
                "enabled": settings.telegramEnabled,
                "notification_chat_id": settings.notificationIsChannel ? NSNull() : (notificationID.map { $0 as Any } ?? NSNull()),
                "notification_channel_id": settings.notificationIsChannel ? (notificationID.map { $0 as Any } ?? NSNull()) : NSNull(),
            ],
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: document)
            Task {
                defer { endOperation() }
                do {
                    let result = try await backend.applyConfig(data: data)
                    parseConfig(result.data)
                    try SettingsStore.save(settings)
                    statusText = "Settings saved"
                    await refreshStatus(silent: true)
                } catch {
                    lastError = error.localizedDescription
                    statusText = error.localizedDescription
                }
            }
        } catch {
            endOperation()
            lastError = "Settings could not be serialized."
        }
    }

    func saveBackgroundImmediately() {
        isSavingBackground = true
        saveConfiguration()
        isSavingBackground = false
    }

    private func validateSettingsForSave() -> String? {
        let tz = settings.timezone.trimmingCharacters(in: .whitespacesAndNewlines)
        if tz.isEmpty || TimeZone(identifier: tz) == nil {
            return "Invalid IANA timezone (e.g. Europe/Berlin)."
        }
        let start = settings.busyStartLocal.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = settings.busyEndLocal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let startMins = Self.parseHHMM(start), let endMins = Self.parseHHMM(end) else {
            return "Work hours must use HH:MM format (e.g. 08:00)."
        }
        if startMins >= endMins {
            return "Work start must be earlier than work end."
        }
        let trimmedPrompt = settings.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedPrompt.isEmpty {
            return "Prompt must not be empty."
        }
        if settings.prompt.count > 500 {
            return "Prompt must be 500 characters or fewer."
        }
        let trimmedNotificationID = settings.notificationID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotificationID.isEmpty && Int64(trimmedNotificationID) == nil {
            return "Notification chat/channel ID must be numeric."
        }
        return nil
    }

    private static func parseHHMM(_ value: String) -> Int? {
        let parts = value.split(separator: ":")
        guard parts.count == 2,
              parts[0].count == 2, parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        return hour * 60 + minute
    }

    // MARK: – Telegram & Calibration Actions

    func transferTelegramCredential() {
        let trimmed = telegramToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = "Enter your Telegram bot token."
            return
        }
        do {
            try KeychainStore.save(trimmed, account: "telegram_token")
            telegramToken = ""
            telegramTokenConfigured = true
            lastError = nil
            statusText = "Telegram token saved to Keychain."
            Task { await refreshStatus(silent: true) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func checkTelegramTokenPresence() {
        telegramTokenConfigured = KeychainStore.load(account: "telegram_token") != nil
    }

    func telegramTest() {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.telegramTest()
                if case .object(let object)? = result.data,
                   case .bool(let messageSent)? = object["message_sent"] {
                    statusText = messageSent
                        ? "Telegram API and test message succeeded."
                        : "Telegram API OK. Pair a private chat to test messaging."
                } else {
                    statusText = "Telegram API connection succeeded."
                }
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func renewTelegramPairCode() {
        telegramPairCode = String(
            UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)
        ).uppercased()
    }

    func saveWindowAnchor(_ windowType: String) {
        let date: Date
        if windowType == "five_hour" {
            let totalSeconds = fiveHourRemainingHours * 3600 + fiveHourRemainingMinutes * 60
            date = Date().addingTimeInterval(-Double(5 * 3600 - totalSeconds))
        } else {
            date = weeklyAnchorDate
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let isoString = formatter.string(from: date)
        if windowType == "five_hour" {
            settings.fiveHourMode = "manual"
        }
        perform(["calibrate", "--window-type", windowType, "--anchor", isoString])
    }

    func calibrateWindow(_ windowType: String) {
        saveWindowAnchor(windowType)
    }

    func syncUsage() {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.command(arguments: ["usage"])
                parseUsageSnapshot(result.data, stale: false)
                await refreshStatus(silent: true)
                statusText = "Usage synchronized"
            } catch {
                lastError = error.localizedDescription
                statusText = error.localizedDescription
            }
        }
    }

    func pairTelegram() {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.telegramPair(code: telegramPairCode)
                guard case .object(let object)? = result.data,
                      case .number(let userID)? = object["user_id"],
                      case .number(let chatID)? = object["chat_id"] else {
                    throw ProcessRunnerError.invalidOutput
                }
                let newUserID = String(Int64(userID))
                let newChatID = String(Int64(chatID))
                isApplyingBackendState = true
                settings.telegramUserID = appendIDIfAbsent(newUserID, to: settings.telegramUserID)
                settings.telegramChatID = appendIDIfAbsent(newChatID, to: settings.telegramChatID)
                if settings.notificationID.isEmpty { settings.notificationID = newChatID }
                settings.telegramEnabled = true
                isApplyingBackendState = false
                var parts = ["Telegram paired and enabled."]
                if case .bool(let restarted)? = object["service_restarted"], !restarted {
                    parts.append("Restart the bot from the Telegram tab.")
                }
                statusText = parts.joined(separator: " ")
                try SettingsStore.save(settings)
                await refreshStatus(silent: true)
                renewTelegramPairCode()
                loadTelegramUsers()
            } catch {
                lastError = error.localizedDescription
                statusText = error.localizedDescription
            }
        }
    }

    func refreshTelegramServiceStatus() async {
        do {
            _ = try await backend.command(arguments: ["service", "telegram", "status"])
            telegramBotRunning = true
        } catch {
            telegramBotRunning = false
        }
    }

    func loadTelegramUsers() {
        Task {
            do {
                let result = try await backend.command(arguments: ["telegram-user", "list"])
                if case .object(let data)? = result.data {
                    telegramUserList = parseIDArray(data["allowed_user_ids"])
                    telegramChatList = parseIDArray(data["allowed_chat_ids"])
                    isApplyingBackendState = true
                    settings.telegramUserID = telegramUserList.map(String.init).joined(separator: ", ")
                    settings.telegramChatID = telegramChatList.map(String.init).joined(separator: ", ")
                    isApplyingBackendState = false
                }
            } catch {}
        }
    }

    func addTelegramUser() {
        guard let uid = Int64(newTelegramUserID.trimmingCharacters(in: .whitespaces)) else {
            lastError = "Enter a valid numeric user ID."
            return
        }
        newTelegramUserID = ""
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.command(arguments: ["telegram-user", "add", "--user-id", String(uid)])
                if case .object(let data)? = result.data {
                    telegramUserList = parseIDArray(data["allowed_user_ids"])
                    isApplyingBackendState = true
                    settings.telegramUserID = telegramUserList.map(String.init).joined(separator: ", ")
                    isApplyingBackendState = false
                    statusText = "User \(uid) added"
                }
            } catch { lastError = error.localizedDescription }
        }
    }

    func removeTelegramUser(_ uid: Int64) {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.command(arguments: ["telegram-user", "remove", "--user-id", String(uid)])
                if case .object(let data)? = result.data {
                    telegramUserList = parseIDArray(data["allowed_user_ids"])
                    isApplyingBackendState = true
                    settings.telegramUserID = telegramUserList.map(String.init).joined(separator: ", ")
                    isApplyingBackendState = false
                    statusText = "User \(uid) removed"
                }
            } catch { lastError = error.localizedDescription }
        }
    }

    func addTelegramChat() {
        guard let cid = Int64(newTelegramChatID.trimmingCharacters(in: .whitespaces)) else {
            lastError = "Enter a valid numeric chat ID."
            return
        }
        newTelegramChatID = ""
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.command(arguments: ["telegram-user", "add", "--chat-id", String(cid)])
                if case .object(let data)? = result.data {
                    telegramChatList = parseIDArray(data["allowed_chat_ids"])
                    isApplyingBackendState = true
                    settings.telegramChatID = telegramChatList.map(String.init).joined(separator: ", ")
                    isApplyingBackendState = false
                    statusText = "Chat \(cid) added"
                }
            } catch { lastError = error.localizedDescription }
        }
    }

    func removeTelegramChat(_ cid: Int64) {
        beginOperation()
        lastError = nil
        Task {
            defer { endOperation() }
            do {
                let result = try await backend.command(arguments: ["telegram-user", "remove", "--chat-id", String(cid)])
                if case .object(let data)? = result.data {
                    telegramChatList = parseIDArray(data["allowed_chat_ids"])
                    isApplyingBackendState = true
                    settings.telegramChatID = telegramChatList.map(String.init).joined(separator: ", ")
                    isApplyingBackendState = false
                    statusText = "Chat \(cid) removed"
                }
            } catch { lastError = error.localizedDescription }
        }
    }

    // MARK: – Parsing

    func parseStatus(_ value: JSONValue?) {
        guard case .object(let object) = value else { return }
        isApplyingBackendState = true
        defer { isApplyingBackendState = false }

        lastUpdatedAt = Date()
        if case .bool(let value)? = object["enabled"] { settings.enabled = value }
        if case .bool(let value)? = object["background_enabled"] { settings.backgroundEnabled = value }
        if case .string(let value)? = object["timezone"] { settings.timezone = value }
        if case .bool(let value)? = object["telegram_enabled"] { settings.telegramEnabled = value }
        if case .bool(let value)? = object["telegram_service_running"] { telegramBotRunning = value }
        else { telegramBotRunning = false }
        if case .bool(let value)? = object["telegram_worker_running"] { telegramWorkerRunning = value }
        else { telegramWorkerRunning = false }
        if case .bool(let value)? = object["telegram_token_available"] { telegramTokenAvailable = value }
        else { telegramTokenAvailable = nil }

        // Parse window status
        if case .object(let windows)? = object["windows"] {
            parseWindowStatus("five_hour", windows["five_hour"])
            parseWindowStatus("weekly", windows["weekly"])
        }

        // Parse schedule & usage observation
        var parsedFiveHourFromFresh = false
        var parsedWeeklyFromFresh = false
        var parsedSourceFromFresh = false

        if case .object(let schedule)? = object["schedule"] {
            if case .string(let value)? = schedule["confidence"] { adaptiveConfidence = value }
            else { adaptiveConfidence = "planned" }

            if case .string(let value)? = schedule["status"] { scheduleStatus = value }
            else { scheduleStatus = "unknown" }

            if case .string(let nextAt)? = schedule["next_action_at"], let date = parseISO(nextAt) {
                nextActionDate = date
            } else {
                nextActionDate = nil
            }

            if case .object(let observed)? = schedule["observed_window"] {
                parsedFiveHourFromFresh = parseLimitObject(observed, isFiveHour: true)
                usageIsStale = false
            }
            if case .object(let weeklyObserved)? = schedule["weekly_window"] {
                parsedWeeklyFromFresh = parseLimitObject(weeklyObserved, isFiveHour: false)
            }

            if case .string(let source)? = schedule["usage_source"] {
                parsedSourceFromFresh = true
                if case .string(let captured)? = schedule["usage_captured_at"], let date = parseISO(captured) {
                    usageCapturedAt = date
                    usageSourceText = "\(sourceLabel(source)) · \(formatTimeOnly(date))"
                } else {
                    usageCapturedAt = nil
                    usageSourceText = sourceLabel(source)
                }
            }

            if case .array(let actions)? = schedule["today_actions"] {
                var parsedItems: [ScheduledActionItem] = []
                let formatter = DateFormatter()
                formatter.dateFormat = "HH:mm"
                formatter.timeZone = TimeZone(identifier: settings.timezone)
                var previews: [String] = []
                for value in actions {
                    guard case .object(let action) = value,
                          case .string(let scheduled)? = action["scheduled_at"],
                          let date = parseISO(scheduled) else { continue }
                    let id = stringValue(action["id"]) ?? scheduled
                    let status = stringValue(action["status"]) ?? "planned"
                    let confidence = stringValue(action["confidence"]) ?? "planned"
                    let error = stringValue(action["error"])
                    parsedItems.append(
                        ScheduledActionItem(id: id, scheduledAt: date, status: status, confidence: confidence, error: error)
                    )
                    previews.append(formatter.string(from: date))
                }
                todayActions = parsedItems
                todayAnchorPreview = previews.isEmpty ? "No anchors today" : previews.joined(separator: " → ")
            } else {
                todayActions = []
                todayAnchorPreview = "No anchors today"
            }
        }

        // Fall back to last stored usage_observation if schedule snapshot didn't have a fresh one
        if !parsedFiveHourFromFresh || !parsedWeeklyFromFresh || !parsedSourceFromFresh {
            if case .object(let obs)? = object["usage_observation"] {
                parseUsageSnapshot(.object(obs), stale: !parsedFiveHourFromFresh)
            } else {
                if !parsedFiveHourFromFresh {
                    fiveHourUsagePercent = nil
                    fiveHourResetDate = nil
                    observedResetText = "Not yet observed"
                }
                if !parsedWeeklyFromFresh {
                    weeklyUsagePercent = nil
                    weeklyResetDate = nil
                }
                if !parsedSourceFromFresh {
                    usageCapturedAt = nil
                    usageSourceText = "No usage data"
                    usageIsStale = false
                }
            }
        }

        if case .object(let health)? = object["health"], case .object(let checks)? = health["checks"] {
            if case .object(let background)? = checks["background"] {
                if case .bool(let value)? = background["network_online"] { networkOnline = value }
                else { networkOnline = false }
                if case .bool(let value)? = background["power_assertion"] { powerAssertion = value }
                else { powerAssertion = false }
            }
            if case .object(let claude)? = checks["claude"] {
                if case .bool(let ok)? = claude["ok"] { claudeInstalled = ok }
                if case .string(let auth)? = claude["auth_status"] { claudeAuthStatus = auth }
                if case .string(let command)? = claude["login_command"] { claudeLoginCommand = command }
                claudeAuthHint = claudeAuthStatus == "authenticated"
                    ? "Claude session authenticated."
                    : "Claude session not ready. Run `\(claudeLoginCommand)` in Terminal."
            }
        }
        if case .object? = object["pending_automatic"] { pendingAutomatic = true } else { pendingAutomatic = false }
        if case .object? = object["automatic_blocked"] { automationBlocked = true } else { automationBlocked = false }
        updateMenuBarText()
    }

    private func parseUsageSnapshot(_ value: JSONValue?, stale: Bool) {
        guard case .object(let obs) = value else { return }
        usageIsStale = stale
        if case .object(let limits)? = obs["limits"] {
            if case .object(let five)? = limits["five_hour"] {
                _ = parseLimitObject(five, isFiveHour: true)
            } else {
                fiveHourUsagePercent = nil
                fiveHourResetDate = nil
                observedResetText = "Not yet observed"
            }
            if case .object(let week)? = limits["weekly"] {
                _ = parseLimitObject(week, isFiveHour: false)
            } else {
                weeklyUsagePercent = nil
                weeklyResetDate = nil
            }
        }
        if case .string(let source)? = obs["source"] {
            if case .string(let captured)? = obs["captured_at"], let date = parseISO(captured) {
                usageCapturedAt = date
                usageSourceText = "\(sourceLabel(source)) · \(formatTimeOnly(date))"
            } else {
                usageCapturedAt = nil
                usageSourceText = sourceLabel(source)
            }
        }
    }

    @discardableResult
    private func parseLimitObject(_ limit: [String: JSONValue], isFiveHour: Bool) -> Bool {
        var found = false
        if case .number(let pct)? = limit["used_percentage"] {
            if isFiveHour { fiveHourUsagePercent = pct } else { weeklyUsagePercent = pct }
            found = true
        } else {
            if isFiveHour { fiveHourUsagePercent = nil } else { weeklyUsagePercent = nil }
        }
        if case .string(let reset)? = limit["resets_at"], let date = parseISO(reset) {
            if isFiveHour {
                fiveHourResetDate = date
                observedResetText = formatDateTime(date)
            } else {
                weeklyResetDate = date
            }
            found = true
        } else {
            if isFiveHour {
                fiveHourResetDate = nil
                observedResetText = "Not yet observed"
            } else {
                weeklyResetDate = nil
            }
        }
        return found
    }

    private func parseWindowStatus(_ windowType: String, _ value: JSONValue?) {
        guard case .object(let window) = value else { return }

        if case .string(let anchorISO)? = window["anchor_iso"], !anchorISO.isEmpty {
            let anchorDate = parseISO(anchorISO)
            if windowType == "five_hour" {
                fiveHourIsCalibrated = true
                settings.fiveHourAnchorISO = anchorISO
            } else {
                weeklyIsCalibrated = true
                settings.weeklyAnchorISO = anchorISO
                if let d = anchorDate { weeklyAnchorDate = d }
            }
        } else {
            if windowType == "five_hour" { fiveHourIsCalibrated = false }
            else { weeklyIsCalibrated = false }
        }

        if case .string(let countdown)? = window["countdown"] {
            if windowType == "five_hour" { fiveHourCountdown = countdown }
            else { weeklyCountdown = countdown }
        } else {
            if windowType == "five_hour" { fiveHourCountdown = "—" }
            else { weeklyCountdown = "—" }
        }

        if case .string(let nextRun)? = window["next_run_at"], let date = parseISO(nextRun) {
            let display = formatDateTime(date)
            if windowType == "five_hour" {
                fiveHourNextRunDate = date
                fiveHourNextRunText = display
            } else {
                weeklyNextRunDate = date
                weeklyNextRunText = display
            }
        } else {
            if windowType == "five_hour" {
                fiveHourNextRunDate = nil
                fiveHourNextRunText = "Not scheduled"
            } else {
                weeklyNextRunDate = nil
                weeklyNextRunText = "Not scheduled"
            }
        }

        if case .object(let result)? = window["last_result"],
           case .string(let status)? = result["status"], status == "success" {
            let model = stringValue(result["selected_model"]) ?? "auto"
            let summary = stringValue(result["response_summary"]) ?? ""
            let text = "✓ \(model)\(summary.isEmpty ? "" : " - \(summary)")"
            if windowType == "five_hour" { fiveHourLastResultText = text }
            else { weeklyLastResultText = text }
        } else {
            if windowType == "five_hour" { fiveHourLastResultText = nil }
            else { weeklyLastResultText = nil }
        }

        let calibrationNeededFlag: Bool
        let calibrationErrorMsg: String
        if case .bool(let v)? = window["calibration_needed"] {
            calibrationNeededFlag = v
            calibrationErrorMsg = ""
        } else if case .object(let calibration)? = window["calibration_needed"] {
            calibrationNeededFlag = true
            calibrationErrorMsg = stringValue(calibration["error_message"]) ?? ""
        } else {
            calibrationNeededFlag = false
            calibrationErrorMsg = ""
        }
        if windowType == "five_hour" {
            fiveHourCalibrationNeeded = calibrationNeededFlag
            fiveHourCalibrationError = calibrationErrorMsg
        } else {
            weeklyCalibrationNeeded = calibrationNeededFlag
            weeklyCalibrationError = calibrationErrorMsg
        }
    }

    func parseConfig(_ value: JSONValue?) {
        guard case .object(let object) = value else { return }
        isApplyingBackendState = true
        defer { isApplyingBackendState = false }

        if case .string(let value)? = object["timezone"] { settings.timezone = value }
        if case .string(let value)? = object["model"] { settings.model = value }
        if case .string(let value)? = object["prompt"] { settings.prompt = value }
        if case .number(let value)? = object["timeout_seconds"] { settings.timeout = Int(value) }
        if case .bool(let value)? = object["enabled"] { settings.enabled = value }
        if case .bool(let value)? = object["background_enabled"] { settings.backgroundEnabled = value }

        if case .object(let windows)? = object["windows"] {
            if case .object(let fiveHour)? = windows["five_hour"] {
                if case .bool(let value)? = fiveHour["enabled"] { settings.fiveHourEnabled = value }
                if case .string(let value)? = fiveHour["mode"] { settings.fiveHourMode = value }
                if case .string(let value)? = fiveHour["busy_start_local"] { settings.busyStartLocal = value }
                if case .string(let value)? = fiveHour["busy_end_local"] { settings.busyEndLocal = value }
                if case .array(let values)? = fiveHour["active_weekdays"] {
                    settings.activeWeekdays = values.compactMap {
                        if case .number(let value) = $0 { return Int(value) }
                        return nil
                    }
                }
                if case .string(let value)? = fiveHour["strategy"] { settings.fiveHourStrategy = value }
                if case .number(let value)? = fiveHour["reset_grace_seconds"] { settings.resetGraceSeconds = Int(value) }
                if case .string(let value)? = fiveHour["anchor_iso"] {
                    settings.fiveHourAnchorISO = value
                    fiveHourIsCalibrated = !value.isEmpty
                } else {
                    settings.fiveHourAnchorISO = ""
                    fiveHourIsCalibrated = false
                }
                if case .number(let value)? = fiveHour["interval_minutes"] { settings.fiveHourIntervalMinutes = Int(value) }
            }
            if case .object(let weekly)? = windows["weekly"] {
                if case .bool(let value)? = weekly["enabled"] { settings.weeklyEnabled = value }
                if case .string(let value)? = weekly["anchor_iso"] {
                    settings.weeklyAnchorISO = value
                    weeklyIsCalibrated = !value.isEmpty
                    if !value.isEmpty, let d = parseISO(value) { weeklyAnchorDate = d }
                } else {
                    settings.weeklyAnchorISO = ""
                    weeklyIsCalibrated = false
                }
                if case .number(let value)? = weekly["interval_minutes"] { settings.weeklyIntervalMinutes = Int(value) }
            }
        }

        if case .object(let telegram)? = object["telegram"] {
            if case .bool(let value)? = telegram["enabled"] { settings.telegramEnabled = value }
            let userList = parseIDArray(telegram["allowed_user_ids"])
            let chatList = parseIDArray(telegram["allowed_chat_ids"])
            telegramUserList = userList
            telegramChatList = chatList
            settings.telegramUserID = userList.map(String.init).joined(separator: ", ")
            settings.telegramChatID = chatList.map(String.init).joined(separator: ", ")
            if case .number(let value)? = telegram["notification_channel_id"] {
                settings.notificationIsChannel = true
                settings.notificationID = String(Int64(value))
            } else if case .number(let value)? = telegram["notification_chat_id"] {
                settings.notificationIsChannel = false
                settings.notificationID = String(Int64(value))
            } else {
                settings.notificationID = ""
            }
        }
        try? SettingsStore.save(settings)
    }

    // MARK: – Utilities & Formatting

    func copyClaudeLoginCommand() {
        copyToClipboard(claudeLoginCommand, feedback: "Copied: \(claudeLoginCommand)")
    }

    func copyToClipboard(_ text: String, feedback: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        statusText = feedback
    }

    func openLogsFolder() {
        let logsURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "ClaudeWindowStarter/shared/logs")
        try? FileManager.default.createDirectory(at: logsURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(logsURL)
    }

    func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    func menuBarCountdownText(now: Date = Date()) -> String? {
        guard settings.showMenuBarCountdown, settings.enabled else { return nil }
        let target: Date? = {
            if let reset = fiveHourResetDate, reset > now { return reset }
            if settings.fiveHourMode == "adaptive" { return nextActionDate }
            return fiveHourNextRunDate ?? weeklyNextRunDate
        }()
        guard let target, target > now else { return nil }
        return Self.shortCountdown(to: target, now: now)
    }

    static func countdown(to target: Date?, now: Date = Date()) -> String {
        guard let target else { return "—" }
        let seconds = Int(target.timeIntervalSince(now))
        guard seconds > 0 else { return "Now" }
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        let secs = seconds % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(secs)s" }
        return "\(secs)s"
    }

    static func shortCountdown(to target: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(target.timeIntervalSince(now)))
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        if days > 0 { return "\(days)d\(hours)h" }
        if hours > 0 { return "\(hours)h\(String(format: "%02d", minutes))m" }
        return "\(max(1, minutes))m"
    }

    func formatDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.timeZone = TimeZone(identifier: settings.timezone)
        return formatter.string(from: date)
    }

    func formatTimeOnly(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: settings.timezone)
        return formatter.string(from: date)
    }

    func formattedWeekdaysSummary() -> String {
        let sorted = settings.activeWeekdays.sorted()
        if sorted == [1, 2, 3, 4, 5] { return "Mon–Fri" }
        if sorted == [1, 2, 3, 4, 5, 6, 7] { return "Every day" }
        let names = [1: "Mon", 2: "Tue", 3: "Wed", 4: "Thu", 5: "Fri", 6: "Sat", 7: "Sun"]
        return sorted.compactMap { names[$0] }.joined(separator: ", ")
    }

    private func sourceLabel(_ source: String) -> String {
        switch source {
        case "oauth_usage_api": return "OAuth API"
        case "claude_code_cli": return "CLI /usage"
        case "cache": return "Cached"
        default: return source
        }
    }

    private func beginOperation() {
        activeOperations += 1
        busy = activeOperations > 0
    }

    private func endOperation() {
        activeOperations = max(0, activeOperations - 1)
        busy = activeOperations > 0
    }

    private func parseIDArray(_ value: JSONValue?) -> [Int64] {
        guard case .array(let arr)? = value else { return [] }
        return arr.compactMap {
            if case .number(let n) = $0 { return Int64(n) }
            return nil
        }
    }

    private func parseISO(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = formatter.date(from: text) { return d }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    private func parseRunResult(_ value: JSONValue?) {
        guard case .object(let object) = value else { return }
        if case .object(let verification)? = object["usage_window_verification"],
           case .bool(let verified)? = verification["verified"] {
            usageWindowText = verified ? "Official reset time verified" : "Using 5-hour estimate"
        }
    }

    private func renderResult(arguments: [String], result: CommandEnvelope) -> String {
        let command = arguments.first ?? ""
        guard let data = result.data else { return result.status }
        if command == "logs",
           case .object(let object) = data,
           case .array(let lines)? = object["lines"] {
            return lines.compactMap {
                if case .string(let line) = $0 { return line }
                return nil
            }.joined(separator: "\n")
        }
        if command == "run", case .object(let object) = data {
            let model = stringValue(object["selected_model"]) ?? "auto"
            return "Run succeeded (\(model))"
        }
        if command == "status", case .object = data {
            return "Updated at \(formatTimeOnly(Date()))"
        }
        if command == "calibrate" {
            return "Window calibrated"
        }
        if command == "service", arguments.count >= 3 {
            return "Telegram service: \(arguments[2])"
        }
        if case .string(let value) = data { return value }
        return result.status.capitalized
    }

    private func stringValue(_ value: JSONValue?) -> String? {
        if case .string(let text) = value { return text }
        return nil
    }

    private func appendIDIfAbsent(_ id: String, to existing: String) -> String {
        let ids = existing.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !ids.contains(id) else { return existing }
        return (ids + [id]).joined(separator: ", ")
    }
}
