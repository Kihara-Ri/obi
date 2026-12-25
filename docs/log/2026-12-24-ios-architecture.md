# iOS 账本、页面订阅与依赖边界

## 改动

1. 离线契约沿用服务器固定样本的 15 个接口、77 步操作。新增关闭重开、重复回执、队列顺序、重复撤回合并项及中断回滚测试。核对数据、审计和操作回执是否一同回滚。
2. 本机账本的 SQL 只在 ObiLocal/Storage 中执行。LocalStore 提供操作队列与审计查询，汇率缓存仍在事务提交后更新。未修改表结构、排序或合并冲突判断。
3. LedgerTables 按表发布变化，按需建立查询索引。同步和详情按原始 UTF-8 匹配，委托保留 Swift 字符串的规范等价和首行语义。库存缓存依赖副本、模块、设置和包裹，保留完整快照接口供其他读取和持久化使用。
4. 库存和录入共用 ObiCore 的介质、来源与数字参考判定。ObiShelf 只依赖 ObiCore。应用通过 ObiSync 取得离线副本结果，不直接依赖 ObiLocal。
5. Python 测试核对 Swift 依赖声明、界面导入及 SQLite 边界。新增 macOS CI 作业核对契约样本并串行运行 Swift 测试。

## 验证和风险

- Python 987 项、ObiKit 235 项、iPhone 18 Pro 模拟器上的应用测试 114 项通过。改造前并行运行时有一项撤销测试超过 8 秒，串行复测通过。未放宽产品或测试的撤销期限。
- 在隔离的源码快照和独立应用标识上验收，包含工作区已有的离线账本。后续并行的艺人页和组件改动不在该快照中。未触碰用户账本、真机或线上服务，未执行远端 CI。
- 本机索引随首次查询分配，副本内容或顺序变化后重建。等值判断和索引会产生开销，没有以单元测试代替大库性能测量。
- Xcode 提示 AccountSession.restore 同步等待较低优先级的读盘任务。该同步接口和等待逻辑与改造前相同。本轮未更改账户恢复时序。EntryCopyField 和 ObiIcon 的并发编译提示在基线中也存在。

## 过渡检查

无容器变化。未调整视图结构、动画、布局、文案或手势，没有新增动效触发条件。使用相同的预览样本在启动遮罩退出后核对库存页。两张基线截图和改造后截图均为 1206 × 2622，差异仅位于系统时钟。未逐页录制交互动效。

## 三端检查

- iOS 仅替换数据读取与缓存依赖，沿用现有展示规则。模拟器固定样本覆盖国内库存列表、计数、成本缺失提示、筛选和底栏。
- 网页无显示规则或接口变化，无需修改 App.tsx、ShelfPage.tsx、ShelfResults.tsx、DetailDrawer.tsx、ExportListForm.tsx、ManagePage.tsx、RecordForm.tsx、RecordCorrectionForm.tsx、PurchaseDrafts.tsx、ReservationOrderForm.tsx、ReserveFound.tsx、ReserveItemHead.tsx、SaleCostsForm.tsx、SaleDrawer.tsx、SaleForm.tsx、FlowSection.tsx、ListingForm.tsx、ShipForm.tsx、ShipmentCard.tsx、ShipmentEditForm.tsx、ConfirmForm.tsx。
- 安卓沿用网页，本轮无待下发的安卓改动，未打包 APK。
