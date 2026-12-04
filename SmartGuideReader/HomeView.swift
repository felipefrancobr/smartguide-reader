//  HomeView.swift
//  Aba Início: leitura atual, conexão, avisos do sensor, gráfico e resumo do dia.

import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var alerts: Alerts
    @EnvironmentObject var sensor: SensorManager
    @State private var hours: Double = 6

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ReadingCard()
                    ConnectionCard()
                    SensorBanners()
                    chartCard
                    TodayStatsCard()
                    Text("Não é dispositivo médico. Confirme com o glicosímetro antes de qualquer decisão de tratamento.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("SmartGuide")
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Últimas \(Int(hours)) h").font(.headline)
                Spacer()
                Picker("Janela", selection: $hours) {
                    Text("3h").tag(3.0)
                    Text("6h").tag(6.0)
                    Text("12h").tag(12.0)
                    Text("24h").tag(24.0)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 210)
            }
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                GlucoseChart(readings: store.readings,
                             from: ctx.date.addingTimeInterval(-hours * 3600),
                             to: ctx.date,
                             low: alerts.lowThreshold, high: alerts.highThreshold)
                    .frame(height: 230)
            }
            Text("Toque e arraste no gráfico para ver cada leitura.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .card()
    }
}

// MARK: - Leitura atual

struct ReadingCard: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var alerts: Alerts

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            if let r = store.latest {
                content(r, now: ctx.date)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sem leituras ainda").font(.title2.weight(.semibold))
                    Text("As leituras aparecem aqui a cada 5 minutos.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .card()
            }
        }
    }

    private func content(_ r: GlucoseReading, now: Date) -> some View {
        let age = now.timeIntervalSince(r.date) / 60
        let stale = age > 15
        let zone = r.zone(low: alerts.lowThreshold, high: alerts.highThreshold)
        let color = stale ? Color.secondary : zone.color
        let arrow = TrendArrow(mgDlPerMin: r.trendMgDlPerMin)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.label)
                        .strikethrough(stale)
                        .font(.system(size: 76, weight: .bold, design: .rounded))
                        .foregroundStyle(color)
                        .contentTransition(.numericText())
                        .minimumScaleFactor(0.6)
                    Text("mg/dL").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text(arrow.rawValue)
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 74)
                    .background(color.gradient, in: Circle())
            }
            HStack {
                if let d = delta(for: r) {
                    Label(d, systemImage: "plusminus")
                        .labelStyle(.titleOnly)
                        .font(.subheadline.weight(.medium))
                }
                Spacer()
                Text(stale ? "Sem leitura recente · \(Int(age)) min"
                           : (age < 1 ? "agora" : "há \(Int(age)) min"))
                    .font(.subheadline)
                    .foregroundStyle(stale ? Color.orange : Color.secondary)
                Text("· \(r.date.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [color.opacity(0.22), color.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// Variação em relação à leitura de ~5 min antes.
    private func delta(for r: GlucoseReading) -> String? {
        guard let v = r.mgdl,
              let prev = store.readings.last(where: { $0.date < r.date.addingTimeInterval(-60) }),
              let pv = prev.mgdl,
              r.date.timeIntervalSince(prev.date) < 15 * 60 else { return nil }
        let d = Int((v - pv).rounded())
        let mins = Int((r.date.timeIntervalSince(prev.date) / 60).rounded())
        return "\(d >= 0 ? "+" : "")\(d) mg/dL em \(mins) min"
    }
}

// MARK: - Conexão

struct ConnectionCard: View {
    @EnvironmentObject var sensor: SensorManager

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(statusColor.opacity(0.18)).frame(width: 44, height: 44)
                    Image(systemName: statusIcon)
                        .font(.title3)
                        .foregroundStyle(statusColor)
                        .symbolEffect(.pulse, isActive: isBusy)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText).font(.headline)
                    Text(detail(now: ctx.date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if sensor.state == .connected, let level = signalLevel {
                    Image(systemName: "cellularbars", variableValue: level)
                        .foregroundStyle(.secondary)
                }
                actionButton
            }
            .card()
        }
    }

    @ViewBuilder private var actionButton: some View {
        if !sensor.hasSavedSensor {
            Button("Parear") { sensor.pairNewSensor() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        } else {
            Button {
                sensor.reconnect()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.body.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("Reconectar")
        }
    }

    private var isBusy: Bool {
        let busy: [SensorManager.State] = [.scanning, .connecting, .pairing]
        return busy.contains(sensor.state)
    }

    private var statusColor: Color {
        switch sensor.state {
        case .connected: .green
        case .scanning, .connecting, .pairing, .starting: .blue
        case .waiting: .orange
        case .bluetoothOff, .unauthorized, .noSensor: .red
        }
    }

    private var statusIcon: String {
        switch sensor.state {
        case .connected: "dot.radiowaves.left.and.right"
        case .scanning: "magnifyingglass"
        case .connecting, .pairing, .starting: "antenna.radiowaves.left.and.right"
        case .waiting: "antenna.radiowaves.left.and.right.slash"
        case .bluetoothOff, .unauthorized: "exclamationmark.triangle.fill"
        case .noSensor: "sensor"
        }
    }

    private var statusText: String {
        switch sensor.state {
        case .starting: "Iniciando"
        case .bluetoothOff: "Bluetooth desligado"
        case .unauthorized: "Sem permissão de Bluetooth"
        case .scanning: "Procurando sensor…"
        case .connecting: "Conectando…"
        case .pairing: "Pareando (PIN da tampa)"
        case .connected: "Conectado"
        case .waiting: "Sensor fora de alcance"
        case .noSensor: "Nenhum sensor pareado"
        }
    }

    private func detail(now: Date) -> String {
        var parts: [String] = []
        if let n = sensor.sensorName { parts.append(n) }
        if let t = sensor.lastPacketAt {
            let m = Int(now.timeIntervalSince(t) / 60)
            parts.append(m < 1 ? "sinal agora" : "último sinal há \(m) min")
        } else if sensor.state == .waiting {
            parts.append("reconecta sozinho quando o sensor voltar")
        }
        return parts.joined(separator: " · ")
    }

    private var signalLevel: Double? {
        guard let r = sensor.rssi else { return nil }
        switch r {
        case (-65)...: return 1.0
        case (-78)...: return 0.75
        case (-90)...: return 0.5
        default: return 0.25
        }
    }
}

// MARK: - Avisos do sensor

struct SensorBanners: View {
    @EnvironmentObject var sensor: SensorManager

    var body: some View {
        VStack(spacing: 10) {
            if sensor.notActivated {
                Banner(icon: "exclamationmark.octagon.fill",
                       text: "Sensor ainda não ativado. Ative pelo mySugr (Android) e depois toque em reconectar aqui.",
                       tint: .red)
            } else if sensor.warmingUp {
                Banner(icon: "thermometer.medium",
                       text: "Aquecendo. As leituras começam cerca de 1 h após a ativação.",
                       tint: .blue)
            }
            if sensor.calibrationNeeded {
                Banner(icon: "drop.fill",
                       text: "Calibração necessária. Faça pelo mySugr. Até lá, use os valores só como tendência.",
                       tint: .yellow)
            }
            ForEach(otherWarnings, id: \.self) { w in
                Banner(icon: "exclamationmark.triangle.fill", text: w, tint: .orange)
            }
        }
    }

    private var otherWarnings: [String] {
        sensor.friendlyWarnings.filter { !$0.hasPrefix("Aquecendo") && $0 != "Calibração necessária" }
    }
}

// MARK: - Resumo de hoje

struct TodayStatsCard: View {
    @EnvironmentObject var store: GlucoseStore

    var body: some View {
        let start = Calendar.current.startOfDay(for: Date())
        let values = store.readings.filter { $0.date >= start }.compactMap(\.plotValue)

        VStack(alignment: .leading, spacing: 12) {
            Text("Hoje").font(.headline)
            if values.isEmpty {
                Text("Sem leituras hoje.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                let avg = values.reduce(0, +) / Double(values.count)
                let inRange = Double(values.filter { (70...180).contains($0) }.count) / Double(values.count)
                HStack {
                    stat("Média", "\(Int(avg.rounded()))")
                    stat("Mín", "\(Int(values.min()!))")
                    stat("Máx", "\(Int(values.max()!))")
                    stat("No alvo", "\(Int((inRange * 100).rounded()))%")
                }
                Text("No alvo = 70 a 180 mg/dL · \(values.count) leituras")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
