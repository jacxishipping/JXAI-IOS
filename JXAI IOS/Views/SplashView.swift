import SwiftUI

struct SplashView: View {
    @State private var hasAppeared = false

    private let background = Color(red: 0.027, green: 0.035, blue: 0.047)
    private let strokeColor = Color(red: 0.902, green: 0.918, blue: 0.941)
    private let accentColor = Color(red: 0.373, green: 0.914, blue: 0.933)

    var body: some View {
        ZStack {
            background.ignoresSafeArea()

            VStack(spacing: 28) {
                BrandMarkView(strokeColor: strokeColor, accentColor: accentColor)
                    .frame(width: 152, height: 152)
                    .scaleEffect(hasAppeared ? 1 : 0.82)
                    .opacity(hasAppeared ? 1 : 0)

                VStack(spacing: 11) {
                    Text("JXAI")
                        .font(.system(size: 33, weight: .bold, design: .monospaced))
                        .tracking(10)
                        .foregroundStyle(.white)

                    Text("PRIVATE INFERENCE")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .tracking(3.4)
                        .foregroundStyle(.white.opacity(0.5))
                }
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("JXAI. Private inference.")
        .onAppear {
            guard !hasAppeared else { return }
            withAnimation(.spring(duration: 0.85, bounce: 0.26)) {
                hasAppeared = true
            }
        }
    }
}

private struct BrandMarkView: View {
    let strokeColor: Color
    let accentColor: Color

    @State private var isPulsing = false

    private let barHeights: [CGFloat] = [24, 40, 64, 44, 22]
    private let pinOffsets: [CGFloat] = [-28, 0, 28]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 42, style: .continuous)
                .fill(accentColor.opacity(0.16))
                .frame(width: 96, height: 96)
                .blur(radius: 26)

            pins
                .stroke(strokeColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))

            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(strokeColor, lineWidth: 9)
                .frame(width: 116, height: 116)

            HStack(spacing: 6) {
                ForEach(Array(barHeights.enumerated()), id: \.offset) { index, height in
                    Capsule()
                        .fill(accentColor)
                        .frame(width: 10, height: height)
                        .scaleEffect(
                            y: index == 2 && isPulsing ? 1.14 : (index == 2 ? 0.9 : 1),
                            anchor: .center
                        )
                }
            }
        }
        .frame(width: 240, height: 240)
        .scaleEffect(0.633, anchor: .center)
        .frame(width: 152, height: 152)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }

    private var pins: some Shape {
        PinsShape(pinOffsets: pinOffsets)
    }
}

private struct PinsShape: Shape {
    let pinOffsets: [CGFloat]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)

        for offset in pinOffsets {
            path.move(to: CGPoint(x: center.x + offset, y: center.y - 80))
            path.addLine(to: CGPoint(x: center.x + offset, y: center.y - 58))

            path.move(to: CGPoint(x: center.x + offset, y: center.y + 58))
            path.addLine(to: CGPoint(x: center.x + offset, y: center.y + 80))

            path.move(to: CGPoint(x: center.x - 80, y: center.y + offset))
            path.addLine(to: CGPoint(x: center.x - 58, y: center.y + offset))

            path.move(to: CGPoint(x: center.x + 58, y: center.y + offset))
            path.addLine(to: CGPoint(x: center.x + 80, y: center.y + offset))
        }
        return path
    }
}
