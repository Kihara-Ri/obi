# 2026-12-29 · 发行地区全称与流转记录导航

- **作者**：Dot
- **范围**：发行资料、库存与交易标签、实物录入提示，以及 iOS 流转记录的导航。

## 改了什么
统一使用国家或地区名称；仅在地区未核对时保留待核对提示。旧 pressing 分类仍用于业务规则与侧标判断，不迁移数据。首版、再版等实际发行版信息不变。
iOS 流转记录与运输/交易单据改用 LedgerRoute 和 RouteLink，避免 SwiftUI 隐式视图跳转与 NavigationPath 混用时重建栈；点按防重入，返回一个页面。

## 出现的问题
原有 SwiftUI 实现用隐式 NavigationLink 打开流转记录，再用值路由进入运输批次，会导致不一致的路径层级。网页已经用单一抽屉栈。
第一次后端全量测试与前端构建并行，构建清理静态资产时出现 404 和文档路径检查失败；先完成构建后重跑全部 1014 项通过。
服务器 Docker Compose 需要 Buildx 0.17+，已有 Buildx 0.13.1；在隔离目录使用相同 Dockerfile 直接构建了独立测试镜像 obi:region-check，成功，不更改运行服务。

## 怎么解决的
复用现有地区代码映射、RouteLink 和已注册的统一导航目标，旧地区不推断新地区。新增路径回归测试，更新展示契约及手机尺寸验收断言。

## 过渡检查
库存和详情标签、录入提示使用原有容器及文本换行/动效，不新增容器或改变布局结构；较长全称走既有自适应换行。
流转记录页面和单据页面继续使用系统推入及返回过渡，改变的是栈记录方式，每次只追加一个路由。

## 三端检查
- Web：共享 release-metadata.ts 和 CopyEditionFields.tsx 改全称，库存、卡片、详情和交易共用。PackagingIcon.tsx、Cards.css 不改，仍由 ShelfLabels.swift 对应标签布局。
- iOS：ObiEntry 的 ReleaseMetadata.swift、ShelfLabels.swift、CopyMetadata.swift 和 EntryCopySection.swift 同步替换展示口径；CopyCard.tsx 通过 CopyEditionFields.tsx 实现该提示，不需要修改自身。
- 导航：CopyDetailView.swift 与 CopyHistoryPage.swift 使用统一的 LedgerRoute。DetailDrawer.tsx、HistoryPage.tsx、HistoryTimeline.tsx 已共用抽屉栈，不需要改变。
- 网页 304 项单测、类型检查、构建及手机尺寸完整浏览器验收通过。
- Android：WebView 随网页更新，正式发版时再更新外壳。

## 可能带来的新问题
历史外版且无具体地区的记录显示待核对，避免错误推断；同版多地区超过三个时紧凑标签仍折叠为「多地区」，详情保留候选。
导航回归覆盖运输/售出各自追加和返回；无需更改单据或账本操作。

## 关联
D-061 · D-078 · docs/界面与功能定案.md
