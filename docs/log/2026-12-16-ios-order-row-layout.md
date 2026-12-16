# 在途包裹头部金额与专辑行重新排版（iOS 与网页）

在途包裹展开后，每行都重复「运费+打包分摊」，金额 `118 円 (≈¥4.90)` 挤在一行里，金额列又固定 150 宽，导致标题折行，版本标签被挤成竖排，行高和金额位置都不一致。中间试过把说明移到列表头、拆成两行金额，以及把金额撑满整行；用户看过 A/B/C 设计稿后，决定去掉每行的分摊金额，改为精修包裹头部的金额区。设计稿在 `.tmp/design/`（未跟踪）。

- ShipmentPresentation 新增 freightLines、packingLines（AmountLines：主金额加可选的折合人民币），原有 freight、packing、share 文案不变，表单页继续使用。
- ShipmentFacts：标题行保留方式、批次、状态；下面一行是「发货日期 · 张数」，备注用浅色另起一行；再往下是新的 ShipmentCosts 金额区，用浅底圆角块并排显示运费和打包费，中间用细线分隔。没有打包费时只显示运费。每格是小标签加粗体主金额，日元包裹在主金额同一基线后面附「≈¥」折合金额。读屏按格读出标签和金额。
- 用户补充：加上每张分摊，并精修日期与备注。ShipmentPresentation 新增 perCopy，取服务器逐张分摊（运费加打包），不在手机端做除法；各张一致时标签为「每张」，有尾差时取多数一档、标签为「每张约」，任一张缺分摊则显示「待补」。日期与张数改成 calendar、rectangle.stack 图标短句，备注用 text.quote 图标单独一行。三格放不下时，折合金额经 ViewThatFits 换到主金额下方。
- ShipmentContents：去掉列表头说明和每行金额，OrderAlbum 不传金额时整列省略，标题占满整行。
- OrderAlbum 改为顶端对齐，金额列去掉固定的 150 宽度。售出单仍显示右侧金额列，只是改成了顶端对齐。
- ShelfFacts 订单样式：编号框后接「地区 · 介质 · 侧标」和包装图标，作为一组单行显示，放不下时整组换行。TagLines 新增 centered，订单行按行垂直居中，其他调用保持贴顶。

### 网页版同步

- 新组件 `components/ShipmentCosts`（已登记 REGISTRY）：浅底金额区，运费 / 打包 / 每张并排成格，格间细线；日元附「≈¥」折合，窄时折合换到主金额下方。`perCopyShare` 用包裹逐张明细（与原先每行分摊同一算法）统计，一致时标「每张」，有尾差时取多数档标「每张约」。
- `pages/ShipmentCard`：头部说明改为日期、张数图标短句，备注单独一行（新增 CalendarIco、StackIco、QuoteIco）；专辑行不再传 money，去掉「运费+打包分摊」。手机布局下金额区整行铺满，桌面与说明并排、最宽 460px。
- iOS 的标签行居中与单行标签只改了原生端；网页 AlbumSummary 原本就是单行 flex，没有改。

## 过渡检查

- 金额区：主金额用 numericText；折合金额、打包格和分隔线的出现和消失分别走 entryTransition 和 opacity。ShipmentCosts 随 freight、packing 变化做 ledgerAnimation，宽度重新分配时平滑过渡。
- 每张格：随 perCopy 变化做 ledgerAnimation，格子和分隔线的出现与消失走 opacity；单行与两行折合之间由 ViewThatFits 切换，随整块高度过渡。
- 头部说明和备注：备注沿用 entryTransition，整块随 info 和 status 变化做 ledgerAnimation。
- 包裹展开和收起：沿用 ShipmentContents 的同一内容树，高度收放。去掉金额列后行内没有新增容器。
- 网页金额区：新出现的格、主金额与折合金额以 key 重挂并淡入（--dur-fast / --ease-out）；格数变化随 grid 自动分配。
- 网页备注行：放在 Collapse 里，有无备注时平滑展开和收起。
- 网页专辑行：去掉 money 后 album-aside 不渲染，展开和收起仍走 ShipmentStack 原有过渡。
- 标签组内容变化：沿用 OrderAlbum 的 ledgerAnimation(record)；按行居中只改变同一行内的摆放位置，随行一起过渡。

## 验证

- ObiKit 全部测试通过（新增 shipmentHeaderAmountsSplitOriginalAndConvertedLines），1 项 Keychain 测试在 Mac 上跳过。
- 模拟器离线样本：EMS（日元、无打包费）显示单格「运费 2,249 円 ≈¥106.15」；国际小包（人民币、有打包费）显示运费和打包两格。展开 EMS 后，专辑行没有金额，长标题一行显示，标签单行居中。
- 模拟器复看：EMS 显示「运费 | 每张约 750 円 ≈¥35.38」，国际小包显示「运费 | 打包 | 每张 ¥16.50」，日期、张数、备注图标对齐。
- 网页：typecheck、build、273 项单测通过；tools/browser_acceptance.sh 全部通过。样本预览（端口 8791）在 375 宽与桌面宽各看了在途 EMS，展开专辑列表，金额区、图标行和无金额专辑行与 iOS 一致。控制台有一条「fetching the script」错误，/sw.js 直接请求返回 200，应是内置浏览器注册 Service Worker 受限，和本次改动无关，没有深究。
- 未覆盖：网页样本库此刻没有已签收包裹，打包费两格和三格在网页上没实际看到；日元且有打包费的三格窄宽场景（样本库没有），售出单、辅助功能大字号。
