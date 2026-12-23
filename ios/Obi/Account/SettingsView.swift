// 对照 SettingsPage、DataSettings 和 AccountSettings，保留离线样本直接登录。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct SettingsView: View {
    let model: LedgerModel
    let signOut: () async -> Void
    @Environment(\.ledgerReauthorization) private var login
    @State private var confirmSignOut = false
    @State private var tab = "功能"
    @State private var draft = FeatureChoice(LedgerSnapshot())
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 14) {
            ObiSegments(values: ["功能", "数据", "高级", "账户"], selection: $tab, height: 35) { Text($0) }
                .padding(.horizontal, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.isLocalSample, let login {
                        panel("离线样本") {
                            Button("登录账本", icon: "person.badge.key") { Task { await login.perform() } }
                                .foregroundStyle(ObiInk.link).frame(minHeight: 44)
                            Text("样本修改只保存在本机，登录后不会上传。").obiType(.caption).foregroundStyle(ObiInk.muted)
                        }
                    }
                    switch tab {
                    case "功能": ModuleChooser(model: model, draft: $draft)
                    case "数据": data
                    case "高级": AdvancedSettings(model: model)
                    default: account
                    }
                }.padding(.horizontal, 16).padding(.bottom, 92).id(tab).transition(.opacity)
            }.refreshable { await model.refresh() }
        }.obiType(.body).foregroundStyle(ObiInk.text).background(ObiInk.page)
        .buttonStyle(.plain).ledgerAnimation(value: tab).ledgerAnimation(value: expanded)
        .ledgerAnimation(value: model.pending.count).ledgerAnimation(value: model.snapshot.audit.count)
        .onChange(of: FeatureChoice(model.snapshot), initial: true) { _, value in draft = value }
        .confirmationDialog("退出登录？", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { Task { await signOut() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("待处理 \(model.pending.count) 项。退出会移除本机草稿、待发队列和账本副本。")
        }
    }

    @ViewBuilder private var data: some View {
        let recent = Array(model.snapshot.audit.suffix(10).reversed())
        let count = TrashReadModel(snapshot: model.snapshot).count
        panel("备份") {
            LedgerCSV(model: model, sales: false, backup: true, rowTitle: "下载完整备份")
            Text("包含账本、实物照片、封面与实体文件。").obiType(.caption).foregroundStyle(ObiInk.muted)
        }
        panel("导出表格") {
            LedgerCSV(model: model, sales: false, rowTitle: "专辑 CSV")
            if LedgerModules(model.snapshot).trading {
                Divider()
                LedgerCSV(model: model, sales: true, rowTitle: "交易 CSV")
            }
        }
        panel("记录") {
            NavigationLink { TrashView(ledger: model) } label: {
                row("回收站", "trash", count > 0 ? "\(count) 张  ›" : "空  ›")
            }
            Divider()
            if recent.isEmpty { row("最近操作", .web(.history), "暂无") }
            else {
                DisclosureGroup(isExpanded: $expanded) {
                    ForEach(recent.indices, id: \.self) { i in
                        let item = recent[i]
                        HStack {
                            Text(String((item["at"]?.stringValue ?? "").dropFirst(5).prefix(11)).replacingOccurrences(of: "T", with: " "))
                                .foregroundStyle(ObiInk.muted)
                            Text(item["action"]?.stringValue ?? "")
                            Spacer()
                        }.obiType(.caption).padding(.vertical, 5)
                    }
                } label: { row("最近操作", .web(.history), "\(recent.count) 条") }.tint(ObiInk.muted)
            }
        }.ledgerAnimation(value: count)
        if model.apiClient != nil { panel("恢复") { BackupRestore(model: model) } }
    }

    @ViewBuilder private var account: some View {
        panel("本机") {
            DeviceLockRow()
            Divider()
            Button { QuickRequests.shared.pending = .inbox } label: {
                row("分享收件箱", "tray.and.arrow.down", "›")
            }
        }
        panel("账户") {
            if let account = model.account {
                row("服务器地址", "server.rack", account.origin.absoluteString)
                Divider()
                row("登录时间", "clock", account.signedInAt.formatted(date: .numeric, time: .shortened))
                Divider()
            }
            NavigationLink { PendingOperationsView(model: model) } label: {
                row("待处理", "tray", "\(model.pending.count)  ›")
            }
            if model.account != nil {
                Divider()
                Button("退出登录", role: .destructive) {
                    confirmSignOut = true
                }.foregroundStyle(ObiInk.red).frame(minHeight: 44)
            }
        }
    }
    private func row(_ title: String, _ icon: ObiGlyph, _ value: String) -> some View {
        HStack {
            Label(title, icon: icon)
            Spacer()
            Text(value).obiType(.control).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
        }.frame(minHeight: 46).contentShape(Rectangle())
    }
    private func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).obiType(.control, .semibold).foregroundStyle(ObiInk.muted)
            VStack(alignment: .leading, spacing: 4) { content() }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8).obiPanel(14)
        }
    }
}
