// 库存和委托共用方形封面。图片就绪后才允许原地展开，高清图未就绪或失败时保留缩略图。
import SwiftUI

struct ArtworkView: View {
    let source: ArtworkReference?
    let label: String
    let loader: CoverLoader?
    let lastSynced: Date?
    let side: CGFloat
    var radius: CGFloat = 8
    var fillSquare = false
    var catalogSources: [String] = []
    var expansion: Binding<Bool>?

    @State private var loaded: Loaded?
    @State private var full: Loaded?

    private struct Loaded: Identifiable {
        let id: Request
        let image: UIImage
        var catalogURL: String?
    }

    private struct Request: Hashable {
        let source: ArtworkReference?
        let catalog: [String]
        let clientID: ObjectIdentifier?
    }

    private var request: Request {
        Request(source: source, catalog: catalogSources, clientID: loader?.clientID)
    }

    private var current: Loaded? {
        if loaded?.id == request { return loaded }
        if let source, let image = loader?.cachedImage(for: source) {
            return Loaded(id: request, image: image)
        }
        if source == nil, let first = catalogSources.first, let image = loader?.cachedArtwork(first) {
            return Loaded(id: request, image: image, catalogURL: first)
        }
        return nil
    }

    var body: some View {
        let item = current
        let expanded = expansion?.wrappedValue == true
        let tile = RoundedRectangle(cornerRadius: radius)
            .fill(ObiInk.surface3)
            .overlay {
                if let item {
                    Image(uiImage: expanded && full?.id == item.id ? full?.image ?? item.image : item.image)
                        .resizable()
                        .aspectRatio(contentMode: fillSquare ? .fill : .fit)
                        .transition(.opacity)
                } else {
                    Image(systemName: "opticaldisc")
                        .foregroundStyle(ObiInk.muted)
                        .transition(.opacity)
                }
            }
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: radius))
        Group {
            if let expansion {
                Button { ObiHaptics.tick(); expansion.wrappedValue.toggle() } label: { tile }
                .buttonStyle(.plain)
                .disabled(item == nil)
                .accessibilityHidden(item == nil)
                .accessibilityLabel((expanded ? "收起" : "放大") + label)
            } else {
                tile.accessibilityLabel(item == nil ? "\(label)，暂无图片" : label)
            }
        }
        .onChange(of: item?.id) { _, key in
            if key == nil { expansion?.wrappedValue = false }
        }
        .task(id: expanded ? item?.id : nil) {
            guard expanded, let item else { full = nil; return }
            let original: UIImage?
            if let url = item.catalogURL, url.hasPrefix("https://coverartarchive.org/"), url.hasSuffix("/front-250") {
                original = try? await loader?.artwork(String(url.dropLast(3)) + "500")
            } else if item.catalogURL == nil, let source = item.id.source {
                original = try? await loader?.original(source)
            } else { return }
            if let original, !Task.isCancelled { full = Loaded(id: item.id, image: original) }
        }
        .ledgerAnimation(value: item != nil)
        .task(id: LoadKey(request: request, lastSynced: lastSynced)) {
            guard let loader, loaded?.id != request else { return }
            if let source, let image = try? await loader.image(for: source), !Task.isCancelled {
                loaded = Loaded(id: request, image: image)
                return
            }
            for url in catalogSources where !url.isEmpty {
                guard !Task.isCancelled else { return }
                let image = url.hasPrefix("/api/cover/") ? try? await loader.image(for: .cover(url))
                    : try? await loader.artwork(url)
                if let image, !Task.isCancelled {
                    loaded = Loaded(id: request, image: image, catalogURL: url)
                    return
                }
            }
        }
    }

    private struct LoadKey: Equatable {
        let request: Request
        let lastSynced: Date?
    }
}
