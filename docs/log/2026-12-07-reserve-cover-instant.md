# 2026-12-07 · 找专辑封面：已显示过的立刻出现

- **作者**：Claude
- **范围**：前端 `forms/ReserveAlbumSearch.tsx`（`ReserveCover`）；`CHANGELOG.md`。

## 为什么改
- 用户（合成铝哥的委托，点开《Use Your Illusion I》）：列表里专辑图片明明已经加载出来了，进去的时候却不能立马显示。

## 原因
- 条目表单里的封面是新挂载的 `ReserveCover`：`<img loading="lazy">` 在抽屉滑入时还不在视口内，要等滑入后才开始取；而封面多是 Cover Art Archive 地址（`coverartarchive.org/release-group/…/front-250`），每次都先跳转到 archive.org 再取图，国内网络要几秒。存的封面地址失败过的，还会先再失败一次才退回 CAA。

## 改了什么
- `ReserveCover` 记住已读到的封面：`onLoad` 时留一个 `Image` 引用（最多 400 张），浏览器内存缓存就保留解码好的图；同一地址再出现时改用 `loading="eager"`，直接从内存显示。
- 失败过的地址记下来，下次直接从下一个候选（CAA）或首字占位开始。
- 卡片 → 条目表单、搜索结果 → 已选、编辑委托每张定金都受益。

## 过渡检查
- 只是图片更早出现，容器尺寸不变（封面框固定 40px / 表单里同尺寸），不涉及容器变化。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web test`（234 项）。
- 375 宽临时实例：列表封面读完后点开《Rust in Peace》（CAA 封面）和《PINK》，两帧之内表单里的 `img` 已是 `eager`、`complete`、有尺寸（改之前要等抽屉滑入后重新取、跳转，几秒后才出现）。
