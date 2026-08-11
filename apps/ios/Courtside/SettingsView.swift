import SwiftUI
import UserNotifications

// ============================================================
// Settings — directory + detail pages in one sheet, presented
// from the profile avatar menu.
//
// Layout mirrors the system Settings app: identity header,
// inset-grouped cards with the group label ABOVE each card,
// monochrome stroke icons, right-aligned value text + chevron,
// hairline separators inset to the text leading edge, red
// sign-out card. Detail pages swap in place under floating
// glass circle controls (back / close) — no navigation stack.
//
// Every option maps to a real profiles column; edits autosave
// (debounced) through Api.updateProfile and flush on back/close.
// ============================================================

// MARK: - Pages

enum SettingsPage: String, Identifiable {
    case profile, personal, rating, area, services, notifications, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .profile: "Profile"
        case .personal: "Personal Info"
        case .rating: "Rating"
        case .area: "Playing Area"
        case .services: "Services & Rates"
        case .notifications: "Notifications"
        case .about: "About"
        }
    }
}

// MARK: - Model

@MainActor @Observable
final class SettingsModel {
    var draft: Profile?
    var email = ""
    var memberSince: Date?
    var saveError: String?
    /// Notifications are off for droma at the SYSTEM level.
    var systemNotifsDenied = false

    private weak var app: AppState?
    private var saveTask: Task<Void, Never>?

    func load(app: AppState) async {
        self.app = app
        email = app.session?.user.email ?? ""
        memberSince = app.session?.user.createdAt
        if draft == nil {
            if let p = app.profile {
                draft = p
            } else {
                draft = try? await Api.myProfile()
            }
        }
        await refreshSystemPermission()
    }

    func refreshSystemPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        systemNotifsDenied = settings.authorizationStatus == .denied
    }

    /// Debounced autosave — toggles, sliders and typing all funnel here
    /// via onChange(of: draft); back/close flush immediately.
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    func flush() {
        saveTask?.cancel()
        let pending = draft
        Task { await save(pending) }
    }

    private func save(_ profile: Profile? = nil) async {
        guard let p = profile ?? draft, p != app?.profile else { return }
        do {
            try await Api.updateProfile(p)
            app?.profile = p
            app?.didWrite()
            saveError = nil
        } catch {
            saveError = friendlyError(error)
        }
    }

    var displayName: String { draft?.displayName ?? "Player" }

    var ratingSummary: String? {
        guard let p = draft else { return nil }
        if p.ratingUnknown { return "Unrated" }
        guard let system = p.ratingSystem, let value = p.ratingValue else { return nil }
        return "\(system == "usta" ? "NTRP" : "UTR") \(value.asNtrp)"
    }
}

// MARK: - Root sheet

struct SettingsSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var model = SettingsModel()
    @State private var page: SettingsPage?

    /// Clearance content needs under the floating control row at rest.
    private static let headerClearance: CGFloat = 64
    private static let topFadeHeight: CGFloat = 84

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                content
                    .padding(.horizontal, 16)
                    .padding(.top, Self.headerClearance)
                    .padding(.bottom, 48)
            }
            .id(page?.id ?? "directory")
            .transition(
                page == nil
                    ? .move(edge: .leading).combined(with: .opacity)
                    : .move(edge: .trailing).combined(with: .opacity)
            )

            topFade
            controls
        }
        .tint(Theme.accent)
        .task { await model.load(app: app) }
        .onChange(of: model.draft) { old, new in
            // Skip the initial nil -> loaded transition.
            guard old != nil, new != nil else { return }
            model.scheduleSave()
        }
        .onDisappear { model.flush() }
    }

    @ViewBuilder
    private var content: some View {
        if let draft = Binding($model.draft) {
            switch page {
            case nil: SettingsDirectory(model: model, draft: draft, onOpen: open, onSignOut: signOut)
            case .profile: SettingsProfilePage(draft: draft)
            case .personal: SettingsPersonalPage(model: model)
            case .rating: SettingsRatingPage(draft: draft)
            case .area: SettingsAreaPage(draft: draft)
            case .services: SettingsServicesPage(draft: draft)
            case .notifications: SettingsNotificationsPage(model: model, draft: draft)
            case .about: SettingsAboutPage()
            }
            if let error = model.saveError {
                SettingsFooter(text: error, color: .red)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 120)
        }
    }

    private func open(_ target: SettingsPage) {
        withAnimation(.snappy(duration: 0.32)) { page = target }
    }

    private func goBack() {
        model.flush()
        withAnimation(.snappy(duration: 0.32)) { page = nil }
    }

    private func signOut() {
        Task {
            await app.signOut()
            dismiss()
        }
    }

    // Card fill held near-solid through the control row, easing out so
    // scrolled content dissolves underneath the floating buttons.
    private var topFade: some View {
        LinearGradient(
            stops: [
                .init(color: Color(.systemGroupedBackground), location: 0),
                .init(color: Color(.systemGroupedBackground).opacity(0.85), location: 0.55),
                .init(color: Color(.systemGroupedBackground).opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: Self.topFadeHeight)
        .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack {
            if page != nil {
                GlassCircleButton(symbol: "chevron.left", label: "Back to settings", action: goBack)
            } else {
                Color.clear.frame(width: 40, height: 40)
            }
            Spacer()
            GlassCircleButton(symbol: "xmark", label: "Close settings") {
                model.flush()
                dismiss()
            }
        }
        .overlay(
            Text(page?.title ?? "Settings")
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 56)
        )
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .animation(.snappy(duration: 0.32), value: page)
    }
}

// MARK: - Directory

private struct SettingsDirectory: View {
    var model: SettingsModel
    @Binding var draft: Profile
    let onOpen: (SettingsPage) -> Void
    let onSignOut: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            identity

            SettingsGroup("Account") {
                SettingsRow(icon: "person", label: "Profile") { onOpen(.profile) }
                SettingsDividerLine()
                SettingsRow(icon: "envelope", label: "Personal Info") { onOpen(.personal) }
                SettingsDividerLine()
                SettingsRow(icon: "trophy", label: "Rating", value: model.ratingSummary) { onOpen(.rating) }
            }

            SettingsGroup("Play") {
                SettingsRow(icon: "mappin.and.ellipse", label: "Playing Area",
                            value: draft.homeAreaLabel) { onOpen(.area) }
                SettingsDividerLine()
                SettingsRow(icon: "figure.tennis", label: "Services & Rates",
                            value: servicesSummary) { onOpen(.services) }
            }

            SettingsGroup("App") {
                SettingsRow(icon: "bell", label: "Notifications",
                            value: draft.notifyMatches ? "On" : "Off") { onOpen(.notifications) }
                SettingsDividerLine()
                SettingsRow(icon: "info.circle", label: "About",
                            value: Bundle.main.shortVersion) { onOpen(.about) }
            }

            SettingsGroup {
                SettingsRow(icon: "rectangle.portrait.and.arrow.right", label: "Sign Out",
                            tint: .red, showsChevron: false, action: onSignOut)
            }
        }
    }

    private var servicesSummary: String? {
        let count = [draft.offersFreeHits, draft.offersPaidHits, draft.offersLessons]
            .filter { $0 }.count
        return count == 0 ? nil : "\(count) offered"
    }

    private var identity: some View {
        VStack(spacing: 12) {
            Button { onOpen(.profile) } label: {
                SettingsMonogram(name: model.displayName, size: 84)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View profile")

            Text(model.displayName)
                .font(.system(size: 24, weight: .bold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, 12)
        .padding(.bottom, 28)
    }
}

/// Apple-ID-style identity disc, in brand: forest gradient with up to
/// two white initials. (The shared InitialAvatar is a flat 1-initial
/// disc — the identity header wants the fuller treatment.)
private struct SettingsMonogram: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Theme.forestGradient)
            .frame(width: size, height: size)
            .overlay(
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .kerning(0.5)
                    .foregroundStyle(.white)
            )
    }

    private var initials: String {
        name.split(separator: " ").prefix(2)
            .compactMap { $0.first.map(String.init) }
            .joined().uppercased()
    }
}

// MARK: - Detail pages

private struct SettingsProfilePage: View {
    @Binding var draft: Profile

    var body: some View {
        VStack(spacing: 0) {
            SettingsGroup("Name") {
                TextField("Your name", text: $draft.displayName)
                    .font(.system(size: 17))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 46)
            }
            SettingsGroup("Playing background") {
                TextField("A line about your game", text: bind($draft.bio), axis: .vertical)
                    .font(.system(size: 17))
                    .lineLimit(3...6)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            } footer: {
                Text("Your name and background appear on your listings and requests.")
            }
        }
    }
}

private struct SettingsPersonalPage: View {
    var model: SettingsModel

    var body: some View {
        SettingsGroup {
            SettingsLabeledRow(label: "Email", value: model.email)
            SettingsDividerLine(inset: 16)
            SettingsLabeledRow(
                label: "Member since",
                value: model.memberSince?.formatted(date: .abbreviated, time: .omitted) ?? "—"
            )
        } footer: {
            Text("You sign in with this email. It's never shown to other players.")
        }
    }
}

private struct SettingsRatingPage: View {
    @Binding var draft: Profile

    private let ustaValues = Array(stride(from: 2.5, through: 6.0, by: 0.5))
    private let utrValues = (10...165).map { Double($0) / 10 }

    var body: some View {
        VStack(spacing: 0) {
            SettingsGroup {
                SettingsToggleRow(label: "I don't know my rating", isOn: unknownBinding)
            } footer: {
                Text("Your rating helps match you with players at your level.")
            }

            if !draft.ratingUnknown {
                SettingsGroup("System") {
                    Picker("Rating system", selection: systemBinding) {
                        Text("NTRP").tag("usta")
                        Text("UTR").tag("utr")
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }

                SettingsGroup("Level") {
                    Picker("Rating value", selection: valueBinding) {
                        ForEach(draft.ratingSystem == "utr" ? utrValues : ustaValues, id: \.self) {
                            Text($0.asNtrp).tag($0)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 132)
                }
            }
        }
    }

    private var unknownBinding: Binding<Bool> {
        Binding(
            get: { draft.ratingUnknown },
            set: { unknown in
                draft.ratingUnknown = unknown
                if unknown {
                    draft.ratingSystem = nil
                    draft.ratingValue = nil
                } else {
                    draft.ratingSystem = "usta"
                    draft.ratingValue = 4.0
                    draft.ntrp = 4.0
                }
            }
        )
    }

    private var systemBinding: Binding<String> {
        Binding(
            get: { draft.ratingSystem ?? "usta" },
            set: { system in
                draft.ratingSystem = system
                // Land on the system's onboarding default when switching.
                let value = system == "usta" ? 4.0 : 7.0
                draft.ratingValue = value
                if system == "usta" { draft.ntrp = value }
            }
        )
    }

    private var valueBinding: Binding<Double> {
        Binding(
            get: { draft.ratingValue ?? (draft.ratingSystem == "utr" ? 7.0 : 4.0) },
            set: { value in
                draft.ratingValue = value
                // NTRP stays the matching currency; USTA maps 1:1.
                if draft.ratingSystem != "utr" { draft.ntrp = value }
            }
        )
    }
}

private struct SettingsAreaPage: View {
    @Binding var draft: Profile

    @State private var zip = ""
    @State private var looking = false
    @State private var zipError: String?

    private static let metersPerMile = 1609.34

    var body: some View {
        VStack(spacing: 0) {
            SettingsGroup("ZIP code") {
                HStack(spacing: 12) {
                    TextField("ZIP", text: $zip)
                        .font(.system(size: 17))
                        .keyboardType(.numberPad)
                        .onChange(of: zip) { _, new in
                            zip = String(new.filter(\.isNumber).prefix(5))
                            if zip.count == 5, zip != draft.postalCode { lookUp() }
                        }
                    Spacer()
                    if looking {
                        ProgressView()
                    } else if let name = draft.homeAreaLabel {
                        Text(name)
                            .font(.system(size: 17))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 46)
            } footer: {
                if let zipError {
                    Text(zipError).foregroundStyle(.red)
                } else {
                    Text("The center of where you play — listings and matches anchor here.")
                }
            }

            SettingsGroup("Travel radius") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Within \(radiusMiles) mile\(radiusMiles == 1 ? "" : "s")")
                        .font(.system(size: 17))
                    Slider(value: radiusBinding, in: 1...30, step: 1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            } footer: {
                Text("Your exact location is never shown to anyone.")
            }
        }
        .onAppear { zip = draft.postalCode ?? "" }
    }

    private var radiusMiles: Int {
        max(1, Int((Double(draft.travelRadiusM) / Self.metersPerMile).rounded()))
    }

    private var radiusBinding: Binding<Double> {
        Binding(
            get: { Double(radiusMiles) },
            set: { draft.travelRadiusM = min(max(Int($0 * Self.metersPerMile), 500), 100_000) }
        )
    }

    private func lookUp() {
        looking = true
        zipError = nil
        let candidate = zip
        Task {
            let area = await GeoLookup.area(forZip: candidate)
            looking = false
            guard zip == candidate else { return }
            guard let area else {
                zipError = "Couldn't find that ZIP code."
                return
            }
            draft.postalCode = area.postalCode
            draft.homeAreaLabel = area.name ?? area.postalCode
            draft.areaCenterLat = area.center.latitude
            draft.areaCenterLng = area.center.longitude
        }
    }
}

private struct SettingsServicesPage: View {
    @Binding var draft: Profile

    var body: some View {
        VStack(spacing: 0) {
            SettingsGroup("Playing") {
                SettingsToggleRow(label: "Looking for free hits",
                                  subtitle: "Match with players offering free hits",
                                  isOn: $draft.lookingForFreeHits)
                SettingsDividerLine(inset: 16)
                SettingsToggleRow(label: "Offer free hits",
                                  subtitle: "Post casual hits at no charge",
                                  isOn: $draft.offersFreeHits)
            }

            SettingsGroup("Paid sessions") {
                SettingsToggleRow(label: "Offer paid hits", isOn: $draft.offersPaidHits)
                if draft.offersPaidHits {
                    SettingsDividerLine(inset: 16)
                    SettingsRateRow(label: "Paid hit rate", cents: $draft.paidHitRateCents)
                }
                SettingsDividerLine(inset: 16)
                SettingsToggleRow(label: "Offer lessons", isOn: $draft.offersLessons)
                if draft.offersLessons {
                    SettingsDividerLine(inset: 16)
                    SettingsRateRow(label: "Lesson rate", cents: $draft.lessonRateCents)
                }
            } footer: {
                Text("Rates pre-fill your paid listings — you can adjust each one when you post.")
            }
        }
        .animation(.snappy(duration: 0.25), value: draft.offersPaidHits)
        .animation(.snappy(duration: 0.25), value: draft.offersLessons)
    }
}

private struct SettingsNotificationsPage: View {
    var model: SettingsModel
    @Binding var draft: Profile
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            SettingsGroup {
                SettingsToggleRow(label: "Match alerts",
                                  subtitle: "When a listing fits your level and area",
                                  isOn: alertsBinding)
            } footer: {
                Text("We only notify you about play — never marketing.")
            }

            if model.systemNotifsDenied && draft.notifyMatches {
                SettingsGroup {
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 18))
                                .foregroundStyle(.orange)
                                .frame(width: 24)
                            Text("Turn on notifications in iOS Settings")
                                .font(.system(size: 17))
                                .foregroundStyle(Theme.accent)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SettingsRowButtonStyle())
                } footer: {
                    Text("Notifications are currently off for droma at the system level.")
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back from iOS Settings — re-read the permission.
            if phase == .active {
                Task { await model.refreshSystemPermission() }
            }
        }
    }

    private var alertsBinding: Binding<Bool> {
        Binding(
            get: { draft.notifyMatches },
            set: { on in
                draft.notifyMatches = on
                if on {
                    Task {
                        _ = await NotificationPermission.request()
                        await model.refreshSystemPermission()
                    }
                }
            }
        )
    }
}

private struct SettingsAboutPage: View {
    // droma.app still points at the old project — swap once the domain moves.
    private let privacyURL = URL(string: "https://droma-real.vercel.app/privacy")!
    private let termsURL = URL(string: "https://droma-real.vercel.app/terms")!

    var body: some View {
        VStack(spacing: 0) {
            SettingsGroup {
                SettingsLabeledRow(label: "Version", value: Bundle.main.shortVersion)
                SettingsDividerLine(inset: 16)
                SettingsLabeledRow(label: "Build", value: Bundle.main.buildNumber)
            }

            SettingsGroup("Legal") {
                SettingsLinkRow(label: "Privacy Policy", url: privacyURL)
                SettingsDividerLine(inset: 16)
                SettingsLinkRow(label: "Terms of Service", url: termsURL)
            }

            DromaLockup(markSize: 20, tint: Color(.secondaryLabel))
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
        }
    }
}

// MARK: - Building blocks

/// Group label above an inset-grouped card, iOS style — label sized to
/// match row labels (17pt) rather than the system 13pt, per the brand.
private struct SettingsGroup<Content: View, Footer: View>: View {
    let label: String?
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    init(_ label: String? = nil,
         @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.label = label
        self.content = content()
        self.footer = footer()
    }

    init(_ label: String? = nil, @ViewBuilder content: () -> Content) where Footer == EmptyView {
        self.init(label, content: content) { EmptyView() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let label {
                Text(label)
                    .font(.system(size: 17, weight: .semibold))
                    .kerning(0.05)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 16)
                    .padding(.bottom, 7)
            }
            VStack(spacing: 0) { content }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            footer
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 7)
        }
        .padding(.bottom, 24)
    }
}

private struct SettingsRow: View {
    let icon: String
    let label: String
    var value: String? = nil
    var tint: Color = .primary
    var showsChevron = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                Text(label)
                    .font(.system(size: 17))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Spacer(minLength: 12)
                if let value {
                    Text(value)
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(.systemGray3))
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
    }
}

private struct SettingsToggleRow: View {
    let label: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 17))
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            Toggle(label, isOn: $isOn)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, subtitle == nil ? 0 : 10)
        .frame(minHeight: 46)
    }
}

private struct SettingsLabeledRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 17))
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 46)
    }
}

private struct SettingsRateRow: View {
    let label: String
    @Binding var cents: Int?

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 17))
            Spacer(minLength: 12)
            Text("$").foregroundStyle(.secondary)
            TextField("40", text: Binding(
                get: { cents.map { String($0 / 100) } ?? "" },
                set: { cents = Int($0).map { $0 * 100 } }
            ))
            .font(.system(size: 17))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .frame(width: 56)
            Text("/ hr")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 46)
    }
}

private struct SettingsLinkRow: View {
    let label: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 17))
                    .foregroundStyle(.primary)
                Spacer(minLength: 12)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(.systemGray3))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
    }
}

/// Hairline inset to the text leading edge (16 pad + 24 icon + 12 gap);
/// rows without a leading icon pass inset: 16.
private struct SettingsDividerLine: View {
    var inset: CGFloat = 52

    var body: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(height: 0.5)
            .padding(.leading, inset)
            .padding(.trailing, 16)
    }
}

private struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemGray4).opacity(0.5) : .clear)
    }
}

private struct SettingsFooter: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
    }
}

private struct GlassCircleButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(in: Circle())
        .accessibilityLabel(label)
    }
}

// MARK: - Bundle info

private extension Bundle {
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }
    var buildNumber: String {
        object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }
}

// Optional-string binding helper, local to settings pages.
private func bind(_ b: Binding<String?>) -> Binding<String> {
    Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
}
