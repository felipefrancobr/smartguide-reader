//  AppExpiry.swift
//  Apps instalados com Apple ID gratuito (Sideloadly) param de abrir após 7 dias.
//  A data exata está no perfil de provisionamento que o Sideloadly embute no app
//  (embedded.mobileprovision). Lemos essa data e agendamos lembretes locais.

import Foundation
import UserNotifications

enum AppExpiry {

    /// Data de expiração da assinatura, ou nil se não houver perfil (ex.: simulador).
    static var date: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        // O arquivo é um plist XML envolto em assinatura CMS; o XML aparece em texto puro.
        let text = String(decoding: data, as: UTF8.self)
        guard let key = text.range(of: "<key>ExpirationDate</key>"),
              let open = text.range(of: "<date>", range: key.upperBound..<text.endIndex),
              let close = text.range(of: "</date>", range: open.upperBound..<text.endIndex)
        else { return nil }
        return ISO8601DateFormatter().date(from: String(text[open.upperBound..<close.lowerBound]))
    }

    /// Agenda avisos 24 h e 3 h antes de expirar (substitui os anteriores).
    static func scheduleReminders() {
        guard let expiry = date else { return }
        let center = UNUserNotificationCenter.current()
        let ids = ["reinstall-24h", "reinstall-3h"]
        center.removePendingNotificationRequests(withIdentifiers: ids)

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "pt_BR")
        fmt.dateFormat = "EEEE, dd/MM 'às' HH:mm"

        for (id, hoursBefore) in zip(ids, [24.0, 3.0]) {
            let fire = expiry.addingTimeInterval(-hoursBefore * 3600)
            guard fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Reinstale o SmartGuide pelo Sideloadly"
            content.body = "O app para de abrir \(fmt.string(from: expiry)). Ligue o iPhone no PC e reinstale (os dados são mantidos)."
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(
                identifier: id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}
