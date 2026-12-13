import SwiftUI
import PhotosUI

struct ContentView: View {
    // MARK: - Yöneticiler
    @StateObject private var lm = LocalizationManager()
    @StateObject private var savedManager = SavedManager()
    @StateObject private var userManager = UserManager()
    
    @AppStorage("selectedTheme") private var selectedTheme: AppTheme = .system
    @AppStorage("isHapticsEnabled") private var isHapticsEnabled: Bool = true
    
    // MARK: - Durumlar
    @State private var currentScreen: Screen = .splash
    @State private var selectedPostType: PostType?
    @State private var targetPhotoCount: Int = 1
    @State private var sliderValue: Double = 1.0
    @State private var selectedStoryLayout: StoryLayoutPreference = .vertical
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var loadedImages: [PhotoItem] = []
    @State private var selectedCategory: VibeCategory?
    @State private var customVibeText: String = ""
    @State private var needsMusic: Bool = true
    @State private var selectedMusicStyle: MusicStyle?
    @State private var customMusicText: String = ""
    @State private var needsCaption: Bool = false
    @State private var processingMessage: String = ""
    @State private var progressValue: CGFloat = 0.0
    @State private var curatedResults: [CuratedOption] = []
    @State private var currentSessionID: UUID = UUID()
    @State private var selectedOptionForPreview: CuratedOption? = nil
    @State private var showAlert: Bool = false
    @State private var alertMessage: String = ""
    @State private var showRenameAlert = false
    @State private var sessionToRenameID: UUID?
    @State private var newSessionName: String = ""
    @State private var showPaywall: Bool = false
    @State private var sessionShuffleCount: Int = 0
    @State private var isProcessing: Bool = false
    @State private var lastShuffleExcludeOriginalIndexes: [Int] = []
    @State private var currentShuffleSeed: Int = 0
    @State private var analysisClientSessionId: String? = nil
    @State private var backendProgressStage: String? = nil
    
    // NEW: API Integration
    @StateObject private var apiService = APIService.shared
    @State private var apiError: String?
    @State private var showAPIError: Bool = false
    
    // YENİ: İnteraktif Geçiş (Özgür Kaydırma)
    @State private var isProfileOpen: Bool = false
    @State private var dragOffset: CGFloat = 0
    
    private let processingMessageKeys = ["msg_1", "msg_2", "msg_3", "msg_4", "msg_5"]
    
    var turqToPurple: LinearGradient {
        LinearGradient(colors: [Color(red: 0.2, green: 0.9, blue: 0.9), Color.purple], startPoint: .leading, endPoint: .trailing)
    }
    
    var backgroundColor: Color {
        if selectedTheme == .dark { return .black }
        if selectedTheme == .light { return Color(UIColor.systemGroupedBackground) }
        return Color(UIColor.systemBackground)
    }
    
    var textColor: Color {
        if selectedTheme == .dark { return .white }
        if selectedTheme == .light { return .black }
        return .primary
    }
    
    var containerColor: Color {
        if selectedTheme == .dark { return Color.white.opacity(0.08) }
        if selectedTheme == .light { return Color.black.opacity(0.05) }
        return Color.primary.opacity(0.06)
    }

    // MARK: - BODY
    var body: some View {
        ZStack {
            (currentScreen == .splash || currentScreen == .login ? Color.black : backgroundColor).ignoresSafeArea()
            
            Group {
                switch currentScreen {
                case .splash:
                    SplashView(isActive: $currentScreen)
                case .login:
                    LoginView(textColor: .white, containerColor: .gray.opacity(0.2), currentScreen: $currentScreen)
                case .signup:
                    SignupView(textColor: .white, containerColor: .gray.opacity(0.2), currentScreen: $currentScreen)
                case .userDetailsInput:
                    UserDetailsInputView(textColor: textColor, containerColor: containerColor, currentScreen: $currentScreen)
                case .legal:
                    LegalView(textColor: textColor, containerColor: containerColor, currentScreen: $currentScreen)
                case .onboarding, .library:
                    swipeableMainContainer
                case .quantitySelection:
                    quantitySelectionView.transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .trailing)))
                case .input:
                    inputView.transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .trailing)))
                case .processing:
                    processingView.transition(.opacity)
                case .results:
                    resultsView.transition(.move(edge: .trailing))
                        .gesture(DragGesture(minimumDistance: 20).onEnded { if $0.translation.width > 80 { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { reset() } } })
                case .paywall:
                    PaywallView(onClose: { userManager.setPaywallSeen(); withAnimation { currentScreen = .onboarding } }, textColor: textColor, containerColor: containerColor)
                }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: currentScreen)
        .preferredColorScheme(selectedTheme.colorScheme)
        .environmentObject(lm)
        .environmentObject(savedManager)
        .environmentObject(userManager)
        .fullScreenCover(isPresented: $userManager.showPaymentSuccess) {
            PaymentSuccessView(
                onClose: { userManager.showPaymentSuccess = false },
                textColor: textColor,
                containerColor: containerColor
            )
            .environmentObject(userManager)
            .environmentObject(lm)
        }
        .alert(isPresented: $showAlert) {
            Alert(title: Text(lm.text("alert_title")), message: Text(alertMessage), dismissButton: .default(Text(lm.text("ok"))))
        }
        .overlay {
            if let option = selectedOptionForPreview {
                FullScreenPreviewView(option: option, onClose: { withAnimation { selectedOptionForPreview = nil } }).transition(.move(edge: .bottom))
            }
        }
        .alert(lm.text("rename"), isPresented: $showRenameAlert) {
            TextField(lm.text("rename_placeholder"), text: $newSessionName)
            Button(lm.text("ok")) { if let id = sessionToRenameID { savedManager.renameSession(id: id, newName: newSessionName) } }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: userManager.isLoggedIn) { _, isLoggedIn in
            if isLoggedIn {
                // ✅ User-scoped persistence: switch SavedManager namespace on login
                savedManager.setActiveUser(userManager.userId)

                // ✅ Pull server sessions immediately after login
                Task { await savedManager.fetchUserSessions() }

                // ✅ Enforce onboarding/profile gates in correct order
                if !userManager.hasEnteredDetails {
                    withAnimation { currentScreen = .userDetailsInput }
                } else if !userManager.hasAcceptedLegal {
                    withAnimation { currentScreen = .legal }
                } else if !userManager.hasSeenOnboardingPaywall {
                    withAnimation { currentScreen = .paywall }
                } else {
                    withAnimation { currentScreen = .onboarding }
                }
            } else {
                // ✅ Logout should immediately reflect on UI
                savedManager.setActiveUser(nil)
                savedManager.clearForLogout()
                withAnimation { currentScreen = .login }
            }
        }

.onChange(of: currentScreen) { oldValue, newValue in
            if oldValue == .splash && newValue == .login && userManager.isLoggedIn {
                currentScreen = .onboarding
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView(onClose: { showPaywall = false }, textColor: textColor, containerColor: containerColor)
                .environmentObject(lm)
                .environmentObject(userManager)
        }
        .alert("Error", isPresented: $showAPIError) {
            Button("OK") { showAPIError = false }
        } message: {
            Text(apiError ?? "An error occurred")
        }
        .onOpenURL { url in
            guard url.scheme == "creato", url.host == "subscription" else { return }
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let sessionId = components?.queryItems?.first(where: { $0.name == "session_id" })?.value

            if url.path == "/success", let sessionId, !sessionId.isEmpty {
                Task {
                    do {
                        try await APIService.shared.verifySubscriptionCheckout(sessionId: sessionId)
                        await userManager.refreshUserData()
                        await MainActor.run {
                            userManager.subscriptionResultKind = .paymentSuccess
                            userManager.subscriptionResultEndsAt = nil
                            userManager.showPaymentSuccess = true
                        }
                    } catch {
                        await MainActor.run {
                            apiError = error.localizedDescription
                            showAPIError = true
                        }
                    }
                }
            } else if url.path == "/cancel" {
                // No-op
            }
        }
        .task {
            // Refresh user data on app launch if authenticated
            if userManager.isLoggedIn {
                await userManager.refreshUserData()
            }
        }
    }
    
    // MARK: - İNTERAKTİF PENCERE YAPISI
    private var swipeableMainContainer: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                // SOL: Profil
                ProfileView(
                    onClose: { withAnimation { isProfileOpen = false } },
                    onRename: { id, name in sessionToRenameID = id; newSessionName = name; showRenameAlert = true },
                    containerColor: containerColor,
                    textColor: textColor,
                    backgroundColor: backgroundColor
                )
                .frame(width: geometry.size.width)
                
                // SAĞ: Ana Ekran (Onboarding)
                onboardingView
                    .frame(width: geometry.size.width)
            }
            .offset(x: isProfileOpen ? 0 : -geometry.size.width)
            .offset(x: dragOffset)
            // Keep inner ScrollViews working. Only allow container swipe from screen edges
            // so horizontal scrolling inside saved sessions doesn't navigate away.
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        let horizontal = abs(value.translation.width)
                        let vertical = abs(value.translation.height)
                        guard horizontal > vertical else { return }
                        let edgeThreshold: CGFloat = 28
                        let startX = value.startLocation.x
                        let isEdgeSwipe = isProfileOpen
                            ? (startX > geometry.size.width - edgeThreshold) // close profile
                            : (startX < edgeThreshold) // open profile
                        guard isEdgeSwipe else { return }
                        let translation = value.translation.width
                        if isProfileOpen {
                            if translation < 0 { dragOffset = translation } // Sola çek
                        } else {
                            if translation > 0 { dragOffset = translation } // Sağa çek
                        }
                    }
                    .onEnded { value in
                        if dragOffset == 0 { return }
                        let horizontal = abs(value.translation.width)
                        let vertical = abs(value.translation.height)
                        guard horizontal > vertical else {
                            dragOffset = 0
                            return
                        }
                        let edgeThreshold: CGFloat = 28
                        let startX = value.startLocation.x
                        let isEdgeSwipe = isProfileOpen
                            ? (startX > geometry.size.width - edgeThreshold)
                            : (startX < edgeThreshold)
                        guard isEdgeSwipe else {
                            dragOffset = 0
                            return
                        }
                        let translation = value.translation.width
                        let threshold = geometry.size.width / 3
                        
                        withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.8)) {
                            if isProfileOpen {
                                if translation < -threshold { isProfileOpen = false }
                            } else {
                                if translation > threshold { isProfileOpen = true }
                            }
                            dragOffset = 0
                        }
                    }
            )
        }
    }
    
    // MARK: - ALT GÖRÜNÜMLER
    
    private var onboardingView: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: { withAnimation { isProfileOpen = true } }) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title2)
                        .foregroundColor(textColor.opacity(0.6))
                        .padding(10)
                        .background(containerColor)
                        .clipShape(Circle())
                }
                Spacer()
                settingsMenu
            }
            .padding(.horizontal)
            .padding(.top, 10)
            
            Spacer().frame(height: 40)
            
            VStack(spacing: 10) {
                Text(lm.text("app_title"))
                    .font(.system(size: 48, weight: .heavy, design: .rounded))
                    .foregroundStyle(turqToPurple)
                Text(lm.text("onboarding_subtitle"))
                    .font(.title3)
                    .fontWeight(.medium)
                    .foregroundColor(textColor.opacity(0.7))
            }
            
            Spacer().frame(height: 50)
            
            VStack(spacing: 25) {
                HStack(spacing: 20) {
                    ModernSelectionButton(icon: "rectangle.grid.2x2.fill", title: lm.text("post_type_title"), subtitle: lm.text("post_type_desc"), accentColor: Color.blue, containerColor: containerColor, textColor: textColor) { selectType(.post) }
                    ModernSelectionButton(icon: "rectangle.portrait.fill", title: lm.text("story_type_title"), subtitle: lm.text("story_type_desc"), accentColor: Color.orange, containerColor: containerColor, textColor: textColor) { selectType(.story) }
                }.frame(height: 180)
                
                Button(action: { selectedPostType = .musicMatch; targetPhotoCount = 5; withAnimation { currentScreen = .input } }) {
                    ZStack {
                        AnimatedWavyBackground().mask(RoundedRectangle(cornerRadius: 24)).opacity(0.9)
                        HStack(spacing: 15) {
                            AnimatedMusicNotes().foregroundColor(.white)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(lm.text("music_match_type")).font(.title3).fontWeight(.bold)
                                Text(lm.text("music_match_desc")).font(.footnote).opacity(0.8)
                            }.foregroundColor(.white)
                            Spacer()
                            Image(systemName: "arrow.right").font(.title3).foregroundColor(.white.opacity(0.7))
                        }.padding(20)
                    }.frame(height: 100).shadow(color: .purple.opacity(0.4), radius: 15, x: 0, y: 10)
                }
            }.padding(.horizontal, 20)
            
            Spacer()
        }
        .contentShape(Rectangle())
    }
    
    private var settingsMenu: some View {
        Menu {
            Section(header: Text(lm.text("language"))) {
                ForEach(LocalizationManager.Language.allCases) { lang in
                    Button(action: { lm.language = lang }) {
                        HStack {
                            Text(lang.displayName)
                            if lm.language == lang { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            Section(header: Text(lm.text("theme"))) {
                Button(action: { selectedTheme = .system }) { HStack { Label(lm.text("theme_system"), systemImage: "iphone"); if selectedTheme == .system { Image(systemName: "checkmark") } } }
                Button(action: { selectedTheme = .light }) { HStack { Label(lm.text("theme_light"), systemImage: "sun.max"); if selectedTheme == .light { Image(systemName: "checkmark") } } }
                Button(action: { selectedTheme = .dark }) { HStack { Label(lm.text("theme_dark"), systemImage: "moon"); if selectedTheme == .dark { Image(systemName: "checkmark") } } }
            }
            Section { Toggle(isOn: $isHapticsEnabled) { Label(lm.text("haptics"), systemImage: "iphone.radiowaves.left.and.right") } }
        } label: {
            Image(systemName: "gearshape.fill").font(.title2).foregroundColor(textColor.opacity(0.6)).padding(10).background(containerColor).clipShape(Circle())
        }
    }
    
    private var quantitySelectionView: some View {
        VStack(spacing: 20) {
            HStack {
                Button(action: { withAnimation(.easeInOut(duration: 0.3)) { currentScreen = .onboarding } }) {
                    Image(systemName: "arrow.left").font(.title2).padding(12).background(containerColor).clipShape(Circle()).foregroundColor(textColor)
                }
                Spacer()
            }
            .padding(.horizontal).padding(.top)
            
            Spacer()
            
            VStack(spacing: 15) {
                Text(selectedPostType == .story ? lm.text("quantity_title_story") : lm.text("quantity_title_post"))
                    .font(.largeTitle.bold())
                    .foregroundColor(textColor)
                    .multilineTextAlignment(.center)
                Text(lm.text("quantity_subtitle"))
                    .font(.body)
                    .foregroundColor(textColor.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            
            Spacer()
            
            if selectedPostType == .post {
                VStack(spacing: 30) {
                    Text("\(Int(sliderValue))")
                        .font(.system(size: 100, weight: .black, design: .rounded))
                        .foregroundStyle(turqToPurple)
                        .shadow(color: .purple.opacity(0.3), radius: 20)
                        .contentTransition(.numericText())
                    
                    Slider(value: $sliderValue, in: 1...userManager.userPlan.postOutputLimit, step: 1)
                        .tint(.purple)
                        .padding(.horizontal, 30)
                        .onChange(of: sliderValue) { oldValue, newValue in withAnimation { targetPhotoCount = Int(newValue) } }
                }
                .padding(.vertical, 40)
                .background(containerColor)
                .cornerRadius(30)
                .padding(.horizontal)
            } else {
                HStack(spacing: 15) {
                    storyCountButton(count: 1); storyCountButton(count: 2); storyCountButton(count: 4)
                }.padding(.horizontal)
                
                if targetPhotoCount == 2 || targetPhotoCount == 4 {
                    VStack(alignment: .leading, spacing: 15) {
                        Text(lm.text("story_layout_title")).font(.headline).foregroundColor(textColor).padding(.leading)
                        Picker("", selection: $selectedStoryLayout) {
                            if targetPhotoCount == 2 { Text(lm.text("layout_vertical")).tag(StoryLayoutPreference.vertical); Text(lm.text("layout_horizontal")).tag(StoryLayoutPreference.horizontal) }
                            else { Text(lm.text("layout_grid")).tag(StoryLayoutPreference.grid) }
                        }.pickerStyle(SegmentedPickerStyle()).padding(.horizontal)
                    }.padding(.top, 20)
                }
            }
            
            Spacer()
            
            Button(action: { withAnimation(.easeInOut(duration: 0.3)) { currentScreen = .input } }) {
                HStack { Text(lm.text("continue")).font(.headline.bold()); Image(systemName: "arrow.right") }
                    .foregroundColor(.white).frame(maxWidth: .infinity).padding().background(Color.purple).cornerRadius(20).shadow(color: .purple.opacity(0.3), radius: 10, y: 5)
            }
            .padding(.horizontal).padding(.bottom, 40)
        }
    }
    
    private var inputView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                HStack {
                    Button(action: { withAnimation(.easeInOut(duration: 0.3)) { currentScreen = selectedPostType == .musicMatch ? .onboarding : .quantitySelection } }) {
                        Image(systemName: "arrow.left").font(.title2).padding(12).background(containerColor).clipShape(Circle()).foregroundColor(textColor)
                    }
                    VStack(alignment: .leading) {
                        Text(lm.text("pool_title")).font(.headline).foregroundColor(textColor.opacity(0.6))
                        HStack { Text(selectedPostType == .musicMatch ? "\(lm.text("limit")) \(userManager.userPlan.inputLimit(for: .musicMatch))" : "\(lm.text("target")) \(targetPhotoCount)").font(.title3.bold()).foregroundColor(textColor) }
                    }.padding(.leading, 8)
                    Spacer()
                }.padding(.horizontal).padding(.top)
                
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: userManager.userPlan.inputLimit(for: selectedPostType ?? .post), matching: .images) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24).fill(containerColor).overlay(RoundedRectangle(cornerRadius: 24).stroke(style: StrokeStyle(lineWidth: 2, dash: [10])).foregroundColor(textColor.opacity(0.2)))
                        HStack(spacing: 20) {
                            Image(systemName: "photo.badge.plus").font(.system(size: 32)).foregroundColor(.purple).symbolEffect(.bounce, value: loadedImages.count).padding(16).background(Color.purple.opacity(0.1)).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(loadedImages.isEmpty ? lm.text("add_photos") : "\(loadedImages.count) \(lm.text("photos_added"))").font(.headline).foregroundColor(textColor)
                                Text("Max \(userManager.userPlan.inputLimit(for: selectedPostType ?? .post))").font(.caption).foregroundColor(textColor.opacity(0.6))
                            }
                            Spacer()
                        }.padding(20)
                    }
                }.padding(.horizontal).onChange(of: selectedPhotoItems) { oldValue, newItems in Task { await loadImages(from: newItems) } }
                
                if !loadedImages.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(loadedImages) { item in
                                ZStack(alignment: .topTrailing) {
                                    item.image.resizable().aspectRatio(contentMode: .fill).frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 16))
                                    Button(action: { removePhoto(item) }) {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(.white).background(Color.black.clipShape(Circle())).font(.caption)
                                    }.offset(x: 6, y: -6)
                                }
                            }
                        }.padding(.horizontal).padding(.top, 5)
                    }
                }
                
                Divider().padding(.horizontal).opacity(0.3)
                
                VStack(alignment: .leading, spacing: 15) {
                    Text(lm.text("vibe_selection")).font(.title3.bold()).foregroundColor(textColor).padding(.horizontal)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(VibeCategory.allCases) { category in categoryButton(category) }
                        }.padding(.horizontal)
                    }
                    if selectedCategory == .custom {
                        TextField(lm.text("enter_custom_vibe"), text: $customVibeText).padding().background(containerColor).cornerRadius(15).foregroundColor(textColor).padding(.horizontal)
                    }
                }
                
                if selectedPostType == .musicMatch {
                    VStack(alignment: .leading, spacing: 15) {
                        Text(lm.text("music_style_selection")).font(.title3.bold()).foregroundColor(textColor).padding(.horizontal)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(MusicStyle.allCases) { style in
                                    Button(action: { selectedMusicStyle = style }) {
                                        Text(style.localizedName(using: lm)).fontWeight(.bold).padding(.vertical, 12).padding(.horizontal, 20)
                                            .background(selectedMusicStyle == style ? Color.pink : containerColor)
                                            .foregroundColor(selectedMusicStyle == style ? .white : textColor)
                                            .cornerRadius(20)
                                    }
                                }
                            }.padding(.horizontal)
                        }
                        if selectedMusicStyle == .custom {
                            TextField(lm.text("enter_custom_music"), text: $customMusicText).padding().background(containerColor).cornerRadius(15).foregroundColor(textColor).padding(.horizontal)
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        Toggle(isOn: $needsMusic) {
                            HStack { Image(systemName: "music.mic").foregroundColor(.purple).frame(width: 30); Text(lm.text("music_suggestion")).font(.body).foregroundColor(textColor) }
                        }.padding()
                        
                        if needsMusic {
                            Divider().padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack {
                                    ForEach(MusicStyle.allCases) { style in
                                        Button(action: { selectedMusicStyle = style }) {
                                            Text(style.localizedName(using: lm)).font(.caption).padding(8)
                                                .background(selectedMusicStyle == style ? Color.purple.opacity(0.2) : Color.clear)
                                                .foregroundColor(selectedMusicStyle == style ? .purple : textColor)
                                                .cornerRadius(8)
                                        }
                                    }
                                }.padding()
                            }
                            if selectedMusicStyle == .custom {
                                TextField(lm.text("enter_custom_music"), text: $customMusicText).font(.caption).padding(10).background(Color.white.opacity(0.05)).cornerRadius(8).padding(.horizontal).padding(.bottom, 10)
                            }
                        }
                        
                        if selectedPostType == .post {
                            Divider().padding(.horizontal)
                            Toggle(isOn: $needsCaption) {
                                HStack { Image(systemName: "text.quote").foregroundColor(.blue).frame(width: 30); Text(lm.text("caption_suggestion")).font(.body).foregroundColor(textColor) }
                            }.padding()
                        }
                    }.background(containerColor).cornerRadius(20).padding(.horizontal)
                }
                
                Spacer().frame(height: 20)
                
                Button(action: validateAndStart) {
                    Text(selectedPostType == .musicMatch ? lm.text("start_analysis") : lm.text("start_curation"))
                        .font(.headline.bold()).foregroundColor(.white).frame(maxWidth: .infinity).padding()
                        .background(isCurationReady ? Color.purple : Color.gray.opacity(0.3))
                        .cornerRadius(20)
                        .shadow(color: isCurationReady ? .purple.opacity(0.3) : .clear, radius: 10, y: 5)
                }
                .padding(.horizontal).padding(.bottom, 50).disabled(!isCurationReady)
            }
            .padding(.top, 10)
        }
    }
    
    private var processingView: some View {
        VStack(spacing: 30) {
            ZStack {
                Circle().stroke(containerColor, lineWidth: 8).frame(width: 100, height: 100)
                Circle().trim(from: 0, to: progressValue)
                    .stroke(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .frame(width: 100, height: 100)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.5), value: progressValue)
                
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 40))
                    .foregroundColor(.purple)
                    .symbolEffect(.variableColor.iterative.reversing, options: .repeating, value: isProcessing)
            }
            Text(processingMessage)
                .font(.title3).fontWeight(.medium)
                .foregroundColor(textColor.opacity(0.9))
                .transition(.opacity)
                .id(processingMessage)
        }
        .onAppear(perform: startProcessingAnimation)
    }
    
    private var resultsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(lm.text("results_title")).font(.largeTitle.bold()).foregroundColor(textColor)
                    Text(selectedPostType == .musicMatch ? lm.text("music_match_subtitle") : "\(targetPhotoCount) \(lm.text("results_subtitle"))")
                        .font(.body).foregroundColor(textColor.opacity(0.6))
                }.padding([.horizontal, .top])
                
                ForEach(curatedResults) { option in
                    ResultCard(
                        option: option,
                        sessionID: currentSessionID,
                        defaultName: getDefaultSessionName(),
                        textColor: textColor,
                        containerColor: containerColor,
                        onPreviewTap: { if option.postType != .musicMatch { withAnimation { selectedOptionForPreview = option } } }
                    )
                    .environmentObject(lm)
                    .environmentObject(savedManager)
                    .environmentObject(userManager)
                    .scrollTransition(.interactive, axis: .vertical) { content, phase in
                        content
                            .opacity(phase.isIdentity ? 1 : 0.6)
                            .scaleEffect(phase.isIdentity ? 1 : 0.9)
                            .rotation3DEffect(.degrees(phase.value * -5), axis: (x: 1, y: 0, z: 0))
                    }
                }
                
                VStack(spacing: 15) {
                    let remainingShuffles = max(0, userManager.remainingShuffles - sessionShuffleCount)
                    Button(action: {
                        if remainingShuffles > 0 {
                            sessionShuffleCount += 1
                            currentShuffleSeed = Int.random(in: 1...Int(Int32.max))
                            isProcessing = true
                            withAnimation { currentScreen = .processing }
                        } else {
                            alertMessage = lm.text("shuffle_limit_reached")
                            showAlert = true
                        }
                    }) {
                        HStack {
                            Image(systemName: "shuffle")
                                .symbolEffect(.rotate, value: sessionShuffleCount)
                            Text(lm.text("regenerate") + " (\(remainingShuffles))")
                        }
                        .font(.headline.bold()).foregroundColor(.white).frame(maxWidth: .infinity).padding()
                        .background(remainingShuffles > 0 ? LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing) : LinearGradient(colors: [.gray, .gray], startPoint: .leading, endPoint: .trailing))
                        .cornerRadius(20)
                        .opacity(remainingShuffles > 0 ? 1.0 : 0.5)
                        .sensoryFeedback(.success, trigger: sessionShuffleCount)
                    }
                    
                    Button(action: { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { reset() } }) {
                        HStack { Image(systemName: "arrow.counterclockwise"); Text(lm.text("new_curation")) }
                            .font(.headline).foregroundColor(textColor).padding().frame(maxWidth: .infinity).background(containerColor).cornerRadius(20)
                    }
                }.padding(.horizontal).padding(.bottom, 40)
            }
        }
    }

    // MARK: - Logic
    
    private var isCurationReady: Bool {
        if selectedCategory == .custom { return !customVibeText.isEmpty && !loadedImages.isEmpty }
        return !loadedImages.isEmpty && selectedCategory != nil
    }
    
    private func selectType(_ type: PostType) {
        selectedPostType = type
        targetPhotoCount = (type == .story) ? 1 : 5
        sliderValue = Double(targetPhotoCount)
        if type == .story { selectedStoryLayout = .vertical }
        withAnimation { currentScreen = .quantitySelection }
    }
    
    private func removePhoto(_ item: PhotoItem) {
        if let index = loadedImages.firstIndex(of: item) {
            loadedImages.remove(at: index)
        }
    }
    
    private func validateAndStart() {
        if !userManager.checkDailyLimit() {
            alertMessage = lm.text("daily_limit_reached")
            showPaywall = true
            return
        }
        if selectedPostType == .musicMatch {
            userManager.incrementUsage()
            startProcessing()
            return
        }
        if loadedImages.count < targetPhotoCount {
            alertMessage = "\(lm.text("alert_message")) (\(loadedImages.count)/\(targetPhotoCount))"
            showAlert = true
            return
        }
        userManager.incrementUsage()
        startProcessing()
    }
    
    private func startProcessing() {
        currentSessionID = UUID()
        sessionShuffleCount = 0
        currentShuffleSeed = 0
        lastShuffleExcludeOriginalIndexes = []
        analysisClientSessionId = UUID().uuidString
        backendProgressStage = nil
        isProcessing = true
        withAnimation { currentScreen = .processing }
    }
    
    private func startProcessingAnimation() {
        progressValue = 0.0
        processingMessage = lm.text(processingMessageKeys[0])
        
        // Start real API call
        Task {
            await processWithBackend()
        }
    }
    
    // MARK: - Real Backend Processing
    @MainActor
    private func processWithBackend() async {
        let totalSteps = processingMessageKeys.count
        var currentStep = 0

        let clientSessionId = analysisClientSessionId
        let progressPoller: Task<Void, Never>? = {
            guard let id = clientSessionId else { return nil }
            return Task { await pollBackendProgress(clientSessionId: id) }
        }()
        
        // Animate progress messages while API processes
        let progressTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { timer in
            if currentStep < totalSteps - 1 && self.isProcessing && self.backendProgressStage == nil {
                currentStep += 1
                withAnimation { self.processingMessage = self.lm.text(self.processingMessageKeys[currentStep]) }
                let nextProgress = CGFloat(currentStep + 1) / CGFloat(totalSteps)
                withAnimation(.linear(duration: 0.5)) { self.progressValue = min(nextProgress, 0.9) }
                if self.isHapticsEnabled { HapticManager.shared.impact(style: .light) }
            }
        }
        
        do {
            // Prepare images for upload
            let imageDataArray: [Data] = loadedImages.compactMap { photoItem in
                // Compress and prepare image
                if let compressed = APIService.prepareImageForUpload(photoItem.imageData, maxDimension: 1024) {
                    return compressed
                }
                return photoItem.imageData
            }
            
            
// ✅ Shuffle support:
// When user taps Shuffle, ask backend to avoid previous picks.
let excludeOriginalIndexes: [Int]? = {
    guard sessionShuffleCount > 0 else { return nil }
    return lastShuffleExcludeOriginalIndexes.isEmpty ? nil : lastShuffleExcludeOriginalIndexes
}()

// Call the backend API
		            let response = try await apiService.analyzeImages(
		                images: imageDataArray,
		                selectTop: targetPhotoCount,
		                title: getDefaultSessionName(),
		                mode: selectedPostType?.rawValue,
		                needsMusic: needsMusic,
		                musicStyle: selectedMusicStyle?.rawValue,
		                musicText: (selectedMusicStyle == .custom ? customMusicText : nil),
                        language: lm.language.rawValue,
                        clientSessionId: clientSessionId,
		                shuffleSeed: (sessionShuffleCount > 0 ? currentShuffleSeed : nil),
		                excludeOriginalIndexes: excludeOriginalIndexes,
		                isShuffle: sessionShuffleCount > 0
		            ) { progress in
		                Task { @MainActor in
		                    if self.backendProgressStage == nil {
                                self.processingMessage = progress
                            }
		                }
            }
            
            // Stop the timer
            progressTimer.invalidate()
            progressPoller?.cancel()
            
            // Update remaining analyses from server
            userManager.remainingAnalyses = response.remainingAnalyses
            userManager.remainingShuffles = response.remainingShuffles ?? userManager.remainingShuffles

            // Next shuffle should exclude last perfect-match set (not all photos)
            let exclude = (response.imageSets?.perfectMatch?.compactMap { $0.originalIndex })
                ?? response.selectedImages.map { $0.originalIndex }
            lastShuffleExcludeOriginalIndexes = Array(Set(exclude)).sorted()
            
            // Convert API response to app models
            let results = convertAPIResponseToResults(response)
            
            // Complete
            withAnimation(.linear(duration: 0.3)) { progressValue = 1.0 }
            processingMessage = lm.text("msg_5")
            
            if isHapticsEnabled { HapticManager.shared.notification(type: .success) }
            
            // Small delay to show completion
            try? await Task.sleep(nanoseconds: 500_000_000)
            
            isProcessing = false
            curatedResults = results
            withAnimation { currentScreen = .results }
            
        } catch let error as APIError {
            progressTimer.invalidate()
            progressPoller?.cancel()
            isProcessing = false
            if sessionShuffleCount > 0 { sessionShuffleCount = max(0, sessionShuffleCount - 1) }
            
            // Handle specific errors
            switch error {
            case .limitExceeded(let message):
                apiError = message
                showPaywall = true
            case .unauthorized:
                apiError = error.localizedDescription
                userManager.logout(savedManager: savedManager)
                withAnimation { currentScreen = .login }
            default:
                apiError = error.localizedDescription
                showAPIError = true
                withAnimation { currentScreen = .input }
            }
        } catch {
            progressTimer.invalidate()
            progressPoller?.cancel()
            isProcessing = false
            if sessionShuffleCount > 0 { sessionShuffleCount = max(0, sessionShuffleCount - 1) }
            apiError = error.localizedDescription
            showAPIError = true
            withAnimation { currentScreen = .input }
        }
    }

    @MainActor
    private func pollBackendProgress(clientSessionId: String) async {
        while isProcessing && currentScreen == .processing {
            do {
                let progress = try await apiService.getAnalysisProgress(clientSessionId: clientSessionId)
                if let stage = progress.progressStage, !stage.isEmpty {
                    backendProgressStage = stage
                    withAnimation {
                        processingMessage = lm.text(keyForBackendStage(stage))
                    }
                }
                if let pct = progress.progressPercent {
                    withAnimation(.linear(duration: 0.35)) {
                        progressValue = CGFloat(min(max(pct, 0), 1))
                    }
                }
                if progress.status == "completed" || progress.status == "failed" {
                    break
                }
            } catch {
                // ignore transient errors (e.g., 404 before session is created)
            }

            try? await Task.sleep(nanoseconds: 600_000_000)
        }
    }

    private func keyForBackendStage(_ stage: String) -> String {
        switch stage.lowercased() {
        case "created": return "progress_created"
        case "preprocessing": return "progress_preprocessing"
        case "ai_scoring": return "progress_ai_scoring"
        case "spotify": return "progress_spotify"
        case "finalizing": return "progress_finalizing"
        case "music_match_ai": return "progress_music_match_ai"
        case "music_match_spotify": return "progress_music_match_spotify"
        case "completed": return "progress_completed"
        case "failed": return "progress_failed"
        default: return "processing_title"
        }
    }
    
    // MARK: - Convert API Response to App Models
    private func convertAPIResponseToResults(_ response: AnalyzeResponse) -> [CuratedOption] {
        guard let type = selectedPostType else { return [] }
        
        var results: [CuratedOption] = []
        
        // Convert songs + de-duplicate (avoid same song across cards)
        let rawSongs = response.songs.map { $0.toSong() }
        var seenSongKeys = Set<String>()
        let songs: [Song] = rawSongs.filter { song in
            let key = (song.resolvedTrackId?.isEmpty == false) ? song.resolvedTrackId! : "\(song.title)|\(song.artist)"
            if seenSongKeys.contains(key) { return false }
            seenSongKeys.insert(key)
            return true
        }

        let songSet1 = response.songSets?.perfectMatch?.map { $0.toSong() } ?? []
        let songSet2 = response.songSets?.creativeMix?.map { $0.toSong() } ?? []
        let songSet3 = response.songSets?.storySequence?.map { $0.toSong() } ?? []

        var usedSongKeys = Set<String>()
        func pickSong(from groups: [[Song]]) -> Song? {
            for group in groups {
                for song in group {
                    let key = (song.resolvedTrackId ?? "\(song.title)|\(song.artist)").lowercased()
                    if usedSongKeys.contains(key) { continue }
                    usedSongKeys.insert(key)
                    return song
                }
            }
            return nil
        }
        let song1 = pickSong(from: [songSet1, songs])
        let song2 = pickSong(from: [songSet2, Array(songs.dropFirst()), songs])
        let song3 = pickSong(from: [songSet3, Array(songs.dropFirst(2)), songs])
        
        // Captions:
        // - Prefer variation captions if backend provides them (captionSets)
        // - Fallback to a single caption
        let singleCaption = needsCaption ? response.bestCaption : nil
        let caption1 = needsCaption ? (response.captionSets?.perfectMatch ?? singleCaption) : nil
        let caption2 = needsCaption ? (response.captionSets?.creativeMix ?? singleCaption) : nil
        let caption3 = needsCaption ? (response.captionSets?.storySequence ?? singleCaption) : nil

        var finalCaption1 = caption1
        var finalCaption2 = caption2
        var finalCaption3 = caption3

        if needsCaption && response.captionSets == nil, let base = singleCaption, !base.isEmpty {
            finalCaption1 = base
            finalCaption2 = base + " ✨"
            finalCaption3 = base + " • alt"
        }
        
        // ============================================
        // FIX #2: Use 3 distinct image sets from backend
        // Each card gets DIFFERENT photos for variety
        // ============================================
        
        // Helper: Convert image set indices to PhotoItems
        func getPhotosFromSet(_ set: [ImageSetItem]?) -> [PhotoItem] {
            guard let set = set else { return [] }
            var photos: [PhotoItem] = []
            for item in set {
                if item.originalIndex < loadedImages.count {
                    photos.append(loadedImages[item.originalIndex])
                }
            }
            return Array(photos.prefix(targetPhotoCount))
        }
        
        // Fallback: Use selected images if imageSets not available
        func getFallbackPhotos() -> [PhotoItem] {
            var photos: [PhotoItem] = []
            for selectedImage in response.selectedImages {
                if selectedImage.originalIndex < loadedImages.count {
                    photos.append(loadedImages[selectedImage.originalIndex])
                }
            }
            
            // Apply carousel order if available
            if let carouselOrder = response.carouselOrder?.suggestedOrder, !carouselOrder.isEmpty {
                var orderedPhotos: [PhotoItem] = []
                for index in carouselOrder {
                    if index < photos.count {
                        orderedPhotos.append(photos[index])
                    }
                }
                if orderedPhotos.count == photos.count {
                    photos = orderedPhotos
                }
            }
            
            return Array(photos.prefix(targetPhotoCount))
        }
        
        // Get 3 distinct photo sets
        let perfectMatchPhotos = getPhotosFromSet(response.imageSets?.perfectMatch)
        let creativeMixPhotos = getPhotosFromSet(response.imageSets?.creativeMix)
        let storySequencePhotos = getPhotosFromSet(response.imageSets?.storySequence)
        
        // Use fallback if imageSets not available
        let set1 = perfectMatchPhotos.isEmpty ? getFallbackPhotos() : perfectMatchPhotos
        let set2 = creativeMixPhotos.isEmpty ? Array(set1.shuffled()) : creativeMixPhotos
        let set3 = storySequencePhotos.isEmpty ? Array(set1.shuffled()) : storySequencePhotos
        
        if type == .musicMatch {
            // For music match, show each song as a separate option
            for song in songs.prefix(5) {
                let title = song.matchReason?.isEmpty == false
                    ? song.matchReason!
                    : (selectedMusicStyle?.localizedName(using: lm) ?? lm.text("music_style_auto"))
                results.append(CuratedOption(
                    title: title,
                    description: "",
                    photos: set1,
                    song: song,
                    caption: nil,
                    postType: type,
                    storyLayoutPref: nil
                ))
            }
        } else {
            // CARD 1: Perfect Match - Top scoring photos
            let primaryTitle = response.vibe.primary ?? lm.text("title_perfect")
            // Keep this short; don't show long AI reasoning text on the card.
            let primaryDesc = ""
            
            results.append(CuratedOption(
                title: primaryTitle,
                description: primaryDesc,
                photos: set1,  // DISTINCT SET 1
                song: song1,
                caption: finalCaption1,
                postType: type,
                storyLayoutPref: type == .story ? selectedStoryLayout : nil
            ))
            
            // CARD 2: Creative Mix - Different combination
            let altTitle = response.vibe.secondary ?? lm.text("title_alt")
            
            results.append(CuratedOption(
                title: altTitle,
                description: lm.text("desc_alt"),
                photos: set2,  // DISTINCT SET 2
                song: song2,
                caption: finalCaption2,
                postType: type,
                storyLayoutPref: type == .story ? selectedStoryLayout : nil
            ))
            
            // CARD 3: Story Sequence - Chronological/variety
            results.append(CuratedOption(
                title: lm.text("title_bold"),
                description: lm.text("desc_bold"),
                photos: set3,  // DISTINCT SET 3
                song: song3,
                caption: finalCaption3,
                postType: type,
                storyLayoutPref: type == .story ? selectedStoryLayout : nil
            ))
        }
        
        return results
    }
    
    // MARK: - Fallback Mock Results (for offline/demo mode)
    private func generateMockResults() {
        guard let category = selectedCategory, let type = selectedPostType else { return }
        var results: [CuratedOption] = []
        let titleKeys = ["title_perfect", "title_alt", "title_bold"]
        let descKeys = ["desc_perfect", "desc_alt", "desc_bold"]
        let musicReasons = ["reason_energetic", "reason_chill", "reason_emotional", "reason_nostalgic", "reason_dark"]
        let loopCount = (type == .musicMatch) ? 5 : 3
        
        for i in 0..<loopCount {
            var selectedForThisOption: [PhotoItem] = []
            if type == .musicMatch {
                selectedForThisOption = loadedImages
            } else {
                var availablePhotos = loadedImages
                if availablePhotos.count >= targetPhotoCount { availablePhotos = availablePhotos.shuffled() }
                selectedForThisOption = Array(availablePhotos.prefix(targetPhotoCount))
            }
            
            let title: String
            if type == .musicMatch {
                let reasonKey = musicReasons[i % musicReasons.count]
                title = lm.text(reasonKey)
            } else {
                title = lm.text(titleKeys[i % titleKeys.count])
            }
            
            let desc = (type == .musicMatch) ? "" : lm.text(descKeys[i % descKeys.count])
            var generatedCaption: String? = nil
            if needsCaption && type == .post { generatedCaption = getMockCaption(for: category, variant: i) }
            
            var suggestedSong: Song? = nil
            if needsMusic || type == .musicMatch {
                suggestedSong = getSongSuggestion(for: category, variant: i)
            }
            
            results.append(
                CuratedOption(
                    title: title,
                    description: desc,
                    photos: selectedForThisOption,
                    song: suggestedSong,
                    caption: generatedCaption,
                    postType: type,
                    storyLayoutPref: type == .story ? selectedStoryLayout : nil
                )
            )
        }
        self.curatedResults = results
    }
    
    private func getDefaultSessionName() -> String {
        if selectedCategory == .custom { return customVibeText }
        return selectedCategory?.localizedName(using: lm) ?? "Mix"
    }
    
    private func getMockCaption(for category: VibeCategory, variant: Int) -> String {
        switch category {
        case .summer: return "Summer state of mind ☀️🌊"
        case .winter: return "Winter wonderland ☃️"
        case .nature: return "Lost in green 🌿"
        case .party: return "About last night 🎉"
        case .darkAcademia: return "Coffee & books ☕️"
        case .minimalist: return "Less is more ⚪️"
        case .custom: return "Custom vibe ✨"
        }
    }
    
    private func getSongSuggestion(for category: VibeCategory, variant: Int) -> Song {
        return Song(title: "Song \(variant + 1)", artist: "Artist")
    }
    
    private func loadImages(from items: [PhotosPickerItem]) async {
        var newImages: [PhotoItem] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) {
                newImages.append(PhotoItem(imageData: data))
            }
        }
        DispatchQueue.main.async { self.loadedImages = newImages }
    }
    
    private func reset() {
        currentScreen = .onboarding
        selectedPostType = nil
        targetPhotoCount = 1
        sliderValue = 1.0
        selectedStoryLayout = .vertical
        selectedPhotoItems = []
        loadedImages = []
        curatedResults = []
        progressValue = 0.0
        needsCaption = false
        customVibeText = ""
        customMusicText = ""
        selectedMusicStyle = nil
        sessionShuffleCount = 0
    }
    
    private func storyCountButton(count: Int) -> some View {
        let isLocked = count > 1 && !userManager.userPlan.canUseAdvancedStoryLayouts
        return Button(action: {
            if isLocked { showPaywall = true }
            else {
                targetPhotoCount = count
                if count == 4 { selectedStoryLayout = .grid }
                if count == 1 { selectedStoryLayout = .vertical }
            }
        }) {
            VStack {
                if isLocked { Image(systemName: "lock.fill").font(.title2) }
                else { Text("\(count)").font(.largeTitle.bold()) }
                Text(lm.text("photo_count")).font(.caption)
            }
            .frame(width: 80, height: 100)
            .background(targetPhotoCount == count ? Color.purple : containerColor)
            .foregroundColor(targetPhotoCount == count ? .white : (isLocked ? .gray : textColor))
            .cornerRadius(20)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(targetPhotoCount == count ? Color.white : Color.clear, lineWidth: 2))
        }
    }
    
    private func categoryButton(_ category: VibeCategory) -> some View {
        Button(action: { selectedCategory = category }) {
            Text(category.localizedName(using: lm))
                .fontWeight(.medium)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(selectedCategory == category ? Color.purple : containerColor)
                .foregroundColor(selectedCategory == category ? .white : textColor)
                .cornerRadius(25)
                .overlay(RoundedRectangle(cornerRadius: 25).stroke(selectedCategory == category ? Color.purple : Color.clear, lineWidth: 2))
        }
    }
}
