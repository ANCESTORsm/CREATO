import SwiftUI

// MARK: - Tema
enum AppTheme: String, CaseIterable, Identifiable {
    case system = "system", light = "light", dark = "dark"
    var id: String { self.rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Ekranlar
enum Screen: Equatable {
    case splash, login, signup, userDetailsInput, legal, onboarding, quantitySelection, input, processing, results, library, paywall
}

enum PostType: String, Equatable, Codable {
    case post, story, musicMatch
}

enum StoryLayoutPreference: String, CaseIterable, Identifiable, Codable {
    case vertical, horizontal, grid
    var id: String { self.rawValue }
}

enum VibeCategory: String, CaseIterable, Identifiable, Codable {
    case summer, winter, nature, party, darkAcademia, minimalist, custom
    var id: String { self.rawValue }
    
    func localizedName(using lm: LocalizationManager) -> String {
        switch self {
        case .summer: return lm.text("vibe_summer")
        case .winter: return lm.text("vibe_winter")
        case .nature: return lm.text("vibe_nature")
        case .party: return lm.text("vibe_party")
        case .darkAcademia: return lm.text("vibe_academic")
        case .minimalist: return lm.text("vibe_minimal")
        case .custom: return lm.text("vibe_custom")
        }
    }
}

// GÜNCELLENDİ: Auto seçeneği ve AI yazısı temizliği
enum MusicStyle: String, CaseIterable, Identifiable, Codable {
    case auto, pop, lofi, rock, jazz, electronic, classical, custom
    var id: String { self.rawValue }
    
    func localizedName(using lm: LocalizationManager) -> String {
        switch self {
        case .auto: return lm.text("music_style_auto") // Artık sadece "Otomatik" veya "Automatic" dönecek
        case .custom: return lm.text("music_style_custom")
        default: return self.rawValue.capitalized
        }
    }
}

// MARK: - ABONELİK PLANLARI
enum SubscriptionPlan: String, CaseIterable, Identifiable {
    case free, pro, ultra
    var id: String { self.rawValue }
    
    var dailyUsageLimit: Int {
        switch self {
        case .free: return 3
        case .pro: return 10
        case .ultra: return 20
        }
    }
    
    func inputLimit(for type: PostType) -> Int {
        switch self {
        case .free: return type == .musicMatch ? 1 : (type == .story ? 5 : 10)
        case .pro: return type == .musicMatch ? 3 : (type == .story ? 10 : 30)
        case .ultra: return type == .musicMatch ? 5 : 50
        }
    }
    
    var postOutputLimit: Double {
        switch self {
        case .free: return 10.0
        case .pro: return 20.0
        case .ultra: return 20.0
        }
    }
    
    var canUseAdvancedStoryLayouts: Bool {
        switch self {
        case .free: return false
        case .pro, .ultra: return true
        }
    }
    
    var shuffleLimit: Int {
        switch self {
        case .free: return 1
        case .pro: return 3
        case .ultra: return 5
        }
    }
    
    var saveLimit: Int {
        switch self {
        case .free: return 5
        case .pro: return 10
        case .ultra: return 20
        }
    }
    
    var price: String {
        switch self {
        case .free: return "Ücretsiz"
        case .pro: return "₺49.99/ay"
        case .ultra: return "₺99.99/ay"
        }
    }
    
    func features(using lm: LocalizationManager) -> [String] {
        switch self {
        case .free:
            return [lm.text("feat_free_1"), lm.text("feat_free_2"), lm.text("feat_free_3"), lm.text("feat_free_4"), lm.text("feat_free_5")]
        case .pro:
            return [lm.text("feat_pro_1"), lm.text("feat_pro_2"), lm.text("feat_pro_3"), lm.text("feat_pro_4"), lm.text("feat_pro_5")]
        case .ultra:
            return [lm.text("feat_ultra_1"), lm.text("feat_ultra_2"), lm.text("feat_ultra_3"), lm.text("feat_ultra_4"), lm.text("feat_ultra_5")]
        }
    }
}

// MARK: - VERİ YAPILARI (PERSISTENCE İÇİN GÜNCELLENDİ)
struct PhotoItem: Identifiable, Hashable, Codable {
    let id: UUID
    let imageData: Data // Resmi Data olarak saklıyoruz
    
    // UI için Data'yı Image'a çeviriyoruz
    var image: Image {
        if let uiImage = UIImage(data: imageData) {
            return Image(uiImage: uiImage)
        }
        return Image(systemName: "photo")
    }
    
    init(id: UUID = UUID(), imageData: Data) {
        self.id = id
        self.imageData = imageData
    }
    
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool { lhs.id == rhs.id }
}

enum MusicPlatform: String, CaseIterable, Identifiable, Codable {
    case appleMusic = "appleMusic"
    case spotify = "spotify"
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    var iconName: String {
        switch self {
        case .appleMusic: return "music.note"
        case .spotify: return "music.note.list"
        }
    }
}

struct Song: Hashable, Codable {
    let title: String
    let artist: String

    var trackId: String?
    var albumArt: String?
    var previewUrl: String?
    var externalUrl: String?
    var matchReason: String?

    // Legacy Spotify fields kept for backward-compat with saved sessions
    var spotifyId: String?
    var spotifyUrl: String?

    var resolvedTrackId: String? {
        trackId ?? spotifyId
    }

    init(title: String, artist: String, trackId: String? = nil, albumArt: String? = nil, previewUrl: String? = nil, externalUrl: String? = nil, matchReason: String? = nil, spotifyId: String? = nil, spotifyUrl: String? = nil) {
        self.title = title
        self.artist = artist
        self.trackId = trackId
        self.albumArt = albumArt
        self.previewUrl = previewUrl
        self.externalUrl = externalUrl
        self.matchReason = matchReason
        self.spotifyId = spotifyId
        self.spotifyUrl = spotifyUrl
    }

    func deepLinkURL(for platform: MusicPlatform) -> URL? {
        guard let id = resolvedTrackId, !id.isEmpty else {
            let query = "\(title) \(artist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            return URL(string: "https://music.apple.com/search?term=\(query)")
        }
        switch platform {
        case .spotify:
            return URL(string: "spotify:track:\(id)")
        case .appleMusic:
            return URL(string: "music://music.apple.com/album?i=\(id)")
        }
    }
}

struct CuratedOption: Identifiable, Codable {
    let id: UUID
    let title: String
    let description: String
    let photos: [PhotoItem]
    let song: Song?
    let caption: String?
    let postType: PostType
    let storyLayoutPref: StoryLayoutPreference?
    
    init(id: UUID = UUID(), title: String, description: String, photos: [PhotoItem], song: Song?, caption: String?, postType: PostType, storyLayoutPref: StoryLayoutPreference?) {
        self.id = id
        self.title = title
        self.description = description
        self.photos = photos
        self.song = song
        self.caption = caption
        self.postType = postType
        self.storyLayoutPref = storyLayoutPref
    }
}

struct SavedSession: Identifiable, Codable {
    let id: UUID
    var name: String
    let date: Date
    let type: PostType
    var items: [CuratedOption]
}
