// Talk & Translate · v0.19
// Altyazı balonu: konuşanın simgesi ve adı, büyük renkli çeviri, altında küçük orijinal.
import SwiftUI

struct SpeakerAvatar: View {
    let name: String
    let language: AppLanguage
    var size: CGFloat = 38

    private static let palette: [UInt32] = [0x2563EB, 0x0B7A55, 0x7C3AED, 0xD97706, 0xDB2777, 0x0891B2, 0x4F46E5, 0xB45309]

    private var color: Color {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Color(hex: Self.palette[abs(sum) % Self.palette.count])
    }

    private var initial: String {
        name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?"
    }

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.42, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(color))
            .overlay(alignment: .bottomTrailing) {
                Text(language.flag)
                    .font(.system(size: size * 0.38))
                    .offset(x: 4, y: 4)
            }
            .accessibilityHidden(true)
    }
}

struct CaptionBubble: View {
    let name: String
    let from: AppLanguage
    let to: AppLanguage
    let original: String
    let translated: String?
    var isMine = false
    var big = false
    var time: Date?
    var onRepeat: ((Bool) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isMine { Spacer(minLength: 36) }
            if !isMine { SpeakerAvatar(name: name, language: from) }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(name.uppercased())
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(isMine ? Theme.accent : Theme.muted)
                    if let time {
                        Text(time.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.muted)
                    }
                }

                if isMine {
                    Text(original)
                        .font(.system(size: big ? 22 : 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                } else if let translated {
                    Text(translated)
                        .font(.system(size: big ? 30 : 20, weight: .bold))
                        .foregroundStyle(Theme.green)
                    CheckWarnings(original: original, translated: translated, from: from, to: to)
                    HStack(alignment: .top, spacing: 6) {
                        Rectangle().fill(Theme.line).frame(width: 2)
                        Text(original)
                            .font(.system(size: big ? 17 : 14))
                            .foregroundStyle(Theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if let onRepeat {
                        HStack {
                            Spacer()
                            RepeatButton(language: to, compact: true, action: onRepeat)
                        }
                    }
                } else {
                    Text(original)
                        .font(.system(size: big ? 17 : 14))
                        .foregroundStyle(Theme.muted)
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Çevriliyor…").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(isMine ? Theme.accentSoft : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))

            if isMine { SpeakerAvatar(name: name, language: from) }
        }
    }
}
