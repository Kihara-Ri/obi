# 2026-12-26 · 顶部通知改成灵动岛形，导出设置重新分组

- **作者**：Claude
- **范围**：网页 `components/ui/Toast/`、`core/notice.ts`、`core/price-list.ts`、`forms/{ExportListForm,ExportPrices,ExportPriceChain,ExchangeInput,fields}.*`、`styles/tokens.css`；iOS `Components/{IslandNotice,UndoUpload}.swift`、`LedgerTabs.swift`、`Trade/ExchangeButton.swift`、`Shelf/{StockExport,StockExportOptions,CustomerList,ExportPriceChain}.swift`、`Widget/StoreLiveActivity.swift`；测试 `web/tests/notice.test.mjs`、`ios/ObiTests/IslandNoticeTests.swift`

## 改了什么

- 用户反馈三处：iOS 新增后的「撤销」浮条简陋、不像应用的风格；灵动岛没用上；导出唱片一览的设置看起来乱。
- 顶部通知：灵动岛机型上从岛里长出黑色胶囊，左翼圆点和动作，右翼「撤销」，对象名在岛下面一行；其他设备是顶部毛玻璃胶囊，iOS 改成与网页 Toast 同样子。「撤销」底部细线随剩余时间退去。iOS 点或上滑可先收起。
- 逛店查重的实时活动：紧凑态写答案（有 N / 买过 / 没有），图标按答案着色，最小态也显示答案图标。
- 导出：分「清单上显示」（售价 / 对外成本 / 实物照片）和「定价」（算价示例链、人工费一行、利润一行）两组，逐张调价随后，页脚说明放最后。公式说明换成算价示例。金额的币种改成一颗小单位按钮（`CurrencySeg` 的 compact，网页和 iOS 同名参数）。逐张调价每行只写成本和自动价。

## 出现的问题

- 旧浮条固定在顶部往下 52pt，正好压在页头的分段和按钮上；样子是一段文字加蓝色「撤销」，和网页 Toast 不一样。
- 撤销到期时，`LedgerTabs` 外层的条件先变成假，整条直接消失，没有收起动画。
- 灵动岛机型的岛本身是摄像头开孔，盖在它下面的内容看不见，不能简单把胶囊挪到顶上。
- 第一版的剩余时间细线是 8 秒的 CSS 动画，CI 的「委托点圆圈记为找到」验收一直等不到页面上没有动画在跑而超时。
- 云端没有 Swift 编译器和 Xcode，iOS 代码只能对照现有写法写，没能编译和在模拟器上看。

## 怎么解决的

- 通知的第一行和岛一样高，中间空出岛的宽度，内容只放左右两翼和岛下面一行；底色用纯黑（`--island` / `Color.black`），收回到岛的大小时和真正的岛重合。
- 网页用 `clip-path` 从岛的形状展开；iOS 用可动画的遮罩 `IslandMorph` 做插入和移除的过渡。
- 网页的细线改成按计时器剩余毫秒逐帧写缩放（requestAnimationFrame），不再是长 CSS 动画；暂停计时时读到的剩余时间不变，细线自然停住。
- `UndoUpload` 常驻挂载，只在下一个撤销期限到时醒一次（取代每秒刷新的 `TimelineView`），出现和消失都有过渡。
- 拆分规则和算价示例放在 `core/notice.ts`、`core/price-list.ts`（iOS `NoticeText`、`PriceExample`），两端测试用同一组例子。
- 没有选：把撤销挪到底部导航上方（网页抽屉打开时会压住底部按钮）；让通知把页面推下（8 秒后弹回，按钮会在手指下移动）。见 D-077。

## 可能带来的新问题

- iOS 部分未编译、未在真机或模拟器上验证（见上）；合并前需要在 Xcode 里编译并在灵动岛机型上看一遍岛形通知是否和岛对齐。
- 岛的尺寸按 126 × 37、距顶 11pt 估，个别机型可能差 1–2pt。
- 网页的岛形只在主屏幕 App（有安全区）时出现，浏览器里仍是普通胶囊。
- 浏览器验收 `export-list-acceptance.mjs` 在云端的 Chromium 158 上最后一步下载文件名是 `download`，改动前的代码同样失败，属环境差异；前面的开关、收起帧和价格断言都通过。

## 过渡检查

- 通知出现：灵动岛形从岛的大小弹开（网页 `clip-path` 0.56s 回弹，iOS 弹簧动画），两翼和下行随后淡入；消失：内容先淡出，再收回岛的大小。普通胶囊沿用从顶端落下、收回顶端。新通知替换旧通知时原地轻换。减少动态效果时只淡入淡出。
- 撤销按钮底部细线线性退去（网页逐帧写缩放，iOS 线性动画），暂停计时时停住。
- 导出「定价」组整组用 `Collapse`（iOS 用 `entryTransition`）收放，「每张利润」一行单独收放，下面的卡片顺势移动；只开对外成本时示例链的后两格收起，前面的格子平滑变宽；示例里的数字变化时新数字从下方淡入（iOS 数字滚动）。
- 币种小按钮切换时单位字轻轻上推换新。
- 逛店查重：紧凑态的答案文字和图标用系统的数字与符号替换过渡。

## 三端检查

- 网页：`Toast.tsx`、`ExportListForm.tsx`、`ExportPrices.tsx`、`ExportPriceChain.tsx` 已改，在 402 × 874 手机尺寸、亮暗两色截图核对，模拟 62pt 安全区看了岛形。
- iOS：对应 `IslandNotice.swift`（含 `UndoUpload.swift`）、`StockExport.swift`、`StockExportOptions.swift`、`CustomerList.swift`、`ExportPriceChain.swift`、`ExchangeButton.swift` 已同步改；未编译验证。`StoreLiveActivity.swift` 是 iOS 独有的实时活动，网页没有对应。
- `core/notice.ts` 对应 `IslandNotice.swift` 里的 `NoticeText`；`core/price-list.ts` 的 `priceExample` 对应 `ExportPriceChain.swift` 的 `PriceExample`。
- `ios/Obi/LedgerTabs.swift` 只是把撤销浮层改成常驻挂载，对应的 `web/src/App.tsx` 本来就常驻挂载 Toast，不用改。
- `web/src/forms/fields.tsx` 只给 `AmountInput` 加了 `compactUnit` 透传；iOS 对应的是 `Trade/ExchangeButton.swift` 的 `compactUnit`，`ios/Obi/Components/ObiChips.swift` 不涉及币种，不用改。
- `web/src/styles/tokens.css` 新增 `--island` 三个不随主题变化的颜色；iOS 直接用 `Color.black` / `Color.white`（灵动岛本身是纯黑），`ios/Obi/Components/WebDesign.swift` 不用加。
- 安卓：随网页走，等下一次正式版下发（D-022/D-023）。外壳有安全区时同样显示岛形。

## 关联

D-076 · D-077 · 2026-12-25-ios-live-activity.md
