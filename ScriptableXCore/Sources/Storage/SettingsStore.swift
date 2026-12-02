import Combine
import Foundation
import SwiftUI

@MainActor
public final class SettingsStore: ObservableObject {
    @Published public var settings: AppSettings {
        didSet {
            persist()
        }
    }

    public nonisolated static let storageKey = "ScriptableX.settings.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? FileStore.decoder.decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    /// Reads settings outside the main actor, for widget timeline providers.
    public nonisolated static func load(
        defaults: UserDefaults = AppGroup.defaults
    ) -> AppSettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? FileStore.decoder.decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    public func reset() {
        settings = AppSettings()
        defaults.removeObject(forKey: Self.storageKey)
    }

    public var preferredColorScheme: ColorScheme? {
        switch settings.appearance {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    private func persist() {
        guard let data = try? FileStore.encoder.encode(settings) else {
            return
        }
        defaults.set(data, forKey: Self.storageKey)
    }
}
