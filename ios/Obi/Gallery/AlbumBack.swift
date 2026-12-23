// 对照 core/album-back.ts。未核对的发行资料不出现在封底，黑胶只按原始面号分栏。
import ObiCore
import ObiEntry
import SwiftUI

struct AlbumBackFacts {
    struct Track {
        let number, title, duration: String
    }
    struct Side {
        let label: String
        var rows: [Track]
    }
    let vinyl, pending: Bool
    let tracks: [Track]
    let catalog, barcode, imprint, summary: String
    init(_ record: Record) {
        let info = record.releaseInfo
        vinyl = recordMedium(info?.json) == .vinyl
        let identified = [info?.musicBrainzReleaseId, info?.discogsReleaseId, info?.ndlBibId].contains { $0?.whenFilled != nil }
        pending = CopyMetadata(record).isDigitalReference || info?.pendingRelease == "1" || (!identified && info?.manualRelease != "1")
        let number = pending ? "" : info?.catalogNumber ?? ""
        catalog = number.components(separatedBy: CharacterSet(charactersIn: "/／,，")).first?.whenFilled ?? ""
        barcode = pending ? "" : info?.barcode?.whenFilled ?? ""
        imprint = pending ? "" : [number.whenFilled, info?.label?.whenFilled].compactMap { $0 }.joined(separator: " · ")
        let discs = pending ? [] : info?.trackDiscs ?? []
        tracks = discs.flatMap { disc in
            disc.tracks.map {
                Track(number: (discs.count > 1 ? "\(disc.position)-" : "") + $0.displayNumber,
                      title: $0.title, duration: $0.duration ?? "")
            }
        }
        let date = record.json["releaseYear"]?.stringValue?.whenFilled ?? (CopyMetadata(record).isDigitalReference ? nil : info?.releaseDate)
        let year = String((date ?? "").prefix(4))
        var parts = [String]()
        if year.count == 4 && year.allSatisfy(\.isNumber) { parts.append("℗ " + year) }
        if !tracks.isEmpty {
            parts.append("\(tracks.count) 首")
            let lengths = discs.flatMap(\.tracks).compactMap(\.lengthMs).filter { $0 > 0 }
            if lengths.count == tracks.count {
                let seconds = Int((lengths.reduce(0.0) { $0 + Double($1) } / 1000).rounded())
                parts.append(seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                             : String(format: "%d:%02d", seconds / 60, seconds % 60))
            }
        }
        summary = parts.joined(separator: " · ")
    }
    var sides: [Side] {
        guard vinyl else { return [] }
        var result = [Side]()
        for row in tracks {
            guard let match = row.number.wholeMatch(of: /(?:[0-9]+-)?(([a-zA-Z])[0-9]*)/) else { return [] }
            let label = match.2.uppercased()
            if result.last?.label != label { result.append(Side(label: label, rows: [])) }
            result[result.count - 1].rows.append(Track(number: String(match.1), title: row.title, duration: row.duration))
        }
        return result.count > 1 ? result : []
    }
}

struct AlbumBack: View {
    let record: Record
    let facts: AlbumBackFacts
    let size: CGFloat
    let liked: Bool
    let date: String?
    var body: some View {
        HStack(spacing: 0) {
            if !facts.vinyl { spine(-90) }
            VStack(alignment: .leading, spacing: 6) {
                Text(record.artist ?? "").font(.caption.smallCaps()).tracking(1)
                Text(record.title ?? "").bold().lineLimit(2)
                Divider()
                if facts.pending { Text("曲目待核对").foregroundStyle(ObiInk.muted) }
                ScrollView {
                    let sides = facts.sides
                    if sides.isEmpty { list(facts.tracks) }
                    else {
                        LazyVGrid(columns: [.init(.flexible(), alignment: .top), .init(.flexible(), alignment: .top)]) {
                            ForEach(sides.indices, id: \.self) { i in
                                VStack(alignment: .leading) {
                                    Text("SIDE " + sides[i].label).bold()
                                    list(sides[i].rows)
                                }
                            }
                        }
                    }
                }
                Divider()
                HStack {
                    VStack(alignment: .leading) {
                        if !facts.barcode.isEmpty { Text(facts.barcode).monospacedDigit().tracking(1) }
                        if !facts.imprint.isEmpty { Text(facts.imprint) }
                        if facts.pending { Text((facts.vinyl ? "黑胶" : "CD") + " · " + ShelfLabels(record).packaging) }
                        Text(facts.summary)
                    }.obiType(.detail)
                    Spacer()
                    VStack {
                        Text(liked ? "珍藏" : "入藏").bold()
                        Text(date?.whenFilled?.replacingOccurrences(of: "-", with: ".") ?? "未记日期")
                    }.font(.system(size: 9)).padding(5).foregroundStyle(ObiInk.red)
                        .overlay { RoundedRectangle(cornerRadius: 4).stroke(ObiInk.red) }.rotationEffect(.degrees(-7))
                }
            }.padding(12)
            if !facts.vinyl { spine(90) }
        }.obiType(.caption).frame(width: size, height: size).background(ObiInk.panel)
    }
    private func spine(_ degrees: Double) -> some View {
        Text([record.artist, record.title].compactMap { $0 }.joined(separator: " · "))
            .obiType(.detail, .semibold).lineLimit(1).frame(width: size - 14)
            .rotationEffect(.degrees(degrees)).frame(width: 17, height: size).background(ObiInk.track)
    }
    private func list(_ tracks: [AlbumBackFacts.Track]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(tracks.indices, id: \.self) { i in
                let t = tracks[i]
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(t.number).foregroundStyle(ObiInk.muted)
                    Text(t.title)
                    Spacer(minLength: 0)
                    if !t.duration.isEmpty { Text(t.duration).monospacedDigit() }
                }
            }
        }.obiType(.detail)
    }
}
