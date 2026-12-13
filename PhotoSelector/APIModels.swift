import Foundation

// MARK: - API Response Wrapper
struct APIResponse<T: Codable>: Codable {
    let success: Bool
    let message: String?
    let data: T?
    let error: String?
    let code: String?
}

// MARK: - Auth Models
struct AuthLoginRequest: Codable {
    let provider: String
    let token: String?
    let email: String
    let displayName: String?
    let socialId: String
    let profileImageUrl: String?
}

struct EmailLoginRequest: Codable {
    let email: String
    let password: String
}

struct RegisterRequest: Codable {
    let email: String
    let password: String
    let displayName: String?
}

struct AuthResponse: Codable {
    let token: String
    let user: UserData
}

struct UserData: Codable {
    let id: String
    let email: String
    let displayName: String?
    let firstName: String?
    let lastName: String?
    let areaCode: String?
    let phone: String?
    let profileImageUrl: String?
    let plan: String
    let planLimits: PlanLimitsData
    let remainingAnalyses: Int
    let remainingShuffles: Int?
    let totalAnalysesCount: Int?
    let subscriptionStatus: String?
    let subscriptionEndsAt: String?
    let cancelAtPeriodEnd: Bool?
    let createdAt: String?
    let isNewUser: Bool?
}

struct PlanLimitsData: Codable {
    let maxPhotos: Int
    let dailyLimit: Int
    let features: [String]?
}

// MARK: - Analysis Models
struct AnalyzeRequest: Codable {
    let images: [ImageData]
    let selectTop: Int?
    let title: String?
    let mode: String?
    let needsMusic: Bool?
    let musicStyle: String?
    let musicText: String?
    let language: String?
    let clientSessionId: String?

    // ✅ Shuffle support
    let shuffleSeed: Int?
    let excludeOriginalIndexes: [Int]?
    let isShuffle: Bool?
}

struct AnalysisProgressData: Codable {
    let sessionId: String
    let status: String
    let progressStage: String?
    let progressPercent: Double?
    let progressUpdatedAt: String?
}

struct ImageData: Codable {
    let base64: String
    let mimeType: String?
}

struct AnalyzeResponse: Codable {
    let sessionId: String
    let totalImagesAnalyzed: Int
    let imagesSelected: Int
    let selectedImages: [SelectedImageData]
    let allScores: [ImageScoreData]?
    let vibe: VibeData
    // Single caption field (new format)
    let caption: String?
    let hashtags: [String]?
    // Legacy: captions object (backward compat)
    let captions: CaptionsData?
    let carouselOrder: CarouselOrderData?
    let songs: [SongData]
    // ✅ Variation captions (optional)
    let captionSets: CaptionSetsData?
    let processingTimeMs: Int
    let remainingAnalyses: Int
    let remainingShuffles: Int?
    
    // ============================================
    // FIX #2: 3 distinct image sets for variety
    // ============================================
    let imageSets: ImageSetsData?
    let songSets: SongSetsData?
    
    // Get the best caption (prefer new single field)
    var bestCaption: String? {
        return caption ?? captions?.bestCaption
    }
}

// 3 distinct image selection sets for variety
struct ImageSetsData: Codable {
    let perfectMatch: [ImageSetItem]?
    let creativeMix: [ImageSetItem]?
    let storySequence: [ImageSetItem]?
}

// Caption sets per variation
struct CaptionSetsData: Codable {
    let perfectMatch: String?
    let creativeMix: String?
    let storySequence: String?
}

struct ImageSetItem: Codable {
    let originalIndex: Int
    let score: Int
    let tags: [String]?
    let reasoning: String?
}

struct SongSetsData: Codable {
    let perfectMatch: [SongData]?
    let creativeMix: [SongData]?
    let storySequence: [SongData]?
}

struct SelectedImageData: Codable {
    let originalIndex: Int
    let score: Int
    let carouselPosition: Int
    let tags: [String]?
    let analysis: ImageAnalysisData?
    let reasoning: String?
    let imageData: String? // Base64 - only when fetching full session
}

struct ImageScoreData: Codable {
    let originalIndex: Int
    let score: Int
    let selected: Bool?
}

struct ImageAnalysisData: Codable {
    let lighting: Int?
    let composition: Int?
    let socialAppeal: Int?
    let colorHarmony: Int?
    let subjectClarity: Int?
}

struct VibeData: Codable {
    let primary: String?
    let secondary: String?
    let keywords: [String]?
    let colorPalette: [String]?
}

// Single caption field (not short/medium/long)
struct CaptionsData: Codable {
    let caption: String?
    let hashtags: [String]?
    
    // Backward compatibility: still decode short/medium/long if present
    let short: String?
    let medium: String?
    let long: String?
    
    // Get the best available caption
    var bestCaption: String? {
        return caption ?? short ?? medium ?? long
    }
}

struct CarouselOrderData: Codable {
    let suggestedOrder: [Int]?
    let orderingRationale: String?
    
    // Handle both "order" and "suggestedOrder" from backend
    enum CodingKeys: String, CodingKey {
        case suggestedOrder
        case order
        case orderingRationale
        case rationale
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        suggestedOrder = try container.decodeIfPresent([Int].self, forKey: .suggestedOrder) 
            ?? container.decodeIfPresent([Int].self, forKey: .order)
        orderingRationale = try container.decodeIfPresent(String.self, forKey: .orderingRationale)
            ?? container.decodeIfPresent(String.self, forKey: .rationale)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(suggestedOrder, forKey: .suggestedOrder)
        try container.encodeIfPresent(orderingRationale, forKey: .orderingRationale)
    }
}

struct SongData: Codable {
    let name: String
    let artist: String
    let albumArt: String?
    let previewUrl: String?
    let matchReason: String?
    let durationMs: Int?

    // iTunes fields
    let trackId: String?
    let externalUrl: String?

    // Legacy Spotify fields (backward-compat)
    let spotifyId: String?
    let spotifyUrl: String?

    enum CodingKeys: String, CodingKey {
        case name, artist, albumArt, previewUrl, matchReason, durationMs
        case trackId, externalUrl
        case spotifyId, spotifyUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        artist = try c.decode(String.self, forKey: .artist)
        albumArt = try c.decodeIfPresent(String.self, forKey: .albumArt)
        previewUrl = try c.decodeIfPresent(String.self, forKey: .previewUrl)
        matchReason = try c.decodeIfPresent(String.self, forKey: .matchReason)
        durationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs)
        externalUrl = try c.decodeIfPresent(String.self, forKey: .externalUrl)
        spotifyUrl = try c.decodeIfPresent(String.self, forKey: .spotifyUrl)

        // trackId may arrive as String or Int from iTunes
        if let strId = try? c.decode(String.self, forKey: .trackId) {
            trackId = strId
        } else if let intId = try? c.decode(Int.self, forKey: .trackId) {
            trackId = String(intId)
        } else {
            trackId = nil
        }
        spotifyId = try c.decodeIfPresent(String.self, forKey: .spotifyId)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(artist, forKey: .artist)
        try c.encodeIfPresent(albumArt, forKey: .albumArt)
        try c.encodeIfPresent(previewUrl, forKey: .previewUrl)
        try c.encodeIfPresent(matchReason, forKey: .matchReason)
        try c.encodeIfPresent(durationMs, forKey: .durationMs)
        try c.encodeIfPresent(trackId, forKey: .trackId)
        try c.encodeIfPresent(externalUrl, forKey: .externalUrl)
        try c.encodeIfPresent(spotifyId, forKey: .spotifyId)
        try c.encodeIfPresent(spotifyUrl, forKey: .spotifyUrl)
    }
}

// MARK: - Session Models
struct SessionSummary: Codable {
    let id: String
    let title: String?
    let status: String
    let totalImagesUploaded: Int
    let imagesSelected: Int?
    let vibe: VibeData?
    let averageScore: Int?
    let songCount: Int?
    let isFavorite: Bool?
    let createdAt: String
}

struct SessionsResponse: Codable {
    let sessions: [SessionSummary]
    let pagination: PaginationData
}

struct PaginationData: Codable {
    let page: Int
    let limit: Int
    let total: Int
    let pages: Int
}

struct FullSessionData: Codable {
    let _id: String
    let userId: String
    let title: String?
    let status: String
    let totalImagesUploaded: Int
    let imagesSelected: Int?
    let selectedImages: [SelectedImageData]?
    let vibe: VibeData?
    let captions: CaptionsData?
    let songs: [SongData]?
    let carouselOrder: CarouselOrderData?
    let isFavorite: Bool?
    let createdAt: String
}

// MARK: - Subscription Models
struct PlanInfo: Codable {
    let id: String
    let name: String
    let price: Double?
    let monthlyPrice: Double?
    let yearlyPrice: Double?
    let features: [String]
    let limits: PlanLimitsData
}

struct PlansResponse: Codable {
    let plans: [PlanInfo]
}

struct CheckoutRequest: Codable {
    let plan: String
    let interval: String
    let successUrl: String?
    let cancelUrl: String?
    let replaceExisting: Bool?
}

struct CheckoutResponse: Codable {
    let sessionId: String
    let url: String
}

struct SubscriptionStatusResponse: Codable {
    let plan: String
    let subscriptionStatus: String?
    let subscriptionEndsAt: String?
    let stripeDetails: StripeDetailsData?
    let limits: PlanLimitsData
}

struct StripeDetailsData: Codable {
    let status: String?
    let currentPeriodStart: String?
    let currentPeriodEnd: String?
    let cancelAtPeriodEnd: Bool?
}

// MARK: - Error Response
struct APIErrorResponse: Codable {
    let success: Bool
    let error: String
    let code: String?
    let details: String?
}

// MARK: - Conversion Extensions
extension SongData {
    func toSong() -> Song {
        return Song(
            title: name,
            artist: artist,
            trackId: trackId ?? spotifyId,
            albumArt: albumArt,
            previewUrl: previewUrl,
            externalUrl: externalUrl ?? spotifyUrl,
            matchReason: matchReason,
            spotifyId: spotifyId,
            spotifyUrl: spotifyUrl
        )
    }
}

extension VibeData {
    func toVibeCategory() -> VibeCategory {
        guard let primary = primary?.lowercased() else { return .custom }
        
        switch primary {
        case let p where p.contains("summer") || p.contains("yaz"): return .summer
        case let p where p.contains("winter") || p.contains("kış"): return .winter
        case let p where p.contains("nature") || p.contains("doğa"): return .nature
        case let p where p.contains("party") || p.contains("parti"): return .party
        case let p where p.contains("academic") || p.contains("akademik"): return .darkAcademia
        case let p where p.contains("minimal"): return .minimalist
        default: return .custom
        }
    }
}
