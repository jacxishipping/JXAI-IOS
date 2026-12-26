import Foundation
import LocalAuthentication
import Observation

enum LockGracePeriod: Int, CaseIterable, Identifiable, Sendable {
    case immediately = 0
    case oneMinute = 60
    case fiveMinutes = 300

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .immediately: "Immediately"
        case .oneMinute: "After 1 minute"
        case .fiveMinutes: "After 5 minutes"
        }
    }
}

@Observable
@MainActor
final class AppLockController {
    enum BiometryKind: Equatable, Sendable {
        case faceID
        case touchID
        case passcode

        var name: String {
            switch self {
            case .faceID: "Face ID"
            case .touchID: "Touch ID"
            case .passcode: "Passcode"
            }
        }

        var symbolName: String {
            switch self {
            case .faceID: "faceid"
            case .touchID: "touchid"
            case .passcode: "lock.open"
            }
        }
    }

    private(set) var isLockEnabled: Bool
    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    private(set) var errorMessage: String?
    private(set) var biometryKind: BiometryKind
    private(set) var gracePeriod: LockGracePeriod

    @ObservationIgnored private var backgroundedAt: Date?

    private static let gracePeriodKey = "appLockGracePeriodSeconds"

    init() {
        let enabled = UserDefaults.standard.bool(forKey: "appLockEnabled")
        let savedGracePeriod = LockGracePeriod(
            rawValue: UserDefaults.standard.integer(forKey: Self.gracePeriodKey)
        ) ?? .immediately
        isLockEnabled = enabled
        isLocked = enabled
        biometryKind = Self.currentBiometryKind()
        gracePeriod = savedGracePeriod
    }

    var toggleTitle: String {
        biometryKind == .passcode ? "Require Device Passcode" : "Require \(biometryKind.name)"
    }

    func setLockEnabled(_ enabled: Bool) {
        errorMessage = nil
        biometryKind = Self.currentBiometryKind()
        if enabled {
            guard Self.canEvaluateDeviceAuthentication() else {
                errorMessage = "Set up Face ID or a device passcode in Settings before turning on the app lock."
                return
            }
            isLockEnabled = true
        } else {
            isLockEnabled = false
        }
        UserDefaults.standard.set(isLockEnabled, forKey: "appLockEnabled")
    }

    func setGracePeriod(_ period: LockGracePeriod) {
        gracePeriod = period
        UserDefaults.standard.set(period.rawValue, forKey: Self.gracePeriodKey)
    }

    func handleEnteredBackground(at date: Date = Date()) {
        guard isLockEnabled else { return }
        backgroundedAt = date
        guard gracePeriod == .immediately else { return }
        errorMessage = nil
        isLocked = true
    }

    func handleBecameActive(at date: Date = Date()) {
        guard isLockEnabled, let backgroundedAt else {
            self.backgroundedAt = nil
            return
        }
        self.backgroundedAt = nil
        guard !isLocked else { return }
        guard Self.shouldLock(after: date.timeIntervalSince(backgroundedAt), gracePeriod: gracePeriod) else {
            return
        }
        errorMessage = nil
        isLocked = true
    }

    func lockNow() {
        guard isLockEnabled else { return }
        backgroundedAt = nil
        errorMessage = nil
        isLocked = true
    }

    nonisolated static func shouldLock(after interval: TimeInterval, gracePeriod: LockGracePeriod) -> Bool {
        interval >= TimeInterval(gracePeriod.rawValue)
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }

        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        do {
            let succeeded = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock JXAI to view your conversations."
            )
            if succeeded {
                isLocked = false
                errorMessage = nil
            }
        } catch {
            guard isLocked else { return }
            errorMessage = message(for: error)
        }
    }

    private func message(for error: Error) -> String? {
        guard let laError = error as? LAError else {
            return "Couldn’t unlock. Try again."
        }
        switch laError.code {
        case .userCancel, .systemCancel, .appCancel, .userFallback:
            return nil
        case .authenticationFailed:
            return "That didn’t match. Try again."
        case .biometryLockout:
            return "Too many attempts. Enter your device passcode to unlock."
        case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
            return "Face ID or a device passcode isn’t set up on this device, so the lock can’t be unlocked."
        default:
            return "Couldn’t unlock. Try again."
        }
    }

    private static func currentBiometryKind() -> BiometryKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .passcode
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        default: return .passcode
        }
    }

    private static func canEvaluateDeviceAuthentication() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }
}
