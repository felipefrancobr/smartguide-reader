//  ContentView.swift
//  Raiz do app: abas Início, Histórico e Ajustes + tema claro/escuro.

import SwiftUI

struct ContentView: View {
    @AppStorage("theme") private var theme: AppTheme = .system

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Início", systemImage: "drop.fill") }
            HistoryView()
                .tabItem { Label("Histórico", systemImage: "chart.xyaxis.line") }
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
        }
        .preferredColorScheme(theme.colorScheme)
    }
}
