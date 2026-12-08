import SwiftUI

/// Charcoal panel used for every card.
struct Panel<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.panelBorder, lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(Theme.label(12))
                .tracking(1.5)
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            if let trailing {
                Text(trailing).font(Theme.label(12)).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// Thick progress ring with a value in the middle.
struct Ring<Center: View>: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 14
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.6), radius: 8)
                .animation(.easeOut(duration: 0.8), value: progress)
            center
        }
    }
}

/// Small labelled statistic.
struct StatTile: View {
    let title: String
    let value: String
    var unit: String? = nil
    var color: Color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(Theme.label(11))
                .tracking(1)
                .foregroundStyle(Theme.secondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(Theme.number(24, weight: .bold)).foregroundStyle(color)
                if let unit {
                    Text(unit).font(Theme.label(12)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shown where a feature arrives in a later phase, so nothing pretends to work.
struct ComingInPhase: View {
    let phase: Int
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text("PHASE \(phase)")
                .font(Theme.label(10))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Theme.panelBorder, in: Capsule())
            Text(text).font(.footnote).foregroundStyle(Theme.secondaryText)
        }
    }
}

struct EmptyHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
