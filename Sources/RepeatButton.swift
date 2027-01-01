// Talk & Translate · v0.11
// Repeat: son çeviriyi yeniden okur. Dokun: normal hız, basılı tut: yavaş.
// Etiket o tarafın dilinde yazar (Tekrar / Repeat / Ripeti …).
import SwiftUI

struct RepeatButton: View {
    let language: AppLanguage
    var dark = false
    var compact = false
    let action: (_ slow: Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: compact ? 13 : 15, weight: .bold))
            if !compact {
                Text(language.repeatLabel)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(dark ? Color.white : Theme.accent)
        .padding(.horizontal, compact ? 10 : 14)
        .frame(height: compact ? 34 : 44)
        .background(Capsule().fill(dark ? Color.white.opacity(0.14) : Theme.accentSoft))
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: 0.45) { action(true) }
        .onTapGesture { action(false) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(language.repeatLabel)
        .accessibilityHint("Son çeviriyi yeniden okur")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action(false) }
        .accessibilityAction(named: "Yavaş oku") { action(true) }
    }
}
