// 对照网页 focusNeed，把缺项定位到表单行和相应输入。
import ObiEntry

enum EntryAnchor: Hashable {
    case photos, lookup, cover, medium, title, artist, region, packaging, obi, price, date, location, status
    case customPackaging, edition, buyPostage, coupon, fees, vinylColor, note, noteAlbum

    init(_ need: EntryNeed) {
        switch need {
        case .release, .reading: self = .lookup
        case .cover: self = .cover
        case .photos: self = .photos
        case .medium: self = .medium
        case .title: self = .title
        case .artist: self = .artist
        case .region: self = .region
        case .packaging: self = .packaging
        case .obi: self = .obi
        case .price: self = .price
        case .date: self = .date
        case .location: self = .location
        case .status: self = .status
        }
    }

    var acceptsInputFocus: Bool {
        switch self {
        case .photos, .cover: false
        default: true
        }
    }

    var receivesInputRequest: Bool {
        switch self {
        case .lookup, .title, .artist, .price, .location: true
        default: false
        }
    }
}
