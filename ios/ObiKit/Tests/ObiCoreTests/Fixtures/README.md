# iOS 增量同步契约样例

在仓库根目录运行下面的命令。生成的 `sync-sequence.json` 随同步契约更新，由脚本维护。

```sh
python3 tools/ios_contract_fixtures.py
python3 tools/ios_contract_fixtures.py --check
```

JSON 顶层包含 `generator`（脚本路径）和按请求顺序排列的 `steps`。每一步有 `name`、未经字段裁剪的同步响应 `changes`，以及由 `/api/state` 的响应正文取出的 `expected.records`、`expected.sales`、`expected.shipments`。

测试从空账本开始，按顺序应用 `changes` 并逐步比较三张表的行值和行序。序列包含首次全量、改备注、新增、移入回收站、售出、打包运输、仅设置变化、纯重排和备份恢复的删除。仅设置变化时 `cursor` 与上一步相同，仍需应用响应。恢复步会从三张表各移除一行。

脚本在临时目录灌入固定样本，用公开的备份恢复操作保留三张完整样本表及用于派生上架顺序的历史，再按剧本执行写入。每次真实同步响应都保留服务器返回的设置、审计和运行信息。

响应生成后没有替换字段。生成时固定 UUID 来源、账本与汇率时钟、同步时钟及 `service.version`（`dev`），因此 `id`、`createdAt`、审计与报价时间、`epoch`、`cursor` 可以逐字节重现。iOS 测试应把 ID 和游标视作不透明值，按原字符串比较和传递。金额字符串和 `null` 均来自服务器。
