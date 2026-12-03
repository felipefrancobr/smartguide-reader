//  SmartGuideReaderApp.swift

import SwiftUI

@main
struct SmartGuideReaderApp: App {
    @StateObject private var store: GlucoseStore
    @StateObject private var alerts: Alerts
    @StateObject private var sensor: SensorManager

    init() {
        let store = GlucoseStore()
        let alerts = Alerts()
        _store = StateObject(wrappedValue: store)
        _alerts = StateObject(wrappedValue: alerts)
        _sensor = StateObject(wrappedValue: SensorManager(store: store, alerts: alerts))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(alerts)
                .environmentObject(sensor)
        }
    }
}
