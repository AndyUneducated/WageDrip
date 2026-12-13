import Foundation
import WageDripCore

/// SwiftUI on macOS also has a `Settings` type (the settings scene). Inside this app, `Settings`
/// always means the user's settings model.
typealias Settings = WageDripCore.Settings

/// State shared between the app and its widget extension through the App Group container.
enum AppGroup {
    static let id = "group.com.andyuneducated.wagedrip"
    static let settingsKey = "settings.v1"

    /// Falls back to standard defaults if the group container is unavailable, so the app still
    /// runs (without sharing) rather than crashing.
    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }

    static var isSharedContainerAvailable: Bool {
        UserDefaults(suiteName: id) != nil
    }

    static func loadSettings() -> Settings {
        Settings.decode(from: defaults.data(forKey: settingsKey)).validated()
    }

    static func save(_ settings: Settings) {
        defaults.set(settings.encoded(), forKey: settingsKey)
    }

    /// The default calendar follows the device: engines are cached for as long as settings stay
    /// the same, and a fixed copy would keep the old time zone after the owner travels.
    static func makeEngine(settings: Settings, calendar: Calendar = .autoupdatingCurrent) -> EarningsEngine {
        // China's calendar may have newer year files downloaded since the app was built.
        let provider: HolidayProvider = settings.holidayCalendar == .cn
            ? CNHolidays.cached(storage: defaults) : makeHolidayProvider(settings.holidayCalendar)
        let workdays = WorkdayCalendar(provider: provider,
                                       overrides: settings.dayOverrides, calendar: calendar)
        return EarningsEngine(settings: settings, workdays: workdays, calendar: calendar)
    }

    static func cachedRate(settings: Settings) -> RateResult {
        ExchangeRateStore.cachedRate(for: settings, storage: defaults)
    }

    /// Uses only the cached exchange rate; never touches the network.
    static func converter(settings: Settings) -> DisplayConverter {
        let rate = ExchangeRateStore.cachedRate(for: settings, storage: defaults)
        return DisplayConverter(settings: settings, rate: rate.rate)
    }
}
