import UIKit

@MainActor
final class IdleTimerCoordinator {
    static let shared = IdleTimerCoordinator()

    private var owners: Set<String> = []
    private var originalValue: Bool?

    private init() {}

    func setActive(_ active: Bool, for owner: String) {
        if active {
            guard owners.insert(owner).inserted else { return }
            if owners.count == 1 {
                originalValue = UIApplication.shared.isIdleTimerDisabled
            }
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            guard owners.remove(owner) != nil else { return }
            guard owners.isEmpty else { return }
            if let originalValue {
                UIApplication.shared.isIdleTimerDisabled = originalValue
            }
            originalValue = nil
        }
    }
}
