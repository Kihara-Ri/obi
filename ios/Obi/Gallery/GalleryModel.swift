// 展示范围、版式和顺序，对照 core/gallery.ts。展示与管理各自记住浏览状态。
import Foundation
import ObiCore

enum GalleryMode: String, CaseIterable, Codable, Identifiable {
    case tiles = "封面墙", waterfall = "瀑布流", film = "胶片", flow = "翻阅", crate = "唱片箱"
    case table = "桌面铺开", fan = "扇形展开", isometric = "等距封面墙", ring = "环形展架"
    var id: Self { self }
    var wall: Bool { self == .tiles || self == .waterfall }
    var focus: Bool { [.flow, .crate, .fan, .ring].contains(self) }
    var seconds: Double {
        switch self {
        case .tiles: 8
        case .waterfall, .table: 10
        case .film: 6
        case .crate: 5
        default: 4
        }
    }
}

struct GalleryGroup: Identifiable, Equatable {
    let id: String
    var name: String
    var ids: [String]
    static func all(_ settings: JSONValue) -> [Self] {
        (settings["showcase-groups-v1"]?["groups"]?.arrayValues ?? []).compactMap { row in
            guard let id = row["id"]?.stringValue, let name = row["name"]?.stringValue,
                  let ids = row["recordIds"]?.arrayValues else { return nil }
            return Self(id: id, name: name, ids: ids.compactMap(\.stringValue))
        }
    }
}

enum GalleryScope: Equatable, Codable {
    case all, favorites, artist(String), group(String)
    func label(_ groups: [GalleryGroup]) -> String {
        switch self {
        case .all: "全部收藏"
        case .favorites: "我喜欢"
        case .artist(let name): name
        case .group(let id): groups.first { $0.id == id }?.name ?? "展示组"
        }
    }
    var groupID: String? { if case .group(let id) = self { return id }; return nil }
}

struct GalleryOptions: Codable, Equatable {
    var mode = GalleryMode.tiles
    var scope = GalleryScope.all
    var order = "最近加入"
    var density = 1
    var spacing = 2
    var horizontal = false
    var titles = false
    var pace = 2
    static let speeds = ["很慢", "慢", "标准", "快", "很快"]
    var interval: Double { mode.seconds / [0.5, 0.75, 1, 1.5, 2][pace] }
    var gap: CGFloat { [0, 3.5, 7, 12.6][spacing] }

    func results(_ rows: [Record], query: String, groups: [GalleryGroup], likes: [String: Bool]) -> [ShelfEntry] {
        let group = groups.first { $0.id == scope.groupID }
        let rank = Dictionary((group?.ids ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let filtered = rows.filter { row in
            guard row.collected, let id = row.id else { return false }
            switch scope {
            case .all: return true
            case .artist(let name): return row.artist?.whenFilled == name
            case .favorites: return likes[id] == true
            case .group: return rank[id] != nil
            }
        }
        return InventorySearch.filter(filtered, query: query).sorted { a, b in
            let x = a.id ?? "", y = b.id ?? ""
            if order == "组内顺序", group != nil { return rank[x, default: 0] < rank[y, default: 0] }
            if order == "按艺人" || order == "按专辑名" {
                let artist = (a.artist ?? "").localizedCompare(b.artist ?? "")
                let title = (a.title ?? "").localizedCompare(b.title ?? "")
                for diff in order == "按艺人" ? [artist, title] : [title, artist] {
                    if diff != .orderedSame { return diff == .orderedAscending }
                }
            } else if a.createdAt != b.createdAt { return (a.createdAt ?? "") > (b.createdAt ?? "") }
            return x < y
        }.compactMap(ShelfEntry.init)
    }
}

// gallery-motion.ts 的连续姿态，长度以一张封面为单位。
struct OrbitPose {
    var x = 0.0, y = 0.0, z = 0.0, pitch = 0.0, yaw = 0.0, roll = 0.0, scale = 1.0, opacity = 1.0
    init(_ mode: GalleryMode, _ t: Double) {
        let a = abs(t), sign = t < 0 ? -1.0 : 1.0
        opacity = min(1, max(0, 3.6 - a))
        switch mode {
        case .flow:
            x = sign * (a <= 1 ? 0.55 * a : 0.55 + 0.3 * (a - 1))
            z = 0.14 - 0.38 * min(a, 1) - 0.1 * max(0, a - 1)
            yaw = -sign * min(a, 1) * 60
            scale = 1 - 0.06 * min(a, 3)
        case .crate:
            let tip = min(max(-t, 0), 1)
            y = t < 0 ? -0.58 * t : -0.16 * t
            z = t < 0 ? 0.06 + 0.06 * tip : 0.06 - 0.18 * t
            pitch = t < 0 ? -3 + 78 * tip : -3 - 2 * min(t, 4)
            opacity = 1 - tip * tip
        case .fan:
            let angle = sign * (a <= 1 ? 0.33 * a : 0.33 + 0.19 * (a - 1))
            let turn = a < 1 ? sin(.pi * a) : 0
            x = 1.6 * sin(angle) + sign * 0.05 * turn
            y = -0.08 + 1.6 * (1 - cos(angle))
            z = 0.08 - 0.07 * a + 0.015 * turn
            roll = sign * (a <= 1 ? 19 * a : 19 + 11 * (a - 1))
            scale = 1 - 0.05 * min(a, 4)
            pitch = -3 * turn
            yaw = -sign * 66 * turn
        case .ring:
            x = 1.1 * sin(t * 0.62)
            y = 0.14 - 0.86 * (1 - cos(t * 0.62))
            z = 0.16 - 1.5 * (1 - cos(t * 0.62))
            yaw = -max(-78, min(78, t * 32))
            scale = 1 - 0.04 * min(a, 4)
        default: break
        }
    }
}
