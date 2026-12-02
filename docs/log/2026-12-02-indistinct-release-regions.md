# 2026-12-02 · 同版多地区：分不出版本时按同一版保存

- **作者**：Claude
- **范围**：`web/src/core/release-group.ts`（新）、`web/src/forms/record/IndistinctOffer.tsx`（新）、`forms/record/ReleaseLookupSection.tsx/.css`、`forms/record/pickRelease.ts`、`forms/record/useReleaseLookup.ts`、`core/album-types.ts`、`core/release-source.ts`、`forms/detail/ReleasePage.tsx`、`components/ReleaseCandidateCard/ReleaseSummary.tsx`、`domain.py`、`tests/test_covers_identity.py`、`web/tests/release-group.test.mjs`（新）、`web/tests/helpers/compiled-sources.mjs`、`使用说明.md`、`docs/界面与功能定案.md`

## 改了什么
用户反馈：条码 0634904055622 查到 3 个 XLCD 556（澳 / 英 / 美），条码和编号完全一样，实物往往分不出来。原来只能随便挑一个（记下没核实的地区）或一直挂「未核对」。

- 候选里 ≥2 个版本条码 / 编号、厂牌、介质、名称都相同、只差国家或日期时，候选列表上方出现「看不出是哪一版？这 N 个按同一版保存」，下附一句提示可看外壳背面发行商、价格标签、内圈刻码。
- 选它：以组里第一个候选为代表走原来的选用流程（详情、封面、服务端条码核对不变），然后 `country` 清空，新增 `regionCandidates`（如 `AU / GB / US`）和 `alternateReleaseIds`（其余候选 id），日期取共有的年-月 / 年。日版 / 外版只在整组一致时归类。
- 有绑定身份，所以 `releasePending` 不再算它「未核对」。发行资料页和表单摘要的地区显示「未细分（澳大利亚 / 英国 / 美国）」。
- 服务端 `clean_release_info` 白名单加入两个字段：必须同时绑定资料库版本，地区为两位字母代码，条目 id 格式受限，并强制 `country` 为空。
- 之后重新查询、选具体一版时，`identityFromId` 的身份重置会清掉这两个字段。

## 第二轮（用户确认补上两处遗留）
- 列表行、卡片标签、详情副标题、展示灯箱的地区：`displayRegion` 多一个参数 `regionCandidates`，同版多地区写成「澳/英/美版」，超过三个写「多地区版」；有发行国家时不受影响。
- 编辑时改动条码再改回原值：`changeBarcode` 清身份前把两个同版字段存进 `kept`，原版本复核通过时一并还原。
- 这一轮只跑了单元测试和构建：样本库里没有同版多地区的专辑，又连不上 MusicBrainz，列表标签没有在浏览器里看过；条码改回路径也没有实测。

## 出现的问题
- 样本预览实例连不上 MusicBrainz，真实查询只回 iTunes 一条，无法复现截图里的三版本。

## 怎么解决的
浏览器里临时替换 `fetch`，让 `catalog/barcode` 返回三个同码候选（澳 / 英 / 美），验证入口出现、点击后摘要显示「未细分（澳大利亚 / 英国 / 美国）」与「2013-05」。没有点保存（假 MBID 过不了服务端核对，也不往共享样本库写数据）；保存路径由 `tests/test_covers_identity.py` 的校验测试覆盖。

## 可能带来的新问题
- 其余候选 id 只存不核对条码；只有代表版本经过服务端条码核对。

## 验证
- `python3 tools/run_tests.py` 650 项通过；`npm --prefix web test` 238 项通过（含第二轮）；typecheck、build 通过。
- 手机尺寸（375×812）浏览器实测如上；console 只有一条载入时就有的 service worker 脚本错误，与本次无关。
- 未跑 `tools/browser_acceptance.sh`。

## 过渡检查
- 「按同一版保存」入口：和候选列表同时出现，用已有 `lookup-in` 动画（淡入 + 下移 6px）。
- 点它之后：入口和候选列表一起换成已确认摘要卡，沿用原来「选用此版本」的切换方式，没有新增容器变化。
- 摘要卡地区格的文字从无到「未细分（…）」：在卡片出现时一次性渲染，没有中途变化。
- 第二轮：列表地区文字只是换了写法（「外版」→「澳/英/美版」），随数据一次性渲染，没有新增容器变化；条码还原只改数据，无容器变化。
