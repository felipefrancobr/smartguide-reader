//  SettingsView.swift
//  Aba Ajustes: aparência, alarmes, sensor, instalação, dados, diagnóstico e versão.

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var alerts: Alerts
    @EnvironmentObject var sensor: SensorManager
    @AppStorage("theme") private var theme: AppTheme = .system
    @State private var confirmPair = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Aparência") {
                    Picker("Tema", selection: $theme) {
                        ForEach(AppTheme.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Stepper("Baixa: \(Int(alerts.lowThreshold)) mg/dL",
                            value: $alerts.lowThreshold, in: 55...120, step: 5)
                    Stepper("Alta: \(Int(alerts.highThreshold)) mg/dL",
                            value: $alerts.highThreshold, in: 140...400, step: 10)
                    Stepper("Sem sinal após \(Int(alerts.signalLossMinutes)) min",
                            value: $alerts.signalLossMinutes, in: 10...60, step: 5)
                } header: {
                    Text("Alarmes")
                } footer: {
                    Text("Os alarmes são notificações comuns: não tocam no modo Silencioso ou Foco.")
                }

                Section("Sensor") {
                    LabeledContent("Estado", value: stateText)
                    if let n = sensor.sensorName { LabeledContent("Sensor", value: n) }
                    if let s = sensor.sessionStart {
                        LabeledContent("Ativado em", value: s.formatted(date: .abbreviated, time: .shortened))
                        if let h = sensor.sessionHours {
                            let end = s.addingTimeInterval(TimeInterval(h) * 3600)
                            LabeledContent("Termina em", value: end.formatted(date: .abbreviated, time: .shortened))
                            LabeledContent("Restam", value: remaining(until: end))
                        }
                    }
                    if let r = sensor.rssi { LabeledContent("Sinal", value: "\(r) dBm") }
                    Button("Reconectar") { sensor.reconnect() }
                        .disabled(!sensor.hasSavedSensor)
                    Button("Baixar histórico do sensor (8 h)") { sensor.downloadHistory() }
                        .disabled(sensor.state != .connected)
                    Button("Parear sensor novo") { confirmPair = true }
                        .confirmationDialog("Parear um sensor novo?", isPresented: $confirmPair,
                                            titleVisibility: .visible) {
                            Button("Parear") { sensor.pairNewSensor() }
                            Button("Cancelar", role: .cancel) {}
                        } message: {
                            Text("Ative o sensor antes pelo mySugr e desligue o Bluetooth do outro celular. Tenha o PIN da tampa em mãos.")
                        }
                }

                if let expiry = AppExpiry.date {
                    Section("Instalação") {
                        let soon = expiry.timeIntervalSinceNow < 24 * 3600
                        Label("Reinstalar até \(expiry.formatted(date: .abbreviated, time: .shortened))",
                              systemImage: soon ? "exclamationmark.triangle.fill" : "calendar")
                            .foregroundStyle(soon ? Color.red : Color.primary)
                    }
                }

                Section("Dados") {
                    LabeledContent("Leituras guardadas", value: "\(store.readings.count)")
                    ShareLink("Exportar CSV", item: store.exportCSV())
                }

                Section("Diagnóstico") {
                    NavigationLink("Log Bluetooth") { LogView() }
                }

                Section("Sobre") {
                    LabeledContent("Versão", value: AppInfo.full)
                    Text("App experimental, não é dispositivo médico. Ativação e calibração do sensor são feitas no mySugr.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ajustes")
        }
    }

    private var stateText: String {
        switch sensor.state {
        case .starting: "Iniciando"
        case .bluetoothOff: "Bluetooth desligado"
        case .unauthorized: "Sem permissão"
        case .scanning: "Procurando…"
        case .connecting: "Conectando…"
        case .pairing: "Pareando"
        case .connected: "Conectado"
        case .waiting: "Fora de alcance"
        case .noSensor: "Nenhum sensor"
        }
    }

    private func remaining(until end: Date) -> String {
        let s = max(0, end.timeIntervalSinceNow)
        let d = Int(s / 86_400), h = Int(s.truncatingRemainder(dividingBy: 86_400) / 3600)
        return d > 0 ? "\(d) d \(h) h" : "\(h) h"
    }
}

struct LogView: View {
    @EnvironmentObject var sensor: SensorManager

    var body: some View {
        ScrollView {
            Text(sensor.log.joined(separator: "\n"))
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Log Bluetooth")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(item: sensor.log.joined(separator: "\n"))
        }
    }
}
