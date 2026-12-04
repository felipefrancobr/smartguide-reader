//  HistoryView.swift
//  Aba Histórico: gráfico do período escolhido + lista de todas as leituras por dia.

import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var alerts: Alerts

    enum Period: Double, CaseIterable, Identifiable {
        case day = 1, threeDays = 3, week = 7, twoWeeks = 14
        var id: Double { rawValue }
        var label: String {
            switch self {
            case .day: "24 h"
            case .threeDays: "3 dias"
            case .week: "7 dias"
            case .twoWeeks: "14 dias"
            }
        }
    }

    @State private var period: Period = .day

    private var from: Date { Date().addingTimeInterval(-period.rawValue * 86_400) }

    struct DayGroup: Identifiable {
        let day: Date
        let items: [GlucoseReading]
        var id: Date { day }
    }

    /// Leituras do período, agrupadas por dia (mais recente primeiro).
    private var days: [DayGroup] {
        let cal = Calendar.current
        let items = store.readings.filter { $0.date >= from }
        let grouped = Dictionary(grouping: items) { cal.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { key in
            DayGroup(day: key, items: grouped[key]!.sorted { $0.date > $1.date })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Período", selection: $period) {
                        ForEach(Period.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)

                    GlucoseChart(readings: store.readings, from: from, to: Date(),
                                 low: alerts.lowThreshold, high: alerts.highThreshold)
                        .frame(height: 240)
                        .padding(.vertical, 6)
                }

                if days.isEmpty {
                    Section {
                        Text("Sem leituras neste período.").foregroundStyle(.secondary)
                    }
                }

                ForEach(days) { group in
                    Section {
                        ForEach(group.items) { r in row(r) }
                    } header: {
                        dayHeader(group.day, group.items)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Histórico")
        }
    }

    private func row(_ r: GlucoseReading) -> some View {
        let zone = r.zone(low: alerts.lowThreshold, high: alerts.highThreshold)
        return HStack(spacing: 12) {
            Text(r.date.formatted(date: .omitted, time: .shortened))
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .leading)
            Circle().fill(zone.color).frame(width: 10, height: 10)
            Text(r.label)
                .font(.body.weight(.semibold).monospacedDigit())
            Text("mg/dL").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(TrendArrow(mgDlPerMin: r.trendMgDlPerMin).rawValue)
                .font(.title3)
                .foregroundStyle(zone.color)
        }
    }

    private func dayHeader(_ day: Date, _ items: [GlucoseReading]) -> some View {
        let values = items.compactMap(\.plotValue)
        let avg = values.isEmpty ? 0 : Int((values.reduce(0, +) / Double(values.count)).rounded())
        let title: String = Calendar.current.isDateInToday(day) ? "Hoje"
            : Calendar.current.isDateInYesterday(day) ? "Ontem"
            : day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return HStack {
            Text(title)
            Spacer()
            Text("média \(avg) · \(items.count) leituras").textCase(nil)
        }
    }
}
