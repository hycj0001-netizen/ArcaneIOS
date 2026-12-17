import Foundation

/// 对应 APK 的订阅配置（FongMi / TVBox 风格 JSON）。
struct Subscription: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var url: String
}

final class AppState: ObservableObject {
    @Published var subscriptions: [Subscription] = []
    @Published var activeSubscriptionID: UUID?
    @Published var searchText: String = ""

    private let storageKey = "arcane.subscriptions.v1"

    init() {
        load()
    }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode([Subscription].self, from: data) else { return }
        subscriptions = saved
    }

    func addSubscription(name: String, url: String) {
        let sub = Subscription(name: name.isEmpty ? "订阅" : name, url: url)
        subscriptions.append(sub)
        if activeSubscriptionID == nil { activeSubscriptionID = sub.id }
        save()
    }

    func removeSubscriptions(at offsets: IndexSet) {
        let removed = offsets.map { subscriptions[$0].id }
        subscriptions.remove(atOffsets: offsets)
        if let active = activeSubscriptionID, removed.contains(active) {
            activeSubscriptionID = subscriptions.first?.id
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(subscriptions) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
