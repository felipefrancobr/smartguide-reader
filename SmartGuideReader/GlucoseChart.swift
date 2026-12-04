//  GlucoseChart.swift
//  Gráfico de glicose. Toque e arraste o dedo para ver o valor de cada leitura.

import SwiftUI
import Charts

struct GlucoseChart: View {
    let readings: [GlucoseReading]
    let from: Date
    let to: Date
    let low: Double
    let high: Double

    @State private var selectedDate: Date?

    private var points: [GlucoseReading] {
        readings.filter { $0.date >= from && $0.date <= to && $0.plotValue != nil }
    }

    private var selected: GlucoseReading? {
        guard let d = selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }
    }

    private var yMax: Double { max(300, (points.compactMap(\.plotValue).max() ?? 0) + 20) }

    var body: some View {
        Chart {
            // Faixa-alvo entre os limites de alarme.
            RectangleMark(
                xStart: .value("Início", from), xEnd: .value("Fim", to),
                yStart: .value("Baixa", low), yEnd: .value("Alta", high)
            )
            .foregroundStyle(Color.green.opacity(0.10))

            ForEach(points) { r in
                LineMark(x: .value("Hora", r.date), y: .value("mg/dL", r.plotValue!))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }

            if let s = selected, let v = s.plotValue {
                RuleMark(x: .value("Hora", s.date))
                    .foregroundStyle(Color.secondary.opacity(0.4))
                PointMark(x: .value("Hora", s.date), y: .value("mg/dL", v))
                    .symbolSize(90)
                    .foregroundStyle(s.zone(low: low, high: high).color)
                    .annotation(position: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text("\(s.label) mg/dL").font(.headline)
                            Text(s.date.formatted(date: .omitted, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
            }
        }
        .chartXScale(domain: from...to)
        .chartYScale(domain: 40...yMax)
        .chartXSelection(value: $selectedDate)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [70, 180, 250, 300, 400].filter { $0 <= yMax }) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .overlay {
            if points.isEmpty {
                Text("Sem leituras neste período")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
