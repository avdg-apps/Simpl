import SwiftUI

// MARK: - Shared building blocks

/// Gentle press feedback for custom buttons.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension View {
    /// A paper-coloured panel with a hairline border.
    func surface(_ scheme: ColorScheme, radius: CGFloat = 16, fill: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background(fill ?? scheme.paper, in: shape)
            .overlay(shape.stroke(scheme.hairline, lineWidth: 1))
    }

    /// Row styling so list rows read as separate cards.
    func cardRow() -> some View {
        self
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }
}

/// Small coloured square with the notebook's icon.
struct DeckBadge: View {
    let deck: Deck
    var size: CGFloat = 36
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: deck.symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(scheme.onAccent)
            .frame(width: size, height: size)
            .background(deck.color(scheme), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

/// "12" style badge for due counts.
struct CountPill: View {
    let count: Int
    var color: Color? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text("\(count)")
            .font(.caption2.bold().monospacedDigit())
            .contentTransition(.numericText())
            .animation(.snappy, value: count)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color ?? scheme.accent, in: Capsule())
            .foregroundStyle(scheme.onAccent)
    }
}

/// Three-colour bar showing new / learning / mastered cards.
struct MasteryBar: View {
    let new: Int
    let learning: Int
    let mastered: Int
    var height: CGFloat = 8
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let total = max(new + learning + mastered, 1)
        GeometryReader { geo in
            HStack(spacing: 2) {
                segment(mastered, total, scheme.accent, geo.size.width)
                segment(learning, total, scheme.gradeHard, geo.size.width)
                segment(new, total, scheme.softInk.opacity(0.28), geo.size.width)
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .animation(.smooth(duration: 0.5), value: [new, learning, mastered])
    }

    @ViewBuilder
    private func segment(_ value: Int, _ total: Int, _ color: Color, _ width: CGFloat) -> some View {
        if value > 0 {
            Rectangle().fill(color).frame(width: max(2, width * CGFloat(value) / CGFloat(total)))
        }
    }
}
