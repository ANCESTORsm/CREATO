import SwiftUI
import UIKit
import Combine

// MARK: - KULLANICI YÖNETİCİSİ (BACKEND INTEGRATED)
@MainActor
class UserManager: ObservableObject {

    // AppStorage değişimlerini UI'a zorla yansıtmak için willSet -> objectWillChange
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false {
        willSet { objectWillChange.send() }
    }
    @AppStorage("hasAcceptedLegal") var hasAcceptedLegal: Bool = false {
        willSet { objectWillChange.send() }
    }
    @AppStorage("hasEnteredDetails") var hasEnteredDetails: Bool = false {
        willSet { objectWillChange.send() }
    }
    @AppStorage("hasSeenOnboardingPaywall") var hasSeenOnboardingPaywall: Bool = false {
        willSet { objectWillChange.send() }
    }

    @AppStorage("registeredEmail") var registeredEmail: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("registeredPassword") var registeredPassword: String = "" {
        willSet { objectWillChange.send() }
    }

    @AppStorage("userEmail") var userEmail: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("userName") var name: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("userSurname") var surname: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("userAreaCode") var areaCode: String = "+90" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("userPhone") var phone: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("userPhoneMinDigits") var phoneMinDigits: Int = 10 {
        willSet { objectWillChange.send() }
    }

    @AppStorage("userPlan") var userPlan: SubscriptionPlan = .free {
        willSet { objectWillChange.send() }
    }

    @AppStorage("dailyUsageCount") var dailyUsageCount: Int = 0 {
        willSet { objectWillChange.send() }
    }
    @AppStorage("lastUsageDate") var lastUsageDate: Double = Date().timeIntervalSince1970 {
        willSet { objectWillChange.send() }
    }

    // Backend integration
    @AppStorage("userId") var userId: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("remainingAnalyses") var remainingAnalyses: Int = 3 {
        willSet { objectWillChange.send() }
    }
    @AppStorage("dailyLimit") var dailyLimit: Int = 3 {
        willSet { objectWillChange.send() }
    }
    @AppStorage("maxPhotosAllowed") var maxPhotosAllowed: Int = 10 {
        willSet { objectWillChange.send() }
    }
    @AppStorage("remainingShuffles") var remainingShuffles: Int = 0 {
        willSet { objectWillChange.send() }
    }
    @AppStorage("subscriptionStatus") var subscriptionStatus: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("subscriptionEndsAt") var subscriptionEndsAt: String = "" {
        willSet { objectWillChange.send() }
    }
    @AppStorage("cancelAtPeriodEnd") var cancelAtPeriodEnd: Bool = false {
        willSet { objectWillChange.send() }
    }

    @Published var isAuthenticating: Bool = false
    @Published var authError: String?
    @Published var showPaymentSuccess: Bool = false
    @Published var subscriptionResultKind: SubscriptionResultKind = .paymentSuccess
    @Published var subscriptionResultEndsAt: Date? = nil

    enum SubscriptionResultKind {
        case paymentSuccess
        case cancellationScheduled
    }

    private let api = APIService.shared

    // MARK: - Daily Limit Check
    func checkDailyLimit() -> Bool {
        // Use server-provided remaining analyses
        if remainingAnalyses > 0 { return true }

        // Fallback to local check
        let now = Date().timeIntervalSince1970
        let twentyFourHours: Double = 86400
        if (now - lastUsageDate) > twentyFourHours {
            dailyUsageCount = 0
            return true
        }
        return dailyUsageCount < userPlan.dailyUsageLimit
    }

    func incrementUsage() {
        // Decrement remaining analyses (server will track actual)
        if remainingAnalyses > 0 {
            remainingAnalyses -= 1
        }

        // Also track locally as backup
        let now = Date().timeIntervalSince1970
        let twentyFourHours: Double = 86400
        if (now - lastUsageDate) > twentyFourHours {
            dailyUsageCount = 1
            lastUsageDate = now
        } else {
            dailyUsageCount += 1
        }
    }

    // MARK: - Backend Registration
    func registerUser(email: String, pass: String) {
        self.registeredEmail = email
        self.registeredPassword = pass
        self.userEmail = email

        Task { _ = await registerWithBackend(email: email, password: pass) }
    }

    func registerWithBackend(email: String, password: String, displayName: String? = nil) async -> Bool {
        isAuthenticating = true
        authError = nil
        defer { isAuthenticating = false }

        do {
            let response = try await api.register(email: email, password: password, displayName: displayName)
            updateFromAuthResponse(response)
            // Registration sonrası isLoggedIn’i burada zorlamıyoruz.
            // Akışı ContentView/onboarding yönetsin.
            return true
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    // MARK: - Backend Login
    func attemptLogin(email: String, pass: String) -> Bool {
        Task { _ = await loginWithBackend(email: email, password: pass) }

        // Eski local fallback (senin projede vardı). İstersen kaldırabilirsin.
        if email == registeredEmail && pass == registeredPassword && !email.isEmpty {
            self.userEmail = email
            self.isLoggedIn = true
            return true
        }
        return false
    }

    func loginWithBackend(email: String, password: String) async -> Bool {
        isAuthenticating = true
        authError = nil
        defer { isAuthenticating = false }

        do {
            let response = try await api.login(email: email, password: password)
            updateFromAuthResponse(response)

            // ✅ Login başarılı -> logged in
            self.isLoggedIn = true

            // ❗️ÖNEMLİ: Eskiden burada tüm onboarding flag’leri true yapılıyordu.
            // Bu, profil ekranının bazen atlanmasına sebep oluyordu.
            // Artık koşullu:
            updateProfileCompletionFlag()

            // Legal & Paywall durumunu istersen server’dan belirleyebilirsin.
            // Şimdilik login olan kullanıcılar için genelde true tutuluyor:
            self.hasAcceptedLegal = true
            self.hasSeenOnboardingPaywall = true

            return true
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    // MARK: - Social Login (fallback/local)
    func socialLogin(email: String) {
        self.userEmail = email
        self.isLoggedIn = true
    }

    func socialLoginWithBackend(provider: String, token: String?, email: String, socialId: String, displayName: String? = nil) async -> Bool {
        isAuthenticating = true
        authError = nil
        defer { isAuthenticating = false }

        do {
            let response = try await api.socialLogin(
                provider: provider,
                token: token,
                email: email,
                socialId: socialId,
                displayName: displayName
            )
            updateFromAuthResponse(response)
            self.isLoggedIn = true
            return true
        } catch {
            authError = error.localizedDescription

            // Fallback
            self.userEmail = email
            self.isLoggedIn = true
            return true
        }
    }

    // MARK: - Update from Auth Response
    private func updateFromAuthResponse(_ response: AuthResponse) {
        self.userId = response.user.id
        self.userEmail = response.user.email

        // Prefer explicit first/last; fallback to displayName
        if let fn = response.user.firstName, !fn.isEmpty {
            self.name = fn
        }
        if let ln = response.user.lastName, !ln.isEmpty {
            self.surname = ln
        }
        if let dn = response.user.displayName, !dn.isEmpty, self.name.isEmpty {
            self.name = dn
        }
        if let ac = response.user.areaCode, !ac.isEmpty {
            self.areaCode = ac
        }
        if let phone = response.user.phone, !phone.isEmpty {
            self.phone = phone
        }

        self.remainingAnalyses = response.user.remainingAnalyses
        self.dailyLimit = response.user.planLimits.dailyLimit
        self.remainingShuffles = response.user.remainingShuffles ?? 0
        self.maxPhotosAllowed = response.user.planLimits.maxPhotos
        self.subscriptionStatus = response.user.subscriptionStatus ?? ""
        self.subscriptionEndsAt = response.user.subscriptionEndsAt ?? ""
        self.cancelAtPeriodEnd = response.user.cancelAtPeriodEnd ?? false

        switch response.user.plan.lowercased() {
        case "pro": self.userPlan = .pro
        case "ultra": self.userPlan = .ultra
        default: self.userPlan = .free
        }

        updateProfileCompletionFlag()
    }

    private func updateProfileCompletionFlag() {
        let nameReady = !self.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let surnameReady = !self.surname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let phoneReady = !self.phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && self.phone.isValidPhone(minDigits: max(1, self.phoneMinDigits))
        self.hasEnteredDetails = nameReady && surnameReady && phoneReady
    }

    // MARK: - Refresh User Data
    func refreshUserData() async {
        guard api.isAuthenticated else { return }

        do {
            let userData = try await api.getCurrentUser()
            self.userId = userData.id
            self.userEmail = userData.email
            if let fn = userData.firstName, !fn.isEmpty { self.name = fn }
            if let ln = userData.lastName, !ln.isEmpty { self.surname = ln }
            if let dn = userData.displayName, !dn.isEmpty, self.name.isEmpty { self.name = dn }
            if let ac = userData.areaCode, !ac.isEmpty { self.areaCode = ac }
            if let phone = userData.phone, !phone.isEmpty { self.phone = phone }
            self.remainingAnalyses = userData.remainingAnalyses
            self.dailyLimit = userData.planLimits.dailyLimit
            self.remainingShuffles = userData.remainingShuffles ?? 0
            self.maxPhotosAllowed = userData.planLimits.maxPhotos
            self.subscriptionStatus = userData.subscriptionStatus ?? ""
            self.subscriptionEndsAt = userData.subscriptionEndsAt ?? ""
            self.cancelAtPeriodEnd = userData.cancelAtPeriodEnd ?? false

            switch userData.plan.lowercased() {
            case "pro": self.userPlan = .pro
            case "ultra": self.userPlan = .ultra
            default: self.userPlan = .free
            }
            updateProfileCompletionFlag()
        } catch {
            print("[UserManager] Failed to refresh user data: \(error)")
        }
    }

    func saveDetails(name: String, surname: String, areaCode: String, phone: String) async -> Bool {
        authError = nil
        do {
            let updatedUser = try await api.updateProfile(
                displayName: "\(name) \(surname)".trimmingCharacters(in: .whitespaces),
                firstName: name,
                lastName: surname,
                areaCode: areaCode,
                phone: phone
            )

            self.name = updatedUser.firstName ?? name
            self.surname = updatedUser.lastName ?? surname
            self.areaCode = updatedUser.areaCode ?? areaCode
            self.phone = updatedUser.phone ?? phone
            self.remainingShuffles = updatedUser.remainingShuffles ?? self.remainingShuffles

            updateProfileCompletionFlag()
            return true
        } catch {
            print("[UserManager] Failed to save profile: \(error)")
            authError = error.localizedDescription
            return false
        }
    }

    func completeOnboarding() { isLoggedIn = true }
    func setPaywallSeen() { hasSeenOnboardingPaywall = true }

    func upgradePlan(to plan: SubscriptionPlan) {
        if userPlan != plan { dailyUsageCount = 0 }
        userPlan = plan

        switch plan {
        case .free: maxPhotosAllowed = 10; remainingAnalyses = 3
        case .pro: maxPhotosAllowed = 30; remainingAnalyses = 50
        case .ultra: maxPhotosAllowed = 50; remainingAnalyses = 999
        }
    }

    // ============================================
    // LOGOUT: Kullanıcı değişimi için UI'ı anında güncelle
    // Saved içerikleri diskten silme -> user bazlı kalsın
    // ============================================
    func logout(savedManager: SavedManager? = nil) {
        print("[UserManager] 🔐 Logging out user: \(userEmail)")

        // önce UI state
        isLoggedIn = false

        // token vb. temizliği
        api.logout()

        // backend-specific
        userId = ""
        remainingAnalyses = 3
        dailyLimit = 3
        remainingShuffles = 0
        maxPhotosAllowed = 10
        userPlan = .free
        subscriptionStatus = ""
        subscriptionEndsAt = ""

        // profile verileri (istersen kalıcı da bırakabilirsin; şimdilik temiz)
        name = ""
        surname = ""
        phone = ""
        areaCode = "+90"
        userEmail = ""

        // onboarding flags (yeni user için reset)
        hasEnteredDetails = false
        hasAcceptedLegal = false
        hasSeenOnboardingPaywall = false

        // music account
        UserDefaults.standard.removeObject(forKey: "connectedMusicPlatform")

        // ✅ kritik: diskten silme, sadece ekrandan temizle + user namespace reset
        savedManager?.setActiveUser(nil)
        savedManager?.clearForLogout()

        print("[UserManager] ✅ Logout complete (UI updated immediately)")
    }
}

// MARK: - KAYIT YÖNETİCİSİ (USER-SCOPED PERSISTENCE)
@MainActor
class SavedManager: ObservableObject {
    @Published var savedSessions: [SavedSession] = []

    // aktif kullanıcı
    private var activeUserId: String = "guest"

    // legacy migrate
    private let legacyKey = "savedSessions_persistent_v3"

    private func storageURL(for userId: String) -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = appSupport.appendingPathComponent("CREATO", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            print("[SavedManager] ❌ Failed to create storage directory: \(error)")
        }
        return dir.appendingPathComponent("savedSessions_\(userId).json")
    }

    private func key(for userId: String) -> String {
        "savedSessions_persistent_v3_\(userId)"
    }

    init() {
        loadData()
    }

    func setActiveUser(_ userId: String?) {
        let cleaned = (userId?.isEmpty == false) ? userId! : "guest"
        activeUserId = cleaned
        loadData()
    }

    var totalSavedCount: Int { savedSessions.reduce(0) { $0 + $1.items.count } }

    // Logout’ta sadece RAM temizle (diskte kalsın ki aynı hesap geri gelince gözüksün)
    func clearForLogout() {
        print("[SavedManager] 🧹 Clearing in-memory saved sessions (disk preserved)")
        savedSessions.removeAll()
    }

    // Debug/isteğe bağlı: aktif kullanıcının disk datasını tamamen sil
    func wipeCurrentUserFromDisk() {
        print("[SavedManager] 🗑️ Wiping current user's saved sessions from disk")
        if let url = storageURL(for: activeUserId) {
            try? FileManager.default.removeItem(at: url)
        }
        UserDefaults.standard.removeObject(forKey: key(for: activeUserId))
        savedSessions.removeAll()
    }

    // ============================================
    // Fetch user sessions from backend on login
    // (Sadece log değil; UI’da göstermek istersen buraya set edebilirsin.)
    // ============================================
    @Published var remoteSessions: [SessionSummary] = []

    func fetchUserSessions() async {
        print("[SavedManager] 📥 Fetching user sessions from backend...")
        do {
            let response = try await APIService.shared.getSessions(page: 1, limit: 50)
            print("[SavedManager] ✅ Fetched \(response.sessions.count) sessions from server")
            remoteSessions = response.sessions
        } catch {
            print("[SavedManager] ❌ Failed to fetch sessions: \(error.localizedDescription)")
        }
    }

    func isSaved(optionID: UUID) -> Bool {
        savedSessions.contains { $0.items.contains { item in item.id == optionID } }
    }

    func toggleSave(option: CuratedOption, sessionID: UUID, type: PostType, defaultName: String, userPlan: SubscriptionPlan) -> Bool {
        if isSaved(optionID: option.id) {
            removeOption(id: option.id)
            return true
        } else {
            return save(option: option, sessionID: sessionID, type: type, defaultName: defaultName, userPlan: userPlan)
        }
    }

    private func save(option: CuratedOption, sessionID: UUID, type: PostType, defaultName: String, userPlan: SubscriptionPlan) -> Bool {
        if totalSavedCount >= userPlan.saveLimit { return false }

        if let index = savedSessions.firstIndex(where: { $0.id == sessionID }) {
            if !savedSessions[index].items.contains(where: { $0.id == option.id }) {
                savedSessions[index].items.append(option)
            }
        } else {
            let newSession = SavedSession(id: sessionID, name: defaultName, date: Date(), type: type, items: [option])
            savedSessions.insert(newSession, at: 0)
        }
        saveData()
        return true
    }

    private func removeOption(id: UUID) {
        for i in 0..<savedSessions.count {
            if let itemIndex = savedSessions[i].items.firstIndex(where: { $0.id == id }) {
                savedSessions[i].items.remove(at: itemIndex)
                if savedSessions[i].items.isEmpty {
                    savedSessions.remove(at: i)
                }
                break
            }
        }
        saveData()
    }

    func renameSession(id: UUID, newName: String) {
        if let index = savedSessions.firstIndex(where: { $0.id == id }) {
            savedSessions[index].name = newName
            saveData()
        }
    }

    func deleteSession(id: UUID) {
        savedSessions.removeAll { $0.id == id }
        saveData()
    }

    func deleteItem(sessionId: UUID, itemId: UUID) {
        guard let sessionIndex = savedSessions.firstIndex(where: { $0.id == sessionId }) else { return }
        savedSessions[sessionIndex].items.removeAll(where: { $0.id == itemId })
        if savedSessions[sessionIndex].items.isEmpty {
            savedSessions.remove(at: sessionIndex)
        }
        saveData()
    }

    // UserDefaults Kaydetme (user-scoped)
    private func saveData() {
        guard let url = storageURL(for: activeUserId) else { return }
        do {
            let encoded = try JSONEncoder().encode(savedSessions)
            try encoded.write(to: url, options: .atomic)
        } catch {
            print("[SavedManager] ❌ Failed to persist sessions: \(error)")
        }
    }

    // UserDefaults Yükleme (user-scoped + legacy migrate)
    private func loadData() {
        // 1) preferred: file-based storage in ApplicationSupport
        if let url = storageURL(for: activeUserId),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([SavedSession].self, from: data) {
            self.savedSessions = decoded
            return
        }

        // 2) legacy migrate once (UserDefaults)
        if let legacyData = UserDefaults.standard.data(forKey: key(for: activeUserId)),
           let legacyDecoded = try? JSONDecoder().decode([SavedSession].self, from: legacyData) {
            self.savedSessions = legacyDecoded
            saveData()
            UserDefaults.standard.removeObject(forKey: key(for: activeUserId))
            return
        }

        if let legacyData = UserDefaults.standard.data(forKey: legacyKey),
           let legacyDecoded = try? JSONDecoder().decode([SavedSession].self, from: legacyData) {
            self.savedSessions = legacyDecoded
            saveData()
            UserDefaults.standard.removeObject(forKey: legacyKey)
            return
        }

        self.savedSessions = []
    }
}

// MARK: - HAPTIC
class HapticManager {
    static let shared = HapticManager()
    func impact(style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }
    func notification(type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}

// MARK: - DİL YÖNETİCİSİ
class LocalizationManager: ObservableObject {
    @AppStorage("selectedLanguage") var language: Language = {
        let deviceLang = Locale.current.language.languageCode?.identifier ?? "en"
        return deviceLang == "tr" ? .turkish : .english
    }()
    enum Language: String, CaseIterable, Identifiable {
        case turkish = "tr", english = "en"
        var id: String { self.rawValue }
        var displayName: String { self == .turkish ? "Türkçe" : "English" }
    }
    func text(_ key: String) -> String { language == .turkish ? trStrings[key] ?? key : enStrings[key] ?? key }

    private let trStrings: [String: String] = [
        "app_title": "CREATO", "onboarding_subtitle": "Bugün ne yaratmak istiyorsun?",
        "post_type_title": "Post", "post_type_desc": "Akış için gönderi hazırla",
        "story_type_title": "Story", "story_type_desc": "Hikaye kurgusu oluştur",
        "music_match_type": "Müzik Eşleşmesi", "music_match_desc": "Vibe'ına uygun ritmi bul",
        "back": "Geri", "quantity_title_story": "Story Düzeni", "quantity_title_post": "Kaç Kare?",
        "quantity_subtitle": "Yapay zeka senin için havuzdan en iyi kareleri seçecek.",
        "photo_count": "Foto", "continue": "Devam Et", "pool_title": "Yaratıcı Havuz",
        "target": "Hedef:", "limit": "Limit:", "selection": "Seçim",
        "add_photos": "Fotoğraf Ekle", "photos_added": "Eklendi",
        "ai_will_select": "En iyiler otomatik seçilecek", "ai_music_only": "Müzik analizi yapılacak",
        "vibe_selection": "Vibe (Mod) Seçimi", "music_suggestion": "Müzik Önerisi",
        "music_style_selection": "Müzik Tarzı", "caption_suggestion": "Post Açıklaması",
        "caption_placeholder": "Yapay zeka açıklama yazacak...", "copy": "Kopyala", "copied": "Kopyalandı!",
        "start_curation": "Sihri Başlat ✨", "start_analysis": "Analiz Et 🎵",
        "processing_title": "İşleniyor...", "results_title": "Senin İçin Seçilenler",
        "results_subtitle": "alternatif hazır.", "music_match_subtitle": "Bu karelerin ruhuna en uygun 5 şarkı:",
        "new_curation": "Başa Dön", "regenerate": "Başka Alternatifler Göster",
        "alert_title": "Dikkat", "alert_message": "Hedeflediğin sayı için daha fazla fotoğraf ekle.",
        "ok": "Tamam", "vibe_summer": "Yaz ☀️", "vibe_winter": "Kış ❄️", "vibe_nature": "Doğa 🌳",
        "vibe_party": "Parti 🎉", "vibe_academic": "Akademik 📜", "vibe_minimal": "Minimalist ⚪",
        "vibe_custom": "Özel ✨", "enter_custom_vibe": "Vibe'ı yaz...", "enter_custom_music": "Müzik türü...",
        "msg_1": "Görseller taranıyor...", "msg_2": "Kompozisyon analizi...", "msg_3": "Ritim aranıyor...",
        "msg_4": "Apple Music taranıyor...", "msg_5": "Sonuçlar derleniyor...",
        "progress_created": "Oturum hazırlanıyor...",
        "progress_preprocessing": "Fotoğraflar optimize ediliyor...",
        "progress_ai_scoring": "AI fotoğrafları analiz ediyor...",
        "progress_spotify": "Müzikler bulunuyor...",
        "progress_finalizing": "Son dokunuşlar...",
        "progress_music_match_ai": "Fotoğraflara göre müzik analizi...",
        "progress_music_match_spotify": "Müzik önerileri getiriliyor...",
        "progress_completed": "Tamamlandı!",
        "progress_failed": "İşlem başarısız.",
        "title_perfect": "Mükemmel Uyum", "desc_perfect": "Görsel bütünlük yüksek.",
        "title_alt": "Alternatif Bakış", "desc_alt": "Farklı bir hikaye.",
        "title_bold": "Cesur Seçim", "desc_bold": "Kontrast ve duygu.",
        "reason_energetic": "Enerjik ve Canlı", "reason_chill": "Sakin ve Huzurlu",
        "reason_emotional": "Duygusal Derinlik", "reason_nostalgic": "Nostaljik Esinti",
        "reason_dark": "Karanlık ve Gizemli",
        "layout_vertical": "Altlı Üstlü", "layout_horizontal": "Yan Yana", "layout_grid": "Izgara",
        "story_layout_title": "Story Yerleşimi", "preview": "Önizleme", "settings": "Ayarlar",
        "theme": "Tema", "theme_system": "Sistem", "theme_light": "Aydınlık", "theme_dark": "Karanlık",
        "language": "Dil", "saved_empty": "Henüz bir şey yok.",
        "save_btn": "Kaydet", "saved_btn": "Kaydedildi", "rename": "Adlandır", "rename_placeholder": "Yeni isim...",
        "profile_title": "Profilim", "haptics": "Titreşim", "tap_to_edit_name": "İsim Girmek İçin Dokun",
        "edit_btn": "Düzenle", "done_btn": "Bitti",
        "login_title": "Yaratıcılığını Serbest Bırak", "login_subtitle": "Devam etmek için giriş yap.",
        "login_apple": "Apple ile Giriş Yap", "login_google": "Google ile Giriş Yap", "login_email": "E-posta ile Devam Et",
        "legal_accept": "Kullanım Koşullarını ve Gizlilik Politikasını kabul ediyorum.",
        "paywall_title": "Sınırları Kaldır", "paywall_subtitle": "CREATO Pro ile daha fazlasını üret.",
        "daily_limit_reached": "Günlük limitine ulaştın! (24s bekle veya yükselt)", "upgrade_btn": "Planını Yükselt",
        "lbl_name": "Ad", "lbl_surname": "Soyad", "lbl_phone": "Telefon Numarası", "lbl_email": "E-posta (Değiştirilemez)", "view_plans": "Planları Görüntüle",
        "details_title": "Profilini Tamamla", "details_save": "Bilgileri Kaydet",
        "shuffle_limit_reached": "Yenileme hakkın doldu! Daha fazlası için planını yükselt.", "save_limit_reached": "Kayıt limitine ulaştın! Eski kayıtları sil veya planını yükselt.",
        "signup_title": "Hesap Oluştur", "create_account": "Hesabın yok mu? Kayıt Ol", "lbl_email_input": "E-posta Adresi", "lbl_password": "Şifre",
        "signup_btn": "Devam Et", "logout_btn": "Çıkış Yap", "pass_rule": "Min 8 karakter, 1 büyük & 1 küçük harf.",
        "email_error": "Geçersiz e-posta formatı.", "phone_error": "Telefon numarası eksik veya hatalı.", "login_error_title": "Giriş Başarısız", "login_error_msg": "E-posta veya şifre hatalı.",
        "music_account": "Müzik Hesabı",
        "music_connect": "Bağla",
        "music_disconnect": "Bağlantıyı Kes",
        "music_connected": "Bağlı",
        "music_not_connected": "Bağlı değil",
        "music_style_auto": "Otomatik", "music_style_custom": "Özel",
        "feat_free_1": "Günde 3 Hak", "feat_free_2": "Max 10 Post / 5 Story", "feat_free_3": "Tekli Story Düzeni", "feat_free_4": "1 Shuffle Hakkı", "feat_free_5": "5 Kayıt Limiti",
        "feat_pro_1": "Günde 10 Hak", "feat_pro_2": "Max 30 Post / 10 Story", "feat_pro_3": "Tüm Story Düzenleri", "feat_pro_4": "3 Shuffle Hakkı", "feat_pro_5": "10 Kayıt Limiti",
        "feat_ultra_1": "Günde 20 Hak", "feat_ultra_2": "Max 50 Foto", "feat_ultra_3": "Tüm Özellikler", "feat_ultra_4": "5 Shuffle Hakkı", "feat_ultra_5": "20 Kayıt Limiti"
    ]

    private let enStrings: [String: String] = [
        "app_title": "CREATO", "onboarding_subtitle": "What do you want to create?",
        "post_type_title": "Post", "post_type_desc": "Prepare a feed post",
        "story_type_title": "Story", "story_type_desc": "Create a story layout",
        "music_match_type": "Music Match", "music_match_desc": "Find the rhythm",
        "back": "Back", "quantity_title_story": "Story Layout", "quantity_title_post": "How Many Frames?",
        "quantity_subtitle": "AI will select best shots.", "photo_count": "Photo(s)",
        "continue": "Continue", "pool_title": "Creative Pool", "target": "Target:", "limit": "Limit:",
        "selection": "Selection", "add_photos": "Add Photos", "photos_added": "Added",
        "ai_will_select": "Auto select best", "ai_music_only": "Music analysis",
        "vibe_selection": "Vibe Selection", "music_suggestion": "Music Suggestion",
        "music_style_selection": "Music Style", "caption_suggestion": "Post Caption",
        "caption_placeholder": "AI generated caption...", "copy": "Copy", "copied": "Copied!",
        "start_curation": "Start Magic ✨", "start_analysis": "Analyze 🎵",
        "processing_title": "Processing...", "results_title": "Curated for You",
        "results_subtitle": "ready.", "music_match_subtitle": "Top 5 songs:",
        "new_curation": "Start Over", "regenerate": "Shuffle",
        "alert_title": "Insufficient Photos", "alert_message": "Add more photos.",
        "ok": "OK", "vibe_summer": "Summer ☀️", "vibe_winter": "Winter ❄️", "vibe_nature": "Nature 🌳", "vibe_party": "Party 🎉", "vibe_academic": "Academic 📜", "vibe_minimal": "Minimalist ⚪", "vibe_custom": "Custom ✨", "enter_custom_vibe": "Type vibe...", "enter_custom_music": "Type genre...",
        "msg_1": "Scanning...", "msg_2": "Analyzing...", "msg_3": "Searching rhythms...", "msg_4": "Checking Apple Music...", "msg_5": "Compiling...",
        "progress_created": "Preparing session...",
        "progress_preprocessing": "Optimizing photos...",
        "progress_ai_scoring": "AI is analyzing photos...",
        "progress_spotify": "Finding music...",
        "progress_finalizing": "Finalizing...",
        "progress_music_match_ai": "Analyzing photos for music...",
        "progress_music_match_spotify": "Fetching music suggestions...",
        "progress_completed": "Complete!",
        "progress_failed": "Failed.",
        "title_perfect": "Perfect Match", "desc_perfect": "High consistency.",
        "title_alt": "Alternative", "desc_alt": "Different story.",
        "title_bold": "Bold Choice", "desc_bold": "High contrast.",
        "reason_energetic": "Energetic", "reason_chill": "Chill",
        "reason_emotional": "Emotional", "reason_nostalgic": "Nostalgic", "reason_dark": "Mysterious",
        "layout_vertical": "Vertical", "layout_horizontal": "Side-by-Side", "layout_grid": "Grid",
        "story_layout_title": "Layout", "preview": "Preview", "settings": "Settings",
        "theme": "Theme", "theme_system": "System", "theme_light": "Light", "theme_dark": "Dark",
        "language": "Language", "saved_empty": "Nothing saved.",
        "save_btn": "Save", "saved_btn": "Saved", "rename": "Rename", "rename_placeholder": "New name...",
        "profile_title": "My Profile", "haptics": "Haptics", "tap_to_edit_name": "Tap to set name",
        "edit_btn": "Edit", "done_btn": "Done",
        "login_title": "Unleash Creativity", "login_subtitle": "Login to continue.",
        "login_apple": "Sign in with Apple", "login_google": "Sign in with Google", "login_email": "Continue with Email",
        "create_account": "Don't have an account? Sign up", "signup_title": "Create Account", "signup_btn": "Continue",
        "lbl_email_input": "Email Address", "lbl_password": "Password",
        "legal_accept": "I accept Terms & Privacy.", "paywall_title": "Remove Limits", "paywall_subtitle": "Create more with CREATO Pro.",
        "daily_limit_reached": "Daily limit reached! Upgrade.", "upgrade_btn": "Upgrade Plan",
        "lbl_name": "Name", "lbl_surname": "Surname", "lbl_phone": "Phone Number", "lbl_email": "Email (Locked)", "view_plans": "View Plans",
        "details_title": "Complete Profile", "details_save": "Save Details",
        "shuffle_limit_reached": "Shuffle limit reached! Upgrade plan.", "save_limit_reached": "Save limit reached! Upgrade plan.",
        "logout_btn": "Log Out", "pass_rule": "Min 8 chars, 1 upper & 1 lower.", "email_error": "Invalid email format.", "phone_error": "Invalid phone number.", "login_error_title": "Login Failed", "login_error_msg": "Incorrect email or password.",
        "music_account": "Music Account",
        "music_connect": "Connect",
        "music_disconnect": "Disconnect",
        "music_connected": "Connected",
        "music_not_connected": "Not connected",
        "music_style_auto": "Automatic", "music_style_custom": "Custom",
        "feat_free_1": "3 Credits/Day", "feat_free_2": "Max 10 Post / 5 Story", "feat_free_3": "Single Story Layout", "feat_free_4": "1 Shuffle", "feat_free_5": "5 Saves Limit",
        "feat_pro_1": "10 Credits/Day", "feat_pro_2": "Max 30 Post / 10 Story", "feat_pro_3": "All Story Layouts", "feat_pro_4": "3 Shuffles", "feat_pro_5": "10 Saves Limit",
        "feat_ultra_1": "20 Credits/Day", "feat_ultra_2": "Max 50 Photos", "feat_ultra_3": "All Features", "feat_ultra_4": "5 Shuffles", "feat_ultra_5": "20 Saves Limit"
    ]
}

// MARK: - EXTENSIONS
extension String {
    var isValidEmail: Bool {
        let emailRegEx = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        let emailPred = NSPredicate(format:"SELF MATCHES %@", emailRegEx)
        return emailPred.evaluate(with: self)
    }
    var isValidPassword: Bool {
        let passwordRegEx = "^(?=.*[a-z])(?=.*[A-Z]).{8,}$"
        let passwordPred = NSPredicate(format:"SELF MATCHES %@", passwordRegEx)
        return passwordPred.evaluate(with: self)
    }
    var isValidPhone: Bool {
        isValidPhone(minDigits: 10, maxDigits: 14)
    }

    func isValidPhone(minDigits: Int, maxDigits: Int = 14) -> Bool {
        let digits = self.filter(\.isNumber)
        return digits.count >= minDigits && digits.count <= maxDigits
    }
}
