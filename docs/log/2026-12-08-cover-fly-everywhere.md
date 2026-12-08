# 2026-12-08 · 封面飞入推广到所有列表；委托条目一键复制检索词

- **作者**：Claude
- **范围**：`web/src/core/cover-fly.ts`、`web/src/components/useCoverFly.ts`（新）、`web/src/forms/DetailDrawer.tsx`、`web/src/forms/ReserveItemHead.tsx`、`web/src/forms/ReserveAlbumSearch.tsx`（`ReserveCover` 的 `fly`）、`web/src/pages/ReservationCard.tsx`、`web/src/pages/WantedList.tsx`、`web/src/pages/LookupPage.tsx`、`web/src/pages/ReservationsPage.css`、`web/tests/browser/cover-fly-acceptance.mjs`（新）、`tools/browser_acceptance.sh`

## 改了什么
用户反馈：委托里点专辑、售出中点专辑，不像库存那样封面跟着飞进详情；要找出所有这类界面一并做好。另要在委托条目里方便复制专辑名、乐队名，以及一键复制「乐队名 专辑名 CD」去各平台检索。封面飞入的来源从「只认库存卡片 `.card[data-id]`」改为按 key 找：库存卡片、`.album-summary[data-id]`（售出中、交易记录、海外在途包裹里的专辑行）、任何标了 `data-fly` 的元素（委托 / 想要条目用 `item:条目 id`，查询页「库里已有」用副本 id）。飞入 / 飞回抽成 `useCoverFly`，专辑详情和委托条目表单共用。条目表单头部：专辑名、艺人后面各一个 `CopyButton`；下面一整行按钮写着要复制的「艺人 专辑名 CD」（已找到的用库里那一份的艺人和专辑名），右边「复制」点后变绿色「已复制」。

## 出现的问题
售出中 / 交易记录的卡片 `data-id` 是销售单 id，原来的来源查找对不上专辑，所以不飞。委托条目的封面是 `ReserveCover`（不是 `img.cover`），原来的飞行只找 `img.cover`。

## 怎么解决的
来源查找改成一条组合选择器，`data-fly` 标在外层时取里面的 `.cover`，没有就用它自己；目标大图取抽屉里那块的第一张 `img`。放弃：给每个页面各写一套飞行（重复且容易漏）。抽屉内再点开详情（如销售单抽屉 → 专辑详情、艺人页 → 专辑）不飞：来源在下一层隐藏的抽屉页里，这次只做页面列表。检索词固定写「CD」，按用户给的格式。

## 可能带来的新问题
- 抽屉套抽屉打开的详情仍然只有抽屉自己的推入动画，没有封面飞行。
- 检索词对黑胶也写「CD」；要搜黑胶时需自己改。
- 已验证：`cover-fly-acceptance.mjs`（手机视口：委托待找 / 已找到条目、售出中与交易记录的专辑行点开都出现飞行替身、飞完大封面可见；检索词与艺人复制到剪贴板的内容正确）；人工看过飞行中与复制后的截图。

## 过渡检查
- 打开：来源封面 → 抽屉大封面，fixed 克隆图 480 ms 平移缩放，大封面飞完才显示；关闭：大封面飞回来源 340 ms。来源不在屏幕上或减少动态效果时不飞，只有抽屉自己的滑入 / 滑出。
- 「复制」→「已复制」：只换按钮里的图标和字、背景色 .2s 过渡，按钮所在行高度不变。
- 专辑名 / 艺人旁的复制钮是固定存在的，不引起容器变化。

## 关联
2026-12-08-export-lists.md · 2026-12-08-export-prices-polish.md
