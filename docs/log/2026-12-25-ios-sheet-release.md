# 2026-12-25 · iOS 抽屉松手不再停顿，有未保存改动时下拉直接询问

- **作者**：Claude
- **范围**：`ios/Design/{generate,check-motion}.mjs`、`ios/Obi/Assets.xcassets/Ink*.colorset`、`ios/Obi/Components/{ObiChrome,WebDesign,VinylDisc,SheetGuard,ObiPanelForm}.swift`、`ios/Obi/Detail/CopyEditSheet.swift`、`ios/Obi/Entry/AddRecordView.swift`、`ios/ObiTests/WebDesignTests.swift`

## 改了什么

- 界面颜色从 `UIColor { traits in … }` 改为资源颜色，仍由 `generate.mjs` 从 `tokens.css` 导出，色值不变。
- 编辑、交易和添加专辑的面板有未保存改动时，往下拉会弹出和「取消」相同的确认。

## 出了什么问题

- 下拉收起抽屉，松手后画面停约 150 毫秒才往下滑。拉得不够、弹回原位时没有这个停顿。
- 改过内容后下拉只会弹回，没有任何提示。

## 怎么解决的

- 逐帧记录对照：空白应用里的系统抽屉不停顿，Obi 里连空面板也停，与面板内容、导航栈、高度设置都无关。
- 抽屉弹出和收起时，系统只改了背后页面的一项属性：玻璃层级（`_UITraitGlassElevationLevel`）。动态闭包颜色依赖整组属性，所以背后所有页面的文字都重新解析、排版，包括看不见的库存、在途和「更多」。
- 资源颜色只看深浅色和对比度，玻璃层级变化不再触发重排。
- `check-motion.mjs` 禁止再写 `UIColor` 动态闭包。`inkColorsFollowLightAndDark` 核对深浅色值。
- SwiftUI 只能禁止下拉，不会告知用户拉过。`SheetGuard` 在系统回调前接一层，其余回调原样转回。

## 可能带来什么新问题

- `SheetGuard` 依赖系统弹出控制器的 delegate。以后系统若改了接法，会退回原来的弹回，不会误丢内容。
- 新增颜色要改 `generate.mjs` 再导出，不能直接在 Swift 里写深浅两个值。

## 过渡检查

- 抽屉收起：系统手势动画从松手位置继续，不改时长和曲线。
- 有未保存改动时下拉：面板平滑弹回，同时弹出系统确认框。

## 三端检查

- iOS：对照 `Drawer.tsx`、`tokens.css`、`Splash.css`。
- 网页不用改：`Drawer.tsx` 松手后本来就从当前位置续滑，有改动时先问是否放弃。`tokens.css`、`Splash.css` 色值没变。
- 网页不用改：`RecordForm.tsx`、`RecordCorrectionForm.tsx` 已通过 `setDrawerDirty` 登记未保存状态，由 `useDrawerStack.ts` 统一询问。
- 网页不用改：`Seg.css`、`layout.css` 的样式和色值没变，`ObiChrome.swift` 只换了颜色的取法。
- 安卓：随网页走，不用改。

## 关联

- D-002、D-071、D-072
