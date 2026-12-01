import SwiftUI

// MARK: - Staggered entrance
/// Fades and lifts a view into place when it first appears. Respects Reduce Motion.
struct StaggeredAppear: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: (shown || reduceMotion) ? 0 : 18)
            .onAppear {
                guard !shown else { return }
                let delay = reduceMotion ? 0 : Double(index) * 0.07
                withAnimation(.spring(response: 0.55, dampingFraction: 0.86).delay(delay)) { shown = true }
            }
    }
}

// MARK: - Hover lift (Mac and iPad pointer)
struct HoverLift: ViewModifier {
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering ? 1.015 : 1)
            .shadow(color: scheme.ink.opacity(hovering ? 0.14 : 0), radius: hovering ? 14 : 0, y: hovering ? 6 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func staggeredAppear(_ index: Int = 0) -> some View { modifier(StaggeredAppear(index: index)) }
    func hoverLift() -> some View { modifier(HoverLift()) }
}

// MARK: - Confetti
/// A short burst of falling paper pieces for finishing a session.
struct ConfettiView: View {
    var colors: [Color]

    private struct Piece: Identifiable {
        let id: Int
        let x: CGFloat
        let delay: Double
        let duration: Double
        let size: CGFloat
        let colorIndex: Int
        let spin: Double
        let drift: CGFloat
    }

    @State private var pieces: [Piece] = ConfettiView.makePieces()
    @State private var fall = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static func makePieces() -> [Piece] {
        (0..<48).map { i in
            Piece(id: i,
                  x: CGFloat.random(in: 0.04...0.96),
                  delay: Double.random(in: 0...0.5),
                  duration: Double.random(in: 1.6...2.8),
                  size: CGFloat.random(in: 8...14),
                  colorIndex: Int.random(in: 0..<8),
                  spin: Double.random(in: 240...720) * (Bool.random() ? 1 : -1),
                  drift: CGFloat.random(in: -60...60))
        }
    }

    var body: some View {
        GeometryReader { geo in
            if !reduceMotion && !colors.isEmpty {
                ZStack {
                    ForEach(pieces) { p in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(colors[p.colorIndex % colors.count])
                            .frame(width: p.size, height: p.size * 0.55)
                            .rotationEffect(.degrees(fall ? p.spin : 0))
                            .rotation3DEffect(.degrees(fall ? p.spin : 0), axis: (x: 1, y: 0, z: 0))
                            .position(x: geo.size.width * p.x + (fall ? p.drift : 0),
                                      y: fall ? geo.size.height + 40 : -30)
                            .opacity(fall ? 0 : 1)
                            .animation(.easeIn(duration: p.duration).delay(p.delay), value: fall)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { fall = true }
    }
}
