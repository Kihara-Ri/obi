# 2026-12-07 · 手机抽屉取消聚焦输入层，改为就地输入

- **作者**：Claude
- **范围**：新增 `components/ui/KeyboardFocus/useInPlaceFields.ts`；删除 `components/ui/FocusInput/`（`FocusInput`、`useFloatingFields`）；改 `components/ui/Drawer.tsx`、`Drawer.css`、`components/ui/index.ts`、`forms/fields.tsx`（AmountInput）、`forms/FocusField.tsx`、`forms/record/ReleaseLookupSection.tsx/.css`、`components/ShopField.tsx`、`ShopNameInput.tsx`；手机 16px：`ReleaseMetadataFields.css`、`forms/fields.css`、`pages/ReservationsPage.css`；测试 `web/tests/pwa-guards.test.mjs` 与 4 个浏览器验收脚本；文档 PWA与触屏规范 §5 §6、界面与功能定案、REGISTRY、`web/tests/browser/README.md`、CHANGELOG。

## 为什么改
- 用户（截图：备注从底部弹出的输入窗口）：取消掉这种弹出窗口的输入设计，统一改为在输入框的位置输入；手机键盘不能挤压页面元素、不能让页面抽搐；把输入框定位到合适位置时要平滑移动，不能一下跳过去。
- 推翻 2026-10-28 的用户定案（聚焦输入层）。当年改成浮层是因为就地聚焦时 WebKit 平移可视视口、抽屉代码再去抵消，来回打架（见 2026-10-28-floating-fields.md）。这次的做法不和 WebKit 抢：让它根本没有理由平移。

## 改了什么
- `useInPlaceFields`（Drawer 接入，只在手机 sheet 断点生效）：
  - 键盘是盖在抽屉上的另一层：抽屉不缩、不平移；`.drawer-body` 底部补 `var(--kb)` 的滚动余量，元素不被挤压。
  - 点按一个会被键盘盖住的框：拦下原生聚焦，手势内先聚焦贴在屏幕顶部的透明代理框 `.kb-proxy`（同类键盘：inputmode / enterkeyhint 照抄），键盘照常弹出，WebKit 认为没有东西被盖住，不平移；同时正文用 rAF ease-out 320ms 平滑滚到让这个框落在键盘上方可见区约 35% 处；滚完 `focus({preventScroll:true})` 交给真正的框，光标放到末尾。
  - 本来就露在键盘上方的框直接聚焦，什么都不动；已经在编辑的框再点放行给原生放光标。
  - 键盘真实高度（visualViewport resize）到来时更新余量，比估算高再平滑补一次；键盘收起时若滚动位置超出无余量时的上限，先平滑滚回再撤余量，不被截断跳动。
  - label / Tab / 程序聚焦：补一次平滑对齐。`focusInPlace(el)` 给代码里的聚焦用（ShopField 展开新店名框）。
  - 不接管只读 / 禁用与非文字类型。减少动画偏好下直接到位。
- 删掉三处自带浮层：金额框 `AmountInput`、专辑名 / 艺人 `FocusField`（保留名字，变成普通 Field）、发行版查询（按钮外观改成真正的输入框，回车 / 「查询」提交，查不到后再点是另起编号的草稿，失焦不提交即丢弃，点「查询」不会先失焦）。
- 抽屉里原来小于 16px 的输入（行组 15、发行资料 15、封面网址 13、预定备注 15）改成 16px，避免 iOS 聚焦时整页放大；`pwa-guards` 去掉「抽屉里可以更小」的例外。
- 验收脚本不再找「完成」浮层，直接在原框里填写。

## 过渡检查
- 露出被盖住的输入框：正文滚动用 ease-out 320ms 平滑完成，抽屉容器本身不动（录到的 sheet top 全程 10）。
- 键盘收起：先平滑滚回、再撤余量，滚动位置不会被截断跳动。
- 删除的浮层原本有自己的滑入动画，现在没有新容器出现 / 消失。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web run build`、`npm --prefix web test`（234 项）、`tools/browser_acceptance.sh`。
- 内置浏览器 375×812（Chromium，没有真实软键盘，用改写 `visualViewport.height` 模拟）：
  - 预定条目表单点备注（在键盘线之上）：直接聚焦，正文不滚，没有浮层，打字进原框。
  - 编辑专辑点专辑名（y=674，键盘估算线 471）：焦点先在代理框，正文 0 → 460 平滑滚动约 350ms，滚完焦点交给专辑名（y=214），sheet 不动。
  - 模拟键盘 420：已露出，不再滚；键盘收起：460 平滑回到 362（新上限）后余量归零。
  - 键盘开着时点底部「备注 · 这张专辑」：平滑滚到键盘上方（底 311 < 键盘线 392）后聚焦，键盘不收。
  - 发行版输入框：真正的 input，可直接输入。

## 没验证 / 风险
- **本机没有 iOS 模拟器、也没有真机**，代理框不平移、键盘在手势内弹出、交焦点时键盘不闪，都只在原理与 Chromium 上验证，需要在 iPhone 主屏幕 PWA 上确认。
- 代理框接住键盘到交焦点之间（约 0.3 秒）打的字会落在代理框里丢掉。
- 键盘高度在真实高度到来前按屏高 42% 估算；输入法候选栏更高时会在 resize 后再平滑补一段。
