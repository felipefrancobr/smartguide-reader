//  Alerts.swift
//  Alarmes locais: glicose baixa/alta e "sem sinal".
//
//  Limitação importante: sem o entitlement de Critical Alerts (que a Apple só
//  concede a apps médicos aprovados), estas notificações respeitam o modo
//  Silencioso e o Foco. Não confie nelas como único alarme de hipoglicemia.

import Foundation
import UserNotifications

@MainActor
final class Alerts: ObservableObject {
    @Published var lowThreshold: Double {
        didSet { UserDefaults.standard.set(lowThreshold, forKey: "lowThreshold") }
    }
    @Published var highThreshold: Double {
        didSet { UserDefaults.standard.set(highThreshold, forKey: "highThreshold") }
    }
    /// Minutos sem leitura até avisar.
    @Published var signalLossMinutes: Double {
        didSet { UserDefaults.standard.set(signalLossMinutes, forKey: "signalLossMinutes") }
    }

    private var lastAlert: [String: Date] = [:]
    private let repeatEvery: TimeInterval = 30 * 60

    init() {
        let d = UserDefaults.standard
        lowThreshold = d.object(forKey: "lowThreshold") as? Double ?? 70
        highThreshold = d.object(forKey: "highThreshold") as? Double ?? 250
        signalLossMinutes = d.object(forKey: "signalLossMinutes") as? Double ?? 20
    }

    func requestPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                if granted { AppExpiry.scheduleReminders() }
            }
    }

    /// Chamar a cada leitura NOVA e recente (não para histórico baixado via RACP).
    func evaluate(_ r: GlucoseReading) {
        rescheduleSignalLoss()

        let value: Double
        if r.label == "LO" { value = 0 } else if r.label == "HI" { value = 999 }
        else if let v = r.mgdl { value = v } else { return }

        if value <= lowThreshold {
            fire(key: "low", title: "Glicose BAIXA: \(r.label) mg/dL",
                 body: "Confirme com o glicosímetro antes de agir.")
        } else if value >= highThreshold {
            fire(key: "high", title: "Glicose alta: \(r.label) mg/dL",
                 body: "Confirme com o glicosímetro antes de agir.")
        } else {
            lastAlert["low"] = nil   // saiu da faixa: próximo evento avisa de novo na hora
            lastAlert["high"] = nil
        }
    }

    /// Notificação agendada para daqui a N minutos e reagendada a cada leitura.
    /// Se as leituras pararem (sensor longe, app encerrado, Bluetooth desligado),
    /// ela dispara sozinha, mesmo com o app fechado.
    func rescheduleSignalLoss() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["signal-loss"])
        let content = UNMutableNotificationContent()
        content.title = "Sem leituras do sensor"
        content.body = "Nenhuma leitura há \(Int(signalLossMinutes)) min. Abra o app e verifique o Bluetooth."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: signalLossMinutes * 60, repeats: false)
        c.add(UNNotificationRequest(identifier: "signal-loss", content: content, trigger: trigger))
    }

    private func fire(key: String, title: String, body: String) {
        if let last = lastAlert[key], Date().timeIntervalSince(last) < repeatEvery { return }
        lastAlert[key] = Date()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "\(key)-\(UUID())", content: content, trigger: nil))
    }
}
