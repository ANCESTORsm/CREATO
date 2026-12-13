import SwiftUI
import UIKit

// MARK: - 1. LOGIN VIEW (BACKEND INTEGRATED)
struct LoginView: View {
    @EnvironmentObject var userManager: UserManager
    @EnvironmentObject var lm: LocalizationManager
    var textColor: Color
    var containerColor: Color
    @Binding var currentScreen: Screen
    
    @State private var isEmailLoginMode = false
    @State private var emailInput = ""
    @State private var passwordInput = ""
    @State private var showError = false
    @State private var isLoading = false
    @State private var errorMessage = ""

    private var isEmailValid: Bool { emailInput.isEmpty ? true : emailInput.isValidEmail }
    
    var body: some View {
        ZStack {
            VStack(spacing: 30) {
                Spacer()
                
                // Logo & Title
                VStack(spacing: 20) {
                    if let _ = UIImage(named: "AppIconImage") {
                        Image("AppIconImage")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 120, height: 120)
                            .cornerRadius(25)
                    } else {
                        Image(systemName: "camera.aperture")
                            .font(.system(size: 80))
                            .foregroundColor(.purple)
                    }
                    Text("CREATO")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundColor(textColor)
                    Text(lm.text("login_subtitle"))
                        .font(.title3)
                        .foregroundColor(.gray)
                }
                
                Spacer()
                
                // Login Options
                VStack(spacing: 15) {
                    if isEmailLoginMode {
	                        VStack(spacing: 12) {
	                            TextField(lm.text("lbl_email_input"), text: $emailInput)
	                                .keyboardType(.emailAddress)
	                                .autocapitalization(.none)
	                                .textInputAutocapitalization(.never)
	                                .autocorrectionDisabled(true)
	                                .foregroundColor(textColor)
	                                .tint(textColor)
	                                .padding()
	                                .background(containerColor)
	                                .cornerRadius(10)
	                                .overlay(
	                                    RoundedRectangle(cornerRadius: 10)
	                                        .stroke((!emailInput.isEmpty && !isEmailValid) ? Color.red : Color.clear, lineWidth: 1)
	                                )

	                            if !emailInput.isEmpty && !isEmailValid {
	                                Text(lm.text("email_error"))
	                                    .font(.caption)
	                                    .foregroundColor(.red)
	                                    .frame(maxWidth: .infinity, alignment: .leading)
	                            }
                            
                            SecureField(lm.text("lbl_password"), text: $passwordInput)
                                .foregroundColor(textColor)
                                .tint(textColor)
                                .padding()
                                .background(containerColor)
                                .cornerRadius(10)
                            
                            Button(action: { loginWithEmail() }) {
                                HStack {
                                    if isLoading {
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    }
                                    Text(lm.text("continue"))
                                        .bold()
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.purple)
                                .cornerRadius(15)
	                            }
	                            .disabled(isLoading || emailInput.isEmpty || passwordInput.isEmpty || !emailInput.isValidEmail)
                            
                            Button(action: { withAnimation { isEmailLoginMode = false } }) {
                                Text(lm.text("back"))
                                    .foregroundColor(.gray)
                            }
                        }
                        .padding(.horizontal)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        // ============================================
                        // SOCIAL LOGIN DISABLED - Using Email/Password only
                        // ============================================
                        
                        /* DISABLED: Apple Sign In
                        LoginButton(icon: "applelogo", title: lm.text("login_apple"), color: .black) {
                            loginWithApple()
                        }
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.3), lineWidth: 1))
                        */
                        
                        /* DISABLED: Google Sign In
                        LoginButton(icon: "g.circle.fill", title: lm.text("login_google"), color: .red) {
                            loginWithGoogle()
                        }
                        */
                        
                        // Email Login (PRIMARY)
                        LoginButton(icon: "envelope.fill", title: lm.text("login_email"), color: .purple) {
                            withAnimation { isEmailLoginMode = true }
                        }
                        
                        // Sign Up
                        Button(action: { withAnimation { currentScreen = .signup } }) {
                            Text(lm.text("create_account"))
                                .bold()
                                .foregroundColor(.purple)
                        }
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, 30)
                
                Spacer()
            }
            
            // Loading overlay
            if isLoading {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .allowsHitTesting(true)
            }
        }
        .alert(isPresented: $showError) {
            Alert(
                title: Text(lm.text("login_error_title")),
                message: Text(errorMessage.isEmpty ? lm.text("login_error_msg") : errorMessage),
                dismissButton: .default(Text("OK"))
            )
        }
    }
    
    // MARK: - Login Methods
    
    private func loginWithEmail() {
        isLoading = true
        
        Task {
            let success = await userManager.loginWithBackend(email: emailInput, password: passwordInput)
            
            await MainActor.run {
                isLoading = false
                if !success {
                    // Show specific error message from backend
                    let error = userManager.authError ?? lm.text("login_error_msg")
                    
                    // Map error codes to user-friendly messages
                    if error.contains("not found") || error.contains("USER_NOT_FOUND") || error.contains("password") || error.contains("INVALID_PASSWORD") {
                        // Security + UX: don't reveal whether the email exists.
                        errorMessage = lm.text("login_error_msg")
                    } else {
                        errorMessage = error
                    }
                    
                    showError = true
                }
            }
        }
    }
    
    /* DISABLED: Social Login Methods
    private func loginWithApple() { ... }
    private func loginWithGoogle() { ... }
    */
}

struct LoginButton: View {
    let icon: String
    let title: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                Text(title).fontWeight(.bold)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding()
            .background(color)
            .cornerRadius(15)
        }
    }
}

// MARK: - 2. SIGNUP VIEW (BACKEND INTEGRATED)
struct SignupView: View {
    @EnvironmentObject var userManager: UserManager
    @EnvironmentObject var lm: LocalizationManager
    var textColor: Color
    var containerColor: Color
    @Binding var currentScreen: Screen
    
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isLoading = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var emailInUse = false
    
    var isEmailValid: Bool { email.isValidEmail }
    var isPasswordValid: Bool { password.isValidPassword }
    var isPasswordMatch: Bool { !password.isEmpty && password == confirmPassword }
    var canProceed: Bool { isEmailValid && isPasswordValid && isPasswordMatch && !isLoading }
    
    var body: some View {
        ZStack {
            VStack(spacing: 20) {
                // Back button
                HStack {
                    Button(action: { withAnimation { currentScreen = .login } }) {
                        Image(systemName: "chevron.left")
                            .font(.title2)
                            .foregroundColor(textColor)
                    }
                    Spacer()
                }
                .padding()
                
                // Title
                Text(lm.text("signup_title"))
                    .font(.largeTitle.bold())
                    .foregroundColor(textColor)
                
                // Form
                VStack(spacing: 20) {
                    // Email field
                    VStack(alignment: .leading, spacing: 6) {
                        TextField(lm.text("lbl_email_input"), text: $email)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .padding()
                            .background(containerColor)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(((!email.isEmpty && !isEmailValid) || emailInUse) ? Color.red : Color.clear, lineWidth: 1)
                            )
                            .onChange(of: email) { _, _ in
                                emailInUse = false
                            }
                        
                        if !email.isEmpty && !isEmailValid {
                            Text(lm.text("email_error"))
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        if emailInUse {
                            Text(lm.language == .turkish ? "Bu e-posta zaten kullanımda." : "This email is already in use.")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    
                    // Password field
                    VStack(alignment: .leading, spacing: 6) {
                        SecureField(lm.text("lbl_password"), text: $password)
                            .padding()
                            .background(containerColor)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke((!password.isEmpty && !isPasswordValid) ? Color.red : Color.clear, lineWidth: 1)
                            )
                        
                        HStack {
                            Image(systemName: isPasswordValid ? "checkmark.circle.fill" : "info.circle")
                            Text(lm.text("pass_rule"))
                        }
                        .font(.caption)
                        .foregroundColor(isPasswordValid ? .green : .gray)
                    }

                    // Confirm Password
                    VStack(alignment: .leading, spacing: 6) {
                        SecureField(lm.language == .turkish ? "Şifre (Tekrar)" : "Confirm Password", text: $confirmPassword)
                            .padding()
                            .background(containerColor)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke((!confirmPassword.isEmpty && !isPasswordMatch) ? Color.red : Color.clear, lineWidth: 1)
                            )

                        if !confirmPassword.isEmpty && !isPasswordMatch {
                            Text(lm.language == .turkish ? "Şifreler eşleşmiyor." : "Passwords do not match.")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
                .padding(.horizontal)
                
                Spacer()
                
                // Register button
                Button(action: { registerWithBackend() }) {
                    HStack {
                        if isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                        Text(lm.text("signup_btn"))
                            .bold()
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(canProceed ? Color.purple : Color.gray.opacity(0.5))
                    .cornerRadius(15)
                }
                .padding()
                .disabled(!canProceed)
            }
            
            // Loading overlay
            if isLoading {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .allowsHitTesting(true)
            }
        }
        .alert(isPresented: $showError) {
            Alert(
                title: Text("Registration Error"),
                message: Text(errorMessage),
                dismissButton: .default(Text("OK"))
            )
        }
    }
    
    private func registerWithBackend() {
        isLoading = true
        
        Task {
            let success = await userManager.registerWithBackend(email: email, password: password)
            
            await MainActor.run {
                isLoading = false
                
                if success {
                    // ============================================
                    // NAVIGATION FLOW: Signup -> UserDetails -> Legal -> Paywall -> Onboarding
                    // Don't auto-complete onboarding, force user through flow
                    // ============================================
                    userManager.hasEnteredDetails = false
                    userManager.hasAcceptedLegal = false
                    userManager.hasSeenOnboardingPaywall = false
                    userManager.isLoggedIn = false  // Will be set true after completing flow
                    
                    withAnimation { currentScreen = .userDetailsInput }
                } else {
                    // Show specific error for email already exists
                    let error = userManager.authError ?? "Registration failed. Please try again."
                    
                    if error.contains("already") || error.contains("EMAIL_EXISTS") || error.contains("409") {
                        emailInUse = true
                        errorMessage = lm.language == .turkish
                            ? "Bu e-posta adresi zaten kullanımda."
                            : "This email is already in use. Please login instead."
                    } else {
                        errorMessage = error
                    }
                    
                    showError = true
                }
            }
        }
    }
}

// MARK: - 3. USER DETAILS INPUT
struct UserDetailsInputView: View {
    @EnvironmentObject var userManager: UserManager
    @EnvironmentObject var lm: LocalizationManager
    var textColor: Color
    var containerColor: Color
    @Binding var currentScreen: Screen

    @State private var name = ""
    @State private var surname = ""
    @State private var selectedCountry: Country = Country.defaultForDevice()
    @State private var areaCode = "+90"
    @State private var phone = ""
    @State private var isSaving = false
    @State private var saveError: String?

    var isPhoneValid: Bool { phone.isValidPhone(minDigits: selectedCountry.minDigits, maxDigits: selectedCountry.maxDigits) }
    var isFormValid: Bool { !name.isEmpty && !surname.isEmpty && isPhoneValid }

    private struct Country: Identifiable, Hashable {
        let code: String
        let dialCode: String
        let minDigits: Int
        let maxDigits: Int
        let nameTr: String
        let nameEn: String
        var id: String { code }

        func displayName(using lm: LocalizationManager) -> String {
            let name = (lm.language == .turkish ? nameTr : nameEn)
            return "\(name) \(dialCode)"
        }

        static func defaultForDevice() -> Country {
            let region = (Locale.current.region?.identifier ?? "US").uppercased()
            return countries.first(where: { $0.code == region }) ?? countries.first(where: { $0.code == "TR" }) ?? countries.first!
        }

        static let countries: [Country] = [
            Country(code: "TR", dialCode: "+90", minDigits: 10, maxDigits: 10, nameTr: "Türkiye", nameEn: "Turkey"),
            Country(code: "US", dialCode: "+1", minDigits: 10, maxDigits: 10, nameTr: "Amerika", nameEn: "United States"),
            Country(code: "GB", dialCode: "+44", minDigits: 10, maxDigits: 10, nameTr: "Birleşik Krallık", nameEn: "United Kingdom"),
            Country(code: "DE", dialCode: "+49", minDigits: 10, maxDigits: 11, nameTr: "Almanya", nameEn: "Germany"),
            Country(code: "FR", dialCode: "+33", minDigits: 9, maxDigits: 9, nameTr: "Fransa", nameEn: "France"),
            Country(code: "NL", dialCode: "+31", minDigits: 9, maxDigits: 9, nameTr: "Hollanda", nameEn: "Netherlands"),
            Country(code: "ES", dialCode: "+34", minDigits: 9, maxDigits: 9, nameTr: "İspanya", nameEn: "Spain"),
            Country(code: "IT", dialCode: "+39", minDigits: 9, maxDigits: 10, nameTr: "İtalya", nameEn: "Italy"),
            Country(code: "AE", dialCode: "+971", minDigits: 9, maxDigits: 9, nameTr: "BAE", nameEn: "UAE"),
            Country(code: "SA", dialCode: "+966", minDigits: 9, maxDigits: 9, nameTr: "Suudi Arabistan", nameEn: "Saudi Arabia")
        ]
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text(lm.text("details_title"))
                .font(.largeTitle.bold())
                .foregroundColor(textColor)

                VStack(spacing: 15) {
                    // Country + phone
                    VStack(alignment: .leading, spacing: 8) {
                        Text(lm.language == .turkish ? "Ülke" : "Country")
                            .font(.caption)
                            .foregroundColor(textColor.opacity(0.7))

                        Menu {
                            ForEach(Country.countries) { country in
                                Button(action: { selectCountry(country) }) {
                                    Text(country.displayName(using: lm))
                                }
                            }
                        } label: {
                            HStack {
                                Text(selectedCountry.displayName(using: lm))
                                    .foregroundColor(textColor)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .foregroundColor(textColor.opacity(0.6))
                            }
                            .padding()
                            .background(containerColor)
                            .cornerRadius(10)
                        }
                    }

                    TextField(lm.text("lbl_name"), text: $name)
                        .padding()
                        .background(containerColor)
                        .cornerRadius(10)
                    TextField(lm.text("lbl_surname"), text: $surname)
                        .padding()
                        .background(containerColor)
                        .cornerRadius(10)
                    VStack(alignment: .leading) {
                        HStack {
                            Text(areaCode)
                                .font(.headline)
                                .foregroundColor(textColor)
                                .frame(width: 70)
                                .padding(.vertical, 12)
                                .background(containerColor)
                                .cornerRadius(10)
                            TextField(lm.text("lbl_phone"), text: $phone)
                                .keyboardType(.numberPad)
                                .padding()
                                .background(containerColor)
                                .cornerRadius(10)
                                .onChange(of: phone) { _, newValue in
                                    let digits = newValue.filter(\.isNumber)
                                    let capped = String(digits.prefix(selectedCountry.maxDigits))
                                    if capped != newValue { phone = capped }
                                }
                        }
                        if !phone.isEmpty && !isPhoneValid {
                            Text(lm.language == .turkish
                                 ? "Telefon numarası en az \(selectedCountry.minDigits) haneli olmalı."
                                 : "Phone number must be at least \(selectedCountry.minDigits) digits.")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
            .padding(.horizontal)

            Spacer()

            Button(action: submitDetails) {
                HStack {
                    if isSaving {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    }
                    Text(lm.text("details_save")).bold()
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(isFormValid ? Color.purple : Color.gray.opacity(0.5))
                .cornerRadius(15)
            }
            .padding()
            .disabled(!isFormValid || isSaving)
        }
        .onAppear {
            name = userManager.name
            surname = userManager.surname
            if let match = Country.countries.first(where: { $0.dialCode == userManager.areaCode }) {
                selectedCountry = match
            } else {
                selectedCountry = Country.defaultForDevice()
            }
            areaCode = selectedCountry.dialCode
            phone = userManager.phone
            userManager.phoneMinDigits = selectedCountry.minDigits
        }
        .alert("Error", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(saveError ?? "")
        }
    }

    private func submitDetails() {
        guard isFormValid else { return }
        isSaving = true
        Task {
            await MainActor.run {
                userManager.phoneMinDigits = selectedCountry.minDigits
            }
            let success = await userManager.saveDetails(name: name, surname: surname, areaCode: areaCode, phone: phone)
            await MainActor.run {
                isSaving = false
                if success {
                    withAnimation { currentScreen = .legal }
                } else {
                    saveError = userManager.authError ?? lm.text("login_error_msg")
                }
            }
        }
    }

    private func selectCountry(_ country: Country) {
        selectedCountry = country
        areaCode = country.dialCode
        userManager.phoneMinDigits = country.minDigits

        // Keep digits only and cap to max length for the selected country.
        let digits = phone.filter(\.isNumber)
        phone = String(digits.prefix(country.maxDigits))
    }
}


// MARK: - 4. LEGAL VIEW
struct LegalView: View {
    @EnvironmentObject var userManager: UserManager
    @EnvironmentObject var lm: LocalizationManager
    var textColor: Color
    var containerColor: Color
    @Binding var currentScreen: Screen
    
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(systemName: "doc.text.fill")
                .font(.system(size: 60))
                .foregroundColor(.purple)
            
            Text("Legal")
                .font(.largeTitle.bold())
                .foregroundColor(textColor)
            
            Text("Lorem ipsum dolor sit amet...")
                .multilineTextAlignment(.center)
                .foregroundColor(.gray)
                .padding()
            
            Spacer()
            
            Button(action: {
                userManager.hasAcceptedLegal = true
                // ============================================
                // NAVIGATION: Legal -> Paywall (not directly to onboarding)
                // ============================================
                withAnimation { currentScreen = .paywall }
            }) {
                Text(lm.text("legal_accept"))
                    .bold()
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color.purple)
                    .foregroundColor(.white)
                    .cornerRadius(15)
            }
            .padding()
        }
    }
}

// MARK: - 5. PAYWALL VIEW (REAL STRIPE INTEGRATION)
struct PaywallView: View {
    var onClose: () -> Void
    var textColor: Color
    var containerColor: Color
    
    @EnvironmentObject var userManager: UserManager
    @EnvironmentObject var lm: LocalizationManager
    
    @State private var isLoading = false
    @State private var webAuth = WebAuthCoordinator()
    @State private var activeAlert: PaywallAlert? = nil

    enum PaywallAlert: Identifiable {
        case error(String)
        case cancel
        case resume
        case switchPlan(SubscriptionPlan, String)

        var id: String {
            switch self {
            case .error: return "error"
            case .cancel: return "cancel"
            case .resume: return "resume"
            case .switchPlan(let plan, let interval): return "switch_\(plan.rawValue)_\(interval)"
            }
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                // Close button
                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.largeTitle)
                            .foregroundColor(.gray)
                    }
                }
                .padding()
                
                // Title
                VStack(spacing: 10) {
                    Text(lm.text("paywall_title"))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(textColor)
                    Text(lm.text("paywall_subtitle"))
                        .font(.body)
                        .foregroundColor(.gray)
                }
                
                // Current status (show remaining credits for all plans)
                VStack(spacing: 10) {
                    let dailyLimit = max(userManager.dailyLimit, 1)
                    let progress = Double(dailyLimit - max(0, userManager.remainingAnalyses)) / Double(dailyLimit)
                    let isPaid = userManager.userPlan != .free
                    let isCanceling = userManager.cancelAtPeriodEnd || userManager.subscriptionStatus.lowercased() == "canceling"

                    HStack(alignment: .center, spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [.purple.opacity(0.9), .blue.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                            Image(systemName: "sparkles")
                                .foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(lm.language == .turkish ? "Planın" : "Your Plan")
                                .font(.caption)
                                .foregroundColor(textColor.opacity(0.7))
                            HStack(spacing: 8) {
                                Text(userManager.userPlan.rawValue.capitalized)
                                    .font(.headline.bold())
                                    .foregroundColor(textColor)
                                if isPaid {
                                    Text(isCanceling ? (lm.language == .turkish ? "İptal Ediliyor" : "Canceling") : (lm.language == .turkish ? "Aktif" : "Active"))
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background((isCanceling ? Color.orange : Color.green).opacity(0.18))
                                        .foregroundColor(isCanceling ? .orange : .green)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(lm.language == .turkish ? "Bugün Kalan" : "Remaining Today")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(textColor.opacity(0.9))
                            Spacer()
                            Text("\(userManager.remainingAnalyses)/\(dailyLimit)")
                                .font(.subheadline.bold())
                                .foregroundColor(textColor)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08)).frame(height: 8)
                                Capsule()
                                    .fill(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(12, CGFloat(progress) * geo.size.width), height: 8)
                            }
                        }
                        .frame(height: 8)
                    }

                    // Only show end date AFTER cancellation is scheduled
                    if isPaid, isCanceling, !userManager.subscriptionEndsAt.isEmpty {
                        HStack {
                            Image(systemName: "calendar")
                                .foregroundColor(.orange)
                            Text(lm.language == .turkish ? "Bitiş:" : "Ends:")
                                .foregroundColor(textColor.opacity(0.75))
                            Spacer()
                            Text(userManager.subscriptionEndsAt.prefix(10))
                                .foregroundColor(textColor.opacity(0.9))
                        }
                        .font(.subheadline)
                    }
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .fill(
                            LinearGradient(
                                colors: [containerColor.opacity(0.95), containerColor.opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .cornerRadius(15)
                
                // Plan cards - NO MOCK UPGRADE
                VStack(spacing: 20) {
                    // Free plan - just select, no purchase needed
                    PlanCardReal(
                        plan: .free,
                        color: .gray,
                        isCurrentPlan: userManager.userPlan == .free,
                        isLoading: false
                    ) {
                        // If user is on a paid plan, tapping Free means "cancel renewal" (no immediate downgrade)
                        if userManager.userPlan != .free {
                            if userManager.cancelAtPeriodEnd {
                                activeAlert = .resume
                            } else {
                                activeAlert = .cancel
                            }
                        } else {
                            userManager.setPaywallSeen()
                            userManager.completeOnboarding()
                            onClose()
                        }
                    }
                    
                    // Pro plan - Real Stripe checkout
                    PlanCardReal(
                        plan: .pro,
                        color: .blue,
                        isCurrentPlan: userManager.userPlan == .pro,
                        isLoading: isLoading
                    ) {
                        requestPurchasePlan(.pro, interval: "monthly")
                    }
                    
                    // Ultra plan - Real Stripe checkout
                    PlanCardReal(
                        plan: .ultra,
                        color: .purple,
                        isCurrentPlan: userManager.userPlan == .ultra,
                        isLoading: isLoading
                    ) {
                        requestPurchasePlan(.ultra, interval: "monthly")
                    }
                }
                .padding()

                // Cancel subscription (only for paid plans)
                if userManager.userPlan != .free {
                    if userManager.cancelAtPeriodEnd {
                        Button(action: { activeAlert = .resume }) {
                            Text(lm.language == .turkish ? "Aboneliği Devam Ettir" : "Resume Subscription")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.green.opacity(0.15))
                                .cornerRadius(16)
                        }
                        .padding(.horizontal)
                    } else {
                        Button(role: .destructive, action: { activeAlert = .cancel }) {
                            Text(lm.language == .turkish ? "Aboneliği İptal Et" : "Cancel Subscription")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.red.opacity(0.15))
                                .cornerRadius(16)
                        }
                        .padding(.horizontal)
                    }
                }
                
                // Continue with free
                Button(action: {
                    userManager.setPaywallSeen()
                    userManager.completeOnboarding()
                    onClose()
                }) {
                    Text(lm.language == .turkish ? "Ücretsiz Devam Et" : "Continue with Free")
                        .font(.footnote)
                        .foregroundColor(.gray)
                        .underline()
                }
                .padding(.bottom, 20)
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .error(let message):
                return Alert(
                    title: Text("Error"),
                    message: Text(message),
                    dismissButton: .default(Text("OK"))
                )
            case .cancel:
                return Alert(
                    title: Text(lm.language == .turkish ? "Aboneliği iptal et?" : "Cancel subscription?"),
                    message: Text(
                        lm.language == .turkish
                        ? "Ücret iadesi yok. Abonelik yenilenmeyecek ve dönem sonunda otomatik olarak bitecek."
                        : "No refunds. Renewal will be turned off and access ends at the period end."
                    ),
                    primaryButton: .destructive(Text(lm.language == .turkish ? "İptal Et" : "Cancel")) {
                        cancelSubscription()
                    },
                    secondaryButton: .cancel()
                )
            case .resume:
                return Alert(
                    title: Text(lm.language == .turkish ? "Abonelik devam etsin mi?" : "Resume subscription?"),
                    message: Text(
                        lm.language == .turkish
                        ? "Yenileme tekrar açılacak ve aboneliğin aktif kalacak."
                        : "Renewal will be turned back on and your subscription will stay active."
                    ),
                    primaryButton: .default(Text(lm.language == .turkish ? "Devam Ettir" : "Resume")) {
                        resumeSubscription()
                    },
                    secondaryButton: .cancel()
                )
            case .switchPlan(let plan, let interval):
                return Alert(
                    title: Text(lm.language == .turkish ? "Planı değiştirmek istiyor musun?" : "Switch plan?"),
                    message: Text(
                        lm.language == .turkish
                        ? "Zaten bir aboneliğin var. Devam edersen mevcut planın iptal olacak ve yeni paket bugünden itibaren devreye girecek."
                        : "You already have a subscription. If you continue, your current plan will be canceled and the new plan starts today."
                    ),
                    primaryButton: .destructive(Text(lm.language == .turkish ? "Devam Et" : "Continue")) {
                        purchasePlan(plan, interval: interval, replaceExisting: true)
                    },
                    secondaryButton: .cancel()
                )
            }
        }
    }
    
    // ============================================
    // REAL STRIPE CHECKOUT - No mock upgrade
    // ============================================
    private func requestPurchasePlan(_ plan: SubscriptionPlan, interval: String) {
        guard plan != .free else { return }
        guard userManager.userPlan != plan else { return } // same plan disabled anyway

        // If user already has a paid plan, require confirmation to replace
        if userManager.userPlan != .free {
            activeAlert = .switchPlan(plan, interval)
            return
        }

        purchasePlan(plan, interval: interval, replaceExisting: false)
    }

    private func purchasePlan(_ plan: SubscriptionPlan, interval: String, replaceExisting: Bool) {
        guard plan != .free else { return }
        
        isLoading = true
        
        Task {
            do {
                let response = try await APIService.shared.createCheckout(
                    plan: plan.rawValue,
                    interval: interval,
                    replaceExisting: replaceExisting
                )
                
                await MainActor.run {
                    isLoading = false
                    
                    if let url = URL(string: response.url) {
                        webAuth.start(url: url, callbackScheme: "creato") { callbackUrl, error in
                            Task { @MainActor in
                                if let error = error {
                                    activeAlert = .error(error.localizedDescription)
                                    return
                                }

                                guard let callbackUrl else {
                                    activeAlert = .error("Checkout was cancelled.")
                                    return
                                }

                                let components = URLComponents(url: callbackUrl, resolvingAgainstBaseURL: false)
                                let host = callbackUrl.host ?? ""
                                let path = callbackUrl.path
                                let sessionId = components?.queryItems?.first(where: { $0.name == "session_id" })?.value

                                if host == "subscription", path == "/cancel" {
                                    return
                                }

                                if host == "subscription", path == "/success", let sessionId, !sessionId.isEmpty {
                                    do {
                                        try await APIService.shared.verifySubscriptionCheckout(sessionId: sessionId)
                                        await userManager.refreshUserData()
                                        userManager.subscriptionResultKind = .paymentSuccess
                                        userManager.subscriptionResultEndsAt = nil
                                        userManager.showPaymentSuccess = true
                                        onClose()
                                    } catch {
                                        activeAlert = .error(error.localizedDescription)
                                    }
                                } else {
                                    // Fallback: refresh status
                                    await userManager.refreshUserData()
                                    onClose()
                                }
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    activeAlert = .error(error.localizedDescription)
                }
            }
        }
    }

    private func cancelSubscription() {
        isLoading = true
        Task {
            do {
                let endsAt = try await APIService.shared.cancelSubscription()
                await userManager.refreshUserData()

                await MainActor.run {
                    isLoading = false
                    userManager.subscriptionResultKind = .cancellationScheduled
                    userManager.subscriptionResultEndsAt = endsAt
                    userManager.showPaymentSuccess = true
                    onClose()
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    activeAlert = .error(error.localizedDescription)
                }
            }
        }
    }

    private func resumeSubscription() {
        isLoading = true
        Task {
            do {
                _ = try await APIService.shared.resumeSubscription()
                await userManager.refreshUserData()
                await MainActor.run {
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    activeAlert = .error(error.localizedDescription)
                }
            }
        }
    }
}

// Real plan card without mock upgrade
struct PlanCardReal: View {
    let plan: SubscriptionPlan
    let color: Color
    let isCurrentPlan: Bool
    let isLoading: Bool
    let action: () -> Void
    
    @EnvironmentObject var lm: LocalizationManager
    
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(plan.rawValue.capitalized)
                        .font(.title2.bold())
                        .foregroundColor(color)
                    
                    Spacer()
                    
                    if isCurrentPlan {
                        Text(lm.language == .turkish ? "Mevcut" : "Current")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(color.opacity(0.2))
                            .foregroundColor(color)
                            .cornerRadius(8)
                    } else if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                    }
                }
                
                Text(plan.price)
                    .font(.headline)
                    .foregroundColor(.primary)
                
                ForEach(plan.features(using: lm), id: \.self) { feature in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(color)
                            .font(.caption)
                        Text(feature)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding()
            .background(isCurrentPlan ? color.opacity(0.1) : Color.gray.opacity(0.1))
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isCurrentPlan ? color : Color.clear, lineWidth: 2)
            )
        }
        .disabled(isCurrentPlan || isLoading)
    }
}

// Safari View for Stripe checkout
import AuthenticationServices

final class WebAuthCoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func start(url: URL, callbackScheme: String, completion: @escaping (URL?, Error?) -> Void) {
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callbackUrl, error in
            completion(callbackUrl, error)
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = true
        self.session = session
        session.start()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
    }
}

struct PaymentSuccessView: View {
    var onClose: () -> Void
    var textColor: Color
    var containerColor: Color

    @EnvironmentObject var userManager: UserManager
    @EnvironmentObject var lm: LocalizationManager

    var body: some View {
        let isCancellation = userManager.subscriptionResultKind == .cancellationScheduled
        let title = isCancellation
            ? (lm.language == .turkish ? "Abonelik İptali Planlandı" : "Cancellation Scheduled")
            : (lm.language == .turkish ? "Ödeme Başarılı" : "Payment Successful")
        let subtitle: String = {
            if isCancellation {
                if let endsAt = userManager.subscriptionResultEndsAt {
                    let formatter = DateFormatter()
                    formatter.dateStyle = .medium
                    formatter.timeStyle = .none
                    let endsText = formatter.string(from: endsAt)
                    return lm.language == .turkish
                        ? "Yenileme kapatıldı. Planın \(endsText) tarihine kadar devam edecek."
                        : "Renewal is off. Your plan stays active until \(endsText)."
                }
                return lm.language == .turkish
                    ? "Yenileme kapatıldı. Planın dönem sonunda bitecek."
                    : "Renewal is off. Your plan ends at the period end."
            }
            return (lm.language == .turkish ? "Planın güncellendi:" : "Your plan is now:") + " \(userManager.userPlan.rawValue.capitalized)"
        }()

        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: isCancellation ? "calendar.badge.clock" : "checkmark.seal.fill")
                    .font(.system(size: 64))
                    .foregroundColor(isCancellation ? .orange : .green)
                Text(title)
                    .font(.largeTitle.bold())
                    .foregroundColor(.white)
                Text(subtitle)
                    .foregroundColor(.white.opacity(0.85))
                    .padding(.top, 4)
                    .padding(.horizontal, 24)
                    .multilineTextAlignment(.center)

                Spacer()
                Button(action: onClose) {
                    Text(lm.language == .turkish ? "Devam Et" : "Continue")
                        .font(.headline.bold())
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.purple)
                        .cornerRadius(16)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
        }
    }
}

// MARK: - 6. PROFIL EKRANI
struct ProfileView: View {
    var onClose: () -> Void; var onRename: (UUID, String) -> Void; var containerColor: Color; var textColor: Color; var backgroundColor: Color
    @EnvironmentObject var savedManager: SavedManager; @EnvironmentObject var lm: LocalizationManager; @EnvironmentObject var userManager: UserManager
    @State private var selectedFilter: PostType = .post; @State private var itemToDetail: CuratedOption?; @State private var isEditingMode: Bool = false; @State private var showPaywall: Bool = false
    
    var body: some View {
        VStack(spacing: 0) {
            // SABİT BAŞLIK
            VStack(spacing: 0) {
                HStack {
                    if !isEditingMode { Button(action: onClose) { Image(systemName: "xmark").font(.title2).padding(10).background(containerColor).clipShape(Circle()).foregroundColor(textColor) } } else { Spacer().frame(width: 40) }
                    Spacer(); Text(lm.text("profile_title")).font(.headline).foregroundColor(textColor); Spacer()
                    Button(action: { withAnimation { isEditingMode.toggle() } }) { Text(isEditingMode ? lm.text("done_btn") : lm.text("edit_btn")).fontWeight(.bold).padding(.vertical, 8).padding(.horizontal, 16).background(isEditingMode ? Color.purple : containerColor).foregroundColor(isEditingMode ? .white : textColor).cornerRadius(20) }
                }.padding().background(backgroundColor)
                VStack(spacing: 15) {
                    ZStack { Circle().fill(LinearGradient(colors: [.orange, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 90, height: 90).shadow(color: .purple.opacity(0.3), radius: 10); Text(userManager.name.prefix(1).uppercased().isEmpty ? "U" : userManager.name.prefix(1).uppercased()).font(.system(size: 36, weight: .bold)).foregroundColor(.white); if isEditingMode { Circle().stroke(backgroundColor, lineWidth: 3).background(Circle().fill(Color.blue)).frame(width: 26, height: 26).overlay(Image(systemName: "pencil").font(.caption).foregroundColor(.white)).offset(x: 30, y: 30) } }
                    if isEditingMode {
                        VStack(spacing: 10) {
                            TextField(lm.text("lbl_name"), text: $userManager.name).padding().background(containerColor).cornerRadius(10)
                            TextField(lm.text("lbl_surname"), text: $userManager.surname).padding().background(containerColor).cornerRadius(10)
                            HStack {
                                TextField("+", text: $userManager.areaCode).frame(width: 60).padding().background(containerColor).cornerRadius(10)
                                TextField(lm.text("lbl_phone"), text: $userManager.phone).padding().background(containerColor).cornerRadius(10)
                            }
                            HStack { Image(systemName: "lock.fill"); Text(userManager.userEmail) }.font(.caption).foregroundColor(.gray)

                            MusicAccountSection(containerColor: containerColor, textColor: textColor)
                        }
                        .padding(.horizontal, 30)
                    } else {
                        Text(userManager.name.isEmpty ? lm.text("tap_to_edit_name") : "\(userManager.name) \(userManager.surname)").font(.title2.bold()).foregroundColor(textColor)
                        Text("\(userManager.areaCode) \(userManager.phone)").font(.body).foregroundColor(textColor.opacity(0.8))
                        Text(userManager.userEmail).font(.caption).foregroundColor(.gray)
                        Button(action: { showPaywall = true }) {
                            HStack { Text(userManager.userPlan.rawValue.capitalized).bold(); Text("• \(lm.text("view_plans"))").font(.caption) }
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Color.purple.opacity(0.15)).foregroundColor(.purple).cornerRadius(20)
                        }
                    }
                }.padding(.bottom, 20).background(backgroundColor)
                HStack(spacing: 15) { FilterButton(title: "Post", type: .post, selected: selectedFilter) { withAnimation { selectedFilter = .post } }; FilterButton(title: "Story", type: .story, selected: selectedFilter) { withAnimation { selectedFilter = .story } }; FilterButton(title: "Music", type: .musicMatch, selected: selectedFilter) { withAnimation { selectedFilter = .musicMatch } } }.padding(.bottom).background(backgroundColor)
            }
            // KAYAN LİSTE
            ScrollView {
                VStack {
                    let filteredSessions = savedManager.savedSessions.filter { $0.type == selectedFilter }
                    if filteredSessions.isEmpty { VStack(spacing: 20) { Spacer().frame(height: 50); Image(systemName: "bookmark.slash").font(.system(size: 50)).foregroundColor(textColor.opacity(0.3)); Text(lm.text("saved_empty")).font(.body).foregroundColor(textColor.opacity(0.5)) }.frame(maxWidth: .infinity) }
                    else { LazyVStack(spacing: 20) { ForEach(filteredSessions) { session in SavedSessionCard(session: session, isEditing: isEditingMode, textColor: textColor, containerColor: containerColor, onRename: { newName in savedManager.renameSession(id: session.id, newName: newName) }, onTapItem: { item in if !isEditingMode { itemToDetail = item } }, onDeleteItem: { itemId in savedManager.deleteItem(sessionId: session.id, itemId: itemId) }) } }.padding() }
                    if isEditingMode { Button(action: {
                        // PRIVACY: Pass savedManager to clear local data on logout
                        userManager.logout(savedManager: savedManager)
                        onClose()
                    }) { HStack { Image(systemName: "rectangle.portrait.and.arrow.right"); Text(lm.text("logout_btn")) }.font(.headline).foregroundColor(.red).padding().frame(maxWidth: .infinity).background(containerColor).cornerRadius(15) }.padding(.horizontal, 30).padding(.vertical, 30) }
                    Spacer().frame(height: 50)
                }
            }.animation(nil, value: selectedFilter)
        }
        .background(backgroundColor.ignoresSafeArea())
        .fullScreenCover(item: $itemToDetail) { item in SavedDetailView(option: item, onClose: { itemToDetail = nil }, textColor: textColor, containerColor: containerColor, backgroundColor: backgroundColor) }
        .sheet(isPresented: $showPaywall) { PaywallView(onClose: { showPaywall = false }, textColor: textColor, containerColor: containerColor) }
        .onChange(of: isEditingMode) { _, newValue in
            if !newValue {
                let valid = !userManager.name.isEmpty && !userManager.surname.isEmpty && userManager.phone.isValidPhone(minDigits: max(1, userManager.phoneMinDigits))
                if valid {
                    Task { _ = await userManager.saveDetails(name: userManager.name, surname: userManager.surname, areaCode: userManager.areaCode, phone: userManager.phone) }
                }
            }
        }
    }
}

// MARK: - YARDIMCI GÖRÜNÜMLER
struct SavedSessionCard: View {
    let session: SavedSession
    let isEditing: Bool
    let textColor: Color
    let containerColor: Color
    var onRename: (String) -> Void
    var onTapItem: (CuratedOption) -> Void
    var onDeleteItem: (UUID) -> Void

    @EnvironmentObject var savedManager: SavedManager
    @State private var editableName: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if isEditing {
                    HStack {
                        Image(systemName: "pencil.line").foregroundColor(.purple)
                        TextField("Grup Adı", text: $editableName, onCommit: { onRename(editableName) })
                            .font(.headline)
                            .foregroundColor(textColor)
                    }
                    .padding(8)
                    .background(Color.black.opacity(0.1))
                    .cornerRadius(8)
                } else {
                    Text(session.name)
                        .font(.headline)
                        .foregroundColor(textColor)
                        .lineLimit(1)
                }

                Spacer()

                if isEditing {
                    Button(action: { withAnimation { savedManager.deleteSession(id: session.id) } }) {
                        Image(systemName: "trash.circle.fill")
                            .font(.title2)
                            .foregroundColor(.red)
                    }
                    .transition(.scale)
                } else {
                    Text(formatDate(session.date))
                        .font(.caption)
                        .foregroundColor(textColor.opacity(0.5))
                }
            }
            .padding(.horizontal)

            Group {
                if session.items.count > 2 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 15) {
                            ForEach(session.items) { item in
                                SavedItemPreview(item: item, isEditing: isEditing, onDelete: { onDeleteItem(item.id) })
                                    .onTapGesture { if !isEditing { onTapItem(item) } }
                                    .opacity(isEditing ? 0.85 : 1.0)
                            }
                        }
                        .padding(.horizontal)
                    }
                } else {
                    HStack(spacing: 15) {
                        ForEach(session.items) { item in
                            SavedItemPreview(item: item, isEditing: isEditing, onDelete: { onDeleteItem(item.id) })
                                .onTapGesture { if !isEditing { onTapItem(item) } }
                                .opacity(isEditing ? 0.85 : 1.0)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .background(containerColor)
            .cornerRadius(20)
        }
        .onAppear { editableName = session.name }
        .onChange(of: isEditing) { _, newValue in
            if !newValue {
                onRename(editableName)
            } else {
                editableName = session.name
            }
        }
    }

    func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM"
        return formatter.string(from: date)
    }
}

struct SavedItemPreview: View {
    let item: CuratedOption
    var isEditing: Bool = false
    var onDelete: (() -> Void)? = nil

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let firstPhoto = item.photos.first {
                firstPhoto.image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 140, height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 15))
                    .overlay(VStack { Spacer(); if item.song != nil { HStack { Image(systemName: "music.note"); Spacer() }.padding(8).foregroundColor(.white) } })
            } else if item.postType == .musicMatch && item.song != nil {
                ZStack {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(Color.black.opacity(0.3))
                        .frame(width: 140, height: 140)
                    VStack { Image(systemName: "music.note").font(.largeTitle).foregroundColor(.purple) }
                }
            } else {
                RoundedRectangle(cornerRadius: 15)
                    .fill(Color.black.opacity(0.1))
                    .frame(width: 140, height: 180)
            }

            if isEditing {
                Button(action: { onDelete?() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                        .shadow(radius: 4)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// GÜNCELLENDİ: Eşzamanlı (Simultaneous) Jest (Fotoğraf kaydırmayı engellemez)
struct SavedDetailView: View {
    let option: CuratedOption; var onClose: () -> Void; var textColor: Color; var containerColor: Color; var backgroundColor: Color
    @EnvironmentObject var lm: LocalizationManager; @State private var isCopied: Bool = false
    var body: some View { ZStack { backgroundColor.ignoresSafeArea(); VStack { HStack { Spacer(); Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundColor(textColor.opacity(0.8)).padding() } }; ScrollView { VStack(spacing: 20) { if !option.photos.isEmpty { if option.postType == .story { StoryCanvasView(photos: option.photos, layoutPref: option.storyLayoutPref).frame(maxWidth: .infinity, alignment: .center).frame(height: 500).cornerRadius(15).padding() } else { TabView { ForEach(option.photos) { photo in photo.image.resizable().aspectRatio(contentMode: .fit).tag(photo.id) } }.tabViewStyle(PageTabViewStyle(indexDisplayMode: .always)).frame(height: 500) } }; if let caption = option.caption { HStack(alignment: .top) { Text(caption).font(.callout).foregroundColor(textColor).padding(12); Spacer(); Button(action: { UIPasteboard.general.string = caption; withAnimation { isCopied = true }; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { isCopied = false } } }) { VStack { Image(systemName: isCopied ? "checkmark" : "doc.on.doc"); Text(isCopied ? lm.text("copied") : lm.text("copy")).font(.caption2) }.foregroundColor(isCopied ? .green : .blue).padding(10).background(Color.blue.opacity(0.1)).cornerRadius(10) }.padding(8) }.background(containerColor).cornerRadius(15).padding(.horizontal) }; if let song = option.song { MusicPlayerView(song: song, textColor: textColor, containerColor: containerColor).padding(.horizontal) }; Spacer().frame(height: 50) } } } }
        // DÜZELTME: simultaneousGesture ile sadece dikey hareketi yakala
        .simultaneousGesture(
            DragGesture().onEnded { value in
                if value.translation.height > 100 && abs(value.translation.width) < 50 {
                    onClose()
                }
            }
        )
    }
}

struct FullScreenPreviewView: View {
    let option: CuratedOption; var onClose: () -> Void
    var body: some View { ZStack { Color.black.ignoresSafeArea(); VStack { HStack { Spacer(); Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundColor(.white.opacity(0.8)).padding() } }; Spacer(); if option.postType == .story { StoryCanvasView(photos: option.photos, layoutPref: option.storyLayoutPref).frame(maxWidth: .infinity, alignment: .center).aspectRatio(9/16, contentMode: .fit).padding() } else { TabView { ForEach(option.photos) { photo in photo.image.resizable().aspectRatio(contentMode: .fit).tag(photo.id) } }.tabViewStyle(PageTabViewStyle(indexDisplayMode: .always)).frame(height: 500) }; Spacer(); if let song = option.song { VStack { Text(song.title).font(.headline).foregroundColor(.white); Text(song.artist).font(.subheadline).foregroundColor(.gray) }.padding(.bottom, 40) } } }.gesture(DragGesture().onEnded { value in if value.translation.height > 100 { onClose() } }) }
}
