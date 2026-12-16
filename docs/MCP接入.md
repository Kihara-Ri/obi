# MCP 接入：让 Agent 直接调用 Obi

> 决策见 D-051、D-058、D-059。OAuth 入口在 `server/oauth_api.py`，工具表在 `server/mcp_tools.py`。

服务器版在 `POST /mcp` 提供 Streamable HTTP MCP。支持 OAuth 的客户端发起申请后，由 Obi 所有者在网页审批。脚本可用手工令牌直接调用 HTTP，两边复用同一套业务处理。

## 连接

1. 展开「设置 → 高级 → MCP 服务」：选「Claude Code」复制现成的 `claude mcp add` 命令，或选「其他客户端」复制地址 `https://your.domain/mcp`，在客户端添加远程 HTTP 连接。
2. 由客户端申请要调用的权限，例如国内盘点只需 `inventory:read`。常用组合：盘点 `inventory:read collection:list`、采购 `insight:read collection:read`、上架卖货 `listing:read trading:write`、校对资料 `record:correct`；审批页会标出申请涵盖哪些场景、哪些权限可写。只请求连接的客户端先取得 `mcp:connect`，随后可根据工具的 `insufficient_scope` 提示提出新增权限。
3. 在客户端打开的 Obi 页面登录，核对注册编号、登记回调地址和每项权限的影响。客户端名称和用途为自报。可拒绝、仅本次（15 分钟且无法续期）或允许至撤销（客户端须支持保存及轮换续期凭据）。
4. 使用同一客户端连接及其已有授权开启新对话，可继续使用有效权限。重新注册、新增权限或失去客户端凭据时重新审批。在 Obi 设置的「已连接」列表里点开一个连接，可看权限、最近活动，随时撤销授权。

OAuth 使用授权码、S256 PKCE、`resource=https://your.domain/mcp` 与回调 `iss`。当前提供标准动态注册（DCR），支持公用客户端或客户端密钥认证，注册的 HTTPS 回调须匹配，原生客户端支持 HTTP 回环回调。仅支持客户端元数据文档（CIMD）的客户端需使用兼容方式。连接复用取决于客户端是否保存注册与续期凭据。Codex CLI 已在本机样本环境验证钥匙串存储、跨对话复用与续期。Dot 的连接复用仍待验证。

支持 `--scopes` 和动态注册选项的 Codex CLI 可用 `codex mcp login obi --scopes inventory:read --oauth-client-registration dcr` 显式申请国内库存权限。

### Codex 在 Mac，审批在 iPhone

适用于已配置公网 HTTPS、绑定动态码并开启「二手交易」的服务器版。Mac 需要保留这份 Obi 源码和 Python 3，适配器从仓库读取工具定义。Codex CLI 0.173.0 的 `mcp login --no-browser` 仍需回传回调 URL。以下方式用单独的 stdio 连接，不改已有 HTTP OAuth 连接。

**首次配置**　在 Mac 的 Obi 源码根目录执行，替换示例域名。只填源地址，末尾不加 `/mcp`。首次登记后重开 Codex 会话，让它加载工具。

```sh
codex mcp add obi-wanted -- "$(command -v python3)" "$PWD/tools/obi_codex.py" serve https://your.domain
codex mcp get obi-wanted
```

**每次需要审批时**　在同一 Mac 用户下运行以下命令。在外面可以让 Mac 上的 Codex 运行它，保持命令运行并立即把输出中的 HTTPS 链接和核对码发到自己的私密对话。无需开放 Mac 端口。Mac 进程必须能访问该 HTTPS 源并写入自己的用户目录。

```sh
python3 tools/obi_codex.py login https://your.domain
```

1. 用 iPhone Safari 打开链接，检查域名，按提示登录 Obi。不要转发链接，不把动态码输入聊天。申请 10 分钟失效。
2. 比对 Mac 和手机上的两组四位核对码。客户端使用公开编号，名称不能证明身份。只同意自己刚发起且核对码一致的申请，否则点「拒绝」。
3. 核对查委托（含客户称呼）和改委托。默认仅本次，从同意起 15 分钟，或选允许至撤销。点「核对一致，允许」。Mac 通常在下一轮轮询时就绪，手机不接收令牌，不必复制回调。
4. 让 Codex 使用 **obi-wanted** 的 `list_wanted` 按专辑名查重。确认归属后才用 `add_wanted`，传最新 `revision`、`items` 和 `target`，再查询核对。工具可在审批前列出，每次调用才读授权。接口只申请 `reserve:read reserve:write`，其中写权限本身还允许修改寻找状态等委托操作，适配器仅开放上述两个工具。网络中断后先回读，避免重复写入。

**撤销**　在手机「设置 → 高级 → MCP 服务 → 已连接」选「Codex · Mac 委托适配器」撤销，或在 Mac 运行 `python3 tools/obi_codex.py logout https://your.domain` 撤销并清除当前本地凭据。仅删除 Codex 配置不会撤销服务器授权。重复审批会新建授权，旧连接请在设置中逐项撤销。Mac 将令牌按源保存在用户私有的 `~/.obi-codex/`（目录 0700、文件 0600，明文），用进程锁和原子替换协调轮换。勿分享、同步到仓库或作为聊天附件。拒绝或超时不会改变已有授权。

**协议**　这是 Obi 专用的跨设备流程，采用 RFC 8628 的分离凭据和轮询方式。没有通用短码兑换入口，不在发现文档声明标准设备授权端点。Mac 以表单 POST 到 `/oauth/device/start`，传固定 `scope`、`resource=<HTTPS 源>/mcp` 和公开的 `client_id`（`obi-codex-` 加源地址 SHA-256 前 20 位十六进制）。返回的 `verification_uri_complete` 只在片段中携带审批编号，`user_code` 仅用于比对。另一份独立的 `device_code` 留在 Mac 进程内，随资源和客户端编号 POST 到 `/oauth/device/poll`。每个实例每分钟最多新建 10 次，初始间隔 5 秒，过快时 `slow_down` 将间隔增加 5 秒。手机用同源 JSON POST 到 `/api/oauth/device`，审批绑定登录会话、CSRF 和当前所有者。请求只可决定一次，兑换在同一写事务中消费，续期与撤销复用 OAuth 接口。

### Obi 原生应用授权

配置 HTTPS 公网源并绑定动态码后，原生应用可向同一授权服务器申请 `resource=https://your.domain/api` 和 `scope=app:ledger`。MCP 使用 `/mcp` 资源及其对应权限。两类令牌各自绑定资源，手工令牌不能签发 `app:ledger`。

1. 使用 `application_type: native`、`token_endpoint_auth_method: none` 注册，例如回调 `io.github.example.obi:/oauth`。私有 scheme 使用小写反向域名，必须带路径，回调地址按登记原文匹配。需要续期时在 `grant_types` 同时声明 `authorization_code` 和 `refresh_token`。
2. 用系统浏览器会话打开 `/oauth/authorize`，显式传入应用资源、权限、`state` 和 S256 PKCE 参数。网页要求所有者登录并审批。客户端声明了续期时，应用资源的审批页预选「允许至撤销」，MCP 仍预选「仅本次」。应用收到回调后应核对 `state` 和 `iss`，再用登记的 `redirect_uri` 和原始 `code_verifier` 兑换。
3. 用访问令牌调用账本接口。授权、兑换和续期都须显式传入所属资源的 `resource`，缺失时返回 `invalid_target`。客户端撤销使用客户端凭据与 `token`，服务端在可用资源中查找该客户端的令牌并撤销整组授权，忽略传入的 `resource`。访问令牌最长有效 15 分钟。「允许至撤销」可续期，没有固定的续期或闲置期限。每次续期都须保存新令牌，重放已消耗的续期令牌会撤销整组授权。
4. 账本写操作的审计记录带 `iPhone · 客户端名称`。所有者可在网页「设置 → 高级 → MCP 服务」查看连接、最近使用和撤销授权。

### 高级兼容 · 手工令牌

在「设置 → 高级 → MCP 服务」底部点「签发手工令牌」，选择所需权限，签发时保存令牌。手工令牌和网页授权列在同一张「已连接」列表里，点开可改权限、换令牌或撤销。也可用[服务器命令行](对外令牌.md)签发。MCP OAuth 令牌供 `/mcp` 使用，直接调用有独立权限的对外 REST 接口用手工令牌。

```sh
docker compose exec app python3 -m server.client_admin add 采购Agent --scope insight:read
docker compose exec app python3 -m server.client_admin add 上架Agent --scope listing:read --scope trading:write
```

**Claude Code**

```sh
claude mcp add --transport http obi https://your.domain/mcp --header "Authorization: Bearer obi_client_…"
```

**Codex CLI**

从客户端的密钥配置提供 `OBI_MCP_TOKEN` 环境变量，再登记 MCP 地址。

```sh
codex mcp add obi --url https://your.domain/mcp --bearer-token-env-var OBI_MCP_TOKEN
```

**能填请求头的客户端**（Cursor、VS Code 等）：传输方式选 HTTP（Streamable HTTP），地址 `https://your.domain/mcp`，请求头 `Authorization: Bearer obi_client_…`。

```json
{"mcpServers": {"obi": {"type": "http", "url": "https://your.domain/mcp",
                        "headers": {"Authorization": "Bearer obi_client_…"}}}}
```

**只支持本机命令的客户端**（如 Claude Desktop 的配置文件）：用 `mcp-remote` 中转。

```json
{"mcpServers": {"obi": {"command": "npx", "args": ["-y", "mcp-remote", "https://your.domain/mcp",
                        "--header", "Authorization:Bearer obi_client_…"]}}}
```

**Claude 网页版和桌面版的远程连接器**。如果添加自定义连接器时显示「Request headers」，填入 Obi 的 HTTPS MCP 地址，选择「No sign-in」，将 `Authorization` 的值设为 `Bearer <Obi 令牌>`。请求头认证是逐步开放的测试功能。没有此入口的账户可使用 Claude Code，桌面版也可按上面的本机命令方式中转。[Claude 请求头认证说明](https://claude.com/docs/connectors/custom/add-unlisted#authenticate-with-request-headers)

## 工具

工具按令牌的权限列出。只有 `insight:read` 的令牌只看得到采购评估的两个工具。工具和对应 HTTP 路由复用业务逻辑，各自采用下面列出的授权和返回格式。

Agent 可以根据用户直接提出的任务，自主选择和组合工具。单次工具调用会按它自己的权限和业务规则校验。向用户报告时，说明核对了什么、交付了什么、哪些事项待确认，以及实际写入的内容。发布、库存和交易操作以本次任务范围为准。

| 工具 | 权限 | 对应接口 | 读写 |
| --- | --- | --- | --- |
| `get_purchase_profile` | `insight:read` | `GET /api/insight/profile` | 只读 |
| `evaluate_candidates` | `insight:read` | `POST /api/insight/evaluate`（单条查询也用它） | 只读 |
| `list_cd_albums` | `collection:list` | `GET /api/collection/cd-albums`（HTTP 一次全量，MCP 每页 200） | 只读，分页 |
| `list_domestic_inventory` | `inventory:read` | `GET /api/inventory/domestic` | 只读，逐件分页 |
| `find_copies` | `record:correct` | 无（仅 MCP） | 只读，按 id 或名称、编号、条码查副本的当前资料与 `revision` |
| `correct_record_metadata` | `record:correct` | `POST /api/records/correction`（账本会话鉴权） | 写单张副本的标题、版号 |
| `find_purchases` | `collection:read` | `GET /api/collection/purchases` | 只读，分页 |
| `find_listing_copies` | `listing:read` | `GET /api/listing/agent/package?q=…` | 只读，分页 |
| `get_listing_package` | `listing:read` | `GET /api/listing/agent/package?id=…`（见下） | 只读 |
| `record_listing_receipt` | `trading:write` | `POST /api/listing/agent/receipts` | 写，可重试 |
| `update_listing_status` | `trading:write` | 无（仅 MCP） | 写，可重试：已登记商品的改价、下架、重新上架 |
| `record_paid_order` | `trading:write` | `POST /api/trading/agent/orders` | 写，可重试 |
| `record_settlement` | `trading:write` | `POST /api/trading/agent/settlements` | 写，可重试 |
| `list_open_orders` | `trading:write` | 无（仅 MCP） | 只读，售出中的闲鱼订单及还差的收货 / 到账 |
| `draft_purchase` | `purchase:draft` | 无（仅 MCP） | 写「待确认买入」草稿，不改账本；同一商品链接可重试 |
| `list_wanted` | `reserve:read` | 无（仅 MCP） | 只读：自己想要的和客户委托里的专辑 |
| `choose_wanted_target` | `reserve:write` | 无（仅 MCP） | 不写入：弹出「这张算谁的」选项卡片 |
| `add_wanted` | `reserve:write` | 无（仅 MCP） | 写，可重试：把专辑记进用户选的委托 |
| `show_find` | `reserve:write` | 无（仅 MCP） | 不写入：弹出「确认找到的货」卡片 |
| `update_wanted_status` | `reserve:write` | 无（仅 MCP） | 写，可重试：标记已找到 / 撤回待找 |
| `withdraw_wanted` | `reserve:write` | 无（仅卡片调用） | 写：撤销卡片上刚加的专辑 |

- 每个工具带参数说明（`inputSchema`）、返回格式（`outputSchema`）和 `readOnlyHint` / `idempotentHint` 标记，客户端可据此校验结果、决定哪些调用先问你。返回格式只约束列出的字段，结果里可能另有字段。
- 成功结果同时放在 `structuredContent` 和文本里。出错返回 `isError: true`，`structuredContent` 是 `{code, message, retryable, hint}`，文本是同一份 JSON：

  | `code` | 含义 | `retryable` |
  | --- | --- | --- |
  | `invalid_argument` | 参数不符合要求 | 否 |
  | `invalid_cursor` | 游标无效或来自别的工具 | 否 |
  | `not_found` | 副本或记录不存在 | 否 |
  | `module_off` | 所需模块在设置里关着，需用户开启 | 否 |
  | `insufficient_scope` | 手工令牌缺这项权限（另带 `scope`） | 否 |
  | `conflict` | 状态已变（如回执不一致、订单未登记），重新读取核对后再提交 | 是 |
  | `stale_revision` | 更正用的版本过期，另带副本现状 `current` | 是 |
  | `needs_choice` | 委托没指定加给谁，另带可选项（`matches`、`people`），交给用户选 | 否 |
  | `internal` | Obi 内部出错，稍后原样重试 | 是 |

  OAuth 权限不足仍走 HTTP 403 的 scope 提示。
- **翻页**：列表工具（`list_cd_albums`、`list_domestic_inventory`、`find_copies`、`find_purchases`、`find_listing_copies`）都返回 `total` 和 `nextCursor`，把 `nextCursor` 作为参数 `cursor` 传回取下一页，`null` 表示没有了。游标只在同一个工具里有效；旧的 `offset` 参数仍兼容。
- **副本基础字段**：上面列表里返回副本的工具，每条都有 `id`、`revision`、`status`（`held` 在库、`in_transit` 在途、`sale_pending` 售出中、`resold` 已卖出、`removed` 在回收站）、`location`（`domestic` / `overseas` / `null`）、`catalogNumber`、`barcode`、`label`（贴在包装上的运输批次编号，如 `261209-07`；编号上线前运回的为 `null`，按名称查找时也能用编号搜），再加各自的字段（如 `listed`、`photoCount`）。
- **`update_listing_status`** 用于已用 `record_listing_receipt` 登记过的闲鱼商品：回读确认后，`status: "offline"` 去掉 Obi 上架标记（保留商品链接），`"online"` 带 `price` 记改价，原本已下架则重新标为上架。传副本当前 `revision`；不给 `price` 沿用上次价格。价格只记在同步状态里，不改账本金额。没有回执时返回 `conflict`。
- 经 MCP 写入的账本操作在操作记录里带调用方（`via`，如 `MCP · 上架Agent`、`MCP · Claude Code`），「设置 → 数据 → 最近操作」里显示为小标签；网页端操作不带。
- **`list_open_orders`** 按付款日期列出「售出中」的闲鱼销售单：订单号、付款日、成交价、商品、已知的收货与到账日期，`missing` 列出还差的项，核实后用 `record_settlement` 补齐。
- **`get_listing_package`** 返回资料包清单和 `download.url`。签名链接最长有效 10 分钟，并绑定副本版本、照片版本及顺序。由 OAuth 获取的链接随该授权撤销或到期失效。收到 409 时获取新版清单并核对。

### 更正副本标题和版号

网页从「专辑详情 → 管理 → 更正标题和版号」进入。MCP 调用 `correct_record_metadata`。两者共用保存逻辑，针对已存在的一件副本。重新匹配发行版请走「编辑专辑」中的版本查询。

- 传入副本 `id`、当前整数 `revision`，以及至少一项 `title`（非空，最多 500 字符）、`catalogNumber`（最多 5000 字符）。保留省略的字段，空编号清除当前编号。先用同一权限下的 `find_copies` 取副本 `id` 与当前 `revision`（含海外、在途、已售和回收站里的副本）。
- 成功返回 `id`、`revision`、`changed` 与实际更正的字段。原值相同则返回 `changed: false`，版本号保持原样。版本冲突时返回 `code: "stale_revision"` 和副本现状 `current`（`revision`、专辑名、编号等），核对后用新 `revision` 重试。已有发行版关联、照片、库存、上架和交易资料保留。
- 这项操作单独授权 `record:correct`：网页授权由客户端申请，手工令牌在签发或改权限时勾选。该权限只开放查副本当前资料与更正，读取上架资料或登记交易分别授权。
- 支持动态注册的 Codex CLI 可运行 `codex mcp login obi --scopes record:correct --oauth-client-registration dcr`。同一连接还需要已有工具时，在请求中同时列出那些权限。在 Obi 网页选择「允许至撤销」后，保存凭据的客户端可跨对话调用和续期，后续更正无需 Obi 动态码。撤销位置为「设置 → 高级 → MCP 服务」。

### 记待确认买入

`draft_purchase` 把决定买下的唱片记成草稿：`items` 一次 1–20 张，每张 `artist`、`title`、`price`（大于 0，按 `currency` 计，JPY 或 CNY，默认 JPY）必填，可带 `buyPostage`、`date`、`location`（店铺）、`url`（http(s) 商品页）、`catalogNumber`、`barcode`、`condition`、`note`。同一 `url` 已有草稿时返回原草稿，所以可以原样重试。最多积压 100 张。需要开启「收藏成本」模块。

- 草稿出现在库存页顶部「待确认买入」。点「核对入账」打开添加专辑表单：带入艺人、专辑名、金额、店铺，按条码或唱片编号自动查发行版，品相、理由和商品链接写进备注。保存后才入账，并在同一事务里清掉草稿，所以不会重复入账；草稿已经入账或丢弃时，保存会被拒绝。「丢弃」需要点两下。
- Agent 碰不到账本和金额：这项权限只能写草稿，草稿要你在 Obi 里核对后才变成买入记录。操作记录分别写「记录买入草稿」和「记录买入」（带草稿来源）。
- 网页授权时，「采购」一组权限会带上 `purchase:draft`；手工令牌在签发或改权限时勾选「记待确认买入」。回滚到旧版本时，这项权限自动失效，其余令牌照常可用。

### 帮我找专辑（委托）

对 ChatGPT 或 Claude 说「帮我找这张」，Agent 先用 `list_wanted` 看委托里是谁要的；没记过、你也没说是谁要的，就调用 `choose_wanted_target`，对话里弹出一张选项卡片：

- **委托里已经在找**：同名专辑已在谁的委托里，点一下表示「就是这条」，不重复添加。
- **加进去**：「我自己想要」、每位客户（最近有委托的在前，点了加到他最近一次委托；没有委托的开一次新委托）、「新客户」（输入称呼）。点完即写入，卡片上可「撤销」。

找到货时 Agent 调用 `show_find`，卡片列出标价、店铺、品相、编号和链接，按钮是「记一笔待确认买入」（连接有 `purchase:draft` 时；草稿带 `wantedItemId`，在 Obi 核对入账时那条委托自动标记已找到）、「只标记已找到」和「不是这张」。每次点选后卡片会把结果告诉 Agent，不用再打字。

- 卡片是 [MCP Apps](https://modelcontextprotocol.io/extensions/apps/overview) 视图（`resources/read` 取 `ui://obi/wanted-card.html`，`text/html;profile=mcp-app`），不加载任何外部资源，客户名只在你的对话里显示。不支持卡片的客户端拿到同样的数据，Agent 会把选项编号列给你，回一个数字即可。
- `add_wanted` 的 `target` 必须来自你的选择：`mine`、`order`（`personId` + `orderId`）、`new_order`（`personId`）、`new_customer`（`name`）。缺了返回 `needs_choice`。同一处已有同名在找的专辑时原样返回，可重试；`revision` 过期返回 `stale_revision`（带 `current.revision`）。
- 经 Agent 加入的条目在委托页说明行末尾写「经 ChatGPT」；「撤销」只能删经 Agent 加入、还在待找的条目，随之空出来的新委托 / 新客户一起删。定金、交付、删客户只能在 Obi 里操作。
- 权限：`reserve:read`（查委托，含客户称呼）、`reserve:write`（改委托）。网页授权时「找唱片」一组包含这两项及采购评估、记待确认买入。需要开启「二手交易」模块。回滚到旧版本时这两项权限自动失效。

## 场景模板（prompts）

[接口场景指南](接口场景指南.md)的场景也提供可选模板，描述任务目标、业务边界和交付要求。Agent 根据已有信息和本次要求选择工具。客户端也可以直接接收自然语言描述的任务。模板按权限列出。

| 模板 | 需要的权限 | 参数 |
| --- | --- | --- |
| `xianyu_listing` 闲鱼上架到入账 | `listing:read` + `trading:write` | `record`：要卖的唱片 |
| `check_before_buying` 买前查重复 | `collection:read` | `record`：一张或多张唱片 |
| `purchase_scouting` 采购时挑出值得买的 | `insight:read` | `source`：网站或页面；`budget`（可选）。有 `purchase:draft` 时，选中的几张可记成待确认买入 |
| `domestic_stocktake` 国内盘点 | `inventory:read` | `focus`（可选）：如「没上架的」「缺照片的」 |
| `batch_correction` 批量校对标题和版号 | `record:correct` | `targets`：清单、搜索词或规则 |
| `find_album` 帮我找这张 | `reserve:read` + `reserve:write` | `album`：艺人和专辑名，可带版本要求 |

模板要求 Agent 发布前给你确认文案和价格、只登记核实过的事实、不替你下单；盘点只读，批量校对先给你改动表、确认后再提交。

## 协议细节

- 传输采用无状态 Streamable HTTP，响应为 `application/json`，`GET /mcp` 返回 405。`2026-07-28` 客户端可调用 server/discover，也可直接调用工具和模板。请求带协议版本、方法和适用的名称请求头以及匹配的请求元数据，成功结果带 `resultType: complete`。见 [现代 Streamable HTTP 规范](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http)。
- 旧版客户端继续通过 initialize 协商 `2025-11-25`、`2025-06-18` 或 `2025-03-26`。旧版握手提出其他版本时回 `2025-06-18`。请求头指定不支持的版本时返回 HTTP 400 与 `-32022`，附支持版本列表。
- 两种协议均提供 ping、tools/list、tools/call、prompts/list、prompts/get。未知方法返回 JSON-RPC `-32601`，新版同时返回 HTTP 404。通知返回 202，未知工具或模板及结构无效的参数返回 `-32602`。
- 已启用 OAuth 时，缺少有效凭据返回 HTTP 401，`WWW-Authenticate` 提供 `resource_metadata`。已授权但调用更高权限工具时返回 HTTP 403 和最小所需 scope。旧令牌沿用原有鉴权。见 [MCP OAuth 授权规范](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization)。

## 验证

`python3 tools/run_tests.py test_mcp test_client_api test_mcp_oauth` 用固定样本和回环 HTTP 验证授权、续期、撤销、权限隔离、兼容令牌与库存分页。

跨设备回归用 `python3 tools/run_tests.py test_oauth_device`。已安装 Codex 时可另跑 `python3 tests/codex_device_smoke.py`，它使用临时 HOME、临时 Codex 配置和固定样本，实际启动 app-server 调用两个工具。手机审批和 HTTPS 传输在测试内模拟，不连接真实实例。
