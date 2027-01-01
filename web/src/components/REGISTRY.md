# 组件注册表

新建任何 UI 前先读这里。已有相似组件时，**扩展它的 props**，不要新建近似品。新组件先登记再写代码（ai-kit R4）。
`components/` 不 import `pages/` 与 `forms/`（`web/tests/layering.test.mjs` 机检）：要打开表单或挂页面的卡片放 `pages/`（`BulkBar` `SaleCard` `ShipmentCard` `PeekUnderlay`），表单复用的纯展示行放这里（`AlbumLine`）。
`ui/` 下的单元组件是通用件：不依赖业务类型，可以整个目录原样复制到其他项目（样式随目录，颜色只用 token）。

## 单元组件（`components/ui/<Name>/`，组件 + 样式 + 入口同目录）

| 组件 | 用途 | 关键 props | 键盘 / 语义 | 非颜色的状态区分 |
| --- | --- | --- | --- | --- |
| `Dropdown` | 自定义下拉选择（排序、筛选、表单选项） | `value` `options[{value,label,disabled?}]` `label` `onPick` `disabled?` | role=combobox + listbox；↑↓ Home End Enter Space Esc、字母跳转；读屏名称「label：当前值」；外部点击/触摸关闭；底部放不下自动向上展开 | 当前值填充；键盘导航中当前值加粗、高亮项填充 |
| `Combobox` | 可输入又可下拉的组合框，输入过滤、可填列表外的新值 | `value` `onChange` `options[{value,label,leading?}]` `listLabel` `leading?` `emptyHint?` | role=combobox + aria-activedescendant；↑↓ Enter Esc Tab；外部点击关闭 | 高亮项填充 |
| `Seg` | 分段控件（互斥选择），滑块动画 | `options[{value,label,ariaLabel?,title?,disabled?}]` `value` `onValue` `ariaLabel?` `disabled?` `persistKey?`（页面切换重挂后仍从上次位置滑过去） | role=group + 每段 aria-pressed；←→↑↓ Home End 移动焦点 | 选中段加粗 + 滑块 |
| `TabPanel` | 标签页内容区：切换时按方向滑入并淡入，首次不播 | `value` `order[]` `children` | role=tabpanel；与 `Seg` 配合 | 方向性滑入 |
| `OptionCards` | 带图标的互斥选项卡（图标上、文字下，选中强调描边 + 淡底），适合选项能画出来的设置 | `options[{value,label,icon}]` `value` `onValue` `ariaLabel` `columns?`(每行张数，默认一行) | role=radiogroup / radio；←→↑↓ 移动并选中 | 选中描边 |
| `SwipeRow` | 左滑露出操作的列表行（手机库存列表：上架 / 下架、记录售出）：拖过一半松手停在展开位，同时只展开一行 | `actions[{label,onClick,tone?,ariaLabel?}]` `disabled?`（选择模式） `as?`（div / article / li） `hint?` + `onHintShown?`（手势演示：稍后自动滑开 60% 再收回，减少动画偏好下不播） + 原生属性透传 | 只接管触摸，竖向滚动交给浏览器；点行外 / 点内容层收回，展开时内容层的点按不触发；收起时操作按钮 tabIndex=-1 | 内容层位移露出按钮；主操作主色实底 |
| `Switch` | 开关 | `on` `onToggle` `label?` `disabled?` | role=switch + aria-checked；命中区向外扩 | 旋钮位置 |
| `NavRow` | 导航列表行：图标 + 标题 + 右侧数值/控件 + 箭头，一行一件事，没有副标题 | `icon` `title` `value?` `trailing?` `href?`｜`onClick?` | 链接 / 按钮 / 静态三种形态 | 右侧数值与箭头 |
| `McpSettings/Activity` | 按连接或全局查看活动、核对待提交计划 | `connection?` | 沿用 Collapse | 设置 · 高级 |
| `Collapse` | 内容区平滑展开 / 收起（高度 + 淡入），收起时内容 inert 但保持挂载；加 `className="collapse-overflow"` 时展开动画结束后不再裁剪（里面有往外弹的下拉列表时用） | `open` `children` `id?` `className?` | 触发按钮自行设 aria-expanded / aria-controls | 展开动画 |
| `forms/record/ReleaseChoice` | 发行版候选的操作区。只有国会图书馆的品番候选可确认并保留输入的条码 | `candidate` `lookup` | 条码的明确确认与仅选发行版分开 | 随候选卡折叠 |
| `UnverifiedTag` | 「未核对」虚线小标记：副本还没绑定发行版（`releasePending`）。用在列表行信息尾、卡片标签、详情「发行资料」行 | `r` | 不可交互；标记关闭时 `aria-hidden` | 虚线框 + 文字（不靠颜色）；状态变化时宽度 0fr↔1fr 过渡收起 |
| `LikeHeart` | 专辑「我喜欢」爱心：空心 / 实心，点一下立即保存，只有图标 | `id` | 空心 vs 实心形状 + `aria-pressed` | 色变 + 轻微按压缩放 |
| `useCoverFly` | 抽屉里的大封面从页面上的来源封面飞入、整个抽屉关闭时飞回（`core/cover-fly`）；来源是库存卡片、售出中 / 交易记录 / 海外在途的专辑行（`.album-summary[data-id]`）或标了 `data-fly` 的元素（委托 / 想要条目 `item:条目 id`、查询页的库里已有） | `DetailDrawer`、`ReserveItemHead` | 飞行 480 ms 打开 / 340 ms 关闭；减少动态效果下不飞 |
| `CopyButton` | 一键复制：专辑详情的专辑名、唱片编号、条码旁的图标按钮，复制后图标变对勾并弹提示 | `text` `label` `variant`（图标、分组或主按钮） | 复制图标 → 对勾，`aria-label` | 图标变色 |
| `ShipmentStack` | 包裹内专辑（运输批次，以及售出中多张发给客户的包裹）：默认收起为叠放封面（≤5 张 + `+N`），点击展开为列表；批次抽屉里 `defaultOpen` 直接展开 | `records` `children`（展开后的列表） `defaultOpen?` | 叠放 vs 列表 + 箭头朝向，`aria-expanded` | 封面收成小缩略、箭头翻转 |
| `ShipmentCosts` | 包裹头部金额区：运费 / 打包 / 每张分摊并排成格，小标签 + 粗体主金额，日元附「≈¥」折合，窄时折合换行；每张取服务器逐张分摊，有尾差时取多数档并标「每张约」 | `s`（Shipment）；导出 `perCopyShare` | 每格 `role=group` 带完整读屏文字 | 新格与变化的金额淡入 |
| `Disclosure` | 折叠说明：把解释性文字收起来，主界面只留控件和数字 | `summary?`（默认「说明」） `children` | 原生 details，键盘/读屏开箱可用 | 前置箭头旋转 |
| `Splash` | 启动加载画面 + 进入主界面的转场：唱片转动 → 沿中线裂成上下两半 → 主界面从中心圆形扩散露出；极快就绪不显示，显示后至少停留 500ms | `ready` | role=status、aria-label「加载中」；`prefers-reduced-motion` 只淡出 | 唱片转动与退场形变 |
| `SearchField` | 搜索框：放大镜 + 清除按钮，Esc 清空 | `value` `onChange` `ariaLabel` `placeholder?` `inputMode?`（金额用 decimal / numeric） | 清除后焦点回到输入框 | 有内容时出现清除按钮 |
| `BarcodeScanner` / `ScanField` | 相机扫码层；`ScanField` 把扫码图标（可选「×」清空）嵌进输入框右端：全屏后置摄像头取景，识别到校验位正确的 EAN / UPC 条码即回调并关闭（portal 到 body） | `onDetect(code)` `onClose`；ScanField `onScan` `onClear` | 无权限 / 无 HTTPS / 无摄像头给一句原因并可返回；关闭即停相机 | 相机请求 1080p 并开连续对焦，点按取景重新对焦；识别器见 `core/barcode-detector`（原生优先，iPhone 用 zxing-wasm） |
| `useInPlaceFields` / `focusInPlace` | 手机抽屉就地输入（`ui/KeyboardFocus`，2026-12-07 取代 FocusInput 聚焦输入层）：键盘盖在抽屉上，正文补 `--kb` 余量；会被键盘盖住的框先由顶部透明代理框 `.kb-proxy` 在手势内接住键盘，正文平滑滚到键盘上方后交焦点；露着的框直接聚焦 | `useInPlaceFields(rootRef, media)`（Drawer 已接入）；`focusInPlace(el)` 给代码里的聚焦（如 ShopField 展开店名框） | 不接管只读 / 禁用与非文字类型；键盘收起时先平滑滚回余量内再撤余量 | 平滑滚动（ease-out 320ms），减少动画偏好下直接到位 |
| `Toast` | 全局消息：顶部毛玻璃胶囊（与底部导航同一浮层语言），左侧实心圆点 + ✓ / ! / × 标级别，到点淡出；可带一个操作按钮（如「撤销」，停留 8 秒，按钮底部细线随剩余时间退去）。灵动岛机型的主屏幕 App 里变成在安全区下方展开的宽黑色胶囊（`.island`：左侧圆点 + 动作及对象，右侧操作，拆分与判断见 `core/notice.ts`，D-077）；iOS 对照 `IslandNotice` | `kind('ok'｜'warn'｜'err')` `text` `action?` `onDone` | 错误 role=alert，其余 status；悬停/聚焦暂停；点击关闭；错误停留 6 秒，警告 3.5 秒，成功 2 秒 | 圆点颜色与符号按级别区分，另有文字 |
| `useFormFeedback` / `FormMessage` | 抽屉表单字段错误定位与固定底栏错误；不聚焦文字框 | `show` / `clear` / `onSubmitCapture` / `feedback`；`error` | 字段错误与底栏错误使用文字和 role=alert，字段关联 aria 描述 | 适用于需要滚动的表单；原生校验需配合 noValidate |
| `AutoTextarea` | 随内容长高的多行输入 | `value` `maxRows?` + textarea 原生属性 | 宽度变化时重算高度；支持 ref | — |

> **滑块类控件统一用 `useSlidingThumb`**（`ui/SlidingThumb`）：`Seg` 的滑块、库存页国内/海外的下划线共用它，时长与缓动统一取 tokens 的 `--slide-ms` / `--slide-ease`（底栏胶囊也用同一组）。新做带滑块的控件不要再自己测量位置。

> 浮层退出动画：`Dropdown` / `Combobox` 用 `ui/useLeaving`（open 变 false 后保留 120ms 播放 `menu-out` 再隐藏）；`BulkBar` 同理。

> `Switch` 目前还没有页面使用（页内的喜欢开关、巡游开关是各自的专用样式）。新增开关优先用它。

## 其他共用组件（`components/` 与 `forms/`）

| 组件 | 用途 | 备注 |
| --- | --- | --- |
| `PackagingIcon` / `PackagingLabel` / `PackagingPicker` | 包装类型示意图（按 `PACKAGING_PRESETS` 的 value，另有 other / 未填写）；`PackagingLabel` 详情里显示「图标 + 中文名 + 原术语小字」；`PackagingPicker` 是表单里的图标选项卡（`OptionCards` 三列），归不进预设的选「其他」（存为 Other，无结构、不生成 3D） | `kind` / `text` / `value` `onPick` `required?`（必选时隐藏「不清楚」） |
| `ModuleChooser` `ModulePresets` `ModuleTiles` `ModulePhone` `ModuleImpact` `ModuleIcon` | 设置 · 功能与首次设置：使用方式图标卡 → 功能图标开关（点按开关，联动依赖）+ 默认首页 → 迷你手机实时预览底栏与详情管理（新增「+」、收起虚线「−」）；完整变化清单收在「全部变化与说明」 | 预览数据来自 `core/modules` 的 `SURFACE_GROUPS`（含 `icon` 键），与导航及表单的模块判断同步维护；选中/开启用对勾与粗边区分，不只靠颜色 |
| `Details` | 带展开 / 收起高度动画的 `<details>`：用 Chevron 做箭头，替代所有裸 `<details>`；`Disclosure` 基于它 | `summary` `children` `className?` `open?`+`onOpenChange?` 或 `defaultOpen?` |
| `GallerySettings` | 展示页「展示设置」抽屉内容：每项一行（左标题、右 `Seg`）——顺序 / 封面大小 / 间距 / 滑动方向，「显示标题与艺术家」用 `Switch`；巡游速度不在这里；抽屉内容是快照，用本地 state 镜像并回写页面偏好 | `mode` `inGroup` `initial` `onChange` |
| `GalleryRoamingSwitch` `GalleryRoamingPacePicker` | 展示页巡游开关（播放 / 暂停图标按钮）与速度胶囊：胶囊显示倍率，点开就地浮出 5 档 `Seg`（选中即生效、浮层不关，点外面 / Esc 收起）；工具区与沉浸悬浮条共用 | `enabled` `onToggle` / `pace` `onPace` |
| `StageArrow` `StageControls` `stageKey` | 展示舞台的箭头图标、箭头 + 位置指示条、←→ 键处理（`GalleryStageControls.tsx`）；胶片 / 等距 / 中心布局共用 | `next?` / `index` `count` `start` `end` `step` |
| `measureGalleryGridLoop` | 网格布局（封面墙 / 桌面铺开）巡游无缝循环的周期测量：按 offsetTop 数列数与行距，返回副本份数、周期像素与单份可滚距离（`useGalleryRoaming.ts`）；新网格布局要循环时复用它 |
| `GalleryFilmNavigator` | 胶片下方导航：印样条（小封面一排，当前高亮并滚到中间，点击跳转）+ `StageControls` 胶囊；替代原滑杆 |
| `AlbumFlipCard` `AlbumBackCover` `GalleryFocusCaption` | 展示灯箱 2D 专辑卡：正面封面；黑胶在封套后垫一张唱片（`--vinyl-*` token，唱片中心贴封面当标签），`discOut` 时从右侧滑出约 1/3、卡片左移让两者居中，翻面时收回；轻点翻到封底：CD 是内页纸（书脊、曲目、条码区、入藏 / 珍藏印章），黑胶是纸板封套背面（无书脊，曲目按 SIDE A / B 分栏，`trackSides` 认不出面就单列）；未核对只印实物信息 +「曲目待核对」；卡片下方说明：艺人 · 年份；规格签 CD 三格（地区 / 包装 / 编号）、黑胶四格（地区 / 规格 / 包装 / 编号），空值「—」；编号格未核对时是唯一可点的「未核对 ›」（带这张去查询页，同详情页流程）；翻面提示 | `record` `flipped` `liked` `collectedAt?` `discOut?` `onFlip`；说明 `onVerify` | 整张卡是一个按钮（aria-pressed，封底内只用 span）；唱片装饰 aria-hidden | 翻面 3D 旋转；唱片滑出 / 收回与卡片平移走 `--slide-ms` `--slide-ease`；提示两句交叉淡入；「未核对 ›」悬停底色过渡；说明在缩放落定后淡入、关闭时淡出；减少动态效果时无过渡 |
| `useGalleryDragScroll` | 桌面鼠标拖动横向滚动容器（只写 scrollLeft、竖向手势让给页面、拖后吞掉误点 click）；胶片使用，新的横向轨道可复用 |
| `PageVeil` | 库存 ↔ 展示的转场幕布：Splash 转场版合上 → 预加载封面（`core/preload-covers`，上限 48 张、5 秒兜底）→ 打开。仅手机、非历史导航、非减少动态 | `covers: string[]` `onDone` |
| `PeekUnderlay`（`pages/`，要挂页面） | 子页左缘右划返回时垫在内容下面的上一级页面（更多 / 设置），由 `obi-peek` 事件开关，仅手势期间挂载，`inert` | 无（事件驱动） |
| `WhatsNew` | 更新后第一次打开的更新说明弹窗：原生 `<dialog>`，列出上次看过的版本之后的 CHANGELOG 条目（最多 4 版），关闭即记下当前版本；首次安装不弹 | 无（读 `state.service.version`） |
| `ReleaseCandidateCard` `ReleaseSummary` `OriginTag` | 发行版卡片（摘要与角标在同目录 `ReleaseSummary.tsx`）：封面（右下角 `OriginTag` 标来源：此版本 / 同专辑 / iTunes / 上传，样式 `.cover-origin` 与查询页专辑列表共用；封面按 `core/version-cover` 的顺序找）+ 名称 + 来源（艺人下一行小字）→ 关键信息网格 → 可展开的曲目与版本资料（按需取详情，不重复摘要字段）→ 调用方的操作区（render prop）。「查询」页（复制 / 入库）与专辑表单（选用此版本、已确认摘要）共用；头部封面点开放大用 `useArtExpand`（编辑页候选封面行同用）| 候选 `c` `children({info, load, busy})`；`fallbackArt?`；`ReleaseSummary` 另可 `title` `artist` `info` `source?` `url?` `origin?` |
| `LookupProgress` | 查询进度卡：转圈 + 「正在查询 N 个资料库」+ 进度条（后端一次返回，按时间渐近填到九成，不假装完成）+ 「查找：」后列出正在查的资料库官方图标（`sourceIcons.ts` 内联 48px，白底圆形，悬停 / 读屏给全名），右侧「取消」丢弃本次请求。「查询」页与专辑表单的发行版检索共用 | `sources` `retry?`（>0 时标题写「第 N 次重试…」并重播进度条） `onCancel` |
| `NeedChips` | 表单底栏「还差 N 项」：缺项胶囊（点一项由调用方跳到字段，见 `forms/focusNeed`），补一项缩小淡出、其余 FLIP 补位、数字换新，全齐整行 `Collapse` 收起；减少动态效果只留淡入淡出 | `items` `onPick` `id?` `title?`；配合主按钮 `.is-waiting` 灰态（`forms/form-feedback.css`） |
| `CopyField` `CopyFields` | 「这一张」的分组行：`CopyFields` 是带边框的一组；`CopyField` 一行左边项目名（+提示）、右边当前值（没填写「必选」橙字），点整行用 `Collapse` 展开选择器；没填的必选行默认展开、选定即收起；选填行默认收起、点开后保持展开（可连续选几下）；`inline` 时控件直接放在行右边（地区下拉、版本说明输入） | `label` `hint?` `value?` `empty?` `inline?` `labelFor?` `open?` `onOpenChange?`；`forms/record/CopyCard`、`ReleaseDetails`、`CopyEditionFields` 用 |
| `ReleaseDatePicker` `EditionPicker` `DiscStepper`（`ReleasePickers/`） | 发行资料里有固定格式的项用选择代替手打：日期 = 年 / 月 / 日三个下拉（月、日可「不详」，存 YYYY[-MM[-DD]]）；版本说明 = 常用标签多选（认 Discogs 英文写法）+ 一行补充，统一用「、」连接；碟数 = − n + 步进（1–20）。格式读写在 `core/release-fields` | `value` `onChange`；`ReleaseMetadataFields`、`forms/record/CopyCard` 用 |
| `CopyEditionFields` | 「这一张」里的侧标项：带侧标 / 无侧标 + 侧标描述；所有地区可选，`japan` 时提示「日本发行必选」，否则提示其他地区如有侧标可选 | `obi` `japan` `onChange`；默认值由 `core/record-requirements` 的 `copyObi` 算，不写副作用 |
| `PurchaseForm` | 管理页「编辑买入信息」：金额 / 币种 / 买入运费 / 优惠 / 日期 / 额外费用 / 渠道（实付算法在 `core/purchase`） | 复用 `MoneySection`、`ShopField`；管钱的编辑都放这里 |
| `ReservationForms` | 客户表单、已有条目的编辑表单（封面 + 专辑名、艺人、版本要求、价格与利润 `ReserveProfitRows`、备注）、交付时的定金说明 `DeliveryNote`，以及共用的提交钩子 `useReserveSubmit`（数据与匹配在 `core/reservations`） | 「想要」「委托」两页 `ReservationsPage`（`WantedList` / `ReservationCard`）用；委托表单在 `ReservationOrderForm`；添加专辑的「为 X 找」与匹配提示在 `forms/record/ReserveLink` |
| `ReservationOrderForm` | 委托表单：新委托（客户称呼 + 约定日期、备注 + `AlbumsField` 选专辑并逐张填定金）、编辑委托（逐张定金 `OrderDeposits`，旧版整次定金有金额时才显示），以及给已有委托添加专辑 `openAddAlbumsForm` | 预定页页头「新委托」、客户卡片「＋ 新委托」、委托标题行、「＋ 添加专辑」 |
| `ReserveSwitcher` | 委托页的客户切换：`ReserveChips`（全部 + 每位客户，带未交付张数，手机吸在页头下）与「全部」里的 `ReserveSummaryCard`（进度、封面、金额）；两位以上客户才出现 | `ReservationsPage` |
| `ListingCopyEntry` `openListingCopyPage`（`forms/detail/ListingCopyPage`） | 专辑详情的「上架文案」入口行与二级页，逐项阅读、分别复制标题和正文、底栏复制全文 | `DetailDrawer` |
| `ReserveMoney` | 三格金额：应收 / 定金已收 / 毛利 · 利润率，加尾款与未算张数的一行（计算在 `core/reserve-profit`） | `ReservationsPage` 总览卡、`ReserveSummaryCard`、`ReservationCard` |
| `ReserveProfitRows` | 条目表单里的价格 / 定金 / 尾款与买入成本 / 预估运费、包装费 / 毛利润两组行 | `ReservationForms`（`ItemForm`） |
| `WantedList` | 「想要」页（`#wanted`，与 `#reserve` 委托页分开入口）：自己想找的专辑逐条（封面、「找到了」），已入手的收进「已入手 N 张」（`Collapse`）；添加、编辑复用 `openAddAlbumsForm` / `openItemForm`（`mineOwner` 包成一位客户一次委托） | `ReservationsPage` 的 `mine` |
| `ReserveTag` | 库存里委托专辑的标签：「已预定 · 客户」＋「定金已结 / 未结」（`reservedBy` 的 `Hold`），`kind` 为 badge（卡片、列表行）或 pill（专辑详情） | `Cards`（`AlbumCard`）、`DetailDrawer` |
| `ReserveGroups` | `ArtistGroups`：按艺人自动整理（`core/reservations` 的 `byArtist`），列表不止一张时每位艺人组前标头、没写艺人的归「未写艺人」（`Collapse` 展开 / 收起），`row(item, grouped)` 渲染各行 | `ReservationCard`、`WantedList`、`ReserveAlbums`、`ReserveDeposit` |
| `ReserveSections` | 一次委托的清单按状态分段：待找展开，已找到 / 已交付收成一行（张数、一句话、封面叠），段内用 `ArtistGroups`（分段口径 `core/reserve-sections`） | `items` `rec` `profit` `row`；`ReservationCard` 用 | 收起行 `aria-expanded`、箭头旋转 | 2026-12-31 |
| `ReserveDeposit` | 逐张定金：行内 `DepositInput`（`AmountInput`，留空＝未定）、`DepositBadges`（张数 / ¥合计 / N 未定徽标）、编辑委托的 `OrderDeposits`（交付过且没有逐张定金的不给框、不算未定） | `ReserveAlbums`、`ReservationOrderForm` |
| `ExportListForm` `ExportPrices` `ExportPriceChain` | 导出清单抽屉 `openExportList(app, person?)`（2026-12-26 分组：「清单上显示」三个开关 →「定价」：`ExportPriceChain` 算价示例链 + 人工费一行 + 利润一行 → 调整个别价格 → 页脚说明；金额用 `AmountInput compactUnit` 小单位钮）：不给客户是库存清单（国内现货 / 在途 / 海外张数），给了是这位客户的委托清单（另预览合计、已付定金、还需支付）；「显示售价」开关下收起 / 展开「每张利润」，「人工费」一行（成本 × 比例 % + 固定元，售价或成本任一打开时出现）与算法说明，「显示成本」开关，「页脚说明」输入框（随改随存，印在每页底部），库存清单另有「附实物照片」开关（照片由 `core/list-photos` 读入并缩成小图）；`ExportPrices` 是可展开的「调整个别价格」卡片（标题行写手动张数与徽标；每张自己的成本 · 对外 · 自动价，右侧价格框留空用自动价，手动的描边并给「恢复自动」）；利润与人工费随改随存，导出时把改过的批量存为 `record.askPrice`；点「导出 PDF」在页面里生成（定价与内容 `core/price-list`，画页 `core/list-canvas`，颜色、封面与标题折行 `core/list-ink`，段头 / 包装图标 `forms/list-icons`（把应用里的图标渲染成图片交给画页），照片条 `core/list-photos`，装订 `core/pdf-pages`），手机走系统分享面板（生成太久、点按过期时 iOS 拒绝分享，按钮换成「分享 PDF」再点一次） | 库存页页头「导出清单」、委托卡片底部「导出」 | 利润行、人工费行、说明与价格列表用 `Collapse` / `Details` 平滑收起 / 展开；生成中按钮文字换成「正在保存价格…」「正在生成第 n 页…」 |
| `LabelSheetForm` | 运输批次标签抽屉 `openLabelSheet(app, shipmentId)`：一句纸张说明（A4 不干胶 3 × 8 格、几张几页、打印选实际大小），下面一张一行「编号 + 艺人 — 专辑」；「生成 PDF」在页面里画（`core/label-sheet`，装订 `core/pdf-pages`），手机走系统分享面板，点按过期时按钮换成「分享 PDF」再点一次 | 在途包裹卡片（有批次号的）「标签」 | 无容器变化（抽屉内容一次给全，生成中只换按钮文字） |
| `ReserveStatus` | 预定条目行尾的图标状态（样式在同名 `ReserveStatus.css`）：`FoundToggle`（待找空心圆圈 ⇄ 找到 / 入手绿圈打勾的一个按钮，点下先乐观切换再等服务端；只给待找和点圆圈记的、还没入库关联的，见 `ReserveFound` 的 `markFound` / `unmarkFound`；用户点过才播弹出、光圈、画勾 / 褪色动画）、`StateMark`（其余只读状态的灰底小标签：已找到 / 已入手、在途、已交付，和能点的圆圈分开） | `ReservationCard`、`WantedList` |
| `ReserveFound` | `markFound`：行尾空心圆圈，直接记为找到 / 入手（不关联副本，提示可撤销）。`openFound`：条目详情里「扫码入库」时，库里有可关联的副本（`core/reservations` 的 `stockMatches`：上次取消关联的、同名、同艺人，在库 / 在途、未上架、未关联）就先列出点选关联，否则直接打开添加专辑 | `ReservationCard`、`WantedList` |
| `ReserveItemHead` | 预定条目表单头部：一张专辑只出现一次；待找时显示要找的专辑（`ReserveCover`），已找到 / 已交付时换成关联的库存副本（`Cover`、版本标签、成本），状态 / 到手扫码用 `reserve-badge` 小标签；专辑名、艺人旁有 `CopyButton`，下面一整行「艺人 专辑名 CD」一键复制（`ReserveCopyQuery`：右侧黄色圆钮只有图标，复制成功整块点亮——边框发光、一道光扫过、黄圆钮退去、绿色对勾一笔画出，1.6 秒后熄灭，读屏播报「已复制」）；已找到时封面绿圈画在内侧（`::after` inset）；大封面经 `useCoverFly` 从委托 / 想要列表那一行飞入、关闭时飞回 | `ReservationForms`（`ItemForm`） |
| `ReserveAlbums` | `AlbumsField`：已选专辑列表（`withDeposit` 时每张带定金框）+ 专辑搜索 + 虚线「手动填写」钮（笔图标），移除用 × 圆钮，标题旁 `DepositBadges` 徽标，增删走 `Collapse`（挂载下一帧展开、移除先收起再卸载） | `ReservationOrderForm` 两个表单 |
| `ReserveArtistWorks` | 按艺人挑作品：艺人头（`ArtistAvatar`，前 4 张专辑封面）、分类胶囊（默认专辑）、作品列表（默认 `ReserveHit`；给 `list` 时由调用方渲染该分类的作品），逐页读 `/api/catalog/artist-works`，限流自动重试 | `ReserveAlbumSearch`、`LookupText` |
| `LookupText` | 查询页的文字搜索（`searchText`：专辑 + 艺人一起查，只有两边都失败才算失败；艺人名完全一致按 `openArtistFirst` 直接进 `ReserveArtistWorks`，作品用 `AlbumResults` 展开：先是 `ReserveAlbumDetail` 专辑简介，再「看版本、以此入库」；`TabPanel` 切换「其他结果」，部分失败给「重试」） | `LookupPage` |
| `ReserveArtRow` | 委托与想要的专辑行，复用库存 `useArtExpand` 在原位展开封面，文字与操作移到下方，再点还原 | 委托、想要、条目编辑、已选专辑、每张定金 |
| `ReserveAlbumSearch` | 预定的专辑搜索（`/api/catalog/search` + `/api/catalog/artists`，艺人名完全一致直接进 `ReserveArtistWorks`，只到专辑不选版本；还没搜时是「艺人 › 专辑 › 到手扫码」图标引导，有结果后 `Collapse` 收起）与 `ReserveCover`（共用库存 `Cover` 和封面按钮。关联副本优先，条目图和 CAA 依次回退。无图用首字占位，搜索结果点开灯箱，条目由 ReserveArtRow 就地展开。文字编辑、右侧勾选各自独立） | `ReserveAlbums`；`ReserveCover` 也给预定卡片、条目表单用 |
| `ReserveHit` | 找专辑结果的一行：封面点开灯箱（`.cover-zoom`，列表带 `.cover-zoom-group`）、中间文字展开 `ReserveAlbumDetail`（`Collapse`）、右侧圆钮选中 / 取消 | `ReserveAlbumSearch`、`ReserveArtistWorks` |
| `ReserveAlbumDetail` | 一张专辑的就地详情：事实行、评分与风格标签（`core/genres` 译中文）、维基百科简介（四行可展开）、代表版本曲目（`Tracklist`）、来源链接（不显示版本），曲目出错可重试；样式在同名 `.css` | `ReserveHit` |
| `RecordCorrectionForm` | 管理页「更正标题和版号」：只更正选中的副本 | 复用 `Drawer`、`FocusField`、`FormMessage`；以打开时的副本版本保存 |
| `ListingForm` | 详情、左滑和批量上架共用，管理页用同一表单编辑平台和链接。平台是渠道标签（`.shop-chips .chip` + `ShopMark`，「＋」自定义）；标记上架不显示链接 | 复用 `Field`、`AlbumLine`、`ShopMark`、抽屉输入层与表单反馈 |
| `PhotoDownload` | 专辑详情「实物照片」下载图标。有实物照片就显示，不看副本状态和交易模块。手机把原图交给系统分享面板，桌面经普通照片接口下载 ZIP | `id` `count` `revision` `artist` `title`。手机预取照片（经 core/photo-blobs，与详情页缩略图 StripPhoto 共用一份下载），分享在点击时同步调用。加载中禁用，图标有 aria-label |
| `Chevron` | 全站唯一箭头（down / right，open 旋转） | 同一 SVG、14px、同一过渡；禁止再用 › ▾ ▸ 字符或另画箭头；折叠用 `Collapse` |
| `ui/Drawer` | 抽屉 / 手机底部 sheet：遮罩、焦点圈、Esc、下拉收起、脏表单确认 | 存量文件（见 `.ai-kit/legacy.txt`），动到时拆分 |
| `ui/Lightbox` | 照片与封面灯箱，`useLightboxRail` 负责跟手翻页与归位 | 只关最上层，封面按钮可键盘打开 |
| `ui/lightboxSource` | 灯箱的打开来源：点在 `.photo-thumb img` / `.photo-strip a` / `.cover-zoom` 上时给出同组图片列表（封面按 `.cover-zoom-group` 分组，`data-full` 为大图） | `Lightbox` 的全局点击 |
| `ui/LightboxSlide` | 灯箱里的封面先用缩略图，再原位换成解码好的大图，失败保留缩略图。实物照片整张读完才显示（读取中转圈），出错或 12 秒未读完换地址重读一次 | `src` `index` `offset`；重读地址见 `ui/photoSave.ts` 的 `retrySrc` |
| `ui/LightboxBar` | 灯箱顶栏：左「关闭」、中「第几张 / 共几张」、右「保存」（手机走系统分享面板，电脑下载）；固定深色玻璃，不随主题 | `src` `index` `count` `onClose`；保存逻辑与预取在 `ui/photoSave.ts` |
| `ui/PhotoLongPress` | 实物照片长按保存面板：关掉系统长按菜单，按住约半秒弹出「保存到相册 / 取消」，缩略图与灯箱大图通用；App 里挂一次 | 无 props（全局监听 `.photo-strip a img` `.photo-thumb img` `.lb-slide img`）；长按后吞掉松手的 click |
| `NavIcon` | 手机底栏的统一线条图标（展示 / 库存 / 在途 / 售出中 / 更多），24 栅格、currentColor | `name` | 未知名称回退为「更多」点点 | — |
| `EngineMount` | 挂载已安装 Album Engine 插件里的视图（3D 查看器、校准、编辑器） | `kind` `props` `onUnavailable?` | 未安装时不渲染；失败显示 role=alert 提示 | — |
| `AlbumEngineSettings` | 设置「高级」里安装 / 卸载 Album Engine 插件 | 无（读 `useApp().albumEngine`） | 状态 role=status；错误 role=alert | 状态文字 |
| `McpSettings` | 设置「高级 · 扩展」里的「MCP 服务」行（D-052、D-058）：概况（连接数、最近活动、可用标签）；展开后是连接方式（`Seg` 切 Claude Code 命令 / 其他客户端地址，可复制；已有连接时默认收起）、`McpConnectionList`（在用的按客户端归组 `McpGroup`，闲置的收进一行、可多选撤销）。`McpMark` 是客户端标志（iOS、Claude、ChatGPT 用各自图标，只认服务端核对过的来源）。`McpConnection` 每项标记 + 来源 + 权限标签，点开先是操作（改权限、补齐、换令牌、两步撤销），再是活动、`McpScopes`（可写 / 只读各一行，默认收起）、时间与回调来源、签发手工令牌（原地表单，令牌只显示一次）；本机站点不显示 | 无（`useMcp` 读取 `/api/clients` 的连接与权限目录） | 连接头 `aria-expanded`；列表标题 aria-live；错误 role=alert；撤销第二下才执行 | 行增删、详情、表单、令牌框都走 `Collapse`；撤销先收起再换数据；箭头旋转 |
| `DiscogsSettings` | 设置「高级 · 资料来源」里的 Discogs 行：副标题写令牌末四位与用户名、状态标签开启 / 未开启；点开是令牌表单（核对并开启 / 更换、移除） | 无（读写 `/api/settings/discogs`） | 基于 `SettingsRow`，区域名「Discogs 检索」；展开内状态 role=status；错误 role=alert；输入框 type=password；移除第二下才执行 | 移除按钮文字变「确认移除」；展开走 `Collapse` |
| `SettingsGroup` / `SettingsRow`（`components/SettingsList`，附图标 `SI`） | 设置页分组列表：组 = 小标题 + 圆角容器 + 组下说明；行 = 彩色图标块 + 标题 / 副标题 + 右侧状态标签或数值 + 箭头；可为链接、按钮、文件选择，或带 children 点开原地展开 | 组 `label` `note?`；行 `icon` `tone` `title` `sub?` `value?` `pill?` `danger?` `href?` `external?` `onClick?` `file?` `region?` `children?` | 组是带名 section，标题 h3；可展开行是按钮带 `aria-expanded` / `aria-controls`；`region` 给整行一个区域名 | 展开走 `Collapse`、箭头旋转；按下只改背景；危险行标题红色 |
| `AppUpdateSection` | 设置「高级」里的「应用更新」（只在安卓壳里显示）：当前版本、自动更新进度、「检查更新」、Android 12+ 的「允许自动安装」 | 无（读 `window.ObiAndroid` 桥） | 状态行 role=status；检查中按钮 disabled + aria-busy | 状态文字 |
| `ImmersiveDiag` | 收藏展示沉浸模式的界面内诊断（只在安卓壳里、某一步没成功时出现）：逐步 ✓/✗ 列出安装包是否支持、调用是否成功、原生是否收到、系统栏是否真的隐藏，并附安装包 / 网页版本与机型；判断逻辑在 `core/android-immersive.ts` | `probe`（`useImmersive` 返回） | role=alert；「知道了」关闭本次 | ✓/✗ 符号 + 失败行加粗 |
| `FeedbackSection` | 设置「高级」里的「反馈问题」：打开 GitHub 新建 issue，正文预填版本、运行方式与 UA，不附带业务数据 | 无（读 `useApp().state.service.version`） | 两个外链 `target=_blank`，文字带 ↗ | 文字 |
| `ShopField` | 购买渠道字段：品牌行两排横滑 + 连锁品牌的分店面板（文件夹标签），可加新店铺 / 新分店；历史店铺归并见 `core/shop-groups` | 子件 `ShopBranchPanel`、`ShopLines`、`ShopNameInput`、`useShopBrands`；样式 `ShopField.css`。同文件导出 `ShopMark`（品牌图标，无图标时首字底块；「私人」渠道画 `PersonIco`，判断用 `core/channels`） |
| `ShowcaseSwitch` | 手机顶栏的「库存｜展示」切换（仅以管理为主的用户显示） | `current` | 基于 `Seg` | 选中段 |
| `ThemeToggle` | 浅色 / 深色 / 跟随系统 | 基于 `Seg` |
| `BulkBar`（`pages/`，要打开表单） | 库存页底部悬浮的批量操作条；清空选择时先播放退出动画再卸载 | `page` `ids` `isTrash` | role=toolbar | 已选数量 |
| `useActionFlip`（`pages/`） | 一排操作按钮增减、改字时的过渡：留下的滑到新位置和宽度，新的淡入 | `(root, layout)`，按钮带 `data-act` | 减少动态效果时直接切换 | — |
| `openShipmentDrawer`（`pages/ShipmentDrawer`，要挂卡片） | 运输批次抽屉（复用 `ShipmentCard`，可签收 / 回滚），从流转记录点开 | `id` `backLabel?` `focusCopyId?` | 返回钮写明回到哪里；当前副本有文字标记 | 抽屉下钻完成后平滑定位，颜色高亮退为描边 |
| `HistoryTimeline`（`components/HistoryTimeline`） | 顶部显示买入到售出或持有天数，等待虚线按已等天数与完成实线等比显示，跨日平滑伸缩，每组一张卡片，新的在上；只展示，步骤由 `core/copy-history` 推出 | `groups` `purchase` `showUndone` `onOpen` | 当前一步 `aria-current="step"`；能点开的步骤是按钮 | 撤销的步骤走 `Collapse`，其余变化走 `useAmountTransition` |
| `HistoryEntry` / `openHistoryPage`（`forms/detail/HistoryPage`） | 专辑详情的「流转记录」入口行（右侧写最近一步）与二级页 | `r` / `id` | 基于 `NavRow`，`aria-label` 带最近一步 | 文字变化淡入 |
| `RollbackBlocked` / `rollbackStuck` / `rollbackTitle`（`forms/RollbackBlockers`） | 「回滚签收」被挡时的弹窗正文（方案 A 精简列表）：灰字「这批 N 张里有 M 张不在国内库存」、卡住的专辑逐行（小封面 + 专辑名 / 艺人 + 状态标签 + 箭头，最多 5 行，再多写「等 N 张」）、按状态的解决提示；标题换成「还不能回滚签收」，底部只有「知道了」。售出中的行打开售出单，其余打开专辑详情，都带「返回回滚签收」 | `shipmentId` `stuck` / `(app, shipmentId)` | 基于 `NavRow`；`aria-label` 带专辑名、状态和去向；列表是 `role=group` | 状态标签写文字（售出中 / 回收站…），回收站虚线框；行逐个淡入上移 |
| `openSaleDrawer` / `shippingSaleOf`（`pages/SaleDrawer`，要挂卡片） | 单独打开一笔售出单的抽屉，复用 `SaleCard`（修改费用 / 确认收货 / ⋯ 退款退货、撤销售出）；`shippingSaleOf` 找专辑当前挂着的售出中交易 | `(app, id, back)` / `(app, recordId)` | 抽屉自带返回按钮；卡片里的专辑和艺人带「返回售出单」 | 沿用 `SaleCard` 的天数徽标与按钮 |
| `PurchaseDrafts`（`pages/PurchaseDrafts`，要开表单） | 库存页「待确认买入」：Agent 经 MCP `draft_purchase` 记下的草稿（`core/purchase-drafts`）。每行专辑、艺人、标价 · 店铺 · 品相 · 来源，「商品页」「丢弃」（点两下）「核对入账」（`openRecordForm` 带 `draft`：表单顶部 `DraftBanner`，按条码 / 唱片编号自动查发行版，保存时同一事务清掉草稿） | 无（读 `state.settings`） | 区域 aria-label「待确认买入」；「丢弃」失焦即撤销待确认 | 整卡 `Collapse`；行出现展开、消失先收起 320ms；「确认丢弃」红字 |
| `ShelfListedSeg`（`pages/`） | 库存页上架筛选「全部｜已上架 N｜未上架 N」，计数与列表同口径（地区 + 介质 + 搜索）；0 张的段变灰 | `records` `query` `value` `onValue` | 基于 `Seg`；段名「已上架 N 张」 | 数字变化淡入 |
| `ShelfResults`（`pages/`） | 库存结果按买入月份或艺人分组，按录入或上架顺序逐张排列 | `records` `sort` `renderCard` |
| `Cover` `Thumb` `PriceCell` | 封面、缩略图、价格格 | 卡片 / 详情 / 销售行共用 |
| `PageHead` `Ledger` | 页头与侧栏账本 | |
| `Sidebar` `MobileNav`（`AppNav`） | 桌面侧栏与手机底栏；`navCounts` 算两处共用的各页数量 | 仅供 `App` 外壳使用；入口按模块开关过滤 |
| `SaleProgressRows` / `newSaleProgress`（`forms/`） | 发货状态、已收定金、尾款日、归属客户的输入行，记录售出和「定金与发货」共用；`newSaleProgress` 在选「已发货」时把售出日记为发货日 | `value` `onValue` `day` `people` `fixed?` `cny?` `showShipped?` | 基于 `Seg` `MoneyRow` `DateChipsRow` | 行增减走 `Collapse` |
| `ShipMates` / `defaultMates`（`forms/`） | 合并发货的勾选列表：同一位客户其余待发的交易，发货表单和委托交付共用 | `sales` `chosen` `onToggle` | 原生复选框；还差尾款写文字 | — |
| `openSaleTermsForm` `openBalanceForm` `openShipForm`（`forms/SaleProgressForm`） | 定金与发货、收到尾款、发货三个抽屉表单 | `(app, sale)` | 底栏取消 + 主按钮 | 主按钮文案随勾选笔数变化 |
| `DetailSection`（`forms/detail/`） | 二级查看页（管理、发行资料）的分组卡片：图标 + 标题，右上角可带「编辑」 | `icon` `title` `edit?` | 编辑按钮的读屏名写全称 | — |
| `PurchaseSection`（`forms/detail/`） | 管理页的买入卡片：折合成本大字、实付与额外费用、日期 / 渠道 / 汇率一行 | `r` | 基于 `DetailSection` `Rows` | — |
| `forms/fields.tsx` | `Field` `TextareaField` `DateChipsRow` | 表单字段构造 |
| `forms/record/*` | 专辑表单的拆分模块：`useReleaseLookup` / `pickRelease`（发行版检索、校验、确认、手动录入）、`releaseCover`（选版后封面匹配：此版本 CAA 正面图优先，其次 iTunes 精确）、`useCoverSearch`、`useRecordHints`、`useCostPreview`；区块 `ReleaseLookupSection`（状态来自 `core/release-flow`）`RegionGroup`（候选列表 `CandidateList`：只差地区的一组合成组卡，展开「按同一版保存」或选具体地区；重复条目已由 `core/release-merge` 合并并标「已合并 N 条」）`CopyCard`（「这一张」逐项确认）`PhotoEntry`（实物照片一行横向滚动，右侧固定「添加」方块）`ReleaseDetails`（`RecordCredits` 专辑名 / 艺人行、`ReleaseFix` 版本卡「更正资料」面板、`PackageReview` 包装与黑胶规格行）`CoverPanel`（版本卡封面区：状态、候选图三列点选、上传 / 网址 / 先不要；点卡片上的封面展开，「更正资料」在标题右侧）`SourceRows`（有资料库没连上时逐个列出、单库重试）`useLookupResults`（单库重试与「返回 N 个结果」）`MoneySection`；`useOffline`；`buildPayload` | 仅供 `RecordForm` 组合，行为与拆分前一致；检索逻辑只改 `useReleaseLookup`，不在区块组件里写请求 |
| `forms/SalePrices.tsx` | `SalePrices` `priceTotal` `roundPrices` | 合单逐张成交价行（专辑 + 金额框），记录售出与修改销售费用共用；共享费用不在这里 |
| `forms/SaleAmountRow.tsx` | `SaleAmountRow` | 记录售出的金额行：合单显示成交合计，单张填成交价；有按定金成交的专辑时币种固定人民币 |
| `forms/PaidPrice.tsx` | `PaidPrice` | 委托交付里按定金成交的金额，写「定金已结」，点一下换成输入框（`Collapse`）；没定金的直接显示输入框 |
| `forms/shipShared.tsx` | `ShipMoneyRows` `ShipCostLine` `shipCny` `roundFor` 及运输方式、运费折算文案 | 打包运输、编辑包裹共用的行式费用组（运输方式、发货日期、运费、打包费、关税）；三项各选 円｜元 |
| `forms/shared.ts` | `useFormSubmit` `useRate` `bulkAction` | 提交流程统一入口；元数据确认结果已合并时用 `refresh:false` 跳过财务刷新 |

## 约定

- 新单元组件：`components/ui/<Name>/<Name>.tsx` + `<Name>.css` + `index.ts`，并在 `components/ui/index.ts` 导出；`main.tsx` 已在页面样式之前 `import './components/ui'`，保证基础样式先于页面里的覆盖规则。
- 组件文件头部写用途、关键行为与键盘约定；样式只用 token（`var(--…)`）。
- 上下文里的尺寸 / 外观覆盖（如 `.gallery-setting .seg button`）留在使用处所属的页面样式里，组件自己的 CSS 只放通用外观。
- 动效：时长与缓动用 `tokens.css` 的 `--dur-fast/--dur/--dur-slow`、`--ease-out`（进场减速）、`--ease-soft`（状态过渡）；滑块仍用 `--slide-ms/--slide-ease`。`prefers-reduced-motion` 下 `base.css` 全局关闭动画与过渡。按钮没有全局按下位移（见 AGENTS.md）。

- `ListingCopy`：文案卡片，空态（就地生成 / 手动编写）、阅读（长文限高渐隐，就地展开，sticky 收起条）、编辑（输入框就地编辑；完成/保存在表单底栏）；复用 AutoTextarea。
- `ListingPhotos`：本副本自适应缩略图（加载骨架/失败态）、右下角图标复制单张；复用 PhotoDownload 保存全部，不混入资料库封面。
- `ListingOptions`（forms）：默认折叠的风格、本次补充与生成选项；复用 ListingPreferences。
- `ArtistProfile`：艺人抽屉主体（纯展示）。手机单列；桌面抽屉加宽成两栏，左边侧栏，右边作品目录。用 `core/work-ownership.ts` 算出每部作品的收藏状态和未关联副本，管理「选作品」模式。
- `ArtistAvatar`（`ArtistAvatar/`）：艺人头像，用给的专辑封面拼（4 张以上拼 2×2，否则第一张，都读不到显示首字）；读不出的封面剔除，图读到后淡入；尺寸与圆角由调用方 className 定。用于 `ArtistHero`、`ReserveArtistWorks`。
- `ArtistHero`（`ArtistHero/`）：艺人页头部。头像用收藏封面拼成（`ArtistAvatar`）；下面是名字和一行摘要、收藏数字（持有 / 售出中 / 曾收藏，为 0 时变灰）、音乐类型标签；别名点「别名 N」展开。右上「⋯」展开 `source` 插槽；同目录的 `ArtistSource` 是来源与资料管理面板。
- `ArtistCatalog`（`ArtistCatalog/`）：作品目录。「全部 / 已收藏 N / 待确认 N」筛选（复用 Seg）、胶囊分类、读取与发行版核对进度、「选作品」提示条；手机是列表行，桌面是封面网格，点开的作品占满一行。同目录：`ArtistWorkItem`（一行作品，选作品模式下点行即关联）、`WorkBadge`（已收藏 / 曾收藏 / 待确认标记，形状 + 图标 + 文字区分）、`WorkDetail`（点开后的待确认确认框、我的副本及对应方式、关联其他副本）、`WorkCover`（按需加载封面的闸门）、`CopyList`（副本列表，增删时行高平滑展开 / 收起，艺人页各副本列表共用）。艺人抽屉的发行版核对循环在 `hooks/useReleaseCheck.ts`；区块收起时保留原内容用 `hooks/useLatched.ts`。
- `ArtistResolution`：艺人候选确认，包括查找中、候选列表、同名提示、搜索名称；确认区送进抽屉底栏。另有未找到和无法连接两种状态。

## iOS 原生录入

| 组件 | 用途 | 非颜色的状态区分 |
| --- | --- | --- |
| `PurchaseDayPicker` | 添加专辑与编辑买入信息共用，点选任意日即收起，翻月不提交 | 系统单选日历浮层 |
| `AddRecordView` / `RecordLookupSection` / `EntryLookupField` / `EntryCandidates` | 新增专辑、条码或编号检索、手动录入与候选选择 | 原生分段、状态图形、候选展开箭头 |
| `EntryCopySection` / `EntryCopyField` / `EntryPackaging` / `EntryVinylFields` / `EntryEditionPicker` | 实物确认、包装与黑胶选项、版本说明 | 缺项自动展开，已选值和对勾 |
| `EntryPurchaseSection` / `EntryAmountRow` / `EntryRemarks` / `EntryCoverPanel` / `EntryPhotoSection` | 采购、备注、封面与实物照片 | 表单标签、进度和失败提示；复用原生 `ArtworkView`、`PhotoStrip` |
| `InventoryEntryRow` | 共享同一行身份的待同步与正式副本 | 待同步文字、需处理入口与正式副本详情入口 |

- `forms/ExchangeInput.tsx`：所有金额使用 fields.tsx 的 AmountInput、MoneyRow 与 CurrencySeg（复用 Seg）。固定记账币种通过 useExchange 在行内折算，禁止另做下拉或弹窗。iOS 对应 CurrencySeg 与 ExchangeAmount。
