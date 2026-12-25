// 查询 → 唱片店。保留相机连续识别，只有点「查发行版」才把条码交给在线查询。
import ObiCore
import ObiEntry
import ObiReserve
import ObiSync
import SwiftUI

struct StoreScanner: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let lookup: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var input = ""
    @State private var checked = StoreSubmission()
    @State private var history = StoreHistory()
    private var error: String? { checked.error }
    private var result: StoreCheck? { checked.result }
    @State private var paused = false
    @State private var visit = StoreVisit()
    private let requests = QuickRequests.shared
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        camera.id("finder")
                        queryBar
                        if let error {
                            Text(error).foregroundStyle(ObiInk.red).obiType(.control).entryTransition()
                        }
                        if let result {
                            StoreResults(check: result, model: model, covers: covers, lookup: lookup)
                                .id(result.code).transition(.opacity)
                        } else if error == nil {
                            Label("对准条码，连续核对本机账本", systemImage: "barcode.viewfinder")
                                .obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
                        }
                    }.padding(16)
                }
                .onChange(of: result?.code) {
                    withAnimation(reduced ? nil : LedgerMotion.slide) { proxy.scrollTo("finder", anchor: .top) }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(ObiInk.page).foregroundStyle(ObiInk.text)
            .navigationTitle("唱片店").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("最近扫码", systemImage: "clock.arrow.circlepath") {
                        ForEach(history.codes, id: \.self) { code in
                            Button(code) { paused = true; check(code, camera: false) }
                        }
                    }.disabled(history.codes.isEmpty)
                }
            }
            .onChange(of: requests.pending, initial: true) { resume() }
            .onChange(of: model.tables.records) { refresh() }
            .onChange(of: model.tables.settings) { refresh() }
            .onChange(of: model.tables.modules) { refresh() }
        }
        .onDisappear { visit.end() }
    }

    // 从灵动岛回来时扫码页可能还开着，直接接着扫，不重复弹出。
    private func resume() {
        guard requests.pending == .scan else { return }
        requests.pending = nil
        typing = false
        paused = false
    }

    private var camera: some View {
        ZStack {
            if paused {
                Button("继续扫码", systemImage: "barcode.viewfinder") { typing = false; paused = false }
                    .buttonStyle(ObiActionStyle(primary: true))
            } else {
                BarcodeScannerView(acceptsScans: phase == .active && !typing, providesFeedback: false,
                                   onScan: { check($0, camera: true) }, onManualEntry: { typing = true })
            }
        }
        .frame(maxWidth: .infinity).frame(height: paused ? 64 : 230)
        .background(ObiInk.panel).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .topTrailing) {
            if !paused {
                Button("暂停扫码", systemImage: "pause.fill") { paused = true }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44).obiFloating().padding(8)
            }
        }
        .ledgerAnimation(value: paused)
    }

    private var queryBar: some View {
        HStack {
            TextField("手动输入条码", text: $input).keyboardType(.numberPad).focused($typing)
                .onChange(of: input) { _, value in
                    withAnimation(reduced ? nil : LedgerMotion.layout) { checked.edited(value) }
                }
                .onSubmit { check(input, camera: false) }.onChange(of: typing) { if typing { paused = true } }
            if !input.isEmpty {
                Button("清空", systemImage: "xmark.circle.fill") {
                    withAnimation(reduced ? nil : LedgerMotion.layout) {
                        input = ""
                        checked = StoreSubmission()
                    }
                    typing = true
                }.labelStyle(.iconOnly).foregroundStyle(ObiInk.muted)
            }
            Button("查重") { check(input, camera: false) }.buttonStyle(ObiActionStyle(primary: true))
                .disabled(input.isEmpty)
        }.padding(10).obiPanel(14).ledgerAnimation(value: input.isEmpty)
    }

    private func find(_ value: String) -> StoreCheck? {
        let book = model.snapshot
        return StoreCheck(value, records: book.records,
                          targets: LedgerModules(book).trading ? ReserveLedger(book).targets : [])
    }

    private func refresh() {
        guard let code = result?.code else { return }
        withAnimation(reduced ? nil : LedgerMotion.layout) { checked = StoreSubmission(code, result: find(code)) }
    }

    private func check(_ raw: String, camera: Bool) {
        let code = StoreCheck.digits(raw)
        if camera {
            guard !paused, !typing, phase == .active else { return }
            if let result, StoreCheck.key(result.code) == StoreCheck.key(code) { return }
        }
        typing = false
        let hit = find(code)
        withAnimation(reduced ? nil : LedgerMotion.layout) {
            input = code
            checked = StoreSubmission(code, result: hit)
        }
        guard let hit else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        history.visit(code)
        visit.record(hit)
        switch hit.finding {
        case .owned: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .history: ObiHaptics.press()
        case .missing: ObiHaptics.tick()
        }
    }
}
