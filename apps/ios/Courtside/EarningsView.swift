import SwiftUI

// ============================================================
// Earnings: the provider's money surface. A compact, buttonless
// blue pass on the dashboard — Apple Wallet meets the Passport —
// that zooms into a full-screen command center: hero balance,
// payout account state, and activity. The one blue family in
// the app; everything else stays forest/gray/green.
// ============================================================

// MARK: - Palette

/// Deep water under stadium lights: midnight base, royal accents,
/// electric highlights, icy text. Financial but still Droma —
/// no purple, no fintech neon.
private enum Sea {
    /// #0A1834 — deep midnight blue.
    static let top = Color(red: 0.039, green: 0.094, blue: 0.204)
    /// #050E20 — midnight floor.
    static let bottom = Color(red: 0.020, green: 0.055, blue: 0.125)
    /// #2E63F0 — royal blue, the action accent on white.
    static let royal = Color(red: 0.180, green: 0.388, blue: 0.941)
    /// #56CFFF — electric highlight for line work and glow.
    static let electric = Color(red: 0.337, green: 0.812, blue: 1.0)
    /// #EAF3FF — icy white for text on blue.
    static let ice = Color(red: 0.918, green: 0.953, blue: 1.0)

    static var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Payout account state

/// Payout rails aren't live pre-launch; the surfaces they'll drive
/// are designed now. Default is the honest `.comingSoon` — the
/// DEBUG env PAYOUT_STATE=connected|incomplete|none previews the
/// post-launch states without faking them in production.
enum PayoutAccount: Equatable {
    case comingSoon
    case notConnected
    case incomplete
    case connected(kind: String, last4: String)

    static var current: PayoutAccount {
        #if DEBUG
        switch ProcessInfo.processInfo.environment["PAYOUT_STATE"] {
        case "connected": return .connected(kind: "Checking", last4: "4821")
        case "incomplete": return .incomplete
        case "none": return .notConnected
        default: break
        }
        #endif
        return .comingSoon
    }

    /// True when the user still has setup to do (post-launch states).
    var needsSetup: Bool {
        self == .notConnected || self == .incomplete
    }
}

// MARK: - Stats

/// Money derives from sessions actually provided — same honest
/// rules as the dashboard: completed = available, booked-future =
/// pending. Never self-reported, never projected.
struct EarningsStats {
    let availableCents: Int
    let pendingCents: Int

    init(hits: [MyHit]) {
        let mine = hits.filter { $0.myRole == "owner" }
        availableCents = mine
            .filter { $0.status == .completed }
            .compactMap(\.priceCents).reduce(0, +)
        pendingCents = mine
            .filter { $0.status == .confirmed && $0.startAt > .now }
            .compactMap(\.priceCents).reduce(0, +)
    }

    var isEmpty: Bool { availableCents == 0 && pendingCents == 0 }
}

/// What the tile (and hero) should lead with.
private enum MoneyState {
    case available      // money ready; pending may ride along
    case pendingOnly
    case setupNeeded    // no money and the account needs attention
    case fresh          // nothing yet

    init(stats: EarningsStats, account: PayoutAccount) {
        if stats.availableCents > 0 { self = .available }
        else if stats.pendingCents > 0 { self = .pendingOnly }
        else if account.needsSetup { self = .setupNeeded }
        else { self = .fresh }
    }
}

/// One line answering "is my payout setup complete?" — shown small
/// on the tile and under the hero. No fake payout dates: timing
/// copy appears only once real payout schedules exist.
private func accountLine(_ account: PayoutAccount) -> String {
    switch account {
    case .comingSoon: "Payouts open at launch"
    case .notConnected: "Payout setup needed"
    case .incomplete: "Finish payout setup"
    case .connected(_, let last4): "Paying out to •••• \(last4)"
    }
}

// MARK: - Dashboard section (tile + full-page presentation)

struct EarningsSection: View {
    let hits: [MyHit]
    /// Fresh state's "Offer a session" — routes into the offer
    /// composer after the page dismisses.
    let onOfferSession: () -> Void

    @State private var showPage = false
    @Namespace private var zoom

    var body: some View {
        Button {
            showPage = true
        } label: {
            EarningsTile(stats: EarningsStats(hits: hits), account: .current)
        }
        .buttonStyle(EarningsPressStyle())
        .matchedTransitionSource(id: "earnings-card", in: zoom)
        .sensoryFeedback(.impact(weight: .light), trigger: showPage) { _, opened in opened }
        .fullScreenCover(isPresented: $showPage) {
            EarningsPage(hits: hits, onOfferSession: onOfferSession)
                .navigationTransition(.zoom(sourceID: "earnings-card", in: zoom))
        }
    }
}

private struct EarningsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8),
                       value: configuration.isPressed)
    }
}

// MARK: - Compact tile (buttonless — the whole card is the action)

struct EarningsTile: View {
    let stats: EarningsStats
    let account: PayoutAccount

    private var state: MoneyState { MoneyState(stats: stats, account: account) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EARNINGS")
                .font(.caption2.weight(.semibold))
                .kerning(1.4)
                .foregroundStyle(Sea.ice.opacity(0.62))

            Spacer(minLength: 18)

            switch state {
            case .available:
                money(stats.availableCents, label: "Available")
                footer(pending: stats.pendingCents > 0
                       ? "\(stats.pendingCents.asPrice) pending" : nil,
                       line: accountLine(account))
            case .pendingOnly:
                money(stats.pendingCents, label: "Pending")
                footer(pending: nil,
                       line: "Expected after your next completed session")
            case .setupNeeded:
                message("Finish payout setup",
                        "Connect your payout account to accept paid bookings.")
            case .fresh:
                message("No earnings yet",
                        "Offer your first paid session to start receiving payouts.")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 150)
        .background {
            ZStack {
                Sea.gradient
                // Royal underlight from the lower-left, electric air
                // top-right — the "lit from somewhere" financial sheen.
                RadialGradient(colors: [Sea.royal.opacity(0.30), .clear],
                               center: .init(x: 0.12, y: 1.1),
                               startRadius: 0, endRadius: 300)
                RadialGradient(colors: [Sea.electric.opacity(0.10), .clear],
                               center: .init(x: 0.88, y: 0.05),
                               startRadius: 0, endRadius: 240)
                LinearGradient(colors: [.white.opacity(0.08), .clear],
                               startPoint: .topLeading,
                               endPoint: .init(x: 0.45, y: 0.55))
                FlowMotif()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func money(_ cents: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(cents.asPrice)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Sea.ice)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Sea.ice.opacity(0.66))
        }
    }

    @ViewBuilder
    private func footer(pending: String?, line: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let pending {
                Text(pending)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Sea.ice.opacity(0.58))
            }
            Text(line)
                .font(.caption)
                .foregroundStyle(Sea.ice.opacity(0.42))
        }
        .padding(.top, 9)
    }

    private func message(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Sea.ice)
            Text(body)
                .font(.footnote)
                .foregroundStyle(Sea.ice.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Flow motifs (money moving through the network)

private func flowPath(through points: [CGPoint]) -> Path {
    var path = Path()
    guard let first = points.first else { return path }
    path.move(to: first)
    guard points.count > 1 else { return path }
    for i in 1..<points.count {
        let previous = points[i - 1]
        let mid = CGPoint(x: (previous.x + points[i].x) / 2,
                          y: (previous.y + points[i].y) / 2)
        path.addQuadCurve(to: mid, control: previous)
    }
    path.addLine(to: points[points.count - 1])
    return path
}

/// Card background: one fluid line flowing toward a glowing
/// endpoint, a faint echo beneath it. Abstract payout flow, not a
/// chart. Static on the tile — motion belongs to the full page.
private struct FlowMotif: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let units: [CGPoint] = [
                .init(x: -0.02, y: 0.60), .init(x: 0.30, y: 0.48),
                .init(x: 0.56, y: 0.28), .init(x: 0.88, y: 0.22),
            ]
            let points = units.map { CGPoint(x: $0.x * w, y: $0.y * h) }
            let line = flowPath(through: points)

            // Echo line — thin technical linework under the flow.
            var echo = context
            echo.translateBy(x: 0, y: 12)
            echo.stroke(line, with: .color(.white.opacity(0.06)), lineWidth: 1)

            context.stroke(
                line,
                with: .linearGradient(
                    Gradient(colors: [Sea.electric.opacity(0.05),
                                      Sea.electric.opacity(0.45)]),
                    startPoint: points[0], endPoint: points[3]),
                style: .init(lineWidth: 1.3, lineCap: .round)
            )

            // Waypoint nodes along the route.
            for p in [points[1], points[2]] {
                context.fill(
                    Path(ellipseIn: CGRect(x: p.x - 1.8, y: p.y - 1.8,
                                           width: 3.6, height: 3.6)),
                    with: .color(.white.opacity(0.35))
                )
            }

            // The destination: one glowing endpoint.
            let end = points[3]
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 6))
                layer.fill(
                    Path(ellipseIn: CGRect(x: end.x - 7, y: end.y - 7,
                                           width: 14, height: 14)),
                    with: .color(Sea.electric.opacity(0.55))
                )
            }
            context.fill(
                Path(ellipseIn: CGRect(x: end.x - 2.5, y: end.y - 2.5,
                                       width: 5, height: 5)),
                with: .color(.white.opacity(0.95))
            )
        }
        .allowsHitTesting(false)
    }
}

/// Page hero field: the same route language, immersive — packets
/// drift along the line and the endpoint breathes. Freezes under
/// Reduce Motion.
private struct FlowField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let w = size.width, h = size.height

                // Sparse technical lattice.
                let spacing: CGFloat = 34
                var y: CGFloat = spacing / 2
                while y < h {
                    var x: CGFloat = spacing / 2
                    while x < w {
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                            with: .color(.white.opacity(0.035))
                        )
                        x += spacing
                    }
                    y += spacing
                }

                let units: [CGPoint] = [
                    .init(x: -0.02, y: 0.78), .init(x: 0.22, y: 0.66),
                    .init(x: 0.46, y: 0.48), .init(x: 0.70, y: 0.38),
                    .init(x: 0.90, y: 0.30),
                ]
                let points = units.map { CGPoint(x: $0.x * w, y: $0.y * h) }
                let line = flowPath(through: points)

                var echo = context
                echo.translateBy(x: 0, y: 16)
                echo.stroke(line, with: .color(.white.opacity(0.05)), lineWidth: 1)

                context.stroke(
                    line,
                    with: .linearGradient(
                        Gradient(colors: [Sea.electric.opacity(0.04),
                                          Sea.electric.opacity(0.4)]),
                        startPoint: points[0], endPoint: points[4]),
                    style: .init(lineWidth: 1.4, lineCap: .round)
                )

                // Packets drifting toward the endpoint.
                context.stroke(
                    line,
                    with: .color(Sea.electric.opacity(0.75)),
                    style: .init(lineWidth: 2.2, lineCap: .round,
                                 dash: [3, 150],
                                 dashPhase: CGFloat(-t * 24).truncatingRemainder(dividingBy: 153))
                )

                for p in [points[1], points[2], points[3]] {
                    context.fill(
                        Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)),
                        with: .color(.white.opacity(0.4))
                    )
                }

                // Breathing destination node.
                let end = points[4]
                let breath = 1 + 0.18 * sin(t * 1.7)
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 9))
                    let r = 10 * breath
                    layer.fill(
                        Path(ellipseIn: CGRect(x: end.x - r, y: end.y - r,
                                               width: r * 2, height: r * 2)),
                        with: .color(Sea.electric.opacity(0.5))
                    )
                }
                context.fill(
                    Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)),
                    with: .color(.white.opacity(0.95))
                )
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Full page (the command center)

struct EarningsPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let hits: [MyHit]
    let onOfferSession: () -> Void

    private let account = PayoutAccount.current
    private var stats: EarningsStats { EarningsStats(hits: hits) }
    private var state: MoneyState { MoneyState(stats: stats, account: account) }

    /// Count-in target for the hero numeral.
    @State private var shownCents = 0
    @State private var overlay: PageOverlay?

    /// Paid sessions as the provider, newest first — completed money
    /// plus booked-not-played pending.
    private var activity: [MyHit] {
        hits.filter { $0.myRole == "owner" && ($0.type == .lesson || $0.type == .paidHit) }
            .filter { $0.status == .completed || ($0.status == .confirmed && $0.startAt > .now) }
            .sorted { $0.startAt > $1.startAt }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Sea.gradient.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    hero
                    contentSurface
                }
            }
            .scrollIndicators(.hidden)

            topBar

            if let overlay {
                overlayCard(overlay)
            }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: overlay) { old, new in new != nil }
        .onAppear {
            let target = heroCents
            if reduceMotion {
                shownCents = target
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    withAnimation(.snappy(duration: 0.8)) { shownCents = target }
                }
            }
        }
    }

    private var heroCents: Int {
        state == .pendingOnly ? stats.pendingCents : stats.availableCents
    }

    // MARK: chrome

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Close earnings")
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    // MARK: hero

    private var hero: some View {
        VStack(spacing: 0) {
            Text("EARNINGS")
                .font(.caption.weight(.semibold))
                .kerning(1.8)
                .foregroundStyle(Sea.ice.opacity(0.6))
                .padding(.top, 74)

            switch state {
            case .available, .pendingOnly:
                Text(shownCents.asPrice)
                    .font(.system(size: 58, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Sea.ice)
                    .contentTransition(.numericText(value: Double(shownCents)))
                    .padding(.top, 14)
                Text(state == .pendingOnly ? "Pending" : "Available")
                    .font(.body)
                    .foregroundStyle(Sea.ice.opacity(0.66))
                    .padding(.top, 2)

                VStack(spacing: 3) {
                    if state == .available, stats.pendingCents > 0 {
                        Text("\(stats.pendingCents.asPrice) pending")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Sea.ice.opacity(0.6))
                    }
                    Text(state == .pendingOnly
                         ? "Expected after your next completed session"
                         : accountLine(account))
                        .font(.footnote)
                        .foregroundStyle(Sea.ice.opacity(0.42))
                }
                .padding(.top, 16)

            case .setupNeeded:
                heroMessage("Finish payout setup",
                            "Connect your payout account to accept paid bookings.")
            case .fresh:
                heroMessage("No earnings yet",
                            "Offer your first paid session to start receiving payouts.")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 46)
        .background {
            FlowField()
                .padding(.top, 30)
        }
    }

    private func heroMessage(_ title: String, _ line: String) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Sea.ice)
                .padding(.top, 22)
            Text(line)
                .font(.subheadline)
                .foregroundStyle(Sea.ice.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 44)
        }
    }

    // MARK: white surface

    /// Fixed white with fixed dark text — the page forces dark scheme
    /// for the status bar, so nothing here may be scheme-adaptive.
    private var contentSurface: some View {
        VStack(alignment: .leading, spacing: 0) {
            actions

            sectionLabel("PAYOUT ACCOUNT")
                .padding(.top, actionsPresent ? 30 : 2)
            accountSection
                .padding(.top, 10)

            sectionLabel("RECENT ACTIVITY")
                .padding(.top, 30)
            activitySection
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.top, 26)
        .padding(.bottom, 60)
        .frame(minHeight: 560, alignment: .top)
        .background(Color.white)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28,
                                          style: .continuous))
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .kerning(0.6)
            .foregroundStyle(Color(white: 0.45))
    }

    // MARK: actions (state-relevant only)

    private var actionsPresent: Bool {
        switch state {
        case .fresh, .setupNeeded: true
        case .available: accountIsConnected
        case .pendingOnly: false
        }
    }

    private var accountIsConnected: Bool {
        if case .connected = account { return true }
        return false
    }

    @ViewBuilder
    private var actions: some View {
        switch state {
        case .fresh:
            primaryButton("Offer a session") {
                dismiss()
                onOfferSession()
            }
            if account.needsSetup {
                quietButton("Set up payouts") { showSetupNotice() }
                    .padding(.top, 10)
            }
        case .setupNeeded:
            primaryButton(account == .incomplete ? "Continue setup" : "Set up payouts") {
                showSetupNotice()
            }
        case .available where accountIsConnected:
            primaryButton("Withdraw") {
                show(.notice(
                    title: "Withdrawals open at launch",
                    message: "Your balance stays tracked here. When payouts go live, withdrawals land in your connected account."))
            }
            quietButton("View payout account") {
                if case .connected(let kind, let last4) = account {
                    show(.notice(
                        title: "\(kind) •••• \(last4)",
                        message: "Connected and ready. Managing your payout account opens at launch."))
                }
            }
            .padding(.top, 10)
        default:
            EmptyView()
        }
    }

    private func showSetupNotice() {
        show(.notice(
            title: "Payout setup opens at launch",
            message: "You'll connect a bank or debit card here. Everything you earn until then stays in your balance."))
    }

    private func primaryButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Sea.royal, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func quietButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.body.weight(.semibold))
                .foregroundStyle(Sea.royal)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Sea.royal.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: payout account

    private var accountSection: some View {
        let (title, note): (String, String) = switch account {
        case .comingSoon:
            ("Opens at launch",
             "You'll connect a bank or debit card here to receive payouts.")
        case .notConnected:
            ("Not set up",
             "Connect an account to receive what you earn.")
        case .incomplete:
            ("Not completed",
             "Finish connecting to accept paid bookings.")
        case .connected(let kind, let last4):
            ("\(kind) •••• \(last4)", "Connected")
        }

        return VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.black)
            Text(note)
                .font(.subheadline)
                .foregroundStyle(accountIsConnected ? Sea.royal : Color(white: 0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: activity

    @ViewBuilder
    private var activitySection: some View {
        if activity.isEmpty {
            Text("Completed paid sessions will show up here.")
                .font(.subheadline)
                .foregroundStyle(Color(white: 0.45))
                .padding(.top, 6)
        } else {
            VStack(spacing: 0) {
                ForEach(activity) { hit in
                    Button {
                        show(.activity(hit))
                    } label: {
                        activityRow(hit)
                    }
                    .buttonStyle(.plain)
                    if hit.id != activity.last?.id {
                        Divider().overlay(Color(white: 0.92))
                    }
                }
            }
        }
    }

    private func activityRow(_ hit: MyHit) -> some View {
        let pending = hit.status != .completed
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(activityTitle(hit))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                Text("\(hit.startAt.formatted(.dateTime.month(.abbreviated).day())) · \(hit.courtName)")
                    .font(.caption)
                    .foregroundStyle(Color(white: 0.45))
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(hit.priceCents.map { "+\($0.asPrice)" } ?? "Quote")
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(pending ? Color(white: 0.45) : .black)
                if pending {
                    Text("Pending")
                        .font(.caption2)
                        .foregroundStyle(Color(white: 0.55))
                }
            }
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func activityTitle(_ hit: MyHit) -> String {
        let first = hit.otherName.split(separator: " ").first.map(String.init) ?? hit.otherName
        return "\(hit.type == .lesson ? "Lesson" : "Paid hit") with \(first)"
    }

    // MARK: overlays (custom — sheets inside a zoom cover get swallowed)

    private enum PageOverlay: Equatable {
        case activity(MyHit)
        case notice(title: String, message: String)
    }

    private func show(_ content: PageOverlay) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
            overlay = content
        }
    }

    private func closeOverlay() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
            overlay = nil
        }
    }

    private func overlayCard(_ content: PageOverlay) -> some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { closeOverlay() }

            VStack(alignment: .leading, spacing: 0) {
                switch content {
                case .activity(let hit):
                    transactionDetail(hit)
                case .notice(let title, let message):
                    noticeDetail(title, message)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .zIndex(2)
    }

    private func transactionDetail(_ hit: MyHit) -> some View {
        let pending = hit.status != .completed
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.type == .lesson ? "Lesson" : "Paid hit")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.black)
                    Text("\(hit.otherName) · \(pending ? "Booked for" : "Completed") \(hit.startAt.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.subheadline)
                        .foregroundStyle(Color(white: 0.45))
                }
                Spacer()
                overlayClose
            }

            VStack(spacing: 0) {
                detailRow("Amount", hit.priceCents.map(\.asPrice) ?? "Quoted")
                detailRow("Venue", hit.courtName)
                detailRow("Status", pending ? "Pending" : "Completed", divider: false)
            }
            .padding(.top, 18)

            Text(pending
                 ? "Arrives in your balance after the session completes."
                 : "Paid to your available balance.")
                .font(.footnote)
                .foregroundStyle(Color(white: 0.45))
                .padding(.top, 14)
        }
    }

    private func noticeDetail(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.black)
                Spacer()
                overlayClose
            }
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color(white: 0.4))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Button {
                closeOverlay()
            } label: {
                Text("OK")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Sea.royal, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 22)
        }
    }

    private var overlayClose: some View {
        Button { closeOverlay() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(white: 0.35))
                .frame(width: 30, height: 30)
                .background(Color(white: 0.94), in: Circle())
        }
        .accessibilityLabel("Close")
    }

    private func detailRow(_ label: String, _ value: String, divider: Bool = true) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(Color(white: 0.45))
                Spacer(minLength: 12)
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 10)
            if divider {
                Divider().overlay(Color(white: 0.92))
            }
        }
    }
}
