import Foundation
import LocalAuthentication
import Observation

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

    init() {
        let enabled = UserDefaults.standard.bool(forKey: "appLockEnabled")
        isLockEnabled = enabled
        isLocked = enabled
        biometryKind = Self.currentBiometryKind()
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

    func lockIfEnabled() {
        guard isLockEnabled else { return }
        errorMessage = nil
        isLocked = true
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
