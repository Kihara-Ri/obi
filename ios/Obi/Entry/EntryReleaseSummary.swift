// 发行版候选与已确认摘要复用来源链接、事实标签和同尺寸封面。
import ObiCore
import ObiEntry
import SwiftUI
import UIKit

func entrySourceLink(_ source: (name: String, url: URL)) -> some View {
    Link(source.name + " ↗", destination: source.url)
        .accessibilityLabel("在 \(source.name) 查看")
}

struct EntryReleaseSummary: View {
    let title: String
    let artist: String
    let info: JSONValue
    var sources: String? = nil
    var tag: String? = nil
    var physical: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.whenFilled ?? "未命名专辑").obiType(.body, .semibold)
            if !artist.isEmpty { Text(artist).foregroundStyle(.secondary) }
            if let tag { Text(tag).obiType(.caption, .semibold) }
            if !facts.isEmpty {
                Text(facts.joined(separator: " · "))
                    .obiType(.control).foregroundStyle(.secondary)
            }
            if let sources { Text(sources).obiType(.caption).foregroundStyle(.secondary) }
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: facts)
        .ledgerAnimation(value: title)
        .ledgerAnimation(value: artist)
    }

    private var facts: [String] {
        let digital = isDigitalReference(info)
        let country = physical ? info["countryOverride"]?.stringValue?.whenFilled : nil
        let region = country.map(regionName) ?? ifRegion(digital: digital)
        let number = digital ? nil : CopyMetadata(Record(.object([JSONMember("releaseInfo", info)]))).catalogNumber
        let date = physical && digital ? nil : info["releaseDate"]?.stringValue
        let medium = reportedMedium(info)?.label
        let package = digital ? nil : info["packaging"]?.stringValue.map { packagingDisplay($0).name }
        return [region, date, number, digital && !physical ? "数字参考" : medium, package,
                info["barcode"]?.stringValue, digital && physical ? nil : info["label"]?.stringValue]
            .compactMap { $0?.whenFilled }
    }

    private func ifRegion(digital: Bool) -> String {
        if !digital {
            let name = regionName(info["country"]?.stringValue)
            if !name.isEmpty { return name }
            let group = undeterminedRegion(info)
            if !group.isEmpty { return group }
        }
        return physical ? "地区待核对" : ""
    }
}

struct EntryThumbnail: View {
    let url: URL?
    let side: CGFloat

    var body: some View {
        CachedArtwork(source: url?.absoluteString ?? "", fallback: nil, side: side)
    }
}
