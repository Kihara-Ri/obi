# 2026-12-09 · 手机上「确认上架」转很久：照片原图下了两遍

- **作者**：Claude
- **范围**：`web/src/core/photo-blobs.ts`（新）、`core/download.ts`、`components/ui/photoSave.ts`、`forms/detail/StripPhoto.tsx`（新）、`forms/DetailDrawer.tsx`、`styles/photos.css`、`server/http.py`（CSP）

## 改了什么
用户截图：「标记上架」点「确认上架」后按钮转圈很久。
- 线上核对：`save_listing_details` 在线上库副本上计时 0.085 秒（其中整库备份 0.08 秒），服务端不慢。
- nginx 访问日志：两次上架前都刚打开过专辑详情，同一张照片原图（每张 0.5–0.85 MB）各请求两次，5 张共 10 个请求、约 7 MB；`POST /api/listing/details` 总在这批照片下完后才完成。站点走 HTTP/1.1，手机对同一站点最多 6 个连接，写请求排在照片后面。
- 两次下载的来源：照片条 `<img>` 一次；手机上 `PhotoDownload` 为了点按时能同步调起分享面板，进入详情即 `fetch` 预取原图一次。两者同时发出，iOS 不合并。

## 怎么解决的
- 新增 `core/photo-blobs`：按带版本号的地址缓存原图 Blob（进行中的请求也复用），并给 `<img>` 发本地 `blob:` 地址；最近 40 张，更早的释放。
- 详情页照片条改用 `StripPhoto`：图从 `photoObjectUrl` 取；读到前只显示底色格子、点按不跳走，读到后淡入（`ph-fade`）。
- `fetchPhotoFiles`（保存全部）、`photoFile`（灯箱 / 长按保存单张）都走 `photoBlob`；`blob:` 地址经 `photoSource` 换回原地址起文件名。
- CSP `img-src` 加 `blob:`（不加则缩略图被拦成空白格子，验收时发现）。
- 放弃：等缩略图加载完再预取（依赖 HTTP 缓存，Playwright WebKit 无痕会话里仍重新下载，真机不可靠）。

## 过渡检查
- 缩略图读到后淡入，格子尺寸不变；系统「减少动态效果」下 `ph-fade` 本就只是透明度。灯箱开合不变。

## 可能带来的新问题
- 电脑上照片条原先是懒加载，现在打开详情即读全部原图（原本也会全部读到）。
- 「附实物照片」导出、上架资料页 `GalleryMedia` 仍各自请求照片，未合并。
- 进一步可开 nginx HTTP/2（服务器配置，不在仓库内），未改。
- iOS 实机未复测。已验证：`typecheck`、`npm --prefix web test`（265 通过）、`listing-acceptance.mjs`、`export-list-acceptance.mjs`；WebKit iPhone 视口探针：打开 5 张照片的详情，照片请求 10 → 5，缩略图显示正常，打开灯箱、保存不再发请求。
