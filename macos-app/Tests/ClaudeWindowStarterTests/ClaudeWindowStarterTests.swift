import XCTest
@testable import ClaudeWindowStarter
@testable import ClaudeWindowStarterAgent

final class ClaudeWindowStarterTests: XCTestCase {
    func testEnvelopeDecodesV2SnakeCaseContract() throws {
        let input = #"{"schema_version":2,"ok":true,"status":"success","error":null,"sanitized_message":null,"data":{"enabled":false}}"#
        let value = try JSONDecoder().decode(CommandEnvelope.self, from: Data(input.utf8))
        XCTAssertTrue(value.ok)
        XCTAssertEqual(value.schemaVersion, 2)
        XCTAssertEqual(value.status, "success")
    }

    func testBackgroundModeDefaultsOff() {
        XCTAssertFalse(ClientSettings().backgroundEnabled)
        XCTAssertFalse(ClientSettings().enabled)
    }

    func testSettingsPersistWithoutCredentialsOrLegacyTargetFields() throws {
        let suite = "ClaudeWindowStarterTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = ClientSettings()
        settings.backgroundEnabled = true
        settings.telegramEnabled = true
        settings.telegramUserID = "100"

        try SettingsStore.save(settings, defaults: defaults)

        XCTAssertEqual(SettingsStore.load(defaults: defaults), settings)
        XCTAssertNil(defaults.string(forKey: "telegram_token"))
        XCTAssertNil(defaults.string(forKey: "claude_oauth_token"))
    }

    func testTelegramWorkerReceivesSupervisorPID() {
        let arguments = BackgroundAgent.telegramProcessArguments(
            basePath: "/tmp/ClaudeWindowStarter",
            supervisorPID: 4321
        )
        XCTAssertEqual(
            arguments,
            [
                "-m", "claude_starter", "--home", "/tmp/ClaudeWindowStarter", "--json",
                "telegram-bot", "--token-stdin", "--supervisor-pid", "4321",
            ]
        )
    }

    func testAdaptiveSettingsDefaults() {
        let settings = ClientSettings()
        XCTAssertEqual(settings.fiveHourMode, "adaptive")
        XCTAssertEqual(settings.busyStartLocal, "08:00")
        XCTAssertEqual(settings.busyEndLocal, "17:00")
        XCTAssertEqual(settings.activeWeekdays, [1, 2, 3, 4, 5])
        XCTAssertEqual(settings.fiveHourStrategy, "maximize_quota")
    }

    func testV4ScheduleEnvelopeDecodes() throws {
        let input = #"{"schema_version":4,"ok":true,"status":"success","error":null,"sanitized_message":null,"data":{"busy_period":{"start_local":"08:00","end_local":"17:00"},"today_actions":[{"scheduled_at":"2026-08-24T03:00:00+00:00"}],"next_action_at":"2026-08-24T08:03:00+00:00","confidence":"observed"}}"#
        let value = try JSONDecoder().decode(CommandEnvelope.self, from: Data(input.utf8))
        XCTAssertEqual(value.schemaVersion, 4)
        guard case .object(let data)? = value.data,
              case .string(let confidence)? = data["confidence"] else {
            return XCTFail("Adaptive schedule contract did not decode")
        }
        XCTAssertEqual(confidence, "observed")
    }

    func testBackgroundAgentDelegatesToScheduleTick() {
        XCTAssertEqual(
            BackgroundAgent.schedulerTickArguments(basePath: "/tmp/ClaudeWindowStarter"),
            [
                "-m", "claude_starter", "--home", "/tmp/ClaudeWindowStarter", "--json",
                "schedule", "--tick",
            ]
        )
    }

    @MainActor
    func testParseStatusPopulatesUsageAndScheduleActions() throws {
        let now = Date()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let resetFive = iso.string(from: now.addingTimeInterval(3600 * 3))
        let resetWeek = iso.string(from: now.addingTimeInterval(86400 * 2))
        let nextAction = iso.string(from: now.addingTimeInterval(1800))
        let captured = iso.string(from: now.addingTimeInterval(-60))

        let jsonString = """
        {
          "enabled": true,
          "background_enabled": false,
          "timezone": "Europe/Berlin",
          "telegram_enabled": false,
          "windows": {
            "five_hour": {"enabled": true, "countdown": "—"},
            "weekly": {"enabled": false, "countdown": "—"}
          },
          "schedule": {
            "confidence": "observed",
            "status": "scheduled",
            "usage_source": "oauth_usage_api",
            "usage_captured_at": "\(captured)",
            "next_action_at": "\(nextAction)",
            "observed_window": {"used_percentage": 23.0, "resets_at": "\(resetFive)"},
            "weekly_window": {"used_percentage": 41.0, "resets_at": "\(resetWeek)"},
            "today_actions": [
              {"id": "a1", "scheduled_at": "\(nextAction)", "status": "planned", "confidence": "observed"}
            ]
          }
        }
        """
        let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(jsonString.utf8))
        let model = AppModel(settings: ClientSettings())
        model.parseStatus(decoded)

        XCTAssertTrue(model.settings.enabled)
        XCTAssertEqual(model.fiveHourUsagePercent, 23.0)
        XCTAssertEqual(model.weeklyUsagePercent, 41.0)
        XCTAssertFalse(model.usageIsStale)
        XCTAssertEqual(model.todayActions.count, 1)
        XCTAssertNotNil(model.nextActionDate)
        XCTAssertEqual(model.adaptiveConfidence, "observed")
    }

    @MainActor
    func testParseStatusFallsBackToStaleUsageObservationAndResetsWhenCleared() throws {
        let now = Date()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let captured = iso.string(from: now.addingTimeInterval(-3600))
        let resetFive = iso.string(from: now.addingTimeInterval(1800))

        let jsonString = """
        {
          "enabled": true,
          "background_enabled": false,
          "telegram_enabled": false,
          "schedule": {
            "confidence": "estimated",
            "status": "scheduled",
            "observed_window": null,
            "weekly_window": null,
            "today_actions": []
          },
          "usage_observation": {
            "source": "claude_code_cli",
            "captured_at": "\(captured)",
            "limits": {
              "five_hour": {"used_percentage": 55.0, "resets_at": "\(resetFive)"},
              "weekly": {"used_percentage": 12.0, "resets_at": null}
            }
          }
        }
        """
        let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(jsonString.utf8))
        let model = AppModel(settings: ClientSettings())
        model.parseStatus(decoded)

        XCTAssertEqual(model.fiveHourUsagePercent, 55.0)
        XCTAssertEqual(model.weeklyUsagePercent, 12.0)
        XCTAssertTrue(model.usageIsStale)

        let emptyStatus = try JSONDecoder().decode(
            JSONValue.self,
            from: Data(#"{"enabled": false, "schedule": {"today_actions": []}}"#.utf8)
        )
        model.parseStatus(emptyStatus)
        XCTAssertNil(model.fiveHourUsagePercent)
        XCTAssertNil(model.weeklyUsagePercent)
        XCTAssertFalse(model.usageIsStale)
    }

    @MainActor
    func testWeekdayToggleKeepsAtLeastOneDayAndMenuBarCountdownFormats() {
        var settings = ClientSettings()
        settings.activeWeekdays = [1]
        settings.enabled = true
        settings.showMenuBarCountdown = true
        let model = AppModel(settings: settings)
        model.toggleWeekday(1)
        XCTAssertEqual(model.settings.activeWeekdays, [1])
        XCTAssertNotNil(model.lastError)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        model.fiveHourResetDate = now.addingTimeInterval(3600 * 2 + 60 * 15)
        XCTAssertEqual(model.menuBarCountdownText(now: now), "2h15m")
        XCTAssertEqual(AppModel.countdown(to: model.fiveHourResetDate, now: now), "2h 15m")
    }
}
