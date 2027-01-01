// Talk & Translate · v0.10
// Küçük ses göstergesi: konuşunca çubuklar oynar (mikrofonun sizi duyduğunu gösterir).
import SwiftUI

struct LevelMeter: View {
    let level: Float
    var color: Color = Theme.green

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                let weights: [CGFloat] = [0.55, 0.8, 1.0, 0.8, 0.55]
                Capsule()
                    .fill(color)
                    .frame(width: 4, height: max(4, 22 * CGFloat(level) * weights[i]))
            }
        }
        .frame(height: 22)
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityHidden(true)
    }
}
