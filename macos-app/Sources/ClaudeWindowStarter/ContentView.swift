import AppKit
import SwiftUI

private enum ToolbarTab: String, CaseIterable {
    case status = "Status"
    case settings = "Settings"
    case telegram = "Telegram"
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var selectedTab: ToolbarTab = .status
    @State private var showClaudeAdvanced = false

    private var automationBinding: Binding<Bool> {
        Binding(
            get: { model.settings.enabled },
            set: { model.setAutomationEnabled($0) }
        )
    }

    private var fiveHourBinding: Binding<Bool> {
        Binding(
            get: { model.settings.fiveHourEnabled },
            set: { model.setFiveHourEnabled($0) }
        )
    }

    private var fiveHourModeBinding: Binding<String> {
        Binding(
            get: { model.settings.fiveHourMode },
            set: { model.setFiveHourMode($0) }
        )
    }

    private var weeklyBinding: Binding<Bool> {
        Binding(
            get: { model.settings.weeklyEnabled },
            set: { model.setWeeklyEnabled($0) }
        )
    }

    private var telegramBinding: Binding<Bool> {
        Binding(
            get: { model.settings.telegramEnabled },
            set: { model.setTelegramEnabled($0) }
        )
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { model.settings.model },
            set: { model.setModel($0) }
        )
    }

    private var menuBarCountdownBinding: Binding<Bool> {
        Binding(
            get: { model.settings.showMenuBarCountdown },
            set: { model.setShowMenuBarCountdown($0) }
        )
    }

    private var headerSubtitle: String {
        if model.automationBlocked { return "Action required" }
        if model.settings.enabled {
            return model.settings.backgroundEnabled ? "Active · Sleep prevented" : "Active"
        }
        return "Paused"
    }

    private var headerDotColor: Color {
        if model.automationBlocked || model.lastError != nil { return .orange }
        return model.settings.enabled ? .green : .secondary
    }

    private var telegramPillValue: String {
        if !model.settings.telegramEnabled { return "Off" }
        if model.telegramTokenAvailable == false { return "No Token" }
        if model.telegramWorkerRunning { return "Running" }
        if model.telegramBotRunning { return "Waiting" }
        return "Stopped"
    }

    private var telegramPillColor: Color {
        if !model.settings.telegramEnabled { return .secondary }
        if model.telegramTokenAvailable == false { return .red }
        if model.telegramWorkerRunning { return .green }
        if model.telegramBotRunning { return .orange }
        return .red
    }

    private var telegramDetailLabel: String {
        if model.telegramTokenAvailable == false { return "No Token" }
        if model.telegramWorkerRunning { return "Running" }
        if model.telegramBotRunning { return "Supervisor only" }
        return "Stopped"
    }

    private var telegramDetailDotColor: Color {
        if model.telegramTokenAvailable == false { return .red }
        if model.telegramWorkerRunning { return .green }
        if model.telegramBotRunning { return .orange }
        return .secondary
    }

    private var claudePillValue: String {
        if !model.claudeInstalled { return "Missing" }
        if model.claudeAuthStatus == "authenticated" { return "Ready" }
        if model.claudeAuthStatus == "unknown" { return "Unknown" }
        return "Login"
    }

    private var claudePillColor: Color {
        if !model.claudeInstalled { return .red }
        if model.claudeAuthStatus == "authenticated" { return .green }
        if model.claudeAuthStatus == "unknown" { return .secondary }
        return .orange
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 11)
                .padding(.bottom, 9)

            Picker("", selection: $selectedTab) {
                ForEach(ToolbarTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.bottom, 9)

            Divider()

            Group {
                switch selectedTab {
                case .status:
                    statusTab
                case .settings:
                    settingsTab
                case .telegram:
                    telegramTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
        .frame(width: 400, height: 540)
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            model.bootstrap()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled {
                    await model.refreshStatus(silent: true)
                }
            }
        }
    }

    // MARK: – Header

    private var header: some View {
        HStack(spacing: 10) {
            LogoMark(size: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text("Claude Window Starter")
                        .font(.subheadline.weight(.semibold))
                    if model.busy {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
                HStack(spacing: 5) {
                    Circle()
                        .fill(headerDotColor)
                        .frame(width: 6, height: 6)
                    Text(headerSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                model.setBackgroundEnabled(!model.settings.backgroundEnabled)
            } label: {
                Image(systemName: model.settings.backgroundEnabled ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.settings.backgroundEnabled ? .orange : .secondary)
                    .frame(width: 26, height: 22)
                    .background(
                        model.settings.backgroundEnabled
                            ? Color.orange.opacity(0.14)
                            : Color.secondary.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 6)
                    )
            }
            .buttonStyle(.plain)
            .help(model.settings.backgroundEnabled
                ? "Sleep prevention is on (click to allow sleep)"
                : "Sleep prevention is off (click to keep Mac awake)")

            Toggle("", isOn: automationBinding)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("Enable scheduled window triggers")
        }
    }

    // MARK: – Status Tab (Toolbar Dashboard)

    private var statusTab: some View {
        ScrollView {
            VStack(spacing: 10) {
                alertBanner

                // Quota & Windows
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let now = context.date
                    VStack(spacing: 10) {
                        toolbarCard {
                            fiveHourQuotaSection(now: now)
                            Divider()
                            weeklyQuotaSection(now: now)
                            Divider()
                            HStack {
                                HStack(spacing: 4) {
                                    Text(model.usageSourceText)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if model.usageIsStale {
                                        Text("(stale)")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer()
                                BadgePill(
                                    text: model.adaptiveConfidence.capitalized,
                                    color: confidenceColor(model.adaptiveConfidence)
                                )
                            }
                        }

                        if model.settings.fiveHourEnabled {
                            todayPlanCard(now: now)
                        }
                    }
                }

                // Quick Actions
                HStack(spacing: 8) {
                    Button {
                        model.syncUsage()
                    } label: {
                        Label("Sync Usage", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(model.busy)

                    Button {
                        model.perform(["run", "--trigger", "macos_ui"])
                    } label: {
                        Label("Run Now", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(model.busy)
                }

                // Compact System Strip
                HStack(spacing: 6) {
                    StatusPill(
                        title: "Net",
                        value: model.networkOnline ? "OK" : "Off",
                        color: model.networkOnline ? .green : .orange
                    )
                    StatusPill(
                        title: "Awake",
                        value: model.powerAssertion ? "On" : "Off",
                        color: model.powerAssertion ? .blue : .secondary
                    )
                    StatusPill(
                        title: "Claude",
                        value: claudePillValue,
                        color: claudePillColor
                    )
                    StatusPill(
                        title: "TG",
                        value: telegramPillValue,
                        color: telegramPillColor
                    )
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var alertBanner: some View {
        if !model.claudeInstalled {
            compactBanner(
                icon: "exclamationmark.triangle.fill",
                color: .red,
                message: "Claude Code CLI not found in PATH."
            ) { EmptyView() }
        } else if model.claudeAuthStatus != "authenticated" && model.claudeAuthStatus != "unknown" {
            compactBanner(
                icon: "person.crop.circle.badge.exclamationmark",
                color: .orange,
                message: "Claude CLI is not signed in."
            ) {
                Button("Copy Login") {
                    model.copyClaudeLoginCommand()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        } else if model.hasLoadedBackend && !model.networkOnline {
            compactBanner(
                icon: "wifi.slash",
                color: .orange,
                message: "Offline — waiting for internet connection."
            ) { EmptyView() }
        } else if model.fiveHourCalibrationNeeded || model.weeklyCalibrationNeeded {
            compactBanner(
                icon: "exclamationmark.triangle.fill",
                color: .orange,
                message: "Window calibration needed."
            ) {
                Button("Fix") {
                    selectedTab = .settings
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
    }

    @ViewBuilder
    private func fiveHourQuotaSection(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label("5-Hour Window", systemImage: "clock.arrow.2.circlepath")
                    .font(.caption.weight(.semibold))
                BadgePill(
                    text: model.settings.fiveHourMode == "manual" ? "Manual" : "Adaptive",
                    color: .blue
                )
                Spacer()
                if let pct = model.fiveHourUsagePercent {
                    Text("\(Int(pct.rounded()))%")
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .foregroundStyle(usageColor(pct))
                } else {
                    Text("—")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            if let pct = model.fiveHourUsagePercent {
                ProgressView(value: min(max(pct, 0), 100), total: 100)
                    .tint(usageColor(pct))
                    .controlSize(.small)
            }

            HStack {
                if let reset = model.fiveHourResetDate, reset > now {
                    Text("Resets in \(AppModel.countdown(to: reset, now: now))")
                        .font(.caption.monospacedDigit())
                    Text("· \(model.formatTimeOnly(reset))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if model.settings.fiveHourMode == "manual", model.fiveHourIsCalibrated {
                    Text("Next run in \(AppModel.countdown(to: model.fiveHourNextRunDate, now: now))")
                        .font(.caption.monospacedDigit())
                    Text("· \(model.fiveHourNextRunText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No active window observed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    @ViewBuilder
    private func weeklyQuotaSection(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label("Weekly Limit", systemImage: "calendar")
                    .font(.caption.weight(.semibold))
                if model.settings.weeklyEnabled {
                    BadgePill(text: "Trigger On", color: .green)
                }
                Spacer()
                if let pct = model.weeklyUsagePercent {
                    Text("\(Int(pct.rounded()))%")
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .foregroundStyle(usageColor(pct))
                } else {
                    Text("—")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            if let pct = model.weeklyUsagePercent {
                ProgressView(value: min(max(pct, 0), 100), total: 100)
                    .tint(usageColor(pct))
                    .controlSize(.small)
            }

            HStack {
                if let reset = model.weeklyResetDate, reset > now {
                    Text("Resets \(model.formatDateTime(reset))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(AppModel.countdown(to: reset, now: now))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if model.settings.weeklyEnabled && model.weeklyIsCalibrated {
                    Text("Next run: \(model.weeklyNextRunText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(model.weeklyCountdown)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Weekly reset not yet observed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private func todayPlanCard(now: Date) -> some View {
        toolbarCard {
            if model.settings.fiveHourMode == "adaptive" {
                HStack {
                    Text("Today's Plan")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(model.settings.busyStartLocal)–\(model.settings.busyEndLocal) · \(model.formattedWeekdaysSummary())")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let next = model.nextActionDate {
                    HStack {
                        Text("Next anchor")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(model.formatTimeOnly(next)) · in \(AppModel.countdown(to: next, now: now))")
                            .font(.caption.monospacedDigit().weight(.medium))
                    }
                } else {
                    HStack {
                        Text("Next anchor")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("None remaining today")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if model.todayActions.isEmpty {
                    Text("No anchors scheduled for today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 72), spacing: 6, alignment: .leading)],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(model.todayActions) { action in
                            actionChip(action)
                        }
                    }
                }
            } else {
                HStack {
                    Text("Manual Schedule")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("Every 5h 3m")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if model.fiveHourIsCalibrated {
                    HStack {
                        Text(model.fiveHourCountdown)
                            .font(.system(.title3, design: .monospaced).weight(.semibold))
                        Spacer()
                        Text(model.fiveHourNextRunText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Manual mode selected — set remaining time in Settings.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let last = model.fiveHourLastResultText {
                    Text(last)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func actionChip(_ action: ScheduledActionItem) -> some View {
        let style = actionVisualStyle(action.status)
        return HStack(spacing: 4) {
            Image(systemName: style.icon)
                .font(.system(size: 10))
                .foregroundStyle(style.color)
            Text(model.formatTimeOnly(action.scheduledAt))
                .font(.caption.monospacedDigit())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(style.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        .help("\(action.status.replacingOccurrences(of: "_", with: " ")) (\(action.confidence))")
    }

    private func actionVisualStyle(_ status: String) -> (icon: String, color: Color) {
        switch status {
        case "anchor_succeeded", "manual_window_detected":
            return ("checkmark.circle.fill", .green)
        case "anchor_failed":
            return ("xmark.circle.fill", .red)
        case "skipped_missed", "weekly_exhausted":
            return ("forward.circle.fill", .secondary)
        default:
            return ("clock", .blue)
        }
    }

    // MARK: – Settings Tab

    private var settingsTab: some View {
        ScrollView {
            VStack(spacing: 10) {
                // 5-Hour Scheduler
                toolbarCard {
                    HStack {
                        Label("5-Hour Scheduler", systemImage: "clock.arrow.2.circlepath")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Toggle("", isOn: fiveHourBinding)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                    }

                    Picker("Mode", selection: fiveHourModeBinding) {
                        Text("Adaptive").tag("adaptive")
                        Text("Manual").tag("manual")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if model.settings.fiveHourMode == "adaptive" {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Work start").font(.caption2).foregroundStyle(.secondary)
                                TextField("08:00", text: $model.settings.busyStartLocal)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 78)
                            }
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 14)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Work end").font(.caption2).foregroundStyle(.secondary)
                                TextField("17:00", text: $model.settings.busyEndLocal)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 78)
                            }
                            Spacer()
                            Button("Save") {
                                model.saveConfiguration()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(model.busy)
                            .padding(.top, 14)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Active weekdays")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                ForEach(weekdayOptions, id: \.day) { item in
                                    let selected = model.settings.activeWeekdays.contains(item.day)
                                    Button {
                                        model.toggleWeekday(item.day)
                                    } label: {
                                        Text(item.label)
                                            .font(.caption2.weight(.medium))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 4)
                                            .background(
                                                selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 5)
                                            )
                                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Enter the remaining time in your active 5-hour window:")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack {
                                Stepper("\(model.fiveHourRemainingHours) h", value: $model.fiveHourRemainingHours, in: 0...4)
                                    .font(.caption)
                                Stepper("\(model.fiveHourRemainingMinutes) m", value: $model.fiveHourRemainingMinutes, in: 0...59)
                                    .font(.caption)
                                Spacer()
                                Button("Set Anchor") {
                                    model.saveWindowAnchor("five_hour")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(model.busy)
                            }
                            if model.fiveHourCalibrationNeeded && !model.fiveHourCalibrationError.isEmpty {
                                Text(model.fiveHourCalibrationError)
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }

                // Weekly Limit
                toolbarCard {
                    HStack {
                        Label("Weekly Trigger", systemImage: "calendar")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Toggle("", isOn: weeklyBinding)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                    }
                    Text(model.weeklyIsCalibrated ? "Update last reset time" : "When did the weekly limit last reset?")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        DatePicker("", selection: $model.weeklyAnchorDate,
                                   displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.compact)
                            .labelsHidden()
                        Spacer()
                        Button(model.weeklyIsCalibrated ? "Update" : "Save") {
                            model.saveWindowAnchor("weekly")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.busy)
                    }
                    if let result = model.weeklyLastResultText {
                        Text(result).font(.caption2).foregroundStyle(.secondary)
                    }
                }

                // General & Menu Bar
                toolbarCard {
                    HStack(spacing: 6) {
                        Text("Timezone")
                            .font(.caption.weight(.medium))
                        Spacer()
                        TextField("Europe/Berlin", text: $model.settings.timezone)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 150)
                        Button("Local") {
                            model.settings.timezone = TimeZone.current.identifier
                            model.saveConfiguration()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Use system timezone (\(TimeZone.current.identifier))")
                        Button("Save") {
                            model.saveConfiguration()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.busy)
                    }
                    Divider()
                    Toggle("Show countdown in menu bar", isOn: menuBarCountdownBinding)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.caption)
                }

                // Claude Settings (collapsible so Settings stays uncluttered)
                toolbarCard {
                    DisclosureGroup("Claude Request Settings", isExpanded: $showClaudeAdvanced) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Model").font(.caption)
                                Spacer()
                                Picker("", selection: modelBinding) {
                                    ForEach(["auto", "haiku", "sonnet", "opus"], id: \.self, content: Text.init)
                                }
                                .frame(width: 110)
                            }
                            HStack {
                                Text("Timeout").font(.caption)
                                Spacer()
                                Stepper("\(model.settings.timeout) s", value: $model.settings.timeout, in: 10...1800)
                                    .font(.caption)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Prompt").font(.caption)
                                TextField("Enter prompt…", text: $model.settings.prompt, axis: .vertical)
                                    .textFieldStyle(.roundedBorder)
                                    .lineLimit(2...4)
                                    .font(.caption)
                            }
                            HStack {
                                Spacer()
                                Button("Save Request Settings") {
                                    model.saveConfiguration()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(model.busy)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .padding(14)
        }
    }

    // MARK: – Telegram Tab

    private var telegramTab: some View {
        ScrollView {
            VStack(spacing: 10) {
                // Bot Status & Enable
                toolbarCard {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(model.telegramWorkerRunning ? Color.green.opacity(0.15) : Color.secondary.opacity(0.1))
                                .frame(width: 32, height: 32)
                            Image(systemName: "paperplane.fill")
                                .foregroundStyle(model.telegramWorkerRunning ? .green : .secondary)
                                .font(.system(size: 14))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Telegram Bot").font(.caption.weight(.semibold))
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(telegramDetailDotColor)
                                    .frame(width: 6, height: 6)
                                Text(telegramDetailLabel)
                                    .font(.caption2)
                                    .foregroundStyle(telegramDetailDotColor)
                            }
                        }
                        Spacer()
                        Toggle("", isOn: telegramBinding)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                    }
                    if model.settings.telegramEnabled && model.telegramTokenAvailable == false {
                        Divider()
                        Text("Telegram token not found in Keychain. Enter it below to start the bot.")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                    Divider()
                    HStack(spacing: 6) {
                        Button {
                            model.perform(["service", "telegram", "start"])
                        } label: {
                            Label("Start", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(model.busy || model.telegramBotRunning)
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            model.perform(["service", "telegram", "stop"])
                        } label: {
                            Label("Stop", systemImage: "stop.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(model.busy || !model.telegramBotRunning)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.red)

                        Button {
                            model.perform(["service", "telegram", "restart"])
                        } label: {
                            Label("Restart", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(model.busy)
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Test") { model.telegramTest() }
                            .disabled(model.busy)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }

                // Bot Token
                toolbarCard {
                    HStack {
                        Label("Bot Token", systemImage: "key.fill")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        HStack(spacing: 4) {
                            Circle()
                                .fill(model.telegramTokenConfigured ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(model.telegramTokenConfigured ? "Saved" : "Not saved")
                                .font(.caption2)
                                .foregroundStyle(model.telegramTokenConfigured ? .green : .orange)
                        }
                    }
                    HStack(spacing: 6) {
                        SecureField("Token from BotFather", text: $model.telegramToken)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button("Save") { model.transferTelegramCredential() }
                            .disabled(model.telegramToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }

                // Pairing
                toolbarCard {
                    Label("Secure Pairing", systemImage: "link.badge.plus")
                        .font(.caption.weight(.semibold))
                    Text("Send this command to your bot, then click Pair:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text("/pair \(model.telegramPairCode)")
                            .font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                            .textSelection(.enabled)
                        Button {
                            model.copyToClipboard("/pair \(model.telegramPairCode)", feedback: "Copied /pair command")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Copy /pair command")
                    }
                    HStack(spacing: 6) {
                        Button("Pair & Activate") { model.pairTelegram() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(model.busy)
                        Button("New Code") { model.renewTelegramPairCode() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }

                // Authorized Users
                toolbarCard {
                    HStack {
                        Label("Authorized Users", systemImage: "person.2.fill")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Button { model.loadTelegramUsers() } label: {
                            Image(systemName: "arrow.clockwise").font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    if model.telegramUserList.isEmpty {
                        Text("No authorized users")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(model.telegramUserList, id: \.self) { uid in
                                idRow(icon: "person.fill", tint: .blue, value: uid) {
                                    model.removeTelegramUser(uid)
                                }
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        TextField("Add user ID", text: $model.newTelegramUserID)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button {
                            model.addTelegramUser()
                        } label: {
                            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy || model.newTelegramUserID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                // Authorized Chats
                toolbarCard {
                    Label("Authorized Chats", systemImage: "bubble.left.and.bubble.right.fill")
                        .font(.caption.weight(.semibold))
                    if model.telegramChatList.isEmpty {
                        Text("No authorized chats")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(model.telegramChatList, id: \.self) { cid in
                                idRow(icon: "bubble.left.fill", tint: .teal, value: cid) {
                                    model.removeTelegramChat(cid)
                                }
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        TextField("Add chat ID", text: $model.newTelegramChatID)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button {
                            model.addTelegramChat()
                        } label: {
                            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy || model.newTelegramChatID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                // Notification Settings
                toolbarCard {
                    Label("Notifications", systemImage: "bell.fill")
                        .font(.caption.weight(.semibold))
                    HStack(spacing: 6) {
                        TextField("Chat or channel ID", text: $model.settings.notificationID)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button("Save") {
                            model.saveConfiguration()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.busy)
                    }
                    Toggle("Target is a channel", isOn: $model.settings.notificationIsChannel)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.caption)
                }
            }
            .padding(14)
        }
    }

    // MARK: – Footer Bar

    private var footerBar: some View {
        HStack(spacing: 8) {
            Group {
                if let error = model.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.caption2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(error)
                } else {
                    Text(model.statusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                model.perform(["status"])
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.busy)
            .help("Refresh status")

            Button {
                model.openLogsFolder()
            } label: {
                Image(systemName: "folder")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Open logs folder")

            Button {
                model.quitApp()
            } label: {
                Image(systemName: "power")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Quit Claude Window Starter")
        }
    }

    // MARK: – Helpers & Reusable Views

    private let weekdayOptions: [(day: Int, label: String)] = [
        (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S"), (7, "S"),
    ]

    private func usageColor(_ percent: Double) -> Color {
        if percent >= 90 { return .red }
        if percent >= 70 { return .orange }
        return .green
    }

    private func confidenceColor(_ confidence: String) -> Color {
        switch confidence {
        case "observed": return .green
        case "estimated": return .orange
        default: return .secondary
        }
    }

    @ViewBuilder
    private func toolbarCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.separator, lineWidth: 0.5))
    }

    @ViewBuilder
    private func compactBanner<Action: View>(
        icon: String,
        color: Color,
        message: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .font(.caption)
            Text(message)
                .font(.caption)
                .lineLimit(2)
            Spacer(minLength: 4)
            action()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.25), lineWidth: 0.5))
    }

    @ViewBuilder
    private func idRow(icon: String, tint: Color, value: Int64, onRemove: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(tint).font(.caption2)
            Text(String(value))
                .font(.system(.caption, design: .monospaced))
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill").foregroundStyle(.red).font(.caption)
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: – Supporting Views

struct StatusPill: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(title): \(value)").font(.caption2)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.quaternary, in: Capsule())
    }
}

struct BadgePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct LogoMark: View {
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(LinearGradient(
                    colors: [Color(red: 0.10, green: 0.12, blue: 0.28),
                             Color(red: 0.18, green: 0.10, blue: 0.34)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.12)
                .stroke(Color.cyan.opacity(0.9), lineWidth: size * 0.06)
                .padding(size * 0.18)
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.34, weight: .bold))
                .foregroundStyle(Color.orange)
                .offset(x: size * 0.08, y: -size * 0.05)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Claude Window Starter logo")
    }
}
