//  ContentView.swift

import SwiftUI
import Charts

struct ContentView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var alerts: Alerts
    @EnvironmentObject var sensor: SensorManager
    @State private var hours: Double = 6
    @State private var showLog = false
    @State private var confirmActivation = false

    var body: some View {
        NavigationStack {
            List {
                Section { current }
                Section("Últimas \(Int(hours)) h") {
                    chart.frame(height: 220)
                    Picker("Janela", selection: $hours) {
                        Text("3 h").tag(3.0); Text("6 h").tag(6.0)
                        Text("12 h").tag(12.0); Text("24 h").tag(24.0)
                    }.pickerStyle(.segmented)
                }
                Section("Sensor") { sensorInfo }
                Section("Alarmes") { alarmSettings }
                if let expiry = AppExpiry.date {
                    Section("Instalação") {
                        let soon = expiry.timeIntervalSinceNow < 24 * 3600
                        Label("Reinstalar até \(expiry.formatted(date: .abbreviated, time: .shortened))",
                              systemImage: soon ? "exclamationmark.triangle.fill" : "calendar")
                            .foregroundStyle(soon ? Color.red : Color.primary)
                    }
                }
                Section {
                    Button("Diagnóstico (log BLE)") { showLog = true }
                    ShareLink("Exportar CSV", item: store.exportCSV())
                }
                Section {
                    Text("App experimental, não é dispositivo médico. Confirme com o glicosímetro antes de qualquer decisão de tratamento.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("SmartGuide")
            .sheet(isPresented: $showLog) { LogView() }
        }
    }

    // MARK: Leitura atual

    private var current: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(alignment: .firstTextBaseline) {
                if let r = store.latest {
                    let age = ctx.date.timeIntervalSince(r.date) / 60
                    let stale = age > 15
                    Text(r.label)
                        .strikethrough(stale)
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .foregroundStyle(stale ? Color.secondary : color(for: r))
                    VStack(alignment: .leading) {
                        Text(TrendArrow(mgDlPerMin: r.trendMgDlPerMin).rawValue).font(.largeTitle)
                        Text("mg/dL").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(age < 1 ? "agora" : "há \(Int(age)) min")
                        Text(r.date, style: .time).foregroundStyle(.secondary)
                    }.font(.callout)
                } else {
                    Text("Sem leituras ainda").font(.title2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func color(for r: GlucoseReading) -> Color {
        guard let v = r.mgdl else { return r.label == "LO" ? .red : .orange }
        if v <= alerts.lowThreshold { return .red }
        if v >= alerts.highThreshold { return .orange }
        return .green
    }

    // MARK: Gráfico

    private var chart: some View {
        let from = Date().addingTimeInterval(-hours * 3600)
        let points = store.readings.filter { $0.date >= from && $0.mgdl != nil }
        return Chart {
            RuleMark(y: .value("Baixa", alerts.lowThreshold))
                .foregroundStyle(.red.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            RuleMark(y: .value("Alta", alerts.highThreshold))
                .foregroundStyle(.orange.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            ForEach(points) { r in
                LineMark(x: .value("Hora", r.date), y: .value("mg/dL", r.mgdl!))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: from...Date())
        .chartYScale(domain: 40...max(300, (points.compactMap(\.mgdl).max() ?? 0) + 20))
    }

    // MARK: Sensor

    @ViewBuilder private var sensorInfo: some View {
        LabeledContent("Estado", value: stateText)
        if let n = sensor.sensorName { LabeledContent("Sensor", value: n) }
        if let s = sensor.sessionStart {
            LabeledContent("Iniciado", value: s.formatted(date: .abbreviated, time: .shortened))
            if let h = sensor.sessionHours {
                let end = s.addingTimeInterval(TimeInterval(h) * 3600)
                LabeledContent("Termina", value: end.formatted(date: .abbreviated, time: .shortened))
            }
        }
        if let st = sensor.lastStatus, st.hasProblem {
            Label(st.descriptions.joined(separator: ", "), systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
        if sensor.needsActivation && sensor.state == .connected {
            Button {
                confirmActivation = true
            } label: {
                Label(sensor.activating ? "Ativando…" : "Ativar sensor (iniciar 14 dias)",
                      systemImage: "play.circle.fill")
            }
            .disabled(sensor.activating)
            .confirmationDialog("Ativar o sensor agora?", isPresented: $confirmActivation, titleVisibility: .visible) {
                Button("Ativar") { sensor.activateSensor() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Inicia a sessão de 14 dias e grava a hora atual no sensor, como faz o app oficial. Depois vem 1 h de aquecimento antes das primeiras leituras.")
            }
        }
        Button("Parear sensor novo") { sensor.pairNewSensor() }
        Button("Baixar histórico do sensor (8 h)") { sensor.downloadHistory() }
            .disabled(sensor.state != .connected)
    }

    private var stateText: String {
        switch sensor.state {
        case .starting: "Iniciando"
        case .bluetoothOff: "Bluetooth desligado"
        case .unauthorized: "Sem permissão de Bluetooth"
        case .scanning: "Procurando sensor…"
        case .connecting: "Conectando…"
        case .pairing: "Pareando (digite o PIN da tampa)"
        case .connected: "Conectado"
        case .waiting: "Aguardando sensor"
        }
    }

    // MARK: Alarmes

    @ViewBuilder private var alarmSettings: some View {
        Stepper("Baixa: \(Int(alerts.lowThreshold)) mg/dL", value: $alerts.lowThreshold, in: 55...100, step: 5)
        Stepper("Alta: \(Int(alerts.highThreshold)) mg/dL", value: $alerts.highThreshold, in: 140...400, step: 10)
        Stepper("Sem sinal após \(Int(alerts.signalLossMinutes)) min", value: $alerts.signalLossMinutes, in: 10...60, step: 5)
    }
}

struct LogView: View {
    @EnvironmentObject var sensor: SensorManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(sensor.log.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Log BLE")
            .toolbar {
                ShareLink(item: sensor.log.joined(separator: "\n"))
                Button("Fechar") { dismiss() }
            }
        }
    }
}
