import Foundation
import UIKit

// MARK: - API Error Types
enum APIError: LocalizedError {
    case invalidURL
    case noData
    case decodingError(Error)
    case serverError(String, String?)
    case networkError(Error)
    case unauthorized
    case limitExceeded(String)
    case unknown
    
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL"
        case .noData: return "No data received"
        case .decodingError(let error): return "Decoding error: \(error.localizedDescription)"
        case .serverError(let message, _): return message
        case .networkError(let error): return error.localizedDescription
        case .unauthorized: return "Session expired. Please login again."
        case .limitExceeded(let message): return message
        case .unknown: return "An unknown error occurred"
        }
    }
    
    var code: String? {
        switch self {
        case .serverError(_, let code): return code
        default: return nil
        }
    }
}

// MARK: - API Service
class APIService: ObservableObject {
    static let shared = APIService()
    
    @Published var isLoading = false
    @Published var currentProgress: String = ""
    
    private let session: URLSession
    private var authToken: String? {
        get { UserDefaults.standard.string(forKey: KeychainKeys.authToken) }
        set { UserDefaults.standard.set(newValue, forKey: KeychainKeys.authToken) }
    }
    
    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIConfig.requestTimeout
        config.timeoutIntervalForResource = APIConfig.uploadTimeout
        self.session = URLSession(configuration: config)
    }
    
    // MARK: - Token Management
    func setAuthToken(_ token: String) {
        self.authToken = token
    }
    
    func clearAuthToken() {
        self.authToken = nil
    }
    
    var isAuthenticated: Bool {
        return authToken != nil
    }
    
    // MARK: - Base Request Builder
    private func buildRequest(
        endpoint: String,
        method: String = "GET",
        body: Data? = nil,
        contentType: String = "application/json"
    ) throws -> URLRequest {
        guard let url = URL(string: APIConfig.baseURL + endpoint) else {
            throw APIError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        
        if let token = authToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        
        if let body = body {
            request.httpBody = body
        }
        
        return request
    }
    
    // MARK: - Generic Request Handler
    private func performRequest<T: Codable>(_ request: URLRequest) async throws -> T {
        do {
            let (data, response) = try await session.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.unknown
            }
            
            // Debug logging
            #if DEBUG
            print("[API] \(request.httpMethod ?? "GET") \(request.url?.path ?? "") -> \(httpResponse.statusCode)")
            if let responseString = String(data: data, encoding: .utf8) {
                print("[API] Response: \(responseString.prefix(500))")
            }
            #endif
            
            // Handle HTTP errors
            switch httpResponse.statusCode {
            case 200...299:
                break // Success
            case 401:
                clearAuthToken()
                throw APIError.unauthorized
            case 400:
                if let errorResponse = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
                    if errorResponse.code == "LIMIT_EXCEEDED" {
                        throw APIError.limitExceeded(errorResponse.error)
                    }
                    throw APIError.serverError(errorResponse.error, errorResponse.code)
                }
                throw APIError.serverError("Bad request", nil)
            case 429:
                if let errorResponse = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
                    throw APIError.limitExceeded(errorResponse.error)
                }
                throw APIError.limitExceeded("Rate limit exceeded")
            default:
                if let errorResponse = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
                    throw APIError.serverError(errorResponse.error, errorResponse.code)
                }
                throw APIError.serverError("Server error: \(httpResponse.statusCode)", nil)
            }
            
            // Decode response
            do {
                let decoded = try JSONDecoder().decode(T.self, from: data)
                return decoded
            } catch {
                print("[API] Decoding error: \(error)")
                throw APIError.decodingError(error)
            }
            
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.networkError(error)
        }
    }
    
    // MARK: - ==================== AUTH ENDPOINTS ====================
    
    /// Social login (Apple/Google)
    func socialLogin(
        provider: String,
        token: String?,
        email: String,
        socialId: String,
        displayName: String? = nil,
        profileImageUrl: String? = nil
    ) async throws -> AuthResponse {
        let body = AuthLoginRequest(
            provider: provider,
            token: token,
            email: email,
            displayName: displayName,
            socialId: socialId,
            profileImageUrl: profileImageUrl
        )
        
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.socialLogin,
            method: "POST",
            body: try JSONEncoder().encode(body)
        )
        
        let response: APIResponse<AuthResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Login failed", response.code)
        }
        
        // Save token
        setAuthToken(data.token)
        
        return data
    }
    
    /// Email/password login
    func login(email: String, password: String) async throws -> AuthResponse {
        let body = EmailLoginRequest(email: email, password: password)
        
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.login,
            method: "POST",
            body: try JSONEncoder().encode(body)
        )
        
        let response: APIResponse<AuthResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Login failed", response.code)
        }
        
        setAuthToken(data.token)
        return data
    }
    
    /// Register new account
    func register(email: String, password: String, displayName: String? = nil) async throws -> AuthResponse {
        let body = RegisterRequest(email: email, password: password, displayName: displayName)
        
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.register,
            method: "POST",
            body: try JSONEncoder().encode(body)
        )
        
        let response: APIResponse<AuthResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Registration failed", response.code)
        }
        
        setAuthToken(data.token)
        return data
    }
    
    /// Get current user profile
    func getCurrentUser() async throws -> UserData {
        let request = try buildRequest(endpoint: APIConfig.Endpoints.me)
        let response: APIResponse<UserData> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to get profile", response.code)
        }
        
        return data
    }
    
    /// Refresh auth token
    func refreshToken() async throws -> String {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.refresh,
            method: "POST"
        )
        
        struct RefreshResponse: Codable { let token: String }
        let response: APIResponse<RefreshResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to refresh token", response.code)
        }
        
        setAuthToken(data.token)
        return data.token
    }

    /// Update profile details (name/phone)
    func updateProfile(displayName: String?, firstName: String?, lastName: String?, areaCode: String?, phone: String?) async throws -> UserData {
        struct UpdateProfileRequest: Codable {
            let displayName: String?
            let firstName: String?
            let lastName: String?
            let areaCode: String?
            let phone: String?
        }

        let body = UpdateProfileRequest(displayName: displayName, firstName: firstName, lastName: lastName, areaCode: areaCode, phone: phone)

        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.me,
            method: "PUT",
            body: try JSONEncoder().encode(body)
        )

        let response: APIResponse<UserData> = try await performRequest(request)

        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to update profile", response.code)
        }

        return data
    }
    
    /// Logout
    func logout() {
        clearAuthToken()
    }
    
    // MARK: - ==================== ANALYSIS ENDPOINTS ====================
    
    /// Analyze images - Main endpoint
    func analyzeImages(
        images: [Data],
        selectTop: Int? = nil,
        title: String? = nil,
        mode: String? = nil,
        needsMusic: Bool? = nil,
        musicStyle: String? = nil,
        musicText: String? = nil,
        language: String? = nil,
        clientSessionId: String? = nil,
        shuffleSeed: Int? = nil,
        excludeOriginalIndexes: [Int]? = nil,
        isShuffle: Bool = false,
        onProgress: ((String) -> Void)? = nil
    ) async throws -> AnalyzeResponse {
        await MainActor.run {
            isLoading = true
            currentProgress = "Preparing images..."
        }

        do {
            onProgress?("Encoding images...")
            
            // Convert images to base64
            let imageDataArray: [ImageData] = images.enumerated().map { index, data in
                onProgress?("Processing image \(index + 1)/\(images.count)...")
                return ImageData(
                    base64: data.base64EncodedString(),
                    mimeType: "image/jpeg"
                )
            }
            
            onProgress?("Uploading to server...")
            
            let body = AnalyzeRequest(
                images: imageDataArray,
                selectTop: selectTop,
                title: title,
                mode: mode,
                needsMusic: needsMusic,
                musicStyle: musicStyle,
                musicText: musicText,
                language: language,
                clientSessionId: clientSessionId,
                shuffleSeed: shuffleSeed,
                excludeOriginalIndexes: excludeOriginalIndexes,
                isShuffle: isShuffle
            )
            
            let request = try buildRequest(
                endpoint: APIConfig.Endpoints.analyze,
                method: "POST",
                body: try JSONEncoder().encode(body)
            )
            
            onProgress?("AI is analyzing...")
            
            let response: APIResponse<AnalyzeResponse> = try await performRequest(request)
            
            guard let data = response.data else {
                throw APIError.serverError(response.error ?? "Analysis failed", response.code)
            }
            
            onProgress?("Complete!")

            await MainActor.run {
                isLoading = false
                currentProgress = ""
            }

            return data
        } catch {
            await MainActor.run {
                isLoading = false
                currentProgress = ""
            }
            throw error
        }
    }

    /// Poll analysis progress by clientSessionId
    func getAnalysisProgress(clientSessionId: String) async throws -> AnalysisProgressData {
        let request = try buildRequest(endpoint: APIConfig.Endpoints.progress(clientSessionId: clientSessionId))
        let response: APIResponse<AnalysisProgressData> = try await performRequest(request)
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to fetch progress", response.code)
        }
        return data
    }
    
    /// Get user's analysis sessions
    func getSessions(page: Int = 1, limit: Int = 10) async throws -> SessionsResponse {
        let request = try buildRequest(
            endpoint: "\(APIConfig.Endpoints.sessions)?page=\(page)&limit=\(limit)"
        )
        
        let response: APIResponse<SessionsResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to fetch sessions", response.code)
        }
        
        return data
    }
    
    /// Get specific session with full data
    func getSession(id: String) async throws -> FullSessionData {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.session(id: id)
        )
        
        let response: APIResponse<FullSessionData> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to fetch session", response.code)
        }
        
        return data
    }
    
    /// Delete session
    func deleteSession(id: String) async throws {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.session(id: id),
            method: "DELETE"
        )
        
        struct DeleteResponse: Codable { let message: String? }
        let _: APIResponse<DeleteResponse> = try await performRequest(request)
    }
    
    /// Toggle favorite
    func toggleFavorite(sessionId: String) async throws -> Bool {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.favorite(id: sessionId),
            method: "PUT"
        )
        
        struct FavoriteResponse: Codable { let isFavorite: Bool }
        let response: APIResponse<FavoriteResponse> = try await performRequest(request)
        
        return response.data?.isFavorite ?? false
    }
    
    /// Get shared session (public)
    func getSharedSession(shareLink: String) async throws -> FullSessionData {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.shared(link: shareLink)
        )
        
        let response: APIResponse<FullSessionData> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Session not found", response.code)
        }
        
        return data
    }
    
    // MARK: - ==================== SUBSCRIPTION ENDPOINTS ====================
    
    /// Get available plans
    func getPlans() async throws -> [PlanInfo] {
        let request = try buildRequest(endpoint: APIConfig.Endpoints.plans)
        let response: APIResponse<PlansResponse> = try await performRequest(request)
        
        return response.data?.plans ?? []
    }
    
    /// Create checkout session
    func createCheckout(plan: String, interval: String, replaceExisting: Bool = false) async throws -> CheckoutResponse {
        // Stripe requires https URLs for redirects (except localhost). Only send explicit return URLs when valid.
        func isStripeAllowedReturnBase(_ base: String) -> Bool {
            let lower = base.lowercased()
            return lower.hasPrefix("https://") || lower.hasPrefix("http://localhost") || lower.hasPrefix("http://127.0.0.1")
        }

        let successUrl: String? = isStripeAllowedReturnBase(APIConfig.baseURL)
            ? "\(APIConfig.baseURL)/subscription/success?session_id={CHECKOUT_SESSION_ID}"
            : nil
        let cancelUrl: String? = isStripeAllowedReturnBase(APIConfig.baseURL)
            ? "\(APIConfig.baseURL)/subscription/cancel"
            : nil

        let body = CheckoutRequest(
            plan: plan,
            interval: interval,
            successUrl: successUrl,
            cancelUrl: cancelUrl,
            replaceExisting: replaceExisting
        )
        
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.checkout,
            method: "POST",
            body: try JSONEncoder().encode(body)
        )
        
        let response: APIResponse<CheckoutResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Checkout failed", response.code)
        }
        
        return data
    }
    
    /// Get subscription status
    func getSubscriptionStatus() async throws -> SubscriptionStatusResponse {
        let request = try buildRequest(endpoint: APIConfig.Endpoints.subscriptionStatus)
        let response: APIResponse<SubscriptionStatusResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to get status", response.code)
        }
        
        return data
    }

    /// Verify Stripe checkout session after success redirect (upgrades user immediately)
    func verifySubscriptionCheckout(sessionId: String) async throws {
        let encoded = sessionId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? sessionId
        let request = try buildRequest(endpoint: "\(APIConfig.Endpoints.subscriptionSuccessVerify)?session_id=\(encoded)")

        struct VerifyResponse: Codable { let sessionId: String?; let subscriptionId: String?; let plan: String? }
        let response: APIResponse<VerifyResponse> = try await performRequest(request)

        if response.success == false {
            throw APIError.serverError(response.error ?? "Failed to verify purchase", response.code)
        }
    }
    
    /// Get customer portal URL
    func getPortalURL() async throws -> String {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.portal,
            method: "POST"
        )
        
        struct PortalResponse: Codable { let url: String }
        let response: APIResponse<PortalResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to get portal", response.code)
        }
        
        return data.url
    }
    
    /// Cancel subscription
    func cancelSubscription() async throws -> Date {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.cancel,
            method: "POST"
        )
        
        struct CancelResponse: Codable { let endsAt: String }
        let response: APIResponse<CancelResponse> = try await performRequest(request)
        
        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to cancel", response.code)
        }
        
        // Parse date
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: data.endsAt) ?? Date()
    }

    
    /// Resume subscription renewal (turn off cancel at period end)
    func resumeSubscription() async throws -> Date {
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.resume,
            method: "POST"
        )

        struct ResumeResponse: Codable { let endsAt: String }
        let response: APIResponse<ResumeResponse> = try await performRequest(request)

        guard let data = response.data else {
            throw APIError.serverError(response.error ?? "Failed to resume", response.code)
        }

        let formatter = ISO8601DateFormatter()
        return formatter.date(from: data.endsAt) ?? Date()
    }
    
    /// Restore purchase (for mobile apps)
    func restorePurchase(platform: String, receipt: String?) async throws -> (plan: String, expiresAt: Date)? {
        struct RestoreRequest: Codable {
            let platform: String
            let receipt: String?
        }
        
        struct RestoreResponse: Codable {
            let plan: String?
            let expiresAt: String?
        }
        
        let body = RestoreRequest(platform: platform, receipt: receipt)
        
        let request = try buildRequest(
            endpoint: APIConfig.Endpoints.restorePurchase,
            method: "POST",
            body: try JSONEncoder().encode(body)
        )
        
        let response: APIResponse<RestoreResponse> = try await performRequest(request)
        
        guard let data = response.data, let plan = data.plan, let expiresAtStr = data.expiresAt else {
            return nil
        }
        
        let formatter = ISO8601DateFormatter()
        let expiresAt = formatter.date(from: expiresAtStr) ?? Date()
        
        return (plan, expiresAt)
    }
}

// MARK: - Image Compression Helper
extension APIService {
    /// Compress image data for upload
    static func compressImage(_ data: Data, maxSizeKB: Int = 500) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        
        var compression: CGFloat = 0.8
        var compressedData = image.jpegData(compressionQuality: compression)
        
        // Reduce quality until under max size
        while let data = compressedData, data.count > maxSizeKB * 1024, compression > 0.1 {
            compression -= 0.1
            compressedData = image.jpegData(compressionQuality: compression)
        }
        
        return compressedData
    }
    
    /// Resize and compress image
    static func prepareImageForUpload(_ data: Data, maxDimension: CGFloat = 1024) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        
        let size = image.size
        var newSize = size
        
        // Calculate new size maintaining aspect ratio
        if size.width > maxDimension || size.height > maxDimension {
            let ratio = min(maxDimension / size.width, maxDimension / size.height)
            newSize = CGSize(width: size.width * ratio, height: size.height * ratio)
        }
        
        // Resize
        UIGraphicsBeginImageContextWithOptions(newSize, false, 1.0)
        image.draw(in: CGRect(origin: .zero, size: newSize))
        let resizedImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        
        // Compress
        return resizedImage?.jpegData(compressionQuality: 0.8)
    }
}
