# 2026-12-24 · 实物照片直接存进相册，批量按钮各状态统一

- **作者**：Claude
- **范围**：`ios/Obi/Detail/{PhotoSaver,PhotoSaveButton,OriginalPhotos,CopyPhotoGallery,CopyDetailPhotos}.swift`、`ios/Obi/Components/{PhotoLibrary,SharedFile}.swift`、`ios/Obi/Info.plist`、`web/src/forms/DetailDrawer.tsx`

## 改了什么

- iOS 点「保存」直接写进系统相册，不再先弹一个只有一行按钮的面板。入口有三处：大图右上角、长按缩略图、详情页照片右边的「保存全部」。
- 按钮的状态和网页一样：下载箭头、转圈、对勾。完成后浮出「已保存到相册」。
- 分享保留：大图右上角、长按缩略图、长按「保存全部」。
- 「保存全部」按钮只要有实物照片就显示，网页和 iOS 同时改。
- 下载图标换成网页那一枚，由 `icons.mjs` 导出（D-073）。按钮外形改成网页的描边方框。

## 出了什么问题

- iOS 存不进相册。应用没有声明 `NSPhotoLibraryAddUsageDescription`，系统会把分享面板里的「保存图像」藏掉，不报错。
- 「保存全部」有的详情有，有的没有。它原来是给上架备图用的，两端都限定了交易模块开启、副本在国内或海外库存。

## 怎么解决的

- 补上权限说明，只申请「添加」权限，不读取用户的照片。拒绝后给出「去设置」。
- 写相册用原文件，不重新压缩。模拟器里存进去的三张与服务器原图逐字节相同。
- 处理中不接受第二次点按，免得同一张存两份。
- 新增 `PhotoSaverTests.swift`：权限说明存在、张数提示、拒绝与失败的回退、重复点按。

## 可能带来什么新问题

- 相册里会出现重复照片：同一张存两次，系统不去重，网页也一样。
- 编辑表单里的照片预览仍没有保存按钮。

## 过渡检查

- 保存按钮：三种图标在同一个画框里淡入淡出，按钮大小不变。
- 「已保存」提示：浮层淡入淡出，不推动旁边的内容。
- 网页：按钮随详情一起出现，没有新的容器变化。

## 三端检查

- iOS：改动如上，对照 `PhotoDownload.tsx`、`LightboxBar.tsx`、`photoSave.ts`、`PhotoLongPress.tsx`、`download.ts`。
- 网页：`DetailDrawer.tsx` 去掉按钮的状态限制。保存仍走浏览器的分享面板，网页不能直接写相册。
- 安卓：随网页走，下次正式发版生效。

## 关联

- D-073
