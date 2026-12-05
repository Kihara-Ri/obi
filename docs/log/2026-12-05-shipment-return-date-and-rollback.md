# 2026-12-05 · 专辑详情显示运回日期，回滚签收报错点名卡住的专辑

- **作者**：Claude
- **范围**：`storage.py`（回滚签收检查）；`web/src/pages/ShipmentDrawer.tsx`（新）、`pages/ShipmentCard.tsx`、`forms/DetailDrawer.tsx`、`components/ShipmentStack`、`components/icons.tsx`、`styles/shipments.css`、`components/REGISTRY.md`；样本库 `tools/seed_samples.py`；测试 `tests/test_shipment_rollback.py`（新）、`test_sample_library.py`、`test_rate_boundaries.py`；`CHANGELOG.md`、`使用说明.md`

## 改了什么
- 专辑详情主页在「发行资料」「管理」之间加一行入口：已签收显示「运回 YYYY-MM-DD」（签收日），在途显示「在途 MM-DD 发货」；没走过运输（或包裹已撤销）不显示。点开是「运输批次」抽屉，复用海外在途的包裹卡片（方式、发货日、签收日、运费、打包费、同批专辑默认展开），可直接签收或回滚；点同批专辑进详情，带「返回运输批次」。不跳到「海外在途」页，因为那里只列最近 6 批签收。
- 回滚签收被拦时，报错列出卡住的专辑和它们现在的位置，例如「《Frengers》（售出中）不在国内库存，无法回滚」，超过 5 张时写「等 N 张」。原来的报错只说「其中有专辑已售出或移除」。

## 出现的问题
- 用户反馈：签收后误卖、退货之后，这批包裹仍然回滚不了。在临时库复现「签收 → 售出 → 退货 / 未发货退款 → 回滚签收」都能成功。退货会把专辑还原成国内库存（`sale_action` refund 分支），回滚只拦不在国内库存的专辑，所以退货本身不会卡住回滚。用 Obi MCP 只读查了线上两张 The College Dropout，都是国内库存。由此判断，挡住用户的是同批另一张专辑，可能售出未退、已确认收货、被调回海外或在回收站，但旧报错不说是哪张。用户同意先把报错改成点名，下次再遇到就能直接看到；退货的还原逻辑没有改。
- 样本库原来没有已签收的包裹。素材锁 `sample-bundle.json` 会对 `RECORDS` 做摘要，直接改清单里的状态，`prepare` 会报「样本版本不匹配」。
- `test_rate_boundaries` 用 `backup()['shipments'][0]` 取在途包裹，多了一条包裹后顺序不固定。

## 怎么解决的
- 后端：先收集所有不在国内库存的专辑，再一次性报错，状态名用 `RECORD_STATUS_NAMES`，与前端 `statusName` 同口径。拦截口径没有放宽：旧版「仅退款、买家留着专辑」的仍是售出中，仍然拦住。
- 样本库：不动 `RECORDS`。`seed()` 里先把 frengers / american-football / rmp 调回海外，再发一条 CNY 包裹（运费 60、打包 6，国际小包，09-12 发货），09-20 签收；rmp 签收后售出（DEMO-1003），09-24 买家退货，寄回运费 12。各状态张数不变，交易 2 → 3 笔，包裹 1 → 2 条。
- 测试按状态取包裹，不再按位置取第一条。
- 入口用 `NavRow`，与「发行资料」「管理」同一形态。没有新做一个可点的 `Rows` 行。

## 过渡检查
- 详情的「运回 / 在途」行出现和消失：例如在管理页「调回海外」后，`shipmentId` 被清掉。这一行包在 `Collapse` 里随高度平滑收起，下面的「管理」顺势上移；收起期间仍显示上一次的内容，不会先变空再收。
- 行内文字变化（签收 ↔ 在途、日期改动）：标题和数值以 `key` 重新挂载，用 `--dur-fast` `--ease-out` 淡入。
- 运输批次抽屉的进出：沿用抽屉栈的前进推入和返回滑出，没有新写动效。卡片里的专辑列表默认展开，所以没有展开过程；之后的手动收起和展开沿用 `ShipmentStack` 的 `Collapse`。
- 在抽屉里签收或回滚：确认后整个抽屉栈关闭，回到页面时，包裹在「海外在途」里的换位沿用 `useListFlip`。抽屉里没有原地变化的容器。
- 回滚被拦的报错出现在确认表单底部：沿用 `FormMessage` 的既有表现，这次只变了文字。
- 批次抽屉里卡片不再半透明（`.shipment-sheet .shipment-card.arrived{opacity:1}`）：属于静态样式，不是运行时变化。

## 可能带来的新问题
- 抽屉里的包裹卡片直接沿用 `ShipmentCard`，没有标出是从哪张专辑进来的。如果用户希望高亮当前专辑，再加。
- `DetailDrawer` 静态引入了 `pages/ShipmentDrawer`，`ShipmentCard` 随之进入主 chunk（体积增加很小）。
- 已验证：`python3 tools/run_tests.py` 全部通过（680 项）；`typecheck`、`build`、`npm --prefix web test`（233 项）通过；`tools/browser_acceptance.sh` 通过。在样例库、375 宽下实测：
  - Racing Mount Pleasant 详情显示「运回 2026-09-20」，点开批次抽屉，显示 09-12 发货、已签收 09-20、运费 ¥60 + 打包 ¥6 和 3 张专辑；
  - 进入同批专辑再返回，回到批次抽屉；
  - 在抽屉里回滚签收成功（这批含售出后退货的 rmp），之后详情显示「在途 09-12 发货」；
  - 重新签收并卖出 Frengers 后回滚，报错为「《Frengers》（售出中）不在国内库存，无法回滚；请先处理这些专辑」；
  - 控制台只有手动调错的接口 404 和预期的 400。

## 关联
D-063 · 2026-12-03-sale-item-prices-and-packing.md
