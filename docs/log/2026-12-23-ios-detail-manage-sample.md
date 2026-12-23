# 2026-12-23 · iOS 详情、管理与买入编辑样板

- **作者**：Claude
- **范围**：`ios/Obi/Components/`、`ios/Obi/Detail/`、`ios/Obi/Browsing/CopyDetailView.swift`，以及流转、上架、交易历史和买入分区

## 改了什么

- 新增两份共用骨架：`ObiDetailPage.swift`（查看页）和 `ObiEditSheet.swift`（编辑面板），规则见 D-071。
- 管理页独立为 `CopyManagePage.swift`，分组和顺序照 `ManagePage.tsx`。去掉实物信息、状态段、换封面入口和重复的上架、售出按钮，这些在详情或「编辑」里都有。
- 编辑专辑、更正、买入信息和待处理里的「按现值重做」统一从底部弹出。底栏按钮改用网页的颜色 token。
- 约合人民币统一为一位小数，折合成本加粗，已上架改为绿色带勾标记，地区显示「日版」。
- 辅助功能字号下，金额、折算和日期逐行排列。

## 出现的问题

- 选「保存草稿并退出」后，在收起动画途中碰到面板，系统会把它弹回，而内容已停用，看起来像卡死。
- 放弃确认框从标题处弹出，离「取消」按钮很远。
- 大字号下「买入」一行的金额、折算和日期挤成三列折行。

## 怎么解决的

- 离开时置 `leaving`，未收起就重复 `dismiss()`，视图消失后任务自动取消。
- 确认框挂到「取消」按钮上。
- 辅助功能字号改用竖排布局。
- `CopyDetailTests.swift` 新增管理页字段与网页对照的测试，菜单断言改为面板高度断言。
- 模拟器用离线样本实测：浅色、深色、大字号、键盘、草稿的保存恢复与删除、保存入队与撤销、移库入队与放弃、收起途中点按、未改动时下拉收回。

## 可能带来的新问题

- 样板之外的二级页仍是旧版式，过渡期内两种并存。
- 购买渠道仍是文本框加菜单，网页是品牌和分店两层标签，尚未对齐。
- 添加专辑页共用买入分区，日期行和「已有店铺」字号随之变化。
- 没有实测减弱动态效果和待处理里的「按现值重做」面板。

## 过渡检查

- 编辑面板进出：系统 sheet 动画，可跟手下拉。
- 管理页各行增减、备注与排队状态切换：`entryTransition()` 和 `ledgerAnimation(value:)`。
- 流转分段：`ObiSegments` 滑块。队列提示出现时下方按钮随布局动画移动。
- 底栏必填提示：`ledgerAnimation(value: needs)`。
- 保存按钮文字：`contentTransition(.opacity)`。

## 三端检查

- iOS：向网页靠拢，改动如上。
- 网页与安卓：以网页现状为准，内容和顺序没有变，`DetailDrawer.tsx`、`ManagePage.tsx`、`FlowSection.tsx`、`Rows.tsx`、`PurchaseForm.tsx`、`RecordCorrectionForm.tsx`、`Drawer.css` 都不用改。`useArtExpand.ts` 对应的 `CopyDetailHeader.swift` 只改了地区文案。
- 安卓随网页走，这次不需要发版。

## 关联

D-066 · D-071 · D-015
