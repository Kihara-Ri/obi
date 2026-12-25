# 2026-12-25 · iOS 右滑返回中途松手，导航条不再消失

- **作者**：Claude
- **范围**：`ios/Obi/Components/PushedPage.swift`（新增）、`ios/Obi/{LedgerTabs,Browsing/CopyDetailView,Artist/ArtistPage,Lookup/LookupRootView,Account/PendingOperationsView}.swift`

## 改了什么

- 从首页推入的页面（专辑详情、艺人、运输批次、回收站、查询、待处理）统一加 `pushedPage()`：右滑取消后重置系统导航条。

## 出了什么问题

- 在专辑详情从左缘右滑，不滑到底就松手，返回按钮和「专辑详情」标题一起消失，内容往上顶一截，只能再右滑才能退出。

## 怎么解决的

- 首页隐藏了系统导航条。右滑一开始系统就把它淡出，取消后只改回「显示」标记，透明度停在 0，顶部留白随后也缩掉。
- 先试过 `.toolbar(.visible)`，没用：它改的是同一个标记。现在在取消完成时，发现透明度没恢复就藏一次再显示，透明度和留白一起回来。
- 「查询」页也嵌在「更多」里，那里没有系统导航条，所以加在推入的地方，不写进页面。
- 手势和系统转场在单元测试里跑不出来，没有加自动测试，改在模拟器上录屏逐帧核对。

## 可能带来什么新问题

- 以后新增从首页推入的页面，也要加 `pushedPage()`，否则会有同样的问题。

## 过渡检查

- 录屏按每秒 20 帧看过：弹回结束时导航条和内容都在原位，没有闪动或跳动。进出动画不变。

## 三端检查

- iOS：对照 `App.tsx`、`DetailDrawer.tsx`、`ArtistDrawer.tsx`、`LookupPage.tsx`、`PendingReleases.tsx`。
- 网页不用改：抽屉和子页的标题栏是页面自己的内容，右滑取消时不会被隐藏。
- 安卓：随网页走，不用改。

## 关联

- D-025、D-071
