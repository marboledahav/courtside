import SwiftUI
import MapKit
import CoreLocation
import UIKit

// ============================================================
// The summary composer: one tall card that transforms between a
// prefilled listing summary, per-section editors (morphing via
// matched geometry), a publishing state, and a success state.
// No nested sheets; the card keeps one height throughout.
// ============================================================

struct CreateComposerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var draft: ListingDraft
    let courts: [Court]
    /// Distinct real providers whose listings could answer a service
    /// request (never fabricated).
    let matchingProviderCount: Int
    /// The glass × everywhere: back to the create menu (chooser).
    let onBack: () -> Void
    /// (listingId, coordinate to center on)
    let onViewOnMap: (UUID?, CLLocationCoordinate2D?) -> Void
    let onDone: () -> Void
    let onViewRequest: () -> Void

    private enum Phase: Equatable {
        case composing, publishing
        case success(UUID)
    }

    @State private var phase: Phase = .composing
    @State private var activeSection: CreateSection?
    @State private var editorError: String?
    @State private var publishError: String?
    @State private var courtQuery = ""
    /// The pane ignores the keyboard safe-area region, so the pinned
    /// button tracks the keyboard height manually.
    @State private var keyboardInset: CGFloat = 0
    @FocusState private var noteFocused: Bool
    @Namespace private var createMorphNamespace

    private var morphAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.33, dampingFraction: 0.86)
    }

    var body: some View {
        // Plain stack, NOT safeAreaInset — the inset modifier makes the
        // view greedy and defeats the fitted (content-hugging) card.
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if case .success(let id) = phase {
                    successView(id: id)
                        .transition(.opacity)
                } else if let section = activeSection {
                    editorScaffold(section)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 14)),
                            removal: .opacity))
                } else {
                    summaryList
                        .transition(.opacity.combined(with: .offset(y: 8)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)

            if activeSection == nil { bottomBar }
        }
        .onChange(of: draft) { old, new in
            if !new.edited && old != new { draft.edited = true }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                  let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen
            else { return }
            let overlap = max(0, screen.bounds.height - frame.origin.y)
            withAnimation(.easeOut(duration: 0.22)) { keyboardInset = overlap }
        }
        .task {
            guard draft.areaName == nil else { return }
            let location = CLLocation(latitude: draft.center.latitude, longitude: draft.center.longitude)
            if let request = MKReverseGeocodingRequest(location: location),
               let item = try? await request.mapItems.first {
                draft.areaName = item.addressRepresentations?.cityWithContext(.automatic)
            }
        }
    }

    // MARK: header bits

    /// The native liquid-glass close control, everywhere top-right.
    private func glassX(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(.label))
                .frame(width: 44, height: 44)
                .glass(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to create menu")
        .disabled(phase == .publishing)
    }

    /// Editors confirm with the native glass checkmark, not an ×.
    private var glassCheck: some View {
        Button(action: closeEditor) {
            Image(systemName: "checkmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(.label))
                .frame(width: 44, height: 44)
                .glass(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Done")
    }

    // MARK: summary

    private var summaryList: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(draft.intent.composerTitle)
                            .font(.system(size: 27, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(draft.intent.composerSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    Spacer(minLength: 8)
                    glassX(onBack)
                }
                .padding(.bottom, 14)

                Group {
                    // WHAT and the matching section share the top row.
                    // WHAT gets a fixed share; Players takes the rest
                    // so "Around my level" stays on one line.
                    HStack(alignment: .center, spacing: 12) {
                        pairCell(.activity)
                            .frame(width: 140, alignment: .leading)
                        Rectangle()
                            .fill(Color(.systemGray4))
                            .frame(width: 1, height: 56)
                        pairCell(.players)
                    }

                    centeredRule

                    whenRow

                    ForEach(fullRowSections, id: \.self) { section in
                        centeredRule
                        fullRow(section)
                    }
                }
                // Sections sit slightly right of the page title.
                .padding(.leading, 6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
    }

    /// Sections rendered as full-width rows beneath the pair + when.
    private var fullRowSections: [CreateSection] {
        draft.intent.sections.filter {
            $0 != .activity && $0 != .availability && $0 != .players
        }
    }

    /// Thin gray divider spanning the content width.
    private var centeredRule: some View {
        Rectangle()
            .fill(Color(.systemGray4))
            .frame(height: 1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
    }

    private var rowChevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(.tertiaryLabel))
    }

    private func sectionIcon(_ section: CreateSection) -> String {
        switch section {
        case .activity: "tennisball"
        case .availability: "calendar"
        case .location: "mappin.and.ellipse"
        case .players: "person.2"
        case .pricing: "banknote"
        case .note: "pencil"
        case .advanced: "slider.horizontal.3"
        }
    }

    private func sectionColor(_ section: CreateSection) -> Color {
        section == .players ? Theme.accent : Color(.label)
    }

    /// The icon column: large, vertically centered left of the content.
    private func sectionIconView(_ section: CreateSection) -> some View {
        Image(systemName: sectionIcon(section))
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(sectionColor(section))
            .frame(width: 36, alignment: .leading)
    }

    private func sectionLabelText(_ section: CreateSection) -> some View {
        Text(draft.intent.rowLabel(section))
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(.secondaryLabel))
            .kerning(0.5)
            .morph("label-\(section)", in: createMorphNamespace, enabled: !reduceMotion)
    }

    /// "Main · rest" splits into a bold line and a gray line.
    private func splitValue(_ section: CreateSection) -> (main: String, sub: String?, placeholder: Bool) {
        let value = rowValue(section)
        guard !value.placeholder, let range = value.text.range(of: " · ") else {
            return (value.text, nil, value.placeholder)
        }
        return (String(value.text[..<range.lowerBound]),
                String(value.text[range.upperBound...]), false)
    }

    private func pairCell(_ section: CreateSection) -> some View {
        let value = splitValue(section)
        return Button {
            openEditor(section)
        } label: {
            // Natural glyph width + one fixed gap: the ball and the
            // wider people icon get identical space to their text.
            // No chevrons up here — the cells need every point for
            // one-line values.
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: sectionIcon(section))
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(sectionColor(section))
                VStack(alignment: .leading, spacing: 4) {
                    sectionLabelText(section)
                    // Never truncate — wrap to a second line if needed.
                    Text(value.main)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(value.placeholder ? Color(.secondaryLabel) : Color(.label))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if let sub = value.sub {
                        Text(sub)
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The three-part availability row: day · start window · length.
    private var whenRow: some View {
        Button {
            openEditor(.availability)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(.label))
                    sectionLabelText(.availability)
                    Spacer()
                    rowChevron
                }
                // Three equal thirds, all center-aligned — the groups
                // read equidistant from each other.
                HStack(spacing: 0) {
                    VStack(alignment: .center, spacing: 3) {
                        Text(draft.dayLabel)
                            .font(.system(size: 18, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(draft.day.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 6) {
                        Image(systemName: "clock")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Theme.accent)
                        Text(draft.allDay
                             ? "All day"
                             : "\(draft.earliest.formatted(date: .omitted, time: .shortened))–\(draft.latest.formatted(date: .omitted, time: .shortened))")
                            .font(.footnote.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 6) {
                        Image(systemName: "timer")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color(.label))
                        Text(draft.durationLabel)
                            .font(.footnote.weight(.medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func fullRow(_ section: CreateSection) -> some View {
        let value = splitValue(section)
        return Button {
            openEditor(section)
        } label: {
            HStack(alignment: .center, spacing: 4) {
                sectionIconView(section)
                VStack(alignment: .leading, spacing: 5) {
                    sectionLabelText(section)
                    Text(value.main)
                        .font(.system(size: 18, weight: value.placeholder ? .regular : .semibold))
                        .foregroundStyle(value.placeholder ? Color(.secondaryLabel) : Color(.label))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if let sub = value.sub {
                        Text(sub)
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                rowChevron
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rowValue(_ section: CreateSection) -> (text: String, placeholder: Bool) {
        switch section {
        case .activity: (draft.whatSummary, false)
        case .availability: (draft.whenSummary, false)
        case .location: (draft.whereSummary(courts: courts), false)
        case .players: (draft.matchingSummary, false)
        case .pricing: (draft.pricingSummary, false)
        case .note: (draft.noteSummary ?? draft.intent.noteHint, draft.noteSummary == nil)
        case .advanced: (draft.intent.advancedHint, true)
        }
    }


    // MARK: editor scaffold

    /// One header only: the section name as the title, Done pill and
    /// the glass × on the right. No back button, no duplicated labels.
    private func editorScaffold(_ section: CreateSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(editorTitle(section))
                    .font(.system(size: 27, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .morph("label-\(section)", in: createMorphNamespace, enabled: !reduceMotion)
                Spacer(minLength: 8)
                glassCheck
            }
            .padding(.bottom, 2)
            .padding(.horizontal, 24)

            if let editorError {
                Label(editorError, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.top, 6)
                    .padding(.horizontal, 24)
            }

            // Plain stack (no scroll view): the fitted card hugs each
            // editor's natural height, and the full-bleed separators
            // reach the card edges without scroll clipping.
            editorControls(section)
                .padding(.top, 18)
                .padding(.bottom, 26)
                // Sections sit slightly right of the page title,
                // never left of it.
                .padding(.leading, 30)
                .padding(.trailing, 24)
        }
        .padding(.top, 4)
        .morph("surface-\(section)", in: createMorphNamespace, enabled: !reduceMotion)
    }

    private func editorTitle(_ section: CreateSection) -> String {
        switch section {
        case .activity: "What"
        case .availability: "When"
        case .location: "Where"
        case .players:
            switch draft.intent {
            case .play: "Players"
            case .findCoach: "About you"
            case .offer: "Suitable for"
            }
        case .pricing: draft.intent == .findCoach ? "Budget" : "Rate"
        case .note: "Note"
        case .advanced: "More options"
        }
    }

    @ViewBuilder
    private func editorControls(_ section: CreateSection) -> some View {
        switch section {
        case .activity: activityEditor
        case .availability: whenEditor
        case .location: whereEditor
        case .players: matchingEditor
        case .pricing: pricingEditor
        case .note: noteEditor
        case .advanced: advancedEditor
        }
    }

    private func openEditor(_ section: CreateSection, error: String? = nil) {
        editorError = error
        courtQuery = ""
        withAnimation(morphAnimation) { activeSection = section }
    }

    private func closeEditor() {
        editorError = nil
        noteFocused = false
        withAnimation(morphAnimation) { activeSection = nil }
    }

    // MARK: bottom bar

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let publishError, activeSection == nil, phase == .composing {
                Label(publishError, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: bottomAction) {
                HStack(spacing: 10) {
                    if phase == .publishing { ProgressView().tint(.white) }
                    Text(bottomLabel)
                        .font(.body.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Theme.forest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .disabled(phase == .publishing)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        // The card extends to the physical screen bottom; clear the
        // home indicator, or ride above the keyboard when it's up.
        .padding(.bottom, max(26, keyboardInset + 10))
        .background(Color(.systemBackground))
    }

    private var bottomLabel: String {
        switch phase {
        case .publishing: return draft.intent.loadingLabel
        case .success:
            if draft.intent == .findCoach {
                return matchingProviderCount > 0
                    ? "See \(matchingProviderCount) match\(matchingProviderCount == 1 ? "" : "es")"
                    : "View request"
            }
            return "View on map"
        case .composing:
            if let issue = draft.firstIssue() { return issue.buttonLabel }
            return draft.intent.publishLabel
        }
    }

    private func bottomAction() {
        switch phase {
        case .publishing:
            break
        case .success(let id):
            if draft.intent == .findCoach {
                matchingProviderCount > 0 ? onViewOnMap(nil, nil) : onViewRequest()
            } else {
                onViewOnMap(id, successCoordinate)
            }
        case .composing:
            if let issue = draft.firstIssue() {
                openEditor(issue.section, error: issue.message)
            } else {
                publish()
            }
        }
    }

    private var successCoordinate: CLLocationCoordinate2D? {
        switch draft.whereMode {
        case .oneCourt: courts.first { $0.id == draft.courtId }?.coordinate
        case .fewCourts: courts.first { $0.id == draft.courtIds.first }?.coordinate
        case .anywhere: draft.center
        }
    }

    private func publish() {
        publishError = nil
        withAnimation(morphAnimation) { phase = .publishing }
        Task {
            do {
                let id = try await Api.createListing(draft.rpcParams())
                app.didWrite()
                withAnimation(morphAnimation) { phase = .success(id) }
            } catch {
                publishError = friendlyError(error)
                withAnimation(morphAnimation) { phase = .composing }
            }
        }
    }

    // MARK: success

    private func successView(id: UUID) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    glassX(onDone)
                }
                .padding(.bottom, 6)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.accent)
                    .padding(.bottom, 14)
                Text(successTitle)
                    .font(.system(size: 25, weight: .bold))
                    .padding(.bottom, 4)
                if draft.intent == .findCoach {
                    Text(matchingProviderCount > 0
                         ? "\(matchingProviderCount) coach\(matchingProviderCount == 1 ? "" : "es") and paid partners match your request."
                         : "We’ll let you know when a matching coach or paid partner responds.")
                        .font(.body)
                        .foregroundStyle(Color(.secondaryLabel))
                        .padding(.top, 2)
                } else {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(successLines, id: \.self) { line in
                            Text(line)
                                .font(.body)
                                .foregroundStyle(Color(.secondaryLabel))
                        }
                    }
                    .padding(.top, 6)
                }

                Button("Done", action: onDone)
                    .font(.body.weight(.medium))
                    .tint(Theme.accent)
                    .padding(.top, 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 18)
        }
        .scrollIndicators(.hidden)
    }

    private var successTitle: String {
        switch draft.intent {
        case .play: "You’re live"
        case .findCoach: "Your request is live"
        case .offer: "Your availability is live"
        }
    }

    private var successLines: [String] {
        switch draft.intent {
        case .play:
            [draft.whatSummary,
             draft.whenSummary,
             draft.whereSummary(courts: courts),
             draft.matchingSummary]
        case .offer:
            [draft.whatSummary,
             draft.whenSummary,
             draft.pricingSummary,
             draft.whereSummary(courts: courts)]
        case .findCoach: []
        }
    }

    /// Group header + supporting line above each field cluster — keeps
    /// editors airy instead of cramming controls under the title.
    private func fieldHeader(_ title: String, _ meta: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.body.weight(.semibold))
            Text(meta)
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
        }
    }

    /// Edge-to-edge gray band between field sections. The negative
    /// insets cancel the scaffold's 24pt padding + the 6pt content
    /// indent so the line spans the full card.
    private var sectionSeparator: some View {
        Rectangle()
            .fill(Color(.systemGray5))
            .frame(height: 3)
            .padding(.leading, -30)
            .padding(.trailing, -24)
    }

    // MARK: - What editor

    private var activityEditor: some View {
        VStack(alignment: .leading, spacing: 0) {
            fieldHeader("Session type", draft.intent.activityQuestion)
                .padding(.bottom, 12)
            ForEach(draft.intent.activityOptions) { option in
                optionRow(title: option.title, subtitle: option.subtitle,
                          selected: draft.activity == option.title) {
                    draft.activity = option.title
                }
            }
            if draft.activity == "Something specific" {
                TextField("Describe the session", text: $draft.activityCustom)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 6)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: draft.activity)
    }

    private func optionRow(title: String, subtitle: String? = nil,
                           selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(selected ? Theme.accent : Color(.tertiaryLabel))
            }
            .padding(.vertical, 17)
            .frame(minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - When editor

    private var whenEditor: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                fieldHeader("Day", "When do you want to play?")
                HStack(spacing: 8) {
                    chip("Today", selected: draft.dayChoice == .today) { setDay(.today) }
                    chip("Tomorrow", selected: draft.dayChoice == .tomorrow) { setDay(.tomorrow) }
                    chip("Choose date", selected: draft.dayChoice == .pickDate) { setDay(.pickDate) }
                }
                if draft.dayChoice == .pickDate {
                    DatePicker("Date", selection: dayBinding, in: Date.now..., displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .padding(.top, 2)
                }
            }

            sectionSeparator

            VStack(alignment: .leading, spacing: 12) {
                fieldHeader("Start window",
                            "When a session can begin — not the session’s end time.")
                HStack(spacing: 10) {
                    DatePicker("", selection: earliestBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .disabled(draft.allDay)
                        .opacity(draft.allDay ? 0.45 : 1)
                    Text("–").foregroundStyle(Color(.secondaryLabel))
                    DatePicker("", selection: latestBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .disabled(draft.allDay)
                        .opacity(draft.allDay ? 0.45 : 1)
                    Spacer(minLength: 8)
                    chip("All day", selected: draft.allDay) { toggleAllDay() }
                }
            }

            sectionSeparator

            VStack(alignment: .leading, spacing: 12) {
                fieldHeader("Session length", "Pick every length that works for you.")
                HStack(spacing: 8) {
                    ForEach([30, 60, 90, 120], id: \.self) { m in
                        chip("\(m) min", selected: draft.durations.contains(m)) {
                            if draft.durations.contains(m) { draft.durations.remove(m) }
                            else { draft.durations.insert(m) }
                        }
                    }
                }
            }
        }
    }

    private func setDay(_ choice: DayChoice) {
        let cal = Calendar.current
        draft.dayChoice = choice
        let newDay: Date
        switch choice {
        case .today, .now: newDay = cal.startOfDay(for: .now)
        case .tomorrow: newDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now))!
        case .pickDate: newDay = draft.day
        }
        moveTimes(to: newDay)
    }

    /// All day = a 7 AM–9 PM start window.
    private func toggleAllDay() {
        draft.allDay.toggle()
        if draft.allDay {
            let cal = Calendar.current
            draft.earliest = cal.date(bySettingHour: 7, minute: 0, second: 0, of: draft.day)!
            draft.latest = cal.date(bySettingHour: 21, minute: 0, second: 0, of: draft.day)!
        }
    }

    private func moveTimes(to newDay: Date) {
        let cal = Calendar.current
        func shift(_ t: Date) -> Date {
            let c = cal.dateComponents([.hour, .minute], from: t)
            return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: newDay)!
        }
        draft.day = newDay
        draft.earliest = shift(draft.earliest)
        draft.latest = shift(draft.latest)
    }

    private var dayBinding: Binding<Date> {
        Binding(get: { draft.day },
                set: { moveTimes(to: Calendar.current.startOfDay(for: $0)) })
    }
    /// Crossing values push the opposite bound to keep a valid window.
    private var earliestBinding: Binding<Date> {
        Binding(get: { draft.earliest }, set: {
            draft.earliest = $0
            if draft.latest <= $0 { draft.latest = $0.addingTimeInterval(30 * 60) }
        })
    }
    private var latestBinding: Binding<Date> {
        Binding(get: { draft.latest }, set: {
            draft.latest = $0
            if draft.dayChoice != .now, draft.earliest >= $0 {
                draft.earliest = $0.addingTimeInterval(-30 * 60)
            }
        })
    }

    private func chip(_ label: String, selected: Bool, fullWidth: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? .white : Color(.label))
                .padding(.horizontal, 13)
                .frame(height: 34)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(selected ? Theme.accent : Color(.systemGray6), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Where editor

    private var whereEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldHeader("Location type", "Where can you play?")
                .padding(.bottom, 10)
            optionRow(title: "One court",
                      subtitle: "The session must happen at one specific court.",
                      selected: draft.whereMode == .oneCourt) { draft.whereMode = .oneCourt }
            optionRow(title: "A few courts",
                      subtitle: "Select several locations that work for you.",
                      selected: draft.whereMode == .fewCourts) { draft.whereMode = .fewCourts }
            optionRow(title: "Anywhere nearby",
                      subtitle: "Choose a general area and travel distance.",
                      selected: draft.whereMode == .anywhere) { draft.whereMode = .anywhere }

            sectionSeparator.padding(.vertical, 14)

            switch draft.whereMode {
            case .oneCourt: courtPicker(multi: false)
            case .fewCourts: courtPicker(multi: true)
            case .anywhere: areaPicker
            }
        }
        .animation(.easeInOut(duration: 0.15), value: draft.whereMode)
    }

    private func distanceMiles(_ c: Court) -> Double {
        CLLocation(latitude: c.lat, longitude: c.lng)
            .distance(from: CLLocation(latitude: draft.center.latitude, longitude: draft.center.longitude)) / 1609.34
    }

    private var sortedCourts: [Court] {
        let base = courts.sorted { distanceMiles($0) < distanceMiles($1) }
        guard !courtQuery.isEmpty else { return base }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(courtQuery)
            || ($0.address ?? "").localizedCaseInsensitiveContains(courtQuery)
        }
    }

    @ViewBuilder
    private func courtPicker(multi: Bool) -> some View {
        let selectedIds = multi ? draft.courtIds : [draft.courtId].compactMap { $0 }
        VStack(alignment: .leading, spacing: 8) {
            fieldHeader(multi ? "Courts" : "Court",
                        multi ? "Pick two to five courts that work — selected courts stay pinned."
                              : "Pick the specific court for this session.")
                .padding(.bottom, 4)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(.secondaryLabel))
                TextField("Search courts", text: $courtQuery)
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !multi, let id = draft.courtId, let court = courts.first(where: { $0.id == id }) {
                Map(initialPosition: .region(.init(
                    center: court.coordinate,
                    span: .init(latitudeDelta: 0.012, longitudeDelta: 0.012)))) {
                    Marker(court.name, systemImage: "tennisball.fill", coordinate: court.coordinate)
                        .tint(Theme.accent)
                }
                .frame(height: 130)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .allowsHitTesting(false)
                .id(id)
            }

            let pinned = selectedIds.compactMap { id in courts.first { $0.id == id } }
            // Bounded list keeps the fitted card within the screen;
            // search reaches everything else.
            let rest = Array(sortedCourts.filter { !selectedIds.contains($0.id) }.prefix(8))
            ForEach(pinned + rest) { court in
                courtRow(court, selected: selectedIds.contains(court.id)) {
                    if multi {
                        if let i = draft.courtIds.firstIndex(of: court.id) {
                            draft.courtIds.remove(at: i)
                        } else if draft.courtIds.count < 5 {
                            draft.courtIds.append(court.id)
                        }
                    } else {
                        draft.courtId = court.id
                    }
                }
            }
        }
    }

    private func courtRow(_ court: Court, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(court.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(String(format: "%.1f", distanceMiles(court))) mi · \(court.address ?? "Court")")
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(selected ? Theme.accent : Color(.tertiaryLabel))
            }
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var areaPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldHeader("Area", "A general area and travel distance.")
                .padding(.bottom, 2)
            Map(initialPosition: .region(.init(
                center: draft.center,
                span: .init(latitudeDelta: Double(draft.radiusMiles) * 0.05,
                            longitudeDelta: Double(draft.radiusMiles) * 0.05)))) {
                MapCircle(center: draft.center, radius: Double(draft.radiusMiles) * 1609.34)
                    .foregroundStyle(Theme.accent.opacity(0.14))
                    .stroke(Theme.accent.opacity(0.5), lineWidth: 1.5)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .allowsHitTesting(false)
            .id(draft.radiusMiles)

            Text("Near \(draft.areaName ?? "this area")")
                .font(.body.weight(.medium))

            HStack(spacing: 8) {
                ForEach([3, 6, 10, 15], id: \.self) { mi in
                    chip("\(mi) mi", selected: draft.radiusMiles == mi) { draft.radiusMiles = mi }
                }
            }

            Text("Only this approximate area is shown. Your live location and home address are never shared.")
                .font(.caption)
                .foregroundStyle(Color(.secondaryLabel))
        }
    }

    // MARK: - Matching editor

    private let ntrpValues = stride(from: 1.0, through: 7.0, by: 0.5).map { $0 }

    @ViewBuilder
    private var matchingEditor: some View {
        switch draft.intent {
        case .play: playersEditor
        case .findCoach: aboutYouEditor
        case .offer: suitableForEditor
        }
    }

    private var playersEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldHeader("Level range", "Who would you like to play with?")
                .padding(.bottom, 10)
            optionRow(title: "Around my level",
                      subtitle: "Recommended based on your profile",
                      selected: draft.levelMode == .aroundMine) {
                draft.levelMode = .aroundMine
                if let l = app.profile?.ntrp {
                    draft.levelMin = max(1.0, l - 0.5)
                    draft.levelMax = min(7.0, l + 0.5)
                }
            }
            optionRow(title: "Any level", subtitle: "Open to everyone",
                      selected: draft.levelMode == .any) { draft.levelMode = .any }
            optionRow(title: "Choose a range",
                      subtitle: "Set a specific minimum and maximum",
                      selected: draft.levelMode == .range) { draft.levelMode = .range }

            if draft.levelMode == .range {
                levelRangePickers(min: $draft.levelMin, max: $draft.levelMax)
                    .padding(.top, 6)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: draft.levelMode)
    }

    private func levelRangePickers(min minB: Binding<Double>, max maxB: Binding<Double>) -> some View {
        HStack(spacing: 16) {
            Picker("From", selection: minB) {
                ForEach(ntrpValues, id: \.self) { Text($0.asNtrp).tag($0) }
            }
            Picker("To", selection: maxB) {
                ForEach(ntrpValues, id: \.self) { Text($0.asNtrp).tag($0) }
            }
            Spacer()
        }
        .pickerStyle(.menu)
        .onChange(of: minB.wrappedValue) { _, new in
            if maxB.wrappedValue < new { maxB.wrappedValue = new }
        }
        .onChange(of: maxB.wrappedValue) { _, new in
            if minB.wrappedValue > new { minB.wrappedValue = new }
        }
    }

    private let goalOptions = ["Technique", "Consistency", "Serve", "Match play", "Strategy", "Fitness", "Something else"]

    private var aboutYouEditor: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                fieldHeader("Your level", "Helps a coach or partner tailor the session.")
                HStack(spacing: 8) {
                    Picker("Level", selection: Binding(
                        get: { draft.aboutLevel ?? 3.5 },
                        set: { draft.aboutLevel = $0; draft.aboutBeginner = false; draft.aboutNotSure = false })) {
                        ForEach(ntrpValues, id: \.self) { Text($0.asNtrp).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .opacity(draft.aboutBeginner || draft.aboutNotSure ? 0.4 : 1)
                    chip("Beginner", selected: draft.aboutBeginner) {
                        draft.aboutBeginner.toggle()
                        if draft.aboutBeginner { draft.aboutNotSure = false }
                    }
                    chip("Not sure", selected: draft.aboutNotSure) {
                        draft.aboutNotSure.toggle()
                        if draft.aboutNotSure { draft.aboutBeginner = false }
                    }
                }
            }

            sectionSeparator

            VStack(alignment: .leading, spacing: 8) {
                fieldHeader("Goals", "Pick up to three things to work on.")
                FlowChips(options: goalOptions, selected: draft.goals) { goal in
                    if let i = draft.goals.firstIndex(of: goal) {
                        draft.goals.remove(at: i)
                    } else if draft.goals.count < 3 {
                        draft.goals.append(goal)
                    }
                }
            }
        }
    }

    private var suitableForEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldHeader("Player level", "Who is this session designed for?")
                .padding(.bottom, 10)
            optionRow(title: "Any level", selected: draft.suitableAny) { draft.suitableAny = true }
            optionRow(title: "Choose a range", selected: !draft.suitableAny) { draft.suitableAny = false }
            if !draft.suitableAny {
                levelRangePickers(min: $draft.suitableMin, max: $draft.suitableMax)
                    .padding(.top, 6)
            }
            Toggle("New players welcome", isOn: $draft.newPlayersWelcome)
                .padding(.top, 14)
        }
        .animation(.easeInOut(duration: 0.15), value: draft.suitableAny)
    }

    // MARK: - Pricing editor

    @ViewBuilder
    private var pricingEditor: some View {
        if draft.intent == .findCoach { budgetEditor } else { rateEditor }
    }

    private func moneyField(_ cents: Binding<Int?>, placeholder: String) -> some View {
        HStack(spacing: 6) {
            Text("$").foregroundStyle(Color(.secondaryLabel))
            TextField(placeholder, text: Binding(
                get: { cents.wrappedValue.map { String($0 / 100) } ?? "" },
                set: { cents.wrappedValue = Int($0).map { $0 * 100 } }))
                .keyboardType(.numberPad)
        }
        .padding(.horizontal, 14)
        .frame(width: 140, height: 48)
        .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var budgetEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldHeader("Amount", "What would you like to spend?")
                .padding(.bottom, 10)
            ForEach(BudgetMode.allCases, id: \.self) { mode in
                optionRow(title: mode.label, selected: draft.budgetMode == mode) {
                    draft.budgetMode = mode
                }
            }
            switch draft.budgetMode {
            case .quote: EmptyView()
            case .upTo, .fixed:
                moneyField($draft.budgetHiCents, placeholder: "60").padding(.top, 8)
            case .range:
                HStack(spacing: 10) {
                    moneyField($draft.budgetLoCents, placeholder: "40")
                    Text("–").foregroundStyle(Color(.secondaryLabel))
                    moneyField($draft.budgetHiCents, placeholder: "75")
                }
                .padding(.top, 8)
            }
            Text("You will not be charged when posting. Payment is handled only after a request is accepted.")
                .font(.caption)
                .foregroundStyle(Color(.secondaryLabel))
                .padding(.top, 14)
        }
        .animation(.easeInOut(duration: 0.15), value: draft.budgetMode)
    }

    private var rateEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldHeader("Pricing", "How do you charge?")
                .padding(.bottom, 10)
            ForEach(RateMode.allCases, id: \.self) { mode in
                optionRow(title: mode.label, selected: draft.rateMode == mode) {
                    draft.rateMode = mode
                }
            }
            if draft.rateMode != .discuss {
                moneyField($draft.rateCents, placeholder: "45").padding(.top, 8)
            }
            if draft.rateMode == .perSession, draft.durations.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Per-session pricing works best with one session length.")
                        .font(.footnote)
                        .foregroundStyle(Color(.secondaryLabel))
                    Button("Choose a session length") {
                        withAnimation(morphAnimation) { activeSection = .availability }
                    }
                    .font(.footnote.weight(.semibold))
                }
                .padding(.top, 10)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: draft.rateMode)
    }

    // MARK: - Note editor

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldHeader("Details", "Share what players should expect.")
                .padding(.bottom, 6)
            ZStack(alignment: .topLeading) {
                if draft.note.isEmpty {
                    Text(draft.intent.notePlaceholder)
                        .font(.body)
                        .foregroundStyle(Color(.placeholderText))
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft.note)
                    .font(.body)
                    .frame(minHeight: 150)
                    .scrollContentBackground(.hidden)
                    .focused($noteFocused)
                    .onChange(of: draft.note) { _, new in
                        if new.count > 500 { draft.note = String(new.prefix(500)) }
                    }
            }
            .padding(10)
            .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text("\(draft.note.count)/500")
                .font(.caption2)
                .foregroundStyle(Color(.tertiaryLabel))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .onAppear { noteFocused = true }
    }

    // MARK: - More options editor

    private var advancedEditor: some View {
        VStack(alignment: .leading, spacing: 2) {
            fieldHeader("Session preferences", "Optional — the defaults work for most listings.")
                .padding(.bottom, 10)
            advancedPicker("Session format", selection: $draft.sessionFormat,
                           options: ["Flexible", "Singles", "Doubles", "Drills", "Point play"])
            advancedPicker("Court preference", selection: $draft.courtPreference,
                           options: ["Any court", "Outdoor", "Indoor"])
            advancedPicker("Session style", selection: $draft.sessionStyle,
                           options: ["Casual", "Competitive", "Either"])
            advancedPicker("Visibility", selection: $draft.visibility,
                           options: ["Nearby users", "Matching users"])

            if draft.intent == .offer {
                LabeledContent("Capacity") {
                    Stepper("\(draft.capacity) player\(draft.capacity == 1 ? "" : "s")",
                            value: $draft.capacity, in: 1...4)
                        .fixedSize()
                }
                .font(.body)
                .padding(.vertical, 6)
                advancedPicker("Court fee", selection: $draft.courtFee,
                               options: ["Not specified", "Included", "Paid separately", "Split"])
            }

            LabeledContent("Request handling") {
                Text("Review each request")
                    .foregroundStyle(Color(.secondaryLabel))
            }
            .font(.body)
            .padding(.vertical, 10)
            LabeledContent("Expiration") {
                Text("Closes after the window")
                    .foregroundStyle(Color(.secondaryLabel))
            }
            .font(.body)
            .padding(.vertical, 10)
        }
    }

    private func advancedPicker(_ title: String, selection: Binding<String>,
                                options: [String]) -> some View {
        LabeledContent(title) {
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        .font(.body)
        .padding(.vertical, 2)
    }
}

// MARK: - Bits

/// Row press feedback: subtle scale + fill, per the morph spec.
struct PressableRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .background(
                configuration.isPressed ? Color(.tertiarySystemFill) : .clear,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    /// matchedGeometryEffect that fully disengages for Reduce Motion.
    @ViewBuilder
    func morph(_ id: String, in ns: Namespace.ID, enabled: Bool) -> some View {
        if enabled { matchedGeometryEffect(id: id, in: ns) } else { self }
    }
}

/// Minimal wrapping chip grid (two rows max in practice).
struct FlowChips: View {
    let options: [String]
    let selected: [String]
    let toggle: (String) -> Void

    var body: some View {
        let rows = options.chunked(4)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    ForEach(rows[i], id: \.self) { option in
                        Button { toggle(option) } label: {
                            Text(option)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(selected.contains(option) ? .white : Color(.label))
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background(
                                    selected.contains(option) ? Theme.accent : Color(.systemGray6),
                                    in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
}
