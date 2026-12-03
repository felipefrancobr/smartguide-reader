//  GlucoseStore.swift
//  Guarda as leituras em JSON no próprio app (Documents/readings.json),
//  sem duplicar quando o histórico (RACP) se sobrepõe às leituras ao vivo.

import Foundation

struct GlucoseReading: Codable, Identifiable, Equatable {
    var id: String { "\(sessionStart.timeIntervalSince1970)-\(timeOffsetMinutes)" }
    let sessionStart: Date
    let timeOffsetMinutes: UInt16
    let date: Date
    /// mg/dL; nil para LO/HI (ver `label`).
    let mgdl: Double?
    let label: String          // "94", "LO", "HI"
    let trendMgDlPerMin: Double?
    let qualityPercent: Double?
    let annunciationBits: UInt32
}

@MainActor
final class GlucoseStore: ObservableObject {
    @Published private(set) var readings: [GlucoseReading] = []

    private let url: URL = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("readings.json")

    /// Mantém 30 dias no aparelho.
    private let retention: TimeInterval = 30 * 24 * 3600

    init() { load() }

    var latest: GlucoseReading? { readings.last }

    /// Maior time offset já salvo para a sessão atual (para pedir só o que falta via RACP).
    func lastOffset(for sessionStart: Date) -> UInt16? {
        readings.last(where: { abs($0.sessionStart.timeIntervalSince(sessionStart)) < 120 })?.timeOffsetMinutes
    }

    /// Retorna true se a leitura era nova.
    @discardableResult
    func add(_ m: CGMMeasurement, sessionStart: Date) -> Bool {
        guard m.isUsable else { return false }
        let label: String
        let mgdl: Double?
        if m.glucoseMgDl == -.infinity { label = "LO"; mgdl = nil }
        else if m.glucoseMgDl == .infinity { label = "HI"; mgdl = nil }
        else { mgdl = m.glucoseMgDl; label = String(Int(m.glucoseMgDl.rounded())) }

        let r = GlucoseReading(
            sessionStart: sessionStart,
            timeOffsetMinutes: m.timeOffsetMinutes,
            date: m.time(from: sessionStart),
            mgdl: mgdl,
            label: label,
            trendMgDlPerMin: m.trendMgDlPerMin,
            qualityPercent: m.qualityPercent,
            annunciationBits: m.annunciation.bits
        )
        // O sensor pode reescrever o horário de início em ~2 s; deduplica por offset
        // dentro da mesma sessão (tolerância de 2 min).
        if readings.contains(where: {
            $0.timeOffsetMinutes == r.timeOffsetMinutes &&
            abs($0.sessionStart.timeIntervalSince(r.sessionStart)) < 120
        }) { return false }

        readings.append(r)
        readings.sort { $0.date < $1.date }
        let cutoff = Date().addingTimeInterval(-retention)
        readings.removeAll { $0.date < cutoff }
        save()
        return true
    }

    func exportCSV() -> URL {
        var csv = "data_hora,mg_dl,tendencia_mg_dl_min,qualidade_pct\n"
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        for r in readings {
            csv += "\(f.string(from: r.date)),\(r.label),\(r.trendMgDlPerMin.map { String($0) } ?? ""),\(r.qualityPercent.map { String($0) } ?? "")\n"
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("glicose.csv")
        try? csv.data(using: .utf8)?.write(to: out)
        return out
    }

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([GlucoseReading].self, from: data) else { return }
        readings = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(readings) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
