网页订阅回归由 `node web/tests/browser/context-acceptance.mjs` 执行。使用固定子树分别改变账本、库存、提示、导航、外观和展示状态，断言只有该组订阅者重绘。已接入完整浏览器脚本。

`tools/browser_acceptance.sh` 用隔离样本运行 OAuth 浏览器流程。覆盖审批页载入、填满动态码自动登录后返回、批准、增权拒绝、设置撤销，以及「高级 · 手工令牌」正反向展开。容器检查包括审批卡展开、授权列表载入和撤销收回，并等待尺寸稳定后断言。

动态码登录页的验收模拟验证响应和手机键盘上方的可视高度，覆盖逐位输入、粘贴、自动填入、错码重输、断网重试、卡片过渡和收起键盘后无文档滚动。可用 `OBI_LOGIN_BROWSER=webkit` 运行同一流程。原生键盘和系统自动填码建议需要真机确认。

表单提示验收使用独立固定样本预览：`OBI_FORM_URL=http://127.0.0.1:<空闲端口> node web/tests/browser/form-feedback-acceptance.mjs`。手机与桌面分别验证专辑表单底栏「还差 N 项」（点胶囊跳到字段、补齐收起、旧记录先补资料）、售出表单的必填提示和保存失败提示；保存失败由模拟响应触发，不写入账本。

包装灯箱生命周期回归页只读取固定样本库，不创建或修改记录。先在空的临时目录运行 `tools/seed_samples.py --with-models --data-dir <目录>`，再用 `app.py --no-seed --data-dir <目录> --port <空闲端口>` 启动。

在仓库根目录编译回归页：

```sh
node --input-type=module - <<'JS'
import {build} from './web/node_modules/vite/dist/node/index.js';
await build({configFile:false,root:'web/tests/browser',base:'/model-regression/',build:{outDir:'../../../static/model-regression',emptyOutDir:true,rollupOptions:{input:'web/tests/browser/album-model.html'}}});
JS
```

访问 `/model-regression/album-model.html`：

- 展开包装并取出 CD，点击「重新获取副本」数次；应保留 WebGL、旋转、开合与 CD 姿态。旧实现第一次刷新即退回 CSS 并报告 renderer precision 错误。
- 关闭并重开；应正常创建 WebGL，旧画布的延迟事件不能影响新画布。
- 点击「使 WebGL 上下文丢失」；应退出 WebGL 并报告返回 2D；引擎不再创建 CSS 替代模型。实际收藏灯箱须显示 2D 封面。
- 改变浏览器宽度后，正常模型仍可取放两张 CD；浏览器控制台无异常（主动丢失上下文的预期日志除外）。

完成后删除 `static/model-regression/` 构建产物，避免带入部署包。

真实封面与 3D 参考实体的自动验收统一用 `showcase-acceptance.mjs`。先由固定离线素材包初始化独立样本目录、运行 `tools/preview_samples.py check` 输出 JSON，再启动该目录的服务：

```sh
npm --prefix web run test:browser -- --url http://127.0.0.1:<空闲端口> --expectations <check.json>
```

CI 安装 Playwright 后直接运行；本地已有工具自带 Playwright 时可设置 `OBI_PLAYWRIGHT_MODULE` 为其模块路径，无需新增应用运行依赖。设置 `OBI_PREVIEW_SCREENSHOTS` 可保存三个模型及银色/金色收藏卡截图。`--parts card,models,mobile` 只跑其中几部分（图库检查总会先跑）；CI 把 `card,mobile` 与 `models` 分到两个并行 runner，每项结果带 `ms` 耗时。工具环境也可以导入 `accept(page, {baseURL, expectations})`，或注入它的函数正文；函数不依赖 Node 模块。

验收读取真实已发布实体与真实图片，并逐份比对素材 SHA-256。27 张图库封面必须全部解码、不能是占位符；三个实体的正背面、内页、盘面、附件及附件背面必须由查看器请求。覆盖默认/重开 2D、按需 GLB、查看器挂载与全部贴图加载、桌面/手机全屏画布、上下文丢失后回 2D 与显式重试；包装的开合、旋转、CD 2 独立取放等 3D 动作属于 Album Engine，由引擎项目验收，不在宿主 CI 里验证；控制台错误和 HTTP/传输失败使验收失败。不会创建、修改或发布账本记录。

原 `album-flip-card.test.mjs` 和 `gallery-focus-viewport.test.mjs` 的 11 项源码字符串断言已移到此浏览器入口：

| 原有要求 | 运行中验证 |
|---|---|
| 正面封面、背面封底内页纸、可访问翻转 | 实际点按、`aria-pressed`/`aria-hidden`、封底与入藏章可见、长标题不溢出、翻面不建 WebGL、返回正面 |
| 普通专辑盖「入藏」、喜欢的盖「珍藏」；展示页不可编辑喜欢 | 只替换喜欢目录的只读响应，检查两种印章文字/截图；不写入账本 |
| 模型及共用封面缩放保留 | 真 GLB、模型就绪和封面动画两端的原图比例/缩略图起点 |
| 指针仅倾斜卡片 | 实际鼠标移动、倾斜 CSS 变量和移开复位 |
| 模型填满视口、标题不裁切/阻挡 | 桌面与 390×844 手机画布坐标/尺寸、标题命中属性 |
| 2D 图片为命中区、空白点击关闭 | 实际点封面翻转、点空白关闭、重开复位 |
| 普通光标、导航可用 | 灯箱普通光标；实际换张/返回、重置翻面与 2D |
| 缩放两端保持图片比例 | 检查实际 Web Animations keyframes，几何算法单测继续保留 |

浏览器证明加载与交互链路；封底版式、3D 贴图方向/裁切、穿模仍要查看真实截图。它不等于实机感应或帧率验收。原 `album-model.html` 为隔离几何/生命周期专项，不能替代真实样本验收。

Album Engine 插件生命周期验收用 `engine-plugin-acceptance.mjs`，同样吃 `preview_samples.py check` 的期望 JSON，但按 `--stage` 分四段执行，服务重启与备份/恢复由外部编排：

```sh
node web/tests/browser/engine-plugin-acceptance.mjs --url http://127.0.0.1:<空闲端口> --expectations <check.json> --stage <full-ui|uninstall-while-viewing|after-restart|reinstall-view>
```

- `full-ui` 会先卸载（若已装）、驱动一条可变探针记录走创建/编辑/回收，再做「同任务双击安装」——必须恰好前进一个 revision（Playwright 的动作等待会把排队的第二击落到装完后重渲染出的「卸载」键上，等于真卸载；须用一次 evaluate 内的两次同步 click 模拟真实双击）；随后 3D 从 `/api/twin-model-assets/` 的固定 GLB 渲染、无实体记录保持 2D。
- `uninstall-while-viewing` 用同一浏览器上下文的第二页在 A 页看 3D 时卸载；A 页须释放画布与挂载点、开关消失、卸载标记后零插件资产请求。
- `after-restart` 在服务重启后验证未安装状态持久化、图库与灯箱仅 2D；重启前后的 `/api/twins` 应在去掉 epoch/revision 后逐字段一致。
- `reinstall-view` 经 UI 安装（若未装）并确认同一固定 GLB 再次渲染；它不改写账本数据，可对演示实例安全复跑。

探针记录名「引擎验收临时」；中断的运行可能把它留在库里（表现为图库 17 张、首张占位封面），下一段 `full-ui` 会自动清理，或 `preview_samples.py prepare --rebuild` 重建固定开发目录。期望 JSON 绑定当次种子实例的记录 ID，重建后须重新生成。控制台错误与 HTTP/传输失败一律判失败。

## 上架记录与照片下载

```sh
tools/browser_acceptance.sh
OBI_LISTING_WEBKIT=1 tools/browser_acceptance.sh
```

脚本与 CI 使用同一套固定样本。准备缓存后复制独立实例，用 `seed_listing_reference_photos` 取用已核验的版次参考图集，再启动仅监听回环地址的测试服务。参考图集用于验证下载与顺序，样本备注标明其来源。普通样本保持缺图。

验收实例启动前，给两张固定副本登记回执并写入旧版文案，用于验证启动迁移。主验收走通详情原图 ZIP、手动上架、编辑后读回与排序保留、平台图标和账户入口。手机验收检查 390 和 340 宽的浅色及深色视口、默认最近上架、排序切换与长按菜单。点按时检查对应商品的 App 地址与用户手势。分别模拟切后台再返回和全程停留前台，验证未请求商品网页且还可再次点按。手机批量表单就地填写共享平台和每张副本的链接，再核对写入。默认运行 Chromium，可额外启用 WebKit。系统实际唤起闲鱼和 iOS 原生长按行为须真机核对。

共用的超时、`settle()` 与 `reportFailure()` 在 `acceptance-kit.mjs`。单步 8 秒，可用 `OBI_ACCEPTANCE_TIMEOUT` 调整。截图路径可通过 `OBI_PREVIEW_SCREENSHOTS` 指定。正常页面的 console 与 pageerror 保持为零。

OAuth 验收同样从这个脚本进入。用样本动态码登录后检查更正权限的审批标签、MCP 工具清单和撤销。副本详情 → 管理 → 更正标题和版号检查正反切页的起点、中间帧和终点、抽屉尺寸和圆角，以及减少动效下无位移。手机就地输入后保存，并逐字段比对记录、照片版本、库存状态和交易资料。
