import Foundation

struct CmsCategory: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let parentId: String
}

struct CmsEpisode: Hashable, Codable, Identifiable {
    let name: String
    let url: String
    var id: String { url + "|" + name }
}

struct CmsVideo: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let pic: String
    let remark: String
    let year: String
    let typeName: String
    let area: String
    let lang: String
    let actor: String
    let director: String
    let content: String
    let playFrom: [String]
    let episodes: [[CmsEpisode]]
    let siteKey: String
}
