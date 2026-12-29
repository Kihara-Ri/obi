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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.whenFilled ?? "未命名专辑").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
            if !artist.isEmpty { Text(artist).foregroundStyle(ObiInk.muted) }
            if let tag { Text(tag).obiType(.caption, .semibold) }
            if !facts.isEmpty {
                Text(facts.joined(separator: " · "))
                    .obiType(.control).foregroundStyle(ObiInk.muted)
            }
            if let sources { Text(sources).obiType(.caption).foregroundStyle(ObiInk.muted) }
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: facts)
        .ledgerAnimation(value: title)
        .ledgerAnimation(value: artist)
    }

    private var facts: [String] {
        let digital = isDigitalReference(info)
        let number = digital ? nil : CopyMetadata(Record(.object([JSONMember("releaseInfo", info)]))).catalogNumber
        return [digital ? "" : releaseRegion(info), info["releaseDate"]?.stringValue.map(LedgerDate.release), number,
                digital ? "数字参考" : reportedMedium(info)?.label,
                digital ? nil : info["packaging"]?.stringValue.map { packagingDisplay($0).name },
                info["barcode"]?.stringValue, info["label"]?.stringValue].compactMap { $0?.whenFilled }
    }
}

private func releaseRegion(_ info: JSONValue) -> String {
    regionName(info["country"]?.stringValue).whenFilled ?? undeterminedRegion(info)
}

/// 关键信息两列网格。copy 表示已选定的这一张，地区以手动补录为准。
struct EntryReleaseFacts: View {
    let info: JSONValue
    var copy = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: size.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(facts, id: \.0) { label, value in
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).obiType(.detail).foregroundStyle(ObiInk.faint)
                    Text(value).obiType(.control).monospacedDigit().foregroundStyle(ObiInk.text).contentTransition(.opacity)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .ledgerAnimation(value: info)
    }

    private var facts: [(String, String)] {
        let digital = isDigitalReference(info)
        let manual = copy ? info["countryOverride"]?.stringValue?.whenFilled : nil
        let region = manual.map(regionName) ?? (copy && digital ? "" : releaseRegion(info)).whenFilled ?? (copy ? "地区待核对" : "")
        let all: [(String, String?)] = [
            ("唱片编号", digital ? nil : CopyMetadata(Record(.object([JSONMember("releaseInfo", info)]))).catalogNumber),
            (info["barcodeConfirmedByUser"]?.stringValue == "1" ? "条码（用户确认）" : "条码", info["barcode"]?.stringValue),
            ("厂牌", copy && digital ? nil : info["label"]?.stringValue),
            (manual != nil ? "地区（手动补录）" : "发行地区", region),
            (digital ? "数字发行日" : "发行日", copy && digital ? nil : info["releaseDate"]?.stringValue.map(LedgerDate.release)),
            ("介质", copy ? reportedMedium(info)?.label : nil),
        ]
        return all.compactMap { label, value in value?.whenFilled.map { (label, $0) } }
    }
}

struct EntryThumbnail: View {
    let url: URL?
    let side: CGFloat

    var body: some View {
        CachedArtwork(source: url?.absoluteString ?? "", fallback: nil, side: side)
    }
}
