import SwiftUI

// MARK: - SPLASH SCREEN
struct SplashView: View {
    @Binding var isActive: Screen
    @State private var scale = 0.8
    @State private var opacity = 0.5
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                if let _ = UIImage(named: "AppIconImage") {
                    Image("AppIconImage")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 150, height: 150)
                        .cornerRadius(30)
                } else {
                    Image(systemName: "camera.aperture")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 120, height: 120)
                        .foregroundColor(.purple)
                }
                Text("CREATO")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
            }
            .scaleEffect(scale)
            .opacity(opacity)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5)) {
                scale = 1.1
                opacity = 1.0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                withAnimation(.easeOut(duration: 0.5)) {
                    isActive = .login
                }
            }
        }
    }
}

// MARK: - PLAN KARTI
struct PlanCard: View {
    let plan: SubscriptionPlan
    let color: Color
    let action: () -> Void
    @EnvironmentObject var lm: LocalizationManager
    
    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(plan.rawValue.capitalized).font(.title2).bold()
                    ForEach(plan.features(using: lm), id: \.self) { feature in
                        HStack {
                            Image(systemName: "checkmark.circle.fill").font(.caption)
                            Text(feature).font(.caption)
                        }
                    }
                }
                Spacer()
                Text(plan.price).font(.headline)
            }
            .foregroundColor(.white)
            .padding(20)
            .background(color)
            .cornerRadius(20)
            .shadow(radius: 5)
        }
    }
}

// MARK: - BUTONLAR
struct ModernSelectionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let accentColor: Color
    let containerColor: Color
    let textColor: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 32))
                    .foregroundColor(accentColor)
                    .padding(12)
                    .background(accentColor.opacity(0.2))
                    .clipShape(Circle())
                
                Spacer()
                
                Text(title)
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(textColor)
                
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(textColor.opacity(0.7))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(containerColor)
            .cornerRadius(24)
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(accentColor.opacity(0.3), lineWidth: 1)
            )
        }
    }
}

struct FilterButton: View {
    let title: String
    let type: PostType
    let selected: PostType
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.bold)
                .padding(.vertical, 8)
                .padding(.horizontal, 16)
                .background(selected == type ? Color.orange : Color.clear)
                .foregroundColor(selected == type ? .white : .gray)
                .cornerRadius(20)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(selected == type ? Color.clear : Color.gray.opacity(0.3), lineWidth: 1)
                )
        }
    }
}

// MARK: - SONUÇ KARTI
struct ResultCard: View {
    let option: CuratedOption
    let sessionID: UUID
    let defaultName: String
    let textColor: Color
    let containerColor: Color
    var onPreviewTap: () -> Void
    
    @EnvironmentObject var lm: LocalizationManager
    @EnvironmentObject var savedManager: SavedManager
    @EnvironmentObject var userManager: UserManager
    @State private var showLimitAlert = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(option.title)
                        .font(.title2.bold())
                        .foregroundColor(textColor)
                    if !option.description.isEmpty {
                        Text(option.description)
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }
                }
                Spacer()
                
                Button(action: {
                    withAnimation {
                        let success = savedManager.toggleSave(
                            option: option,
                            sessionID: sessionID,
                            type: option.postType,
                            defaultName: defaultName,
                            userPlan: userManager.userPlan
                        )
                        if !success {
                            showLimitAlert = true
                        } else if UserDefaults.standard.bool(forKey: "isHapticsEnabled") {
                            HapticManager.shared.impact(style: .medium)
                        }
                    }
                }) {
                    Image(systemName: savedManager.isSaved(optionID: option.id) ? "bookmark.fill" : "bookmark")
                        .font(.title2)
                        .foregroundColor(savedManager.isSaved(optionID: option.id) ? .orange : textColor.opacity(0.5))
                        .padding(10)
                        .background(containerColor)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal)
            
            if option.postType != .musicMatch {
                Group {
                    if option.postType == .story {
                        StoryCanvasView(photos: option.photos, layoutPref: option.storyLayoutPref)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .frame(height: 500)
                            .cornerRadius(15)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(option.photos) { photo in
                                    photo.image
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 250, height: 250)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
                .onTapGesture {
                    onPreviewTap()
                }
            }
            
            if let caption = option.caption {
                HStack(alignment: .top) {
                    Text(caption)
                        .font(.callout)
                        .foregroundColor(textColor)
                        .padding(12)
                    Spacer()
                    Button(action: {
                        UIPasteboard.general.string = caption
                    }) {
                        Image(systemName: "doc.on.doc")
                            .foregroundColor(.blue)
                            .padding(10)
                            .background(Color.blue.opacity(0.1))
                            .cornerRadius(10)
                    }
                    .padding(8)
                }
                .background(containerColor.opacity(0.8))
                .cornerRadius(15)
                .padding(.horizontal)
            }
            
            if let song = option.song {
                MusicPlayerView(song: song, textColor: textColor, containerColor: Color.black.opacity(0.3))
                    .padding(.horizontal)
            }
        }
        .padding(.vertical)
        .background(containerColor)
        .cornerRadius(24)
        .padding(.horizontal)
        .alert(lm.text("save_limit_reached"), isPresented: $showLimitAlert) {
            Button("OK", role: .cancel) { }
        }
    }
}

struct StoryCanvasView: View {
    let photos: [PhotoItem]
    let layoutPref: StoryLayoutPreference?
    
    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            ZStack(alignment: .center) {
                Color.black
                switch photos.count {
                case 1:
                    photos[0].image.resizable().scaledToFill().frame(width: w, height: h, alignment: .center).clipped()
                case 2:
                    if layoutPref == .horizontal {
                        HStack(spacing: 2) {
                            photos[0].image.resizable().scaledToFill().frame(width: w/2, height: h, alignment: .center).clipped()
                            photos[1].image.resizable().scaledToFill().frame(width: w/2, height: h, alignment: .center).clipped()
                        }
                    } else {
                        VStack(spacing: 2) {
                            photos[0].image.resizable().scaledToFill().frame(width: w, height: h/2, alignment: .center).clipped()
                            photos[1].image.resizable().scaledToFill().frame(width: w, height: h/2, alignment: .center).clipped()
                        }
                    }
                case 4:
                    VStack(spacing: 2) {
                        HStack(spacing: 2) {
                            photos[0].image.resizable().scaledToFill().frame(width: w/2, height: h/2, alignment: .center).clipped()
                            photos[1].image.resizable().scaledToFill().frame(width: w/2, height: h/2, alignment: .center).clipped()
                        }
                        HStack(spacing: 2) {
                            photos[2].image.resizable().scaledToFill().frame(width: w/2, height: h/2, alignment: .center).clipped()
                            photos[3].image.resizable().scaledToFill().frame(width: w/2, height: h/2, alignment: .center).clipped()
                        }
                    }
                default:
                    if photos.count > 0 {
                        photos[0].image.resizable().scaledToFill().frame(width: w, height: h, alignment: .center).clipped()
                    }
                }
            }
            .frame(width: w, height: h, alignment: .center)
        }
        .aspectRatio(9/16, contentMode: .fit)
    }
}

struct MusicPlayerView: View {
    let song: Song
    var textColor: Color = .white
    var containerColor: Color = Color.black.opacity(0.3)

    @State private var showConnectAlert = false

    private var connectedPlatform: MusicPlatform? {
        guard let raw = UserDefaults.standard.string(forKey: "connectedMusicPlatform") else { return nil }
        return MusicPlatform(rawValue: raw)
    }

    var body: some View {
        Button(action: openSong) {
            HStack(spacing: 15) {
                ZStack {
                    if let artURL = song.albumArt.flatMap({ URL(string: $0) }) {
                        AsyncImage(url: artURL) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().aspectRatio(contentMode: .fill)
                            default:
                                albumArtPlaceholder
                            }
                        }
                        .frame(width: 50, height: 50)
                        .cornerRadius(8)
                    } else {
                        albumArtPlaceholder
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title).font(.headline).foregroundColor(textColor).lineLimit(1)
                    Text(song.artist).font(.caption).foregroundColor(.gray).lineLimit(1)
                    if let platform = connectedPlatform {
                        HStack(spacing: 4) {
                            Image(systemName: platform.iconName)
                                .font(.caption2)
                                .foregroundColor(.gray)
                            Text(platform.displayName)
                                .font(.caption2)
                                .foregroundColor(.gray)
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.forward.app")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            .padding(12)
            .background(containerColor)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.1), lineWidth: 1)
            )
        }
        .alert(
            Text("Music Account"),
            isPresented: $showConnectAlert,
            actions: { Button("OK", role: .cancel) { } },
            message: { Text(connectAlertMessage) }
        )
    }

    private var connectAlertMessage: String {
        let lang = (UserDefaults.standard.string(forKey: "selectedLanguage") ?? "en")
        if lang == "tr" {
            return "Şarkıları açmak için profilinden bir müzik hesabı bağla."
        }
        return "Please connect a music account in your profile to open songs."
    }

    private var albumArtPlaceholder: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 50, height: 50)
            .cornerRadius(8)
            .overlay(Image(systemName: "music.note").foregroundColor(.white))
    }

    private func openSong() {
        guard let platform = connectedPlatform else {
            showConnectAlert = true
            return
        }

        guard let url = song.deepLinkURL(for: platform) else { return }

        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
        } else {
            let query = "\(song.title) \(song.artist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let fallback: URL? = {
                switch platform {
                case .spotify:
                    return URL(string: "https://open.spotify.com/search/\(query)")
                case .appleMusic:
                    return URL(string: "https://music.apple.com/search?term=\(query)")
                }
            }()
            if let fallback { UIApplication.shared.open(fallback) }
        }
    }
}

// MARK: - MUSIC ACCOUNT SECTION (Profile Edit)
struct MusicAccountSection: View {
    var containerColor: Color
    var textColor: Color

    @EnvironmentObject var lm: LocalizationManager
    @State private var connectedPlatform: MusicPlatform? = {
        guard let raw = UserDefaults.standard.string(forKey: "connectedMusicPlatform") else { return nil }
        return MusicPlatform(rawValue: raw)
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(lm.text("music_account"))
                .font(.subheadline.weight(.semibold))
                .foregroundColor(textColor.opacity(0.7))
                .padding(.top, 8)

            MusicAccountRow(
                platform: .spotify,
                isConnected: connectedPlatform == .spotify,
                containerColor: containerColor,
                textColor: textColor,
                onConnect: { connect(.spotify) },
                onDisconnect: { disconnect() }
            )

            MusicAccountRow(
                platform: .appleMusic,
                isConnected: connectedPlatform == .appleMusic,
                containerColor: containerColor,
                textColor: textColor,
                onConnect: { connect(.appleMusic) },
                onDisconnect: { disconnect() }
            )
        }
    }

    private func connect(_ platform: MusicPlatform) {
        UserDefaults.standard.set(platform.rawValue, forKey: "connectedMusicPlatform")
        withAnimation { connectedPlatform = platform }
    }

    private func disconnect() {
        UserDefaults.standard.removeObject(forKey: "connectedMusicPlatform")
        withAnimation { connectedPlatform = nil }
    }
}

private struct MusicAccountRow: View {
    let platform: MusicPlatform
    let isConnected: Bool
    var containerColor: Color
    var textColor: Color
    var onConnect: () -> Void
    var onDisconnect: () -> Void

    @EnvironmentObject var lm: LocalizationManager

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(platform == .spotify ? Color.green : Color.pink)
                    .frame(width: 38, height: 38)
                Image(systemName: platform.iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(platform.displayName)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(textColor)
                Text(isConnected ? lm.text("music_connected") : lm.text("music_not_connected"))
                    .font(.caption)
                    .foregroundColor(isConnected ? .green : .gray)
            }

            Spacer()

            if isConnected {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Button(action: onDisconnect) {
                        Text(lm.text("music_disconnect"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red.opacity(0.12))
                            .cornerRadius(8)
                    }
                }
            } else {
                Button(action: onConnect) {
                    Text(lm.text("music_connect"))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.purple)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.purple.opacity(0.12))
                        .cornerRadius(8)
                }
            }
        }
        .padding(12)
        .background(containerColor)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isConnected ? Color.green.opacity(0.3) : Color.white.opacity(0.06), lineWidth: 1)
        )
    }
}

// MARK: - ANİMASYONLU ARKA PLAN (Sakinleştirilmiş)
struct AnimatedWavyBackground: View {
    @State private var animate = false
    
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.blue.opacity(0.6), Color.purple.opacity(0.6)],
                startPoint: animate ? .topLeading : .bottomLeading,
                endPoint: animate ? .bottomTrailing : .topTrailing
            )
            LinearGradient(
                colors: [Color.cyan.opacity(0.3), Color.pink.opacity(0.3)],
                startPoint: animate ? .bottomLeading : .topLeading,
                endPoint: animate ? .topTrailing : .bottomTrailing
            )
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 8.0).repeatForever(autoreverses: true)) {
                animate.toggle()
            }
        }
        .ignoresSafeArea()
    }
}

struct AnimatedMusicNotes: View {
    @State private var offset1: CGFloat = 0
    @State private var offset2: CGFloat = 0
    @State private var offset3: CGFloat = 0
    
    var body: some View {
        HStack(spacing: -3) {
            Image(systemName: "music.note")
                .offset(y: offset1)
                .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { offset1 = -5 } }
            Image(systemName: "music.note")
                .offset(y: offset2)
                .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true).delay(0.2)) { offset2 = -5 } }
            Image(systemName: "music.note")
                .offset(y: offset3)
                .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true).delay(0.4)) { offset3 = -5 } }
        }
        .font(.title)
    }
}
