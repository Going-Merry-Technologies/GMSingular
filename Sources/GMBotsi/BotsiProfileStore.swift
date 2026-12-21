import Foundation

struct StoredBotsiProfile: Codable, Equatable {
    let publicKey: String
    let appUserId: String
    let profileId: String
}

protocol BotsiProfileStoring {
    func load() -> StoredBotsiProfile?
    func save(_ profile: StoredBotsiProfile)
}

struct UserDefaultsBotsiProfileStore: BotsiProfileStoring {
    private static let key = "gm.botsi.profile"

    let defaults: UserDefaults

    func load() -> StoredBotsiProfile? {
        guard let data = defaults.data(forKey: Self.key) else {
            return nil
        }

        return try? JSONDecoder().decode(StoredBotsiProfile.self, from: data)
    }

    func save(_ profile: StoredBotsiProfile) {
        guard let data = try? JSONEncoder().encode(profile) else {
            return
        }

        defaults.set(data, forKey: Self.key)
    }
}
