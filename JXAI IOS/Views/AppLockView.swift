import SwiftUI

struct AppLockView: View {
    let appLock: AppLockController

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                Image(systemName: "cpu.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(
                        Color.white.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .accessibilityHidden(true)

                Text("JXAI is locked")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.top, 22)

                Text("Your conversations stay on this device.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.top, 8)

                if let message = appLock.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                        .padding(.top, 18)
                        .transition(.opacity)
                }

                Spacer(minLength: 24)

                Button {
                    Task { await appLock.unlock() }
                } label: {
                    HStack(spacing: 9) {
                        if appLock.isAuthenticating {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.black)
                        } else {
                            Image(systemName: appLock.biometryKind.symbolName)
                        }
                        Text("Unlock")
                    }
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(appLock.isAuthenticating)
                .padding(.horizontal, 24)
                .accessibilityLabel("Unlock JXAI")

                Text("Protected with \(appLock.biometryKind.name)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, 14)
                    .padding(.bottom, 28)
            }
        }
        .accessibilityAddTraits(.isModal)
        .task {
            await appLock.unlock()
        }
    }
}
