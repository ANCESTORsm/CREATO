import Foundation

/// API Configuration for CREATO Backend
struct APIConfig {
    // MARK: - Base URL
    /// Change this to your production URL when deploying
    #if DEBUG
    static let baseURL = "http://172.20.10.3:3000"
    #else
    static let baseURL = "https://api.creato.app" // Replace with your production URL
    #endif
    
    // MARK: - Endpoints
    struct Endpoints {
        // Auth
        static let socialLogin = "/api/auth/social-login"
        static let register = "/api/auth/register"
        static let login = "/api/auth/login"
        static let me = "/api/auth/me"
        static let refresh = "/api/auth/refresh"
        
        // Analysis
        static let analyze = "/api/analyze"
        static let analyzeUpload = "/api/analyze/upload"
        static let sessions = "/api/analyze/sessions"
        static func progress(clientSessionId: String) -> String { "/api/analyze/sessions/client/\(clientSessionId)" }
        static func session(id: String) -> String { "/api/analyze/sessions/\(id)" }
        static func favorite(id: String) -> String { "/api/analyze/sessions/\(id)/favorite" }
        static func shared(link: String) -> String { "/api/analyze/shared/\(link)" }
        
        // Subscription
        static let plans = "/api/subscription/plans"
        static let checkout = "/api/subscription/checkout"
        static let subscriptionStatus = "/api/subscription/status"
        static let subscriptionSuccessVerify = "/api/subscription/success"
        static let portal = "/api/subscription/portal"
        static let cancel = "/api/subscription/cancel"
        static let resume = "/api/subscription/resume"
        static let restorePurchase = "/api/subscription/restore-purchase"
    }
    
    // MARK: - Timeouts
    static let requestTimeout: TimeInterval = 900 // 15 minutes for heavy (50-photo) processing
    static let uploadTimeout: TimeInterval = 1800 // 30 minutes for large uploads + processing
    
    // MARK: - Retry Configuration
    static let maxRetries = 3
    static let retryDelay: TimeInterval = 1.0
}

/// Keychain keys for secure storage
struct KeychainKeys {
    static let authToken = "com.creato.authToken"
    static let refreshToken = "com.creato.refreshToken"
    static let userId = "com.creato.userId"
}
