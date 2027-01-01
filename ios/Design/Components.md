# 手机网页与 SwiftUI 组件对应表

由 generate.mjs 从 components.json 生成。路径分别相对 web/src 和 ios/Obi。

网页 | SwiftUI | 复用方式与回归重点
---|---|---
[components/McpSettings/Activity.tsx](../../web/src/components/McpSettings/Activity.tsx) | [Account/OperationActivity.swift](../Obi/Account/OperationActivity.swift) | 全局与按连接活动、审批及回执
[components/McpSettings/McpIssueForm.tsx](../../web/src/components/McpSettings/McpIssueForm.tsx) | [Account/MCPForm.swift](../Obi/Account/MCPForm.swift) | 服务端三档权限、自定义展开与收起
[components/McpSettings/McpConnection.tsx](../../web/src/components/McpSettings/McpConnection.tsx) | [Account/MCPConnectionRow.swift](../Obi/Account/MCPConnectionRow.swift) | 连接等级、活动、权限调整、补齐和撤销
[components/McpSettings/McpConnectionList.tsx](../../web/src/components/McpSettings/McpConnectionList.tsx) | [Account/MCPConnectionList.swift](../Obi/Account/MCPConnectionList.swift) | 客户端分组、闲置区与批量撤销
[components/McpSettings/McpMark.tsx](../../web/src/components/McpSettings/McpMark.tsx) | [Account/MCPConnectionRow.swift](../Obi/Account/MCPConnectionRow.swift) | 客户端标志，iOS、Claude、ChatGPT 用各自图标
[components/McpSettings/McpScopes.tsx](../../web/src/components/McpSettings/McpScopes.tsx) | [Account/MCPConnectionRow.swift](../Obi/Account/MCPConnectionRow.swift) | 可写与只读权限分行收起
[components/McpSettings/McpSettings.tsx](../../web/src/components/McpSettings/McpSettings.tsx) | [Account/MCPSettings.swift](../Obi/Account/MCPSettings.swift) | 概况、连接方式、签发与确认
[styles/tokens.css](../../web/src/styles/tokens.css) | [Components/WebDesign.swift](../Obi/Components/WebDesign.swift) | 双主题、圆角、阴影及动效参数生成。系统主题和手动切换
[styles/layout.css](../../web/src/styles/layout.css) | [Components/ObiChrome.swift](../Obi/Components/ObiChrome.swift) | 玻璃、边框和分段。检查浅色与深色
[components/PageHead.tsx](../../web/src/components/PageHead.tsx) | [Shelf/ShelfHeader.swift](../Obi/Shelf/ShelfHeader.swift) | 前导按钮、标题、导出和新增。窄屏和大字避让
[components/ui/Seg/Seg.tsx](../../web/src/components/ui/Seg/Seg.tsx) | [Components/HeaderSwitch.swift](../Obi/Components/HeaderSwitch.swift) | 库存和展示切换。保留触感反馈
[components/ui/Seg/Seg.css](../../web/src/components/ui/Seg/Seg.css) | [Components/ObiChrome.swift](../Obi/Components/ObiChrome.swift) | 地区、上架、布局滑块。反向和减少动态效果
[components/icons.tsx](../../web/src/components/icons.tsx) | [Components/ObiIcon.swift](../Obi/Components/ObiIcon.swift) | 选定的网页图标自动生成模板资源，与系统图标同一画框，见 D-073
[components/PackagingIcon.tsx](../../web/src/components/PackagingIcon.tsx) | [Shelf/ShelfLabels.swift](../Obi/Shelf/ShelfLabels.swift) | 包装示意图，库存行 13、详情 18
[components/moduleIcons.tsx](../../web/src/components/moduleIcons.tsx) | [Account/ModuleChooser.swift](../Obi/Account/ModuleChooser.swift) | 使用方式、功能模块与手机预览的图标
[App.tsx](../../web/src/App.tsx) | [LedgerTabs.swift](../Obi/LedgerTabs.swift) | 保留原生导航栈、手势和键盘安全区
[components/AppNav.tsx](../../web/src/components/AppNav.tsx) | [Components/MobileDock.swift](../Obi/Components/MobileDock.swift) | 标签列宽与徽标切换。检查长数字
[pages/ShelfPage.tsx](../../web/src/pages/ShelfPage.tsx) | [Browsing/InventoryView.swift](../Obi/Browsing/InventoryView.swift) | 地区、搜索和排序重置范围
[pages/ShelfListedSeg.tsx](../../web/src/pages/ShelfListedSeg.tsx) | [Shelf/ShelfControls.swift](../Obi/Shelf/ShelfControls.swift) | 上架计数和禁用状态。原生输入法与焦点
[pages/ShelfSummary.tsx](../../web/src/pages/ShelfSummary.tsx) | [Shelf/ShelfSummaryRows.swift](../Obi/Shelf/ShelfSummaryRows.swift) | 成本缺失、待核对开关和海外提示
[components/ui/Dropdown/Dropdown.tsx](../../web/src/components/ui/Dropdown/Dropdown.tsx) | [Shelf/ShelfToolbar.swift](../Obi/Shelf/ShelfToolbar.swift) | 排序锚点与上下展开
[pages/ShelfResults.tsx](../../web/src/pages/ShelfResults.tsx) | [Browsing/InventoryRows.swift](../Obi/Browsing/InventoryRows.swift) | 空态、分组及滚动恢复
[components/Cards.tsx](../../web/src/components/Cards.tsx) | [Shelf/ShelfCardGrid.swift](../Obi/Shelf/ShelfCardGrid.swift) | 列表与卡片。标题、艺人、照片数量和上架标识
[components/Cards.css](../../web/src/components/Cards.css) | [Shelf/ShelfLabels.swift](../Obi/Shelf/ShelfLabels.swift) | 地区、包装与版本标签换行
[components/ui/Splash/Splash.tsx](../../web/src/components/ui/Splash/Splash.tsx) | [Components/SplashView.swift](../Obi/Components/SplashView.swift) | 开屏与退场时长。iOS 每次冷启动都播，减少动态效果时只淡出
[pages/useShelfFlip.ts](../../web/src/pages/useShelfFlip.ts) | [Shelf/ShelfFlip.swift](../Obi/Shelf/ShelfFlip.swift) | 切换封面位置和反向。保留原生封面缓存
[pages/BulkBar.tsx](../../web/src/pages/BulkBar.tsx) | [Flow/InventoryBulkBar.swift](../Obi/Flow/InventoryBulkBar.swift) | 多选和退出，批量操作
[components/Cover.tsx](../../web/src/components/Cover.tsx) | [Components/ArtworkView.swift](../Obi/Components/ArtworkView.swift) | 库存与找专辑共用缩略图、占位和已读图片
[components/ReleaseCandidateCard/useArtExpand.ts](../../web/src/components/ReleaseCandidateCard/useArtExpand.ts) | [Detail/CopyDetailHeader.swift](../Obi/Detail/CopyDetailHeader.swift) | 库存详情和找专辑共用封面原地开合。横排信息移到图下，再点复原
[forms/ReserveSections.tsx](../../web/src/forms/ReserveSections.tsx) | [Reserve/ReserveSectionRows.swift](../Obi/Reserve/ReserveSectionRows.swift) | 委托清单按状态分段，待找展开，已找到与已交付收起
[forms/ReserveArtRow.tsx](../../web/src/forms/ReserveArtRow.tsx) | [Reserve/ReserveItemRow.swift](../Obi/Reserve/ReserveItemRow.swift) | 委托与想要列表。放大封面、点文字编辑、行尾勾选互不触发
[forms/ReserveItemHead.tsx](../../web/src/forms/ReserveItemHead.tsx) | [Reserve/ReserveItemForm.swift](../Obi/Reserve/ReserveItemForm.swift) | 编辑页有无关联副本均原地展开，优先用副本封面
[forms/ReserveAlbums.tsx](../../web/src/forms/ReserveAlbums.tsx) | [Reserve/ReserveCatalogSearch.swift](../Obi/Reserve/ReserveCatalogSearch.swift) | 已选作品原地开合，移除与定金跟随行高移动
[forms/ReserveDeposit.tsx](../../web/src/forms/ReserveDeposit.tsx) | [Reserve/ReserveOrderForm.swift](../Obi/Reserve/ReserveOrderForm.swift) | 每张定金的封面原地开合，输入值保留
[components/ui/Lightbox.tsx](../../web/src/components/ui/Lightbox.tsx) | [Reserve/ReserveCatalogResults.swift](../Obi/Reserve/ReserveCatalogResults.swift) | 搜索结果保留全屏翻页，浏览封面不切换选中状态
[forms/ExportListForm.tsx](../../web/src/forms/ExportListForm.tsx) | [Shelf/StockExport.swift](../Obi/Shelf/StockExport.swift) | 导出范围。保留原生分享面板
[pages/TransitPage.tsx](../../web/src/pages/TransitPage.tsx) | [Browsing/TransitView.swift](../Obi/Browsing/TransitView.swift) | 在途汇总、包裹列表和最近签收
[forms/ExchangeInput.tsx](../../web/src/forms/ExchangeInput.tsx) | [Trade/ExchangeButton.swift](../Obi/Trade/ExchangeButton.swift) | AmountInput 与 ExchangeAmount 共用行内円、元分段和折算提示
[forms/shipShared.tsx](../../web/src/forms/shipShared.tsx) | [Flow/ShipmentFields.swift](../Obi/Flow/ShipmentFields.swift) | 运费、打包费、关税各选币种
[pages/ShipmentCard.tsx](../../web/src/pages/ShipmentCard.tsx) | [Flow/ShipmentCardView.swift](../Obi/Flow/ShipmentCardView.swift) | 包裹头部、动作与签收回滚
[components/ShipmentCosts/ShipmentCosts.tsx](../../web/src/components/ShipmentCosts/ShipmentCosts.tsx) | [Flow/ShipmentCardContent.swift](../Obi/Flow/ShipmentCardContent.swift) | 运费、打包、关税与每张分摊金额区。日元折合与「每张约」
[components/ShipmentStack/ShipmentStack.tsx](../../web/src/components/ShipmentStack/ShipmentStack.tsx) | [Flow/ShipmentStack.swift](../Obi/Flow/ShipmentStack.swift) | 叠放封面与展开列表
[core/cover-fly.ts](../../web/src/core/cover-fly.ts) | [Components/CoverFlight.swift](../Obi/Components/CoverFlight.swift) | 封面飞进详情。落点、首次打开和减少动态效果
[components/AlbumSummary.tsx](../../web/src/components/AlbumSummary.tsx) | [Components/OrderAlbum.swift](../Obi/Components/OrderAlbum.swift) | 包裹与售出单专辑行。标题、艺人、编号与版本标签
[components/ReserveTag.tsx](../../web/src/components/ReserveTag.tsx) | [Components/ReserveTag.swift](../Obi/Components/ReserveTag.swift) | 已预定客户与定金状态。库存列表、网格和专辑详情共用
[pages/SaleCard.tsx](../../web/src/pages/SaleCard.tsx) | [Trade/SaleCard.swift](../Obi/Trade/SaleCard.swift) | 售出单金额、成本与利润
[components/PhotoDownload/PhotoDownload.tsx](../../web/src/components/PhotoDownload/PhotoDownload.tsx) | [Detail/PhotoSaveButton.swift](../Obi/Detail/PhotoSaveButton.swift) | 有实物照片就显示，一次把全部原图存进相册
[forms/DetailDrawer.tsx](../../web/src/forms/DetailDrawer.tsx) | [Browsing/CopyDetailView.swift](../Obi/Browsing/CopyDetailView.swift) | 详情摘要、已上架标记、发行资料与管理入口、底部三个操作
[forms/detail/ManagePage.tsx](../../web/src/forms/detail/ManagePage.tsx) | [Detail/CopyManagePage.swift](../Obi/Detail/CopyManagePage.swift) | 管理页分组与顺序，最上面一行编号和录入时间
[forms/detail/HistoryPage.tsx](../../web/src/forms/detail/HistoryPage.tsx) | [Detail/CopyHistoryPage.swift](../Obi/Detail/CopyHistoryPage.swift) | 流转记录页与专辑详情里的入口行
[components/HistoryTimeline/HistoryTimeline.tsx](../../web/src/components/HistoryTimeline/HistoryTimeline.tsx) | [Detail/CopyHistoryPage.swift](../Obi/Detail/CopyHistoryPage.swift) | 顶部显示买入到售出或持有天数。金色线段按自然日跨组等比，撤销不计时。等待虚线与完成实线按天等比，跨日更新。实心点现在，虚线接下来，删除线已撤销
[forms/detail/ListingCopyPage.tsx](../../web/src/forms/detail/ListingCopyPage.tsx) | [Detail/CopyListingTextPage.swift](../Obi/Detail/CopyListingTextPage.swift) | 标题与逐项正文、分组复制和底栏复制全文，检查复核提示和复制反馈
[forms/detail/DetailSection.tsx](../../web/src/forms/detail/DetailSection.tsx) | [Components/ObiDetailPage.swift](../Obi/Components/ObiDetailPage.swift) | 带图标的分组卡片，编辑入口在右上角
[forms/detail/PurchaseSection.tsx](../../web/src/forms/detail/PurchaseSection.tsx) | [Detail/CopyPurchaseDetails.swift](../Obi/Detail/CopyPurchaseDetails.swift) | 买入卡片。折合成本大字，日期、渠道、汇率一行
[forms/detail/FlowSection.tsx](../../web/src/forms/detail/FlowSection.tsx) | [Flow/RecordFlowSection.swift](../Obi/Flow/RecordFlowSection.swift) | 海外与国内分段、说明和移除
[forms/detail/Rows.tsx](../../web/src/forms/detail/Rows.tsx) | [Components/ObiDetailPage.swift](../Obi/Components/ObiDetailPage.swift) | 标签与值的行列表。大字号改竖排
[forms/BatchPurchaseForm.tsx](../../web/src/forms/BatchPurchaseForm.tsx) | [Entry/BatchPurchaseView.swift](../Obi/Entry/BatchPurchaseView.swift) | 批量采购，共用订单字段、逐张核对、整数尾差及一次写入
[forms/BatchPurchaseForm.tsx](../../web/src/forms/BatchPurchaseForm.tsx) | [Entry/BatchOrderSection.swift](../Obi/Entry/BatchOrderSection.swift) | 批量采购的整单购买信息，渠道与金额输入同单张录入
[forms/record/MoneySection.tsx](../../web/src/forms/record/MoneySection.tsx) | [Entry/PurchaseDayPicker.swift](../Obi/Entry/PurchaseDayPicker.swift) | 买入日期。iOS 点选即收起，重复点原日期也收起，翻月不提交
[forms/PurchaseForm.tsx](../../web/src/forms/PurchaseForm.tsx) | [Entry/EntryPurchaseSection.swift](../Obi/Entry/EntryPurchaseSection.swift) | 买入金额、运费、优惠、日期、额外费用和渠道。与添加专辑共用
[forms/RecordCorrectionForm.tsx](../../web/src/forms/RecordCorrectionForm.tsx) | [Detail/CopyEditSheet.swift](../Obi/Detail/CopyEditSheet.swift) | 更正、买入和编辑专辑共用的面板内容、必填提示与底栏
[forms/SaleForm.tsx](../../web/src/forms/SaleForm.tsx) | [Trade/SaleSheet.swift](../Obi/Trade/SaleSheet.swift) | 记录售出、合单与交付。专辑行、金额卡、渠道块、到手预览和更多信息
[forms/SalePrices.tsx](../../web/src/forms/SalePrices.tsx) | [Trade/SaleFormRows.swift](../Obi/Trade/SaleFormRows.swift) | 合单逐张定价，封面与成交价同一行。与修改销售费用共用
[forms/SaleAmountRow.tsx](../../web/src/forms/SaleAmountRow.tsx) | [Trade/SaleSheet.swift](../Obi/Trade/SaleSheet.swift) | 成交合计或单张成交价。按定金成交时不能换币种
[forms/PaidPrice.tsx](../../web/src/forms/PaidPrice.tsx) | [Trade/PaidPrice.swift](../Obi/Trade/PaidPrice.swift) | 按定金成交的金额和「定金已结」，点一下换成输入框
[forms/fields.tsx](../../web/src/forms/fields.tsx) | [Components/ObiChips.swift](../Obi/Components/ObiChips.swift) | 今天、昨天、选日期快捷块，日历在行下展开
[components/ui/Drawer.css](../../web/src/components/ui/Drawer.css) | [Components/ObiEditSheet.swift](../Obi/Components/ObiEditSheet.swift) | 编辑面板高度、拖动条与分组卡片
[forms/SaleCostsForm.tsx](../../web/src/forms/SaleCostsForm.tsx) | [Trade/SaleCostsSheet.swift](../Obi/Trade/SaleCostsSheet.swift) | 修改销售费用。逐张改价和到手预览与记录售出共用
[forms/ConfirmForm.tsx](../../web/src/forms/ConfirmForm.tsx) | [Trade/SaleConfirmationSheet.swift](../Obi/Trade/SaleConfirmationSheet.swift) | 确认收货、退款退货和撤销。先选场景，再出相应字段
[pages/SaleDrawer.tsx](../../web/src/pages/SaleDrawer.tsx) | [Flow/RollbackSaleView.swift](../Obi/Flow/RollbackSaleView.swift) | 从流转记录和回滚受阻的列表进入的售出单，复用销售单卡片
[forms/SaleProgressRows.tsx](../../web/src/forms/SaleProgressRows.tsx) | [Trade/SaleProgressRows.swift](../Obi/Trade/SaleProgressRows.swift) | 发货状态、定金、尾款日、归属客户的输入行。与记录售出共用
[forms/ShipMates.tsx](../../web/src/forms/ShipMates.tsx) | [Trade/SaleProgressRows.swift](../Obi/Trade/SaleProgressRows.swift) | 合并发货的勾选列表
[forms/SaleProgressForm.tsx](../../web/src/forms/SaleProgressForm.tsx) | [Trade/SaleProgressSheet.swift](../Obi/Trade/SaleProgressSheet.swift) | 定金与发货、发货两张面板。收到尾款在 SaleConfirmationSheet
[forms/ReservationForms.tsx](../../web/src/forms/ReservationForms.tsx) | [Reserve/ReserveSheet.swift](../Obi/Reserve/ReserveSheet.swift) | 委托各面板的提交、删除与排队状态
[forms/ReservationOrderForm.tsx](../../web/src/forms/ReservationOrderForm.tsx) | [Reserve/ReserveOrderDeposits.swift](../Obi/Reserve/ReserveOrderDeposits.swift) | 客户输入与逐张定金
[pages/ReserveMoney.tsx](../../web/src/pages/ReserveMoney.tsx) | [Reserve/ReserveMoneyStrip.swift](../Obi/Reserve/ReserveMoneyStrip.swift) | 应收、定金已收、毛利三格；切换胶囊与客户摘要卡在同一 iOS 文件
[pages/ReserveSwitcher.tsx](../../web/src/pages/ReserveSwitcher.tsx) | [Reserve/ReserveMoneyStrip.swift](../Obi/Reserve/ReserveMoneyStrip.swift) | 全部与每位客户的横向胶囊、摘要卡
[forms/ReserveProfitRows.tsx](../../web/src/forms/ReserveProfitRows.tsx) | [Reserve/ReserveProfitSections.swift](../Obi/Reserve/ReserveProfitSections.swift) | 价格、定金、尾款与成本、预估费用、毛利
[forms/ReserveFound.tsx](../../web/src/forms/ReserveFound.tsx) | [Reserve/ReserveCopyPicker.swift](../Obi/Reserve/ReserveCopyPicker.swift) | 从库存或在途选实际副本，整行可点
[forms/ShipForm.tsx](../../web/src/forms/ShipForm.tsx) | [Flow/ShipmentForms.swift](../Obi/Flow/ShipmentForms.swift) | 打包发货与加入在途包裹，费用分摊预览
[forms/ShipmentEditForm.tsx](../../web/src/forms/ShipmentEditForm.tsx) | [Flow/ShipmentEditView.swift](../Obi/Flow/ShipmentEditView.swift) | 编辑包裹字段与增减副本
[forms/LabelSheetForm.tsx](../../web/src/forms/LabelSheetForm.tsx) | [Flow/ShipmentLabelView.swift](../Obi/Flow/ShipmentLabelView.swift) | 标签预览。生成 PDF 后直接弹系统分享面板
[forms/ListingForm.tsx](../../web/src/forms/ListingForm.tsx) | [Flow/BulkListingView.swift](../Obi/Flow/BulkListingView.swift) | 单张与批量上架登记
[forms/RecordForm.tsx](../../web/src/forms/RecordForm.tsx) | [Entry/AddRecordView.swift](../Obi/Entry/AddRecordView.swift) | 添加专辑的分区顺序、缺项提示与底栏
[forms/record/ReleaseLookupSection.tsx](../../web/src/forms/record/ReleaseLookupSection.tsx) | [Entry/RecordLookupSection.swift](../Obi/Entry/RecordLookupSection.swift) | 检索介质、查询框、状态行与候选
[forms/record/CoverPanel.tsx](../../web/src/forms/record/CoverPanel.tsx) | [Entry/EntryCoverPanel.swift](../Obi/Entry/EntryCoverPanel.swift) | 已确认版本卡，点封面换图、候选三列点选，更正资料原地展开
[forms/record/SourceRows.tsx](../../web/src/forms/record/SourceRows.tsx) | [Entry/EntryResultViews.swift](../Obi/Entry/EntryResultViews.swift) | 单库重试、返回上次结果与重读曲目
[forms/record/CopyCard.tsx](../../web/src/forms/record/CopyCard.tsx) | [Entry/EntryCopySection.swift](../Obi/Entry/EntryCopySection.swift) | 「这一张」的实物字段，必选项默认展开
[components/CopyField/CopyField.tsx](../../web/src/components/CopyField/CopyField.tsx) | [Entry/EntryCopyField.swift](../Obi/Entry/EntryCopyField.swift) | 单行实物确认，点开选、选完收起
[components/ShopField.tsx](../../web/src/components/ShopField.tsx) | [Entry/EntryShopField.swift](../Obi/Entry/EntryShopField.swift) | 购买渠道两层选择。店铺图标只用内置的，见日志
[pages/PurchaseDrafts.tsx](../../web/src/pages/PurchaseDrafts.tsx) | [Reserve/PurchaseDraftsView.swift](../Obi/Reserve/PurchaseDraftsView.swift) | 待确认买入列表，核对入账与丢弃
[forms/detail/ReleasePage.tsx](../../web/src/forms/detail/ReleasePage.tsx) | [Detail/CopyDetailFields.swift](../Obi/Detail/CopyDetailFields.swift) | 发行资料页的身份、规格与曲目，编号可复制
[components/Tracklist.tsx](../../web/src/components/Tracklist.tsx) | [Detail/CopyTracklist.swift](../Obi/Detail/CopyTracklist.swift) | 按碟卡片式曲目，候选与专辑介绍共用
[forms/ExportPrices.tsx](../../web/src/forms/ExportPrices.tsx) | [Shelf/CustomerList.swift](../Obi/Shelf/CustomerList.swift) | 逐张调价与合计
[forms/ShowcaseGroupForm.tsx](../../web/src/forms/ShowcaseGroupForm.tsx) | [Gallery/GalleryGroupEditor.swift](../Obi/Gallery/GalleryGroupEditor.swift) | 展示组。原生拖动排序，网页是上移、下移按钮
[components/ArtistResolution.tsx](../../web/src/components/ArtistResolution.tsx) | [Artist/ArtistCandidates.swift](../Obi/Artist/ArtistCandidates.swift) | 确认艺人的候选、没找到与连不上
[components/ArtistHero/ArtistHero.tsx](../../web/src/components/ArtistHero/ArtistHero.tsx) | [Artist/ArtistHero.swift](../Obi/Artist/ArtistHero.swift) | 头像、摘要、收藏数字与风格标签
[components/ArtistHero/ArtistSource.tsx](../../web/src/components/ArtistHero/ArtistSource.tsx) | [Artist/ArtistSourcePanel.swift](../Obi/Artist/ArtistSourcePanel.swift) | 「⋯」展开的来源管理。更换艺人仍用面板
[components/ArtistCatalog/ArtistCatalog.tsx](../../web/src/components/ArtistCatalog/ArtistCatalog.tsx) | [Artist/ArtistCatalogRows.swift](../Obi/Artist/ArtistCatalogRows.swift) | 收藏筛选、分类胶囊与作品列表
[components/ArtistCatalog/ArtistWorkItem.tsx](../../web/src/components/ArtistCatalog/ArtistWorkItem.tsx) | [Artist/ArtistWorkRow.swift](../Obi/Artist/ArtistWorkRow.swift) | 作品行与收藏标记
[components/ArtistCatalog/WorkDetail.tsx](../../web/src/components/ArtistCatalog/WorkDetail.tsx) | [Artist/ArtistWorkDetails.swift](../Obi/Artist/ArtistWorkDetails.swift) | 待确认、我的副本与关联其他副本
[pages/LookupPage.tsx](../../web/src/pages/LookupPage.tsx) | [Lookup/LookupRootView.swift](../Obi/Lookup/LookupRootView.swift) | 查询页。「唱片店」入口只在 iOS
[components/LookupProgress/LookupProgress.tsx](../../web/src/components/LookupProgress/LookupProgress.tsx) | [Lookup/LookupProgressCard.swift](../Obi/Lookup/LookupProgressCard.swift) | 查询进度卡与来源图标
[pages/AlbumResults.tsx](../../web/src/pages/AlbumResults.tsx) | [Lookup/LookupAlbumRow.swift](../Obi/Lookup/LookupAlbumRow.swift) | 专辑结果卡与版本展开
[pages/LookupCard.tsx](../../web/src/pages/LookupCard.tsx) | [Lookup/LookupCandidateRow.swift](../Obi/Lookup/LookupCandidateRow.swift) | 版本卡、复制与以此入库
[forms/ReserveArtistWorks.tsx](../../web/src/forms/ReserveArtistWorks.tsx) | [Lookup/LookupArtistWorks.swift](../Obi/Lookup/LookupArtistWorks.swift) | 艺人作品的分类与分页，找专辑共用
[pages/ShelfResults.tsx](../../web/src/pages/ShelfResults.tsx) | [Flow/TrashView.swift](../Obi/Flow/TrashView.swift) | 回收站的列表、卡片与恢复
[components/ui/Toast/Toast.tsx](../../web/src/components/ui/Toast/Toast.tsx) | [Components/IslandNotice.swift](../Obi/Components/IslandNotice.swift) | 顶部通知：灵动岛机型使用独立通知层全宽展开，回退及网页在安全区下方展开宽胶囊，其他是毛玻璃胶囊；撤销按钮的剩余时间细线
[core/notice.ts](../../web/src/core/notice.ts) | [Components/IslandNotice.swift](../Obi/Components/IslandNotice.swift) | 「动作 · 对象」拆分与灵动岛判断，两端同一组测试例
[forms/ExportPriceChain.tsx](../../web/src/forms/ExportPriceChain.tsx) | [Shelf/ExportPriceChain.swift](../Obi/Shelf/ExportPriceChain.swift) | 导出清单的算价示例链，只开对外成本时收短
