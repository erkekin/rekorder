import SwiftUI

struct LevelMeterView: View {
    let level: Float // 0.0 ... 1.0
    var isEnabled: Bool = true
    var segmentCount: Int = 24

    var body: some View {
        GeometryReader { _ in
            HStack(spacing: 2.5) {
                ForEach(0..<segmentCount, id: \.self) { index in
                    let threshold = Float(index + 1) / Float(segmentCount)
                    let isLit = isEnabled && level >= threshold * 0.92
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(segmentColor(for: index, isLit: isLit))
                }
            }
        }
        .frame(height: 8)
        .animation(.linear(duration: 0.05), value: level)
    }

    private func segmentColor(for index: Int, isLit: Bool) -> Color {
        guard isLit else {
            return Color.primary.opacity(isEnabled ? 0.1 : 0.05)
        }
        let ratio = Double(index) / Double(max(segmentCount - 1, 1))
        if ratio > 0.85 {
            return .red
        } else if ratio > 0.68 {
            return .yellow
        } else {
            return .green
        }
    }
}
