import SwiftUI
import Network
import UIKit

@main
struct Zentra: App {
    var body: some Scene {
        WindowGroup { Diagnostic() }
    }
}

struct Diagnostic: View {
    @State private var monitor = NWPathMonitor()
    @State private var network = "Проверка…"
    @State private var result = "Не проверен"
    @State private var checking = false

    @MainActor private func checkSite() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            var request = URLRequest(url: URL(string: "https://zentravpn.online/")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            request.httpMethod = "GET"
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            result = (200..<300).contains(code) ? "Доступен" : "HTTP: \(code)"
        } catch {
            result = "Нет ответа"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Подключение iPhone") {
                    Label(network, systemImage: "network")
                    LabeledContent("Сайт Zentra", value: checking ? "Проверка…" : result)
                    Button("Проверить сайт") { Task { await checkSite() } }.disabled(checking)
                }
                Section("Тестовая версия") {
                    Label("VPN-туннель не включён в сборку", systemImage: "info.circle")
                }
                Section("Диагностика") {
                    LabeledContent("iOS", value: UIDevice.current.systemVersion)
                    LabeledContent("Сборка", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Local")
                }
            }
            .navigationTitle("Zentra VPN")
            .onAppear {
                monitor = NWPathMonitor()
                monitor.pathUpdateHandler = { path in
                    let name = path.status != .satisfied ? "Нет сети" :
                        path.usesInterfaceType(.wifi) ? "Wi-Fi" :
                        path.usesInterfaceType(.cellular) ? "Мобильная сеть" : "Сеть доступна"
                    DispatchQueue.main.async { network = name }
                }
                monitor.start(queue: DispatchQueue(label: "zentra.network"))
            }
            .onDisappear { monitor.cancel() }
        }
    }
}
