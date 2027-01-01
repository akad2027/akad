// Talk & Translate · v0.12
// Geçmiş listesi, konuşma ayrıntısı ve konuşma bitince çıkan paylaş/kaydet/sil penceresi.
import SwiftUI

// MARK: - Paylaşım düğmeleri (metin + PDF)

struct TranscriptShareButtons: View {
    let transcript: Transcript
    @State private var pdfURL: URL?

    var body: some View {
        VStack(spacing: 10) {
            ShareLink(item: transcript.plainText) {
                Label("Yazılı paylaş (WhatsApp, Mail…)", systemImage: "text.bubble.fill")
                    .font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)

            if let pdfURL {
                ShareLink(item: pdfURL) {
                    Label("PDF paylaş ya da Dosyalara kaydet", systemImage: "doc.richtext.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
            } else {
                ProgressView().frame(minHeight: 50)
            }
        }
        .task(id: transcript.lines.count) {
            pdfURL = try? TranscriptPDF.make(transcript)
        }
    }
}

// MARK: - Konuşma bitince

struct ConversationEndSheet: View {
    let transcript: Transcript
    let onDelete: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Konuşma kaydedildi")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                    Text("\(transcript.lines.count) cümle · \(transcript.durationText) · \(transcript.languagesText)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
            }
            Text("Yalnızca bu telefonda saklanır. Ana ekrandaki Geçmiş'ten her zaman açabilirsiniz.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.body)

            TranscriptShareButtons(transcript: transcript)

            HStack {
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Sil", systemImage: "trash")
                        .font(.system(size: 15, weight: .semibold))
                }
                Spacer()
                Button("Tamam") { onClose() }
                    .font(.system(size: 16, weight: .bold))
            }
            .padding(.top, 4)
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}

// MARK: - Geçmiş listesi

struct HistoryView: View {
    @ObservedObject private var store = HistoryStore.shared
    @AppStorage("historyLock") private var lock = false
    @State private var unlocked = false
    @State private var query = ""
    @State private var confirmDeleteAll = false

    private var filtered: [Transcript] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.items }
        return store.items.filter { t in
            t.lines.contains { $0.original.localizedCaseInsensitiveContains(q) || ($0.translated ?? "").localizedCaseInsensitiveContains(q) }
                || t.languagesText.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        Group {
            if lock && !unlocked {
                lockedView
            } else if store.items.isEmpty {
                emptyView
            } else {
                list
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Geçmiş")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task {
            store.load()
            if lock { unlocked = await HistoryLock.unlock() }
        }
    }

    private var lockedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(Theme.accent)
            Text("Geçmiş kilitli").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            Button("Kilidi aç") {
                Task { unlocked = await HistoryLock.unlock() }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: 40)).foregroundStyle(Theme.muted)
            Text("Henüz kayıtlı konuşma yok").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.ink)
            Text(HistoryStore.enabled
                 ? "Konuş, Dinle, Toplantı ve Sesli mesaj konuşmaları burada birikir."
                 : "Konuşma kaydı Ayarlar'dan kapalı.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List {
            ForEach(filtered) { t in
                NavigationLink {
                    TranscriptDetailView(transcriptID: t.id)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: t.mode.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Theme.accent))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(t.mode.title) · \(t.flagsText)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Theme.ink)
                            Text(t.lines.first?.translated ?? t.lines.first?.original ?? "")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.body)
                                .lineLimit(1)
                            Text("\(t.dateText) · \(t.lines.count) cümle")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .onDelete { offsets in
                offsets.map { filtered[$0].id }.forEach(store.delete)
            }

            Section {
                Button("Tüm geçmişi sil", role: .destructive) { confirmDeleteAll = true }
            }
        }
        .searchable(text: $query, prompt: "Konuşmalarda ara")
        .confirmationDialog("Tüm konuşma geçmişi silinsin mi? Bu geri alınamaz.",
                            isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Tümünü sil", role: .destructive) { store.deleteAll() }
            Button("Vazgeç", role: .cancel) { }
        }
    }
}

// MARK: - Konuşma ayrıntısı

struct TranscriptDetailView: View {
    let transcriptID: UUID
    @ObservedObject private var store = HistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var transcript: Transcript? { store.items.first { $0.id == transcriptID } }

    var body: some View {
        ScrollView {
            if let t = transcript {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(t.mode.title) · \(t.languagesText)")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                    Text("\(t.dateText) · \(t.durationText) · \(t.lines.count) cümle")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)

                    TranscriptShareButtons(transcript: t)
                        .padding(.vertical, 6)

                    ForEach(t.lines) { line in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(line.time.formatted(date: .omitted, time: .shortened)) · \(AppLanguage.find(line.langID).flag) \(line.speaker)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.accent)
                            Text(line.original)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.body)
                            if let tr = line.translated, let to = line.translatedLangID {
                                Text("\(AppLanguage.find(to).flag) \(tr)")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Theme.ink)
                            }
                        }
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                    }
                }
                .padding(20)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Konuşma")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Sil")
            }
        }
        .confirmationDialog("Bu konuşma silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                store.delete(transcriptID)
                dismiss()
            }
            Button("Vazgeç", role: .cancel) { }
        }
    }
}
