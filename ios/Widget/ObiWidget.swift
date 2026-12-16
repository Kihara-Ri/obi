// 快捷入口不读取账本、账户或分享内容，锁屏只显示扫码图标。
import SwiftUI
import WidgetKit

struct ShortcutEntry: TimelineEntry { let date = Date() }

struct ShortcutProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShortcutEntry { ShortcutEntry() }
    func getSnapshot(in context: Context, completion: @escaping (ShortcutEntry) -> Void) { completion(ShortcutEntry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShortcutEntry>) -> Void) {
        completion(Timeline(entries: [ShortcutEntry()], policy: .never))
    }
}

struct ShortcutWidgetView: View {
    @Environment(\.widgetFamily) private var family
    private func destination(_ action: String) -> URL {
        let scheme = (Bundle.main.bundleIdentifier ?? "obi.Widget").dropLast(".Widget".count)
        return URL(string: "\(scheme)://quick/\(action)")!
    }

    var body: some View {
        Group {
            if family == .accessoryCircular {
                Image(systemName: "barcode.viewfinder").font(.title).accessibilityLabel("唱片店查重")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "opticaldisc.fill")
                        Text("Obi").font(.headline)
                        Spacer()
                    }
                    if family == .systemSmall {
                        Image(systemName: "barcode.viewfinder").font(.largeTitle).frame(maxWidth: .infinity)
                        Text("唱片店查重").font(.subheadline.bold()).frame(maxWidth: .infinity)
                    } else {
                        HStack(spacing: 6) {
                            link("scan", "查重", "barcode.viewfinder")
                            link("add", "添加", "plus.circle")
                            link("lookup", "查询", "magnifyingglass")
                            link("inbox", "收件箱", "tray")
                        }
                    }
                }
            }
        }
        .widgetURL(destination("scan"))
        .containerBackground(.background, for: .widget)
    }

    private func link(_ action: String, _ title: String, _ symbol: String) -> some View {
        Link(destination: destination(action)) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title2)
                Text(title).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity, minHeight: 66).background(.quaternary, in: .rect(cornerRadius: 14))
        }
    }
}

@main struct ObiWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ObiQuick", provider: ShortcutProvider()) { _ in ShortcutWidgetView() }
            .configurationDisplayName("Obi 快捷入口")
            .description("扫码查重、添加专辑或打开查询和收件箱。")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}
