//  Theme.swift
//  Tema (sistema/claro/escuro), cores da glicose, estilo de cartões e versão do app.

import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Automático"
        case .light: "Claro"
        case .dark: "Escuro"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }
    static var full: String { "\(version) (build \(build))" }
}

// MARK: - Cores da glicose

enum GlucoseZone {
    case low, inRange, high, veryHigh, unknown

    var color: Color {
        switch self {
        case .low: .red
        case .inRange: .green
        case .high: .orange
        case .veryHigh: Color(red: 0.93, green: 0.35, blue: 0.20)
        case .unknown: .secondary
        }
    }
}

extension GlucoseReading {
    /// Valor numérico para gráficos/cores: LO = 39, HI = 401.
    var plotValue: Double? {
        if let mgdl { return mgdl }
        if label == "LO" { return 39 }
        if label == "HI" { return 401 }
        return nil
    }

    func zone(low: Double, high: Double) -> GlucoseZone {
        guard let v = plotValue else { return .unknown }
        if v <= low { return .low }
        if v >= high + 50 { return .veryHigh }
        if v >= high { return .high }
        return .inRange
    }
}

// MARK: - Cartão

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}

// MARK: - Banner de aviso

struct Banner: View {
    let icon: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
