import SwiftUI
import MapKit
import CoreLocation
import PhotosUI

// ============================================================
// Onboarding: one continuous build-your-Droma composition, not a
// paginated questionnaire. Each answer becomes a permanent visual
// element that moves up into the developing profile; the finished
// composition expands into the real Explore map.
//
// Layout model: the map is ONE view whose frame animates between
// full-screen (radius step) and a top tile (identity onward) in
// screen coordinates; everything else lays out in the safe area
// around those known frames. The radius circle is a SwiftUI
// overlay, not map content — its screen size is what the design
// controls, so it stays buttery during pinches and morphs.
// ============================================================

private let margin: CGFloat = 24
private let tileHeight: CGFloat = 208
private let tileCorner: CGFloat = 24
/// Circle radius as a fraction of the map's short side.
private let circleFractionFull: CGFloat = 0.36
private let circleFractionTile: CGFloat = 0.30
private let metersPerDegree = 111_320.0
private let metersPerMile = 1609.34

struct OnboardingView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let profile: Profile

    @State private var store: OnboardingStore
    @State private var stage: OnboardingStage
    @State private var finished = false

    // Step 1 — location permission card
    @State private var locationEnabled = false
    @State private var locationGranted = false
    @State private var locationBusy = false
    @State private var locationPrefill = LocationPrefill()

    // Step 1b — ZIP fallback (only when location is declined)
    @State private var zipText = ""
    @State private var resolvedArea: PlayingArea?
    @State private var zipLookupFailed = false
    @State private var lookupTask: Task<Void, Never>?
    @FocusState private var zipFocused: Bool

    // Step 2 — radius
    @State private var camera: MapCameraPosition = .automatic
    @State private var rawMiles: Double = 6
    @State private var circleScale: CGFloat = 1
    @State private var manualRadius = false
    @State private var manualText = ""
    @State private var recenterTask: Task<Void, Never>?
    @FocusState private var manualFocused: Bool

    // Step 3 — identity
    @State private var nameText = ""
    @State private var dob = Calendar.current.date(byAdding: .year, value: -25, to: .now) ?? .now
    @State private var dobTouched = false
    @State private var avatarImage: UIImage?
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var nameFocused: Bool

    // Step 4 — level
    @State private var ratingSystem = "usta"
    @State private var ustaSelection: Double? = 4.0
    @State private var utrSelection: Double? = 7.0
    @State private var levelManual = false
    @State private var levelText = ""
    @FocusState private var levelFocused: Bool

    // Step 5 — provider
    @State private var providerChoice: Bool?

    @State private var didPersist = false

    /// Finale: the white dashboard-pane stand-in that rises while the
    /// map expands, so Explore's real pane lands on a surface that is
    /// already there instead of popping in.
    @State private var finaleCard = false

    /// Native-feeling give: the card never translates, it stretches a
    /// few points toward the pull and snaps back.
    @State private var cardStretch: CGSize = .zero
    @State private var stretchAnchor: UnitPoint = .center

    /// Full-screen size including safe areas — the map's fullscreen
    /// frame, kept for region aspect math (UIScreen.main is gone).
    @State private var fullSize = CGSize(width: 393, height: 852)

    @Namespace private var heroNS

    init(profile: Profile) {
        self.profile = profile
        let store = OnboardingStore(userId: profile.id)
        _store = State(initialValue: store)
        _stage = State(initialValue: store.draft.stage)
    }

    // MARK: Derived

    private var draft: OnboardingDraft { store.draft }

    private var displayMiles: Int { Int(min(max(rawMiles, 1), 30).rounded()) }

    private var confirmedSteps: Int {
        switch stage {
        case .location, .zip: 0
        case .radius: 1
        case .identity: 2
        case .level: 3
        case .provider: 4
        case .notifications: 5
        case .ready: 6
        }
    }

    /// Dark atmosphere (gradient + network field): every page except
    /// the full-screen map step and the finale. The map itself only
    /// disappears on the first two.
    private var onDark: Bool {
        [.location, .zip, .identity, .level, .provider].contains(stage) && !finished
    }
    private var mapHidden: Bool { stage == .location || stage == .zip }
    private var mapIsTile: Bool { !mapHidden && stage != .radius && !finished }
    /// The decision sheet is retired — provider lives in the traveling
    /// card and the flow warps straight into Explore after it.
    private var sheetUp: Bool { false }

    private var tileTop: CGFloat { stage == .identity ? 64 : 56 }

    private var nameValid: Bool {
        !nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func anim(_ response: Double = 0.5) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.22)
                     : .spring(response: response, dampingFraction: 0.86)
    }

    private var stepTransition: AnyTransition {
        reduceMotion ? .opacity
                     : .asymmetric(insertion: .offset(y: 26).combined(with: .opacity),
                                   removal: .offset(y: -18).combined(with: .opacity))
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                background
                mapLayer(geo)
                contentLayer(geo)
                if finished { finalePane(geo) }
            }
            .safeAreaInset(edge: .bottom) { bottomBar(geo) }
            .onGeometryChange(for: CGSize.self) { proxy in
                CGSize(width: proxy.size.width,
                       height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
            } action: { fullSize = $0 }
        }
        .sheet(isPresented: Binding(get: { sheetUp }, set: { _ in })) {
            decisionSheet
                .presentationDetents([.height(370)])
                .presentationCornerRadius(30)
                .presentationBackground(.thinMaterial)
                .presentationBackgroundInteraction(.disabled)
                .interactiveDismissDisabled()
        }
        .sensoryFeedback(.impact(weight: .light), trigger: stage) { _, new in new != .ready }
        .sensoryFeedback(.selection, trigger: displayMiles)
        .sensoryFeedback(.selection, trigger: ratingSystem)
        .sensoryFeedback(.selection, trigger: ustaSelection)
        .sensoryFeedback(.selection, trigger: utrSelection)
        .sensoryFeedback(.success, trigger: finished)
        .onAppear(perform: restore)
        .onChange(of: zipText) { _, new in zipChanged(new) }
        .onChange(of: locationEnabled) { _, on in locationToggled(on) }
        .onChange(of: photoItem) { _, item in loadPhoto(item) }
        .statusBarHidden(false)
        .preferredColorScheme(.light)
    }

    // MARK: Background

    private var background: some View {
        ZStack {
            Color(.systemBackground)
            // The light phase keeps a breath of the brand environment —
            // a soft green wash, strongest up top behind the tile.
            LinearGradient(
                colors: [Color(red: 0.895, green: 0.945, blue: 0.918),
                         Color(red: 0.952, green: 0.972, blue: 0.960)],
                startPoint: .top, endPoint: .bottom
            )
            .opacity(onDark ? 0 : 1)
            // Luminous field, not flat dark: deep in the middle, lifted
            // greens breathing in from the edges.
            LinearGradient(
                colors: [Theme.forest, Theme.forestDeep, Color(red: 0.012, green: 0.05, blue: 0.034)],
                startPoint: .top, endPoint: .bottom
            )
            .overlay {
                let lift = Color(red: 0.11, green: 0.38, blue: 0.27)
                ZStack {
                    RadialGradient(colors: [lift.opacity(0.55), .clear],
                                   center: UnitPoint(x: -0.12, y: 0.06),
                                   startRadius: 20, endRadius: 430)
                    RadialGradient(colors: [lift.opacity(0.42), .clear],
                                   center: UnitPoint(x: 1.12, y: 0.34),
                                   startRadius: 10, endRadius: 380)
                    RadialGradient(colors: [Color(red: 0.08, green: 0.30, blue: 0.21).opacity(0.5), .clear],
                                   center: UnitPoint(x: 0.5, y: 1.12),
                                   startRadius: 40, endRadius: 460)
                    RadialGradient(colors: [Theme.signal.opacity(0.09), .clear],
                                   center: UnitPoint(x: 0.5, y: 0.42),
                                   startRadius: 10, endRadius: 320)
                    DriftingLight(active: onDark && !reduceMotion)
                    // The living map is part of the dark atmosphere on
                    // every dark page — the glass refracts it.
                    DromaNetworkField()
                        .padding(.top, 80)
                        .scaleEffect(onDark ? 1 : 1.3)
                }
            }
            .opacity(onDark ? 1 : 0)
        }
        .ignoresSafeArea()
    }

    // MARK: Map layer (absolute frames in screen coordinates)

    private func mapLayer(_ geo: GeometryProxy) -> some View {
        let full = CGSize(width: geo.size.width,
                          height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
        let rect = mapRect(full: full, safeTop: geo.safeAreaInsets.top)
        let corner: CGFloat = mapIsTile ? tileCorner : 0

        return Map(position: $camera, interactionModes: stage == .radius ? [.zoom] : []) {}
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
            .overlay { radiusCircle(rect) }
            .overlay(alignment: .top) {
                if stage == .radius {
                    LinearGradient(stops: [.init(color: .white.opacity(0.95), location: 0),
                                           .init(color: .white.opacity(0.6), location: 0.55),
                                           .init(color: .white.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: geo.safeAreaInsets.top + 150)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                if stage == .radius {
                    LinearGradient(stops: [.init(color: .white.opacity(0), location: 0),
                                           .init(color: .white.opacity(0.68), location: 0.5),
                                           .init(color: .white.opacity(0.94), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 300)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .topLeading) { tileSummary }
            .onMapCameraChange(frequency: .continuous) { ctx in
                guard stage == .radius else { return }
                rawMiles = miles(for: ctx.region)
                scheduleRecenter(ctx.region)
            }
            .frame(width: rect.width, height: rect.height)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay {
                if mapIsTile {
                    RoundedRectangle(cornerRadius: tileCorner, style: .continuous)
                        .strokeBorder(Color(.systemGray5), lineWidth: 1)
                }
            }
            .position(x: rect.midX, y: rect.midY)
            .opacity(mapHidden ? 0 : 1)
            .allowsHitTesting(stage == .radius)
            .ignoresSafeArea()
    }

    private func mapRect(full: CGSize, safeTop: CGFloat) -> CGRect {
        if mapIsTile {
            return CGRect(x: margin, y: safeTop + tileTop,
                          width: full.width - margin * 2, height: tileHeight)
        }
        return CGRect(origin: .zero, size: full)
    }

    private func radiusCircle(_ rect: CGRect) -> some View {
        let radius: CGFloat = {
            if mapIsTile { return tileHeight * circleFractionTile }
            guard rawMiles > 0 else { return rect.width * circleFractionFull }
            let clamp = min(max(rawMiles, 1), 30) / rawMiles
            return rect.width * circleFractionFull * clamp
        }()
        return ZStack {
            Circle().fill(Theme.signal.opacity(0.10))
            Circle().strokeBorder(Theme.signal.opacity(0.85), lineWidth: 1.5)
        }
        .frame(width: radius * 2, height: radius * 2)
        .scaleEffect(circleScale)
        .opacity(finished ? 0 : (mapHidden ? 0 : 1))
        .allowsHitTesting(false)
    }

    @ViewBuilder private var tileSummary: some View {
        if mapIsTile, !finished {
            VStack(alignment: .leading, spacing: 1) {
                Text(draft.playingAreaName ?? draft.postalCode)
                    .font(.system(size: 17, weight: .semibold))
                Text("Within \(draft.travelRadiusMiles) mile\(draft.travelRadiusMiles == 1 ? "" : "s")")
                    .font(.footnote.weight(.medium))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .top) {
                // Keeps the label clear of the Maps attribution at the
                // tile's foot and stays legible over pale streets.
                LinearGradient(colors: [.black.opacity(0.40), .black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 84)
            }
            .transition(.opacity)
        }
    }

    // MARK: Content

    private func contentLayer(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            DromaProgressMark(progress: Double(confirmedSteps) / 6.0,
                              tint: onDark ? .white : Theme.ink)
                .frame(width: 38, height: 38)
                .padding(.top, 8)

            switch stage {
            case .location: locationStep
            case .zip: zipStep
            case .radius: radiusStep
            case .identity:
                Spacer(minLength: 0)
            case .level, .provider:
                VStack(spacing: 0) {
                    Spacer().frame(height: tileTop - 46 + tileHeight + 12)
                    avatarTile
                        .transition(stepTransition)
                    if stage == .provider {
                        levelTile
                            .padding(.top, 10)
                            .transition(stepTransition)
                    }
                    Spacer(minLength: 0)
                }
            case .notifications, .ready:
                composition
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(finished ? 0 : 1)
    }

    // MARK: Step 1 — location

    private var locationStep: some View {
        VStack(spacing: 0) {
            Text("BUILD YOUR DROMA")
                .font(.footnote.weight(.medium))
                .kerning(2.4)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 14)
            Spacer(minLength: 0)
        }
    }

    private var locationCardContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("Enable location")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }

            Text("You can customize location settings later in Settings. We won't share it with others.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 9)

            HStack {
                Text("Explore your location")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.72))
                Spacer()
                Toggle("", isOn: $locationEnabled)
                    .labelsHidden()
                    .tint(Theme.signal)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) { locationEnabled.toggle() }
            }
            .padding(.top, 16)

        }
    }

    /// The radius readout lives inside the same card the location step
    /// used — same anatomy (icon header, gray support, content, white
    /// pill), so the container morph reads as one object.
    private var radiusCardContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "circle.dashed")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("How far would you travel?")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }

            Text("Zoom the map until the circle feels right.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 9)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Group {
                    if manualRadius {
                        ZStack(alignment: .leading) {
                            if manualText.isEmpty {
                                Text("\(displayMiles)")
                                    .font(.system(size: 54, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.25))
                            }
                            TextField("", text: $manualText)
                                .keyboardType(.numberPad)
                                .font(.system(size: 54, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .tint(Theme.signal)
                                .focused($manualFocused)
                                .frame(width: 110)
                                .onChange(of: manualText) { _, new in manualChanged(new) }
                        }
                    } else {
                        Button { startManualEntry() } label: {
                            Text("\(displayMiles)")
                                .font(.system(size: 54, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .contentTransition(.numericText(value: Double(displayMiles)))
                                .animation(.snappy(duration: 0.2), value: displayMiles)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("MILES")
                    .font(.caption.weight(.semibold))
                    .kerning(3)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
            }
            .padding(.top, 6)

            Text("We show this general area—not your live location.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 4)
        }
    }

    /// Flighty-style profile card: avatar first, gray strips for the
    /// facts, the white pill — dark-on-light inside frosted glass.
    private var identityCardContent: some View {
        VStack(spacing: 0) {
            Button { showPhotoPicker = true } label: {
                if let avatarImage {
                    Image(uiImage: avatarImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 76, height: 76)
                        .clipShape(Circle())
                } else {
                    // Same glyph as the app header's ProfileAvatarMenu.
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 76))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(.systemGray3))
                }
            }
            .buttonStyle(.plain)
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)

            Button { showPhotoPicker = true } label: {
                Text(avatarImage == nil ? "Add Photo" : "Change Photo")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.signal)
            }
            .buttonStyle(.plain)
            .padding(.top, 10)

            HStack {
                // Static label — it never yields to the value.
                Text("Your Name")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                TextField("", text: $nameText)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .tint(Theme.signal)
                    .focused($nameFocused)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture { nameFocused = true }
            .padding(.top, 18)

            HStack {
                Text("Date of birth")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(dobTouched ? .white : .white.opacity(0.4))
                Spacer()
                DatePicker("", selection: $dob, in: ...Date.now, displayedComponents: .date)
                    .labelsHidden()
                    .colorScheme(.dark)
                    .tint(.gray)
                    .onChange(of: dob) { dobTouched = true }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
    }

    /// One glass container for every card step — content swaps, the
    /// glass reshapes, and ONE pill travels through (label rolls
    /// natively). From identity on, the card grows to meet the
    /// composition above it, pinning the pill to the far bottom.
    private func morphCard(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            switch stage {
            case .location:
                locationCardContent
                    .transition(stepTransition)
            case .radius:
                radiusCardContent
                    .transition(stepTransition)
            case .identity:
                identityCardContent
                    .transition(stepTransition)
            case .level:
                levelCardContent
                    .transition(stepTransition)
            default:
                providerCardContent
                    .transition(stepTransition)
            }

            if [.identity, .level, .provider].contains(stage) {
                Spacer(minLength: 0)
            }

            cardPill
                .padding(.top, 14)
        }
        // EXACT height, not minHeight: a Spacer inside safeAreaInset
        // content is greedy and would balloon the card to the full
        // proposal (the FloatingPane lesson all over again).
        .frame(height: tallCardHeight, alignment: .top)
        .padding(22)
        .glassEffect(.clear.tint(Theme.forestDeep.opacity(0.5)).interactive(),
                     in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .scaleEffect(x: 1 + cardStretch.width, y: 1 + cardStretch.height,
                     anchor: stretchAnchor)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    // Anchor the far edge so the card stretches toward
                    // the finger without going anywhere.
                    stretchAnchor = UnitPoint(x: value.translation.width >= 0 ? 0 : 1,
                                              y: value.translation.height >= 0 ? 0 : 1)
                    cardStretch = CGSize(
                        width: min(0.015, abs(value.translation.width) / 2600),
                        height: min(0.022, abs(value.translation.height) / 2200))
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) {
                        cardStretch = .zero
                    }
                }
        )
    }

    /// The single traveling pill: white with the Moonlitt press optics —
    /// the body greys under the hold while a light follows the finger.
    private var cardPill: some View {
        ShinePill(
            label: pillLabel,
            busy: locationBusy && stage == .location,
            enabled: !(locationBusy || (stage == .identity && !nameValid)),
            action: pillAction
        )
    }

    /// Fixed content heights for the tall card states: identity ends
    /// right under the map tile; each new block above pushes the next
    /// card lower.
    private var tallCardHeight: CGFloat? {
        switch stage {
        case .identity: 432   // breathing room between tile and card
        case .level: 375
        case .provider: 305
        default: nil
        }
    }

    private var pillLabel: String {
        stage == .location ? "Start" : "Continue"
    }

    private func pillAction() {
        switch stage {
        case .location: continueFromLocation()
        case .radius: confirmRadius()
        case .identity: confirmIdentity()
        case .level: confirmLevel(unknown: false)
        default: confirmProviderAndFinish()
        }
    }

    // MARK: Level card

    private var levelCardContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "figure.tennis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("What's your level?")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }

            Text("Pick the rating system you use — swipe or type your number.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 9)

            systemToggleRow("NTRP", system: "usta")
                .padding(.top, 16)
            systemToggleRow("UTR", system: "utr")
                .padding(.top, 10)

            ZStack {
                if levelManual {
                    HStack {
                        Spacer()
                        TextField("", text: $levelText, prompt: Text(currentLevelString)
                            .foregroundStyle(.white.opacity(0.3)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 40, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .tint(Theme.signal)
                            .focused($levelFocused)
                            .frame(width: 130)
                        Spacer()
                    }
                } else if ratingSystem == "usta" {
                    RatingWheel(values: Array(stride(from: 2.5, through: 6.0, by: 0.5)),
                                selection: $ustaSelection, dark: true,
                                onTapSelected: startLevelManual)
                } else {
                    RatingWheel(values: (10...165).map { Double($0) / 10 },
                                selection: $utrSelection, dark: true,
                                onTapSelected: startLevelManual)
                }
            }
            .frame(height: 70)
            .padding(.top, 10)

            HStack {
                Spacer()
                Button("I'm not sure") { confirmLevel(unknown: true) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .buttonStyle(.plain)
                Spacer()
            }
            .padding(.top, 6)
        }
    }

    private func systemToggleRow(_ label: String, system: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ratingSystem == system ? .white : .white.opacity(0.45))
            Spacer()
            Toggle("", isOn: Binding(
                get: { ratingSystem == system },
                set: { on in
                    withAnimation(.easeInOut(duration: 0.18)) {
                        ratingSystem = on ? system : (system == "usta" ? "utr" : "usta")
                    }
                    commitLevelManualIfNeeded()
                }))
                .labelsHidden()
                .tint(Theme.signal)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.18)) { ratingSystem = system }
            commitLevelManualIfNeeded()
        }
    }

    private var currentLevelString: String {
        ((ratingSystem == "usta" ? ustaSelection : utrSelection) ?? 4.0).asNtrp
    }

    private func startLevelManual() {
        levelText = ""
        levelManual = true
        levelFocused = true
    }

    /// Typed value → snapped to the system's grid and stored.
    private func commitLevelManualIfNeeded() {
        guard levelManual else { return }
        levelFocused = false
        levelManual = false
        guard let typed = Double(levelText) else { return }
        if ratingSystem == "usta" {
            let snapped = min(max((typed * 2).rounded() / 2, 2.5), 6.0)
            ustaSelection = snapped
        } else {
            let snapped = min(max((typed * 10).rounded() / 10, 1.0), 16.5)
            utrSelection = snapped
        }
    }

    // MARK: Provider card

    private var providerCardContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "banknote")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("Host paid sessions or lessons?")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("You can offer lessons, training, or paid practice while still using Droma as a player.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 9)

            HStack {
                Text("I may offer paid sessions")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(providerChoice == true ? .white : .white.opacity(0.45))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { providerChoice == true },
                    set: { providerChoice = $0 }))
                    .labelsHidden()
                    .tint(Theme.signal)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) { providerChoice = !(providerChoice == true) }
            }
            .padding(.top, 16)
        }
    }

    // MARK: Step 1b — ZIP fallback

    private var zipStep: some View {
        VStack(spacing: 0) {
            Text("BUILD YOUR DROMA")
                .font(.footnote.weight(.medium))
                .kerning(2.4)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 14)

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                Text("Where do you want to play?")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Start with the ZIP code at the center of your playing area.")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 48)
            }

            ZStack {
                if zipText.isEmpty {
                    Text("90401")
                        .font(.system(size: 74, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.16))
                }
                TextField("", text: $zipText)
                    .keyboardType(.numberPad)
                    .textContentType(.postalCode)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 74, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .tint(Theme.signal)
                    .focused($zipFocused)
                    .frame(maxWidth: 320)
            }
            .padding(.top, 26)
            .matchedGeometryEffect(id: "zipHero", in: heroNS, isSource: !reduceMotion && stage == .zip)

            Rectangle()
                .fill(.white.opacity(0.16))
                .frame(width: 236, height: 2)
                .clipShape(Capsule())
                .padding(.top, 6)

            ZStack {
                if let name = resolvedArea?.name {
                    Text(name).foregroundStyle(.white.opacity(0.65))
                } else if zipLookupFailed {
                    Text("Check that ZIP").foregroundStyle(.white.opacity(0.45))
                }
            }
            .font(.footnote.weight(.medium))
            .frame(height: 22)
            .padding(.top, 8)
            .animation(.easeInOut(duration: 0.2), value: resolvedArea?.name)

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .transition(stepTransition)
    }

    // MARK: Step 2 — radius

    private var radiusStep: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text("PLAYING AREA")
                    .font(.caption2.weight(.semibold))
                    .kerning(1.8)
                    .foregroundStyle(.secondary)
                Text(areaLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .matchedGeometryEffect(id: "zipHero", in: heroNS,
                                           isSource: !reduceMotion && stage == .radius)
            }
            .padding(.top, 12)

            Spacer(minLength: 0)
        }
        .transition(.opacity)
    }

    private var areaLabel: String {
        if let name = draft.playingAreaName, !name.isEmpty {
            return "\(draft.postalCode) · \(name)"
        }
        return draft.postalCode
    }

    // MARK: Steps 3 & 4 — identity, level

    /// The profile artifact: once identity confirms, avatar and name
    /// become a tile in the composition (rating joins it after level).
    private var avatarTile: some View {
        HStack(spacing: 12) {
            if let avatarImage {
                Image(uiImage: avatarImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color(.systemGray3))
            }
            Text(nameText)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.clear.tint(Theme.forestDeep.opacity(0.4)),
                     in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, margin)
    }

    /// The level artifact — its own block in the stack, matching the
    /// avatar tile's anatomy.
    private var levelTile: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.tennis")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.signal)
                .frame(width: 44)
            Text(tileRatingLine)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.clear.tint(Theme.forestDeep.opacity(0.4)),
                     in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, margin)
    }

    private var tileRatingLine: String {
        if draft.ratingUnknown { return "Tennis · Unrated" }
        guard let system = draft.ratingSystem, let value = draft.ratingValue else { return "Tennis" }
        return "Tennis · \(system == "usta" ? "NTRP" : "UTR") \(value.asNtrp)"
    }

    private var identityAndLevel: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: tileTop - 46 + tileHeight + 24)

            // During .identity the profile lives in the glass card; the
            // settled row appears once the level step takes over.
            if stage == .level {
                identityRow
                levelSelector
                    .transition(stepTransition)
            }

            Spacer(minLength: 0)
        }
    }

    private var identityRow: some View {
        HStack(spacing: 16) {
            Button { showPhotoPicker = true } label: {
                ZStack(alignment: .bottomTrailing) {
                    avatarView(size: stage == .identity ? 64 : 52)
                    if stage == .identity {
                        Circle()
                            .fill(Color(.systemGray5))
                            .frame(width: 22, height: 22)
                            .overlay {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .overlay { Circle().strokeBorder(Color(.systemBackground), lineWidth: 2) }
                            .offset(x: 3, y: 3)
                    }
                }
            }
            .buttonStyle(.plain)
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)

            VStack(alignment: .leading, spacing: 3) {
                if stage == .identity {
                    TextField("Full Name", text: $nameText)
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .tint(Theme.accent)
                        .focused($nameFocused)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    Rectangle()
                        .fill(Color(.systemGray4))
                        .frame(height: 1)
                        .padding(.trailing, 8)
                } else {
                    Text(nameText)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    if let line = ratingLine {
                        Text(line)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if draft.offersPaidSessions == true {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.signal).frame(width: 5, height: 5)
                            Text("Offers paid sessions")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, margin + 2)
        .animation(anim(0.4), value: stage)
    }

    private var ratingLine: String? {
        guard stage != .identity else { return nil }
        guard confirmedSteps >= 4 || stage == .provider || stage == .notifications || stage == .ready
        else { return nil }
        if draft.ratingUnknown { return "Tennis · Unrated" }
        guard let system = draft.ratingSystem, let value = draft.ratingValue else { return nil }
        return "Tennis · \(system.uppercased()) \(value.asNtrp)"
    }

    private func avatarView(size: CGFloat) -> some View {
        Group {
            if let avatarImage {
                Image(uiImage: avatarImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else if nameValid {
                InitialAvatar(name: nameText, size: size)
            } else {
                Circle()
                    .fill(Color(.systemGray6))
                    .frame(width: size, height: size)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.4))
                            .foregroundStyle(Color(.systemGray3))
                    }
            }
        }
    }

    // MARK: Level selector

    private var levelSelector: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("How should we match you?")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("Choose the rating system you use.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 34)

            RatingSystemToggle(selection: $ratingSystem)
                .padding(.top, 22)

            Text(ratingSystem == "usta" ? "USTA" : "UTR")
                .font(.caption.weight(.semibold))
                .kerning(2.2)
                .foregroundStyle(.secondary)
                .padding(.top, 26)

            ZStack {
                if ratingSystem == "usta" {
                    RatingWheel(values: Array(stride(from: 2.5, through: 6.0, by: 0.5)),
                                selection: $ustaSelection)
                } else {
                    RatingWheel(values: (10...165).map { Double($0) / 10 },
                                selection: $utrSelection)
                }
            }
            .frame(height: 84)
            .padding(.top, 2)

            Button("I'm not sure") { confirmLevel(unknown: true) }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 14)
        }
    }

    // MARK: Steps 5–7 — sheet stages + ready composition

    private var composition: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: tileTop - 46 + tileHeight)

            CourseConnector()
                .frame(width: 2, height: 26)
                .padding(.leading, margin + 27)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(stage == .ready ? 1 : 0)

            identityRow

            Spacer(minLength: 0)

            if stage == .ready {
                VStack(spacing: 8) {
                    Text("Your Droma is ready.")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("See who is available near you.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .transition(stepTransition)
                .padding(.bottom, 26)
            }

            Spacer(minLength: 0)
        }
    }

    private var decisionSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stage == .provider {
                providerContent.transition(stepTransition)
            } else {
                notifyContent.transition(stepTransition)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 30)
        .animation(anim(0.45), value: stage)
        .sensoryFeedback(.impact(weight: .light), trigger: providerChoice)
    }

    private var providerContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Do you want to teach or host paid sessions?")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("You can offer lessons, training, or paid practice while still using Droma as a player.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(spacing: 0) {
                choiceRow("Yes, I may offer sessions", selected: providerChoice == true) {
                    providerChoice = true
                }
                Divider().opacity(0.6)
                choiceRow("Not right now", selected: providerChoice == false) {
                    providerChoice = false
                }
            }
            .padding(.top, 14)

            Spacer(minLength: 0)

            Button { confirmProvider() } label: {
                Text("Continue")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.accent)
            .disabled(providerChoice == nil)
            .padding(.bottom, 22)
        }
    }

    private var notifyContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Want to know when the right match appears?")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Droma can notify you when someone nearby fits your level, availability, and playing area.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            Spacer(minLength: 0)

            VStack(spacing: 12) {
                Button { chooseNotifications(true) } label: {
                    Text("Notify me")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)

                Button { chooseNotifications(false) } label: {
                    Text("Not now")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 24)
        }
    }

    private func choiceRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color(.systemGray3))
            }
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Finale pane (matches FloatingPane's mid-detent geometry:
    // 56% of the bottom-ignoring container, 30pt top corners, 9pt side
    // gaps, grounded to the physical bottom)

    private func finalePane(_ geo: GeometryProxy) -> some View {
        let paneHeight = (geo.size.height + geo.safeAreaInsets.bottom) * 0.56
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30,
                                   style: .continuous)
                .fill(Color(.systemBackground))
                .frame(height: paneHeight)
                .padding(.horizontal, 9)
                .offset(y: finaleCard ? 0 : paneHeight + 60)
        }
        .ignoresSafeArea(edges: .bottom)
        .transition(.identity)
        .allowsHitTesting(false)
    }

    // MARK: Bottom bar

    @ViewBuilder private func bottomBar(_ geo: GeometryProxy) -> some View {
        Group {
            switch stage {
            case .location, .radius, .identity, .level, .provider:
                morphCard(geo)
            case .zip:
                cta("Continue", enabled: resolvedArea != nil && zipText.count == 5,
                    action: confirmZip)
                    .padding(.horizontal, margin)
                    .padding(.bottom, 6)
            case .notifications:
                EmptyView()
            case .ready:
                cta("Explore nearby", enabled: true, action: beginFinale)
                    .padding(.horizontal, margin)
                    .padding(.bottom, 6)
            }
        }
        .opacity(finished ? 0 : 1)
    }

    private func cta(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
        }
        .buttonStyle(.glassProminent)
        .tint(Theme.accent)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    // MARK: Actions — location

    /// Flipping the toggle on runs the native permission prompt, then
    /// quietly resolves device → ZIP → area so Continue can jump
    /// straight onto the map. Denial flips the toggle back — the ZIP
    /// fallback is one tap away, never an error.
    private func locationToggled(_ on: Bool) {
        guard on else {
            locationGranted = false
            return
        }
        Task {
            let location = await locationPrefill.currentLocation()
            store.draft.locationPermissionState = locationPrefill.permissionState
            store.save()
            guard locationPrefill.permissionState == .authorized else {
                withAnimation(.easeInOut(duration: 0.2)) { locationEnabled = false }
                return
            }
            locationGranted = true
            guard let location,
                  let zip = await GeoLookup.zip(for: location) else { return }
            resolvedArea = await GeoLookup.area(forZip: zip)
        }
    }

    /// Start IS the permission moment: it prompts even if the toggle
    /// was never touched. The toggle is just an early opt-in. Denied
    /// (now or previously) lands on the ZIP fallback, never an error.
    private func continueFromLocation() {
        if locationGranted, let area = resolvedArea {
            proceedToRadius(with: area)
            return
        }
        locationBusy = true
        Task {
            let location = await locationPrefill.currentLocation()
            store.draft.locationPermissionState = locationPrefill.permissionState
            store.save()
            if locationPrefill.permissionState == .authorized {
                locationGranted = true
                withAnimation(.easeInOut(duration: 0.2)) { locationEnabled = true }
                if resolvedArea == nil, let location,
                   let zip = await GeoLookup.zip(for: location) {
                    resolvedArea = await GeoLookup.area(forZip: zip)
                }
            }
            locationBusy = false
            if locationGranted, let area = resolvedArea {
                proceedToRadius(with: area)
            } else {
                resolvedArea = nil
                store.advance(to: .zip)
                withAnimation(anim(0.5)) { stage = .zip }
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    zipFocused = true
                }
            }
        }
    }

    // MARK: Actions — ZIP

    private func zipChanged(_ new: String) {
        let filtered = String(new.filter(\.isNumber).prefix(5))
        if filtered != new { zipText = filtered }
        resolvedArea = nil
        zipLookupFailed = false
        lookupTask?.cancel()
        guard filtered.count == 5 else { return }
        lookupTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let area = await GeoLookup.area(forZip: filtered)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                resolvedArea = area
                zipLookupFailed = area == nil
            }
        }
    }

    private func confirmZip() {
        guard let area = resolvedArea else { return }
        zipFocused = false
        proceedToRadius(with: area)
    }

    /// Shared landing into the map, from either the granted-location
    /// warp or a confirmed ZIP. The camera starts wide and dives to the
    /// playing area while the sketch dissolves into the real map.
    private func proceedToRadius(with area: PlayingArea) {
        store.draft.postalCode = area.postalCode
        store.draft.playingAreaName = area.name
        store.draft.areaCenterLat = area.center.latitude
        store.draft.areaCenterLng = area.center.longitude
        store.advance(to: .radius)
        let target = Double(draft.travelRadiusMiles)
        rawMiles = target
        circleScale = reduceMotion ? 1 : 0.3
        if reduceMotion {
            camera = .region(fullscreenRegion(miles: target))
            withAnimation(anim()) { stage = .radius }
            circleScale = 1
            return
        }
        camera = .region(fullscreenRegion(miles: target * 3.2))
        withAnimation(anim(0.6)) { stage = .radius }
        withAnimation(.spring(response: 1.0, dampingFraction: 0.95).delay(0.12)) {
            camera = .region(fullscreenRegion(miles: target))
        }
        withAnimation(anim(0.7).delay(0.3)) { circleScale = 1 }
        Task {
            // MapCameraPosition doesn't reliably land a region set mid
            // animation — settle the dive on the exact target once the
            // spring window closes.
            try? await Task.sleep(for: .milliseconds(1500))
            guard stage == .radius, !manualRadius else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.92)) {
                camera = .region(fullscreenRegion(miles: target))
            }
        }
    }

    // MARK: Actions — radius

    private func startManualEntry() {
        manualText = ""   // ghost shows the current value; typing replaces
        manualRadius = true
        manualFocused = true
    }

    private func manualChanged(_ new: String) {
        let filtered = String(new.filter(\.isNumber).prefix(2))
        if filtered != new { manualText = filtered }
        guard let value = Int(filtered), (1...30).contains(value) else { return }
        withAnimation(anim(0.45)) {
            camera = .region(fullscreenRegion(miles: Double(value)))
        }
    }

    private func confirmRadius() {
        manualFocused = false
        manualRadius = false
        recenterTask?.cancel()
        store.draft.travelRadiusMiles = displayMiles
        store.advance(to: .identity)
        let miles = displayMiles
        // Bouncier spring than the other steps: the map visibly
        // crunches down into its tile while the card climbs.
        withAnimation(reduceMotion ? .easeInOut(duration: 0.22)
                                   : .spring(response: 0.62, dampingFraction: 0.72)) {
            stage = .identity
            camera = .region(tileRegion(miles: miles))
        }
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            guard stage == .identity else { return }
            nameFocused = true
            // The frame morph races the camera set inside one
            // transaction, and MapKit writes a refitted camera back to
            // the binding while the spring is still moving — re-assert
            // the tile framing only after the morph has fully settled.
            try? await Task.sleep(for: .milliseconds(500))
            guard mapIsTile, !finished else { return }
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { camera = .region(tileRegion(miles: miles)) }
        }
    }

    // MARK: Actions — identity, level

    private func confirmIdentity() {
        nameFocused = false
        store.draft.fullName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        store.draft.dateOfBirth = dobTouched ? dob : nil
        store.advance(to: .level)
        withAnimation(anim(0.5)) { stage = .level }
    }

    private func confirmLevel(unknown: Bool) {
        commitLevelManualIfNeeded()
        if unknown {
            store.draft.ratingUnknown = true
            store.draft.ratingSystem = nil
            store.draft.ratingValue = nil
        } else {
            store.draft.ratingUnknown = false
            store.draft.ratingSystem = ratingSystem
            store.draft.ratingValue = ratingSystem == "usta" ? ustaSelection : utrSelection
        }
        store.advance(to: .provider)
        withAnimation(anim(0.5)) { stage = .provider }
    }

    /// Last decision → persist everything and warp into Explore.
    private func confirmProviderAndFinish() {
        store.draft.offersPaidSessions = providerChoice == true
        store.save()
        if !didPersist {
            didPersist = true
            Task { await store.persistProfile(current: profile) }
        }
        beginFinale()
    }

    // MARK: Actions — sheet decisions

    private func confirmProvider() {
        store.draft.offersPaidSessions = providerChoice ?? false
        store.advance(to: .notifications)
        withAnimation(anim(0.45)) { stage = .notifications }
    }

    private func chooseNotifications(_ wants: Bool) {
        store.draft.notificationsPreference = wants
        Task {
            if wants {
                let granted = await NotificationPermission.request()
                store.draft.notificationPermissionState = granted ? .authorized : .denied
            }
            store.advance(to: .ready)
            await MainActor.run {
                withAnimation(anim(0.5)) { stage = .ready }
            }
            if !didPersist {
                didPersist = true
                await store.persistProfile(current: profile)
            }
        }
    }

    // MARK: Finale

    private func beginFinale() {
        withAnimation(anim(0.6)) {
            finished = true
            camera = .region(MKCoordinateRegion(
                center: draft.areaCenter ?? CLLocationCoordinate2D(latitude: 34.012, longitude: -118.472),
                span: .init(latitudeDelta: 0.09, longitudeDelta: 0.09)))
        }
        // Map warps in first; the pane draws up right behind it, and the
        // app swap happens over a surface that already looks like Explore.
        if reduceMotion {
            finaleCard = true
        } else {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.85).delay(0.35)) {
                finaleCard = true
            }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 1150))
            await MainActor.run { store.enterApp(app) }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { return }
            await MainActor.run {
                avatarImage = image
                store.saveAvatar(image)
            }
        }
    }

    // MARK: Restore

    private func restore() {
        nameText = draft.fullName.isEmpty ? (stage == .identity ? "" : draft.fullName) : draft.fullName
        if let saved = draft.dateOfBirth {
            dob = saved
            dobTouched = true
        }
        avatarImage = store.loadAvatar()
        zipText = draft.postalCode
        providerChoice = draft.offersPaidSessions
        if let system = draft.ratingSystem { ratingSystem = system }
        if let value = draft.ratingValue {
            if ratingSystem == "usta" { ustaSelection = value } else { utrSelection = value }
        }
        rawMiles = Double(draft.travelRadiusMiles)

        switch stage {
        case .location:
            // A prior grant re-arms the toggle (and re-resolves the area
            // via its onChange) so resume keeps the fast path.
            if draft.locationPermissionState == .authorized {
                locationEnabled = true
            }
        case .zip:
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                zipFocused = true
            }
        case .radius:
            camera = .region(fullscreenRegion(miles: Double(draft.travelRadiusMiles)))
        default:
            camera = .region(tileRegion(miles: draft.travelRadiusMiles == 0 ? 6 : draft.travelRadiusMiles))
            // Post-identity stages display a name; identity itself keeps
            // the placeholder until the user types.
            if stage != .identity, nameText.isEmpty { nameText = profile.displayName }
        }
    }

    // MARK: Region math

    private var center: CLLocationCoordinate2D {
        draft.areaCenter ?? CLLocationCoordinate2D(latitude: 34.012, longitude: -118.472)
    }

    /// Region whose visible width puts `miles` at the design fraction of
    /// the screen — the inverse of `miles(for:)`.
    private func fullscreenRegion(miles: Double) -> MKCoordinateRegion {
        let widthMeters = miles * metersPerMile / circleFractionFull
        let lngDelta = widthMeters / (metersPerDegree * cos(center.latitude * .pi / 180))
        let latDelta = widthMeters * (fullSize.height / fullSize.width) / metersPerDegree
        return MKCoordinateRegion(center: center,
                                  span: .init(latitudeDelta: latDelta, longitudeDelta: lngDelta))
    }

    private func tileRegion(miles: Int) -> MKCoordinateRegion {
        let tileWidth = fullSize.width - margin * 2
        let heightMeters = Double(miles) * metersPerMile / circleFractionTile
        let widthMeters = heightMeters * (tileWidth / tileHeight)
        let lngDelta = widthMeters / (metersPerDegree * cos(center.latitude * .pi / 180))
        return MKCoordinateRegion(center: center,
                                  span: .init(latitudeDelta: heightMeters / metersPerDegree,
                                              longitudeDelta: lngDelta))
    }

    private func miles(for region: MKCoordinateRegion) -> Double {
        let widthMeters = region.span.longitudeDelta
            * metersPerDegree * cos(region.center.latitude * .pi / 180)
        return widthMeters * circleFractionFull / metersPerMile
    }

    /// Pinches anchor at the touch centroid, so the camera wanders off
    /// the playing-area center. Once camera events go quiet, glide the
    /// world back under the (screen-fixed) circle.
    private func scheduleRecenter(_ region: MKCoordinateRegion) {
        recenterTask?.cancel()
        let dLat = abs(region.center.latitude - center.latitude)
        let dLng = abs(region.center.longitude - center.longitude)
        guard dLat > region.span.latitudeDelta * 0.01
            || dLng > region.span.longitudeDelta * 0.01 else { return }
        recenterTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, stage == .radius else { return }
            await MainActor.run {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
                    camera = .region(MKCoordinateRegion(center: center, span: region.span))
                }
            }
        }
    }
}

// ============================================================
// Pieces
// ============================================================

/// The course mark as the onboarding progress motif: the route draws
/// itself in as answers are confirmed; the endpoint ring lights signal
/// green when the composition is complete.
private struct DromaProgressMark: View {
    var progress: Double
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            let g = MarkGeometry.self
            let side = min(geo.size.width, geo.size.height)
            let s = side / g.box
            let inset = CGSize(width: (geo.size.width - side) / 2,
                               height: (geo.size.height - side) / 2)
            let base = tint.opacity(0.18)

            ZStack {
                DromaCourse().stroke(base, style: .init(lineWidth: g.stroke * s, lineCap: .round))
                DromaStem().stroke(progress >= 1 ? tint : base,
                                   style: .init(lineWidth: g.stroke * s, lineCap: .round))
                DromaCourse()
                    .trim(from: 0, to: progress)
                    .stroke(tint, style: .init(lineWidth: g.stroke * s, lineCap: .round))

                Circle()
                    .strokeBorder(progress > 0 ? tint : base, lineWidth: g.nodeRing.stroke * s)
                    .frame(width: (g.nodeRing.r * 2 + g.nodeRing.stroke) * s,
                           height: (g.nodeRing.r * 2 + g.nodeRing.stroke) * s)
                    .position(x: g.nodeRing.cx * s + inset.width,
                              y: g.nodeRing.cy * s + inset.height)

                Circle()
                    .strokeBorder(progress >= 1 ? Theme.signal : base,
                                  lineWidth: g.endRing.stroke * s)
                    .frame(width: (g.endRing.r * 2 + g.endRing.stroke) * s,
                           height: (g.endRing.r * 2 + g.endRing.stroke) * s)
                    .position(x: g.endRing.cx * s + inset.width,
                              y: g.baselineY * s + inset.height)
            }
            .animation(.spring(response: 0.7, dampingFraction: 0.9), value: progress)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Compact glass segmented control for the rating system.
private struct RatingSystemToggle: View {
    @Binding var selection: String
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            segment("USTA", value: "usta")
            segment("UTR", value: "utr")
        }
        .padding(4)
        .glass(in: Capsule())
    }

    private func segment(_ label: String, value: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { selection = value }
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selection == value ? .white : Theme.ink)
                .padding(.horizontal, 26)
                .padding(.vertical, 9)
                .background {
                    if selection == value {
                        Capsule().fill(Theme.ink)
                            .matchedGeometryEffect(id: "pill", in: ns)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

/// Horizontally snapping rating wheel: the selected value rides large
/// in the center, neighbors fall away in scale and opacity. Tapping
/// the centered value hands off to manual entry.
private struct RatingWheel: View {
    let values: [Double]
    @Binding var selection: Double?
    var dark = false
    var onTapSelected: () -> Void = {}

    private let cellWidth: CGFloat = 88

    var body: some View {
        GeometryReader { geo in
            let fallbackWidth = geo.size.width
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(values, id: \.self) { value in
                        Text(value.asNtrp)
                            .font(.system(size: 44, weight: .semibold).monospacedDigit())
                            .foregroundStyle(dark ? .white : Theme.ink)
                            .frame(width: cellWidth)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if value == selection {
                                    onTapSelected()
                                } else {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        selection = value
                                    }
                                }
                            }
                            .visualEffect { content, proxy in
                                let mid = proxy.frame(in: .scrollView).midX
                                let container = proxy.bounds(of: .scrollView)?.width ?? fallbackWidth
                                let d = abs(mid - container / 2)
                                let scale = max(0.52, 1 - (d / container) * 1.15)
                                let fade = max(0.18, 1 - (d / container) * 2.1)
                                return content.scaleEffect(scale).opacity(fade)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection, anchor: .center)
            .safeAreaPadding(.horizontal, (geo.size.width - cellWidth) / 2)
            .onAppear {
                // scrollPosition doesn't apply its initial value until
                // layout exists — re-assert it one tick later.
                guard let target = selection else { return }
                selection = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { selection = target }
                }
            }
        }
    }
}

/// Thin course line linking the completed elements — the mark's
/// language (route + node) applied to the composition itself.
private struct CourseConnector: View {
    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(Theme.forest.opacity(0.22)).frame(width: 2)
            Circle()
                .strokeBorder(Theme.signal.opacity(0.8), lineWidth: 2)
                .frame(width: 7, height: 7)
        }
    }
}

/// White pill with the Moonlitt press behavior: while held, the body
/// dims to gray and a radial light tracks the finger — as if a lamp is
/// aimed where you touch. The label rolls natively when it changes.
private struct ShinePill: View {
    let label: String
    let busy: Bool
    let enabled: Bool
    let action: () -> Void

    @State private var pressed = false
    @State private var touch: CGPoint = .zero

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Capsule().fill(.white)
                if pressed {
                    Capsule().fill(.black.opacity(0.08))
                    RadialGradient(colors: [.white, .white.opacity(0)],
                                   center: UnitPoint(x: touch.x / max(geo.size.width, 1),
                                                     y: touch.y / max(geo.size.height, 1)),
                                   startRadius: 2, endRadius: 95)
                        .clipShape(Capsule())
                        .transition(.opacity)
                }
                if busy {
                    ProgressView().tint(.black)
                } else {
                    Text(label)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.black)
                        .contentTransition(.numericText())
                }
            }
            .contentShape(Capsule())
            .scaleEffect(pressed ? 1.02 : 1)
            .animation(.easeOut(duration: 0.15), value: pressed)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled else { return }
                        pressed = true
                        touch = value.location   // unanimated — follows the finger
                    }
                    .onEnded { value in
                        pressed = false
                        let inside = CGRect(origin: .zero, size: geo.size)
                            .insetBy(dx: -12, dy: -12)
                            .contains(value.location)
                        if inside, enabled, !busy { action() }
                    }
            )
        }
        .frame(height: 52)
        .opacity(enabled || busy ? 1 : 0.55)
    }
}

/// The living network: a stylized Droma neighborhood in the brand
/// green — venues and players as glowing dots, sessions connecting,
/// rates being set. Same energy as the landing page's court motif.
private struct DromaNetworkField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Unit-space layout, hand-placed for composition. Class 0 = venue
    // (bright signal), 1 = player (mint), 2 = faint background node.
    private static let dots: [(x: CGFloat, y: CGFloat, cls: Int)] = [
        (0.18, 0.22, 1), (0.42, 0.14, 2), (0.68, 0.19, 1), (0.88, 0.30, 2),
        (0.10, 0.48, 2), (0.30, 0.40, 0), (0.57, 0.36, 1), (0.80, 0.52, 0),
        (0.22, 0.66, 1), (0.46, 0.58, 2), (0.64, 0.70, 1), (0.90, 0.74, 2),
        (0.12, 0.86, 2), (0.38, 0.82, 0), (0.72, 0.88, 1), (0.54, 0.94, 2),
    ]
    private static let pairs: [(Int, Int)] = [
        (5, 8), (7, 10), (6, 2), (13, 14), (5, 0), (7, 3), (13, 9), (10, 14),
    ]
    private static let events: [String] = [
        "Matched · 4.0", "$45 · rate set", "Connected", "$30 · rate set",
        "Court booked", "Matched · UTR 7", "Connected", "$60 · lesson",
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = reduceMotion ? 47.6
                    : timeline.date.timeIntervalSinceReferenceDate
                let inset: CGFloat = 14
                func at(_ d: (x: CGFloat, y: CGFloat, cls: Int), _ i: Int) -> CGPoint {
                    let drift: CGFloat = d.cls == 2 ? 2.5 : 4.5
                    return CGPoint(
                        x: inset + d.x * (size.width - inset * 2)
                            + sin(t * 0.35 + Double(i) * 1.7) * drift,
                        y: inset + d.y * (size.height - inset * 2)
                            + cos(t * 0.28 + Double(i) * 2.3) * drift
                    )
                }

                // Neighborhood fabric: parks, a street grid, and two
                // diagonal avenues — enough map to read as a place.
                let parks: [CGRect] = [
                    CGRect(x: size.width * 0.05, y: size.height * 0.28,
                           width: size.width * 0.24, height: size.height * 0.15),
                    CGRect(x: size.width * 0.60, y: size.height * 0.05,
                           width: size.width * 0.32, height: size.height * 0.17),
                    CGRect(x: size.width * 0.68, y: size.height * 0.58,
                           width: size.width * 0.26, height: size.height * 0.20),
                    CGRect(x: size.width * 0.16, y: size.height * 0.74,
                           width: size.width * 0.20, height: size.height * 0.14),
                ]
                for park in parks {
                    ctx.fill(Path(roundedRect: park, cornerRadius: 14),
                             with: .color(Theme.signal.opacity(0.05)))
                }

                var grid = Path()
                for f in [0.12, 0.34, 0.56, 0.78] {
                    grid.move(to: CGPoint(x: size.width * f, y: 0))
                    grid.addLine(to: CGPoint(x: size.width * f + 16, y: size.height))
                }
                for f in [0.16, 0.38, 0.60, 0.82] {
                    grid.move(to: CGPoint(x: 0, y: size.height * f))
                    grid.addLine(to: CGPoint(x: size.width, y: size.height * f - 12))
                }
                ctx.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 1)

                var avenues = Path()
                avenues.move(to: CGPoint(x: -10, y: size.height * 0.70))
                avenues.addQuadCurve(to: CGPoint(x: size.width + 10, y: size.height * 0.30),
                                     control: CGPoint(x: size.width * 0.55, y: size.height * 0.58))
                avenues.move(to: CGPoint(x: size.width * 0.24, y: -10))
                avenues.addQuadCurve(to: CGPoint(x: size.width * 0.92, y: size.height + 10),
                                     control: CGPoint(x: size.width * 0.44, y: size.height * 0.52))
                ctx.stroke(avenues, with: .color(.white.opacity(0.10)),
                           style: .init(lineWidth: 2.5, lineCap: .round))

                // Two staggered connection events.
                let period = 3.4
                for channel in 0..<2 {
                    let shifted = t + Double(channel) * period / 2
                    let idx = (Int(shifted / period) * 2 + channel) % Self.pairs.count
                    let phase = (shifted.truncatingRemainder(dividingBy: period)) / period
                    let pair = Self.pairs[idx]
                    let a = at(Self.dots[pair.0], pair.0)
                    let b = at(Self.dots[pair.1], pair.1)

                    let grow = min(1, phase / 0.24)
                    let eased = 1 - pow(1 - grow, 3)
                    let fade = phase > 0.82 ? max(0, 1 - (phase - 0.82) / 0.18) : 1
                    let head = CGPoint(x: a.x + (b.x - a.x) * eased,
                                       y: a.y + (b.y - a.y) * eased)

                    var line = Path()
                    line.move(to: a)
                    line.addLine(to: head)
                    ctx.stroke(line, with: .color(Theme.signal.opacity(0.5 * fade)),
                               style: .init(lineWidth: 1.5, lineCap: .round))

                    // Event chip near the midpoint once the line lands.
                    if phase > 0.3, phase < 0.86 {
                        let chipFade = min(1, (phase - 0.3) / 0.1)
                            * (phase > 0.74 ? max(0, 1 - (phase - 0.74) / 0.12) : 1)
                        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 16)
                        let text = ctx.resolve(
                            Text(Self.events[idx])
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                        )
                        let ts = text.measure(in: CGSize(width: 200, height: 40))
                        var chip = CGRect(x: mid.x - ts.width / 2 - 9,
                                          y: mid.y - ts.height / 2 - 5,
                                          width: ts.width + 18, height: ts.height + 10)
                        // Keep chips fully inside the field.
                        chip.origin.x = min(max(chip.origin.x, 2), size.width - chip.width - 2)
                        chip.origin.y = min(max(chip.origin.y, 2), size.height - chip.height - 2)
                        let chipCenter = CGPoint(x: chip.midX, y: chip.midY)
                        ctx.opacity = chipFade
                        ctx.fill(Path(roundedRect: chip, cornerRadius: chip.height / 2),
                                 with: .color(Theme.forestDeep.opacity(0.72)))
                        ctx.stroke(Path(roundedRect: chip, cornerRadius: chip.height / 2),
                                   with: .color(.white.opacity(0.14)), lineWidth: 1)
                        ctx.draw(text, at: chipCenter)
                        ctx.opacity = 1
                    }
                }

                // Nodes on top: venues render as little courts, players
                // as glowing marks (some ringed), extras as grain.
                for (i, dot) in Self.dots.enumerated() {
                    let p = at(dot, i)
                    let pulse = 0.5 + 0.5 * sin(t * 1.1 + Double(i) * 2.1)
                    switch dot.cls {
                    case 0:
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 22, y: p.y - 18, width: 44, height: 36)),
                                 with: .color(Theme.signal.opacity(0.07 + 0.07 * pulse)))
                        let angle = CGFloat(i) * 0.55 - 0.35
                        let move = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: angle)
                        let court = Path(roundedRect: CGRect(x: -16, y: -9, width: 32, height: 18),
                                         cornerRadius: 3.5).applying(move)
                        var net = Path()
                        net.move(to: CGPoint(x: 0, y: -9))
                        net.addLine(to: CGPoint(x: 0, y: 9))
                        ctx.stroke(court, with: .color(Theme.signal.opacity(0.85)), lineWidth: 1.4)
                        ctx.stroke(net.applying(move),
                                   with: .color(Theme.signal.opacity(0.5)), lineWidth: 1)
                    case 1:
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)),
                                 with: .color(Theme.signal.opacity(0.06 + 0.09 * pulse)))
                        if i % 3 == 0 {
                            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 7.5, y: p.y - 7.5, width: 15, height: 15)),
                                       with: .color(.white.opacity(0.22)), lineWidth: 1)
                        }
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                                 with: .color(Color(red: 0.72, green: 0.95, blue: 0.80).opacity(0.9)))
                    default:
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)),
                                 with: .color(.white.opacity(0.30 + 0.15 * pulse)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Slow drifting highlight for the dark opening — atmosphere, not
/// decoration. Static under Reduce Motion.
private struct DriftingLight: View {
    var active: Bool
    @State private var up = false

    var body: some View {
        Ellipse()
            .fill(.white.opacity(0.045))
            .frame(width: 340, height: 240)
            .blur(radius: 60)
            .offset(x: up ? 70 : -70, y: up ? -120 : -30)
            .onAppear {
                guard active else { return }
                withAnimation(.easeInOut(duration: 13).repeatForever(autoreverses: true)) {
                    up = true
                }
            }
    }
}
