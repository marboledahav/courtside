import Foundation
import CoreLocation
import MapKit
import Observation
import UIKit
import UserNotifications

// ============================================================
// Onboarding state. One draft per signed-in user, persisted to
// UserDefaults after every confirmed step so the flow resumes
// exactly where it stopped if the app closes.
//
// Privacy invariant, mirrored from the DB: the playing area is a
// ZIP centroid + radius the user chose. The "use my location"
// path resolves the device location to a ZIP and then FORGETS the
// device location — only the ZIP's centroid is ever stored.
// ============================================================

enum OnboardingStage: String, Codable {
    case location, zip, radius, identity, level, provider, notifications, ready
}

enum PermissionState: String, Codable {
    case notDetermined, authorized, denied
}

struct OnboardingDraft: Codable {
    var stage: OnboardingStage = .location

    var postalCode: String = ""
    var playingAreaName: String?
    var areaCenterLat: Double?
    var areaCenterLng: Double?
    var travelRadiusMiles: Int = 6

    var fullName: String = ""
    var dateOfBirth: Date?
    var hasAvatar = false

    var ratingSystem: String?      // "usta" | "utr"
    var ratingValue: Double?
    var ratingUnknown = false

    var offersPaidSessions: Bool?
    var notificationsPreference: Bool?

    var locationPermissionState: PermissionState = .notDetermined
    var notificationPermissionState: PermissionState = .notDetermined
    var onboardingComplete = false

    var areaCenter: CLLocationCoordinate2D? {
        guard let areaCenterLat, let areaCenterLng else { return nil }
        return .init(latitude: areaCenterLat, longitude: areaCenterLng)
    }
}

@Observable
final class OnboardingStore {
    let userId: UUID
    var draft: OnboardingDraft

    /// The profile as it will exist after onboarding — cached so the
    /// finale can flip the app into Explore even if the network write
    /// is still in flight.
    private var pendingProfile: Profile?

    init(userId: UUID) {
        self.userId = userId
        draft = Self.load(for: userId) ?? OnboardingDraft()
    }

    // MARK: Persistence

    private static func key(for id: UUID) -> String { "droma.onboarding.\(id.uuidString)" }

    private static func load(for id: UUID) -> OnboardingDraft? {
        guard let data = UserDefaults.standard.data(forKey: key(for: id)) else { return nil }
        return try? JSONDecoder().decode(OnboardingDraft.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(draft) {
            UserDefaults.standard.set(data, forKey: Self.key(for: userId))
        }
    }

    func advance(to stage: OnboardingStage) {
        draft.stage = stage
        save()
    }

    /// True once this user finished onboarding on this device — the
    /// backstop for the RootView gate when the profile row hasn't
    /// caught up (offline completion, stale fetch).
    static func isLocallyComplete(userId: UUID) -> Bool {
        load(for: userId)?.onboardingComplete ?? false
    }

    // MARK: Avatar (local file for the prototype; storage upload
    // comes with the profile-photo pipeline)

    private var avatarURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("onboarding-avatar-\(userId.uuidString).jpg")
    }

    func saveAvatar(_ image: UIImage) {
        let side: CGFloat = 512
        let scale = max(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: avatarURL)
        draft.hasAvatar = true
        save()
    }

    func loadAvatar() -> UIImage? {
        guard draft.hasAvatar else { return nil }
        return UIImage(contentsOfFile: avatarURL.path)
    }

    // MARK: Completion

    /// Map the draft onto the profile row and write it. Called when the
    /// composition reaches its ready state so the network round-trip
    /// hides behind the final screen.
    func persistProfile(current: Profile) async {
        var p = current

        let name = draft.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { p.displayName = name }
        p.homeAreaLabel = draft.playingAreaName ?? draft.postalCode
        p.travelRadiusM = min(max(Int(Double(draft.travelRadiusMiles) * 1609.34), 500), 100_000)
        p.postalCode = draft.postalCode.isEmpty ? nil : draft.postalCode
        p.areaCenterLat = draft.areaCenterLat
        p.areaCenterLng = draft.areaCenterLng

        if draft.ratingUnknown {
            p.ratingSystem = nil
            p.ratingValue = nil
            p.ratingUnknown = true
        } else if let system = draft.ratingSystem, let value = draft.ratingValue {
            p.ratingSystem = system
            p.ratingValue = value
            p.ratingUnknown = false
            // ntrp stays the matching currency; USTA maps 1:1.
            if system == "usta" { p.ntrp = value }
        }

        let offers = draft.offersPaidSessions ?? false
        p.offersPaidHits = offers
        p.offersLessons = offers

        p.notifyMatches = draft.notificationsPreference == true
            && draft.notificationPermissionState == .authorized
        p.onboardingComplete = true

        pendingProfile = p
        draft.onboardingComplete = true
        save()

        try? await Api.updateProfile(p)
    }

    /// Flip the app into Explore. The local flag (saved above) covers
    /// the offline case; the profile write retries on next launch via
    /// the normal profile fetch showing onboarding_complete = false
    /// while the local flag keeps the gate open.
    @MainActor
    func enterApp(_ app: AppState) {
        if let pendingProfile { app.profile = pendingProfile }
        app.onboardingJustCompleted = true
        app.didWrite()
    }
}

// ============================================================
// Geocoding: ZIP → centroid + neighborhood name, and device
// location → ZIP. Same modern MapKit requests HomeView uses.
// ============================================================

struct PlayingArea {
    let postalCode: String
    let name: String?
    let center: CLLocationCoordinate2D
}

enum GeoLookup {
    /// "90401" → centroid + "Santa Monica". US-only for launch.
    static func area(forZip zip: String) async -> PlayingArea? {
        guard let request = MKGeocodingRequest(addressString: "\(zip), United States"),
              let item = try? await request.mapItems.first
        else { return nil }
        // cityWithContext appends region ("Santa Monica, CA") — the
        // composition wants the bare place name.
        let city = item.addressRepresentations?.cityWithContext(.automatic)?
            .components(separatedBy: ",").first?
            .trimmingCharacters(in: .whitespaces)
        return PlayingArea(postalCode: zip, name: city, center: item.location.coordinate)
    }

    /// Device location → the ZIP it sits in. The CLLocation is used
    /// for this lookup and discarded — see the privacy note above.
    /// MKAddress has no granular postal field, so pull the ZIP out of
    /// the formatted US address, anchored on the state code.
    static func zip(for location: CLLocation) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first,
              let full = item.address?.fullAddress
        else { return nil }
        guard let match = full.firstMatch(of: /[A-Z]{2}\s+(\d{5})(?:-\d{4})?\b/) else { return nil }
        return String(match.1)
    }
}

// ============================================================
// One-shot approximate location for the "Use my location" action.
// Kilometer accuracy is deliberate: we only need enough to find
// the ZIP, and it resolves faster than a precise fix.
// ============================================================

@MainActor
final class LocationPrefill: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var fixContinuation: CheckedContinuation<CLLocation?, Never>?
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var permissionState: PermissionState {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: .authorized
        case .denied, .restricted: .denied
        default: .notDetermined
        }
    }

    /// Triggers the system prompt if needed, then resolves one fix.
    /// Returns nil (never throws, never blocks the flow) when the user
    /// declines or no fix arrives.
    func currentLocation() async -> CLLocation? {
        var status = manager.authorizationStatus
        if status == .notDetermined {
            status = await withCheckedContinuation { c in
                authContinuation = c
                manager.requestWhenInUseAuthorization()
            }
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return nil }
        return await withCheckedContinuation { c in
            fixContinuation = c
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        guard status != .notDetermined else { return }
        Task { @MainActor in
            authContinuation?.resume(returning: status)
            authContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in
            fixContinuation?.resume(returning: location)
            fixContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            fixContinuation?.resume(returning: nil)
            fixContinuation = nil
        }
    }
}

// ============================================================
// Notifications: the system prompt fires only after the user picks
// "Notify me" — never on our own initiative.
// ============================================================

enum NotificationPermission {
    static func request() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }
}
