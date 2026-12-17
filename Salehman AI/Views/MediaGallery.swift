import SwiftUI
import AppKit

struct MediaGallery: View {
    let items: [MediaItem]

    private var imageCount: Int { items.filter { $0.kind == .image }.count }
    private var videoCount: Int { items.filter { $0.kind == .video }.count }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220),
                                    spacing: 10, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(items) { item in
                    MediaTile(item: item) { open(item) }
                }
            }
        }

        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.shellFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .strokeBorder(DS.Bezel.shellStroke, lineWidth: 1)
        )
        .frame(maxWidth: 520, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if imageCount > 0 { countPill(icon: "photo.on.rectangle.angled", n: imageCount, word: "image") }
            if videoCount > 0 { countPill(icon: "play.rectangle.fill", n: videoCount, word: "video") }
            Spacer(minLength: 0)
        }
    }

    private func countPill(icon: String, n: Int, word: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            Text("\(n) \(word)\(n == 1 ? "" : "s")")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.4)
        }
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.05)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func open(_ item: MediaItem) {
        guard let url = URL(string: item.url), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { return }
        NSWorkspace.shared.open(url)
    }
}

// MARK: - One tile

private struct MediaTile: View {
    let item: MediaItem
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottomLeading) {
                thumbnail

                if item.kind == .video {
                    playOverlay
                }

                if let source = item.source, !source.isEmpty {
                    sourceFoot(source)
                }
            }

            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                    .strokeBorder(Color.white.opacity(hovering ? 0.18 : 0.08), lineWidth: 1)
            )

            .shadow(color: .black.opacity(hovering ? 0.35 : 0.0),
                    radius: hovering ? 14 : 0, y: hovering ? 6 : 0)
            .scaleEffect(hovering ? 1.02 : 1.0)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(DS.Motion.press) { hovering = h } }
        .help("Open link in your browser")
    }

    private var thumbnail: some View {
        placeholder(systemImage: item.kind == .video ? "film" : "photo")
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.25))
        .clipped()
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.04))
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.25))
        }
    }

    private var playOverlay: some View {
        ZStack {

            Circle()
                .fill(.black.opacity(0.45))
                .frame(width: 44, height: 44)
                .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                .overlay(
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: 1)
                )
                .scaleEffect(hovering ? 1.08 : 1.0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let d = item.duration, !d.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(d)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(.black.opacity(0.65)))
                            .padding(6)
                    }
                }
            }
        }
    }

    private func sourceFoot(_ source: String) -> some View {
        Text(source)
            .font(.system(size: 9.5, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 7).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.6)],
                               startPoint: .top, endPoint: .bottom)
            )
    }
}
