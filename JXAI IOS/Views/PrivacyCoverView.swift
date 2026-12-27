import SwiftUI

struct PrivacyCoverView: View {
    var body: some View {
        ZStack {
            Color(red: 0.027, green: 0.035, blue: 0.047)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(
                        Color.white.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )

                Text("JXAI")
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .tracking(6)
                    .foregroundStyle(.white)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("JXAI")
    }
}
