#!/bin/bash
# 上架记录、商品入口、排序与照片下载的本地一键验收。
# CI 的同名任务也直接调用本脚本（OBI_ACCEPTANCE_HOME 指向已准备的样本目录，OBI_SKIP_BUILD=1 用已构建的 static/），
# 本地与 CI 只有这一份步骤。
# 固定样本目录 OBI_ACCEPTANCE_HOME（默认 ~/.cache/obi-acceptance，仓库外）；首次约 75 秒下载素材，
# 缓存坏了或样本版本变了会自动重建。截图与失败现场在 OBI_PREVIEW_SCREENSHOTS。
# 注意：$VAR 后紧跟全角字符会被 macOS bash 并入变量名，一律写成 ${VAR}。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
HOME_DIR="${OBI_ACCEPTANCE_HOME:-$HOME/.cache/obi-acceptance}"
RUN="$(mktemp -d "${TMPDIR:-/tmp}/obi-listing-run.XXXXXX")"
export OBI_PREVIEW_SCREENSHOTS="${OBI_PREVIEW_SCREENSHOTS:-${RUN}/shots}"
step() { printf '\n== %s\n' "$1"; }

if [ ! -d web/node_modules/playwright ]; then
  echo "缺少前端依赖：先运行 npm --prefix web ci && npx --prefix web playwright install chromium" >&2; exit 1
fi

if [ "${OBI_SKIP_BUILD:-}" != 1 ]; then
  step "构建前端（服务读取 static/）"
  npm --prefix web run build > "${RUN}/build.log" 2>&1 || { cat "${RUN}/build.log"; exit 1; }
fi

step "网页状态订阅隔离"
node web/tests/browser/context-acceptance.mjs

step "顶部通知状态栏安全区"
node web/tests/browser/notice-safe-area-acceptance.mjs

step "准备固定样本缓存 ${HOME_DIR}"
prepare() { OBI_DEV_HOME="$HOME_DIR" python3 tools/preview_samples.py prepare --download > "${RUN}/prepare.log" 2>&1; }
# 自愈：先只丢掉实例重建（已下载的素材按哈希复用），还不行再整个目录重来。
if ! prepare; then
  echo "样本实例不可用（$(tail -1 "${RUN}/prepare.log")），重建实例…"
  rm -rf "${HOME_DIR}/instance"
  if ! prepare; then
    echo "仍不可用，整个样本目录重新下载…"
    rm -rf "$HOME_DIR"
    prepare || { cat "${RUN}/prepare.log"; exit 1; }
  fi
fi

step "复制一份干净实例到 ${RUN}/instance"
copy_instance() { if [ "$(uname)" = Darwin ]; then cp -Rc "${HOME_DIR}/instance" "$1"; else cp -R "${HOME_DIR}/instance" "$1"; fi; }
instance="${RUN}/instance"
copy_instance "$instance"
seed() { python3 -c "import sys; from pathlib import Path; import tools.seed_samples as s; getattr(s, sys.argv[1])(Path(sys.argv[2]))" "$1" "${RUN}/instance"; }
seed seed_listing_reference_photos
seed seed_listing_navigation
seed seed_legacy_listing_copy

stop_server() { kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true; }
start_server() {
  server_log="${RUN}/$1.log"
  shift
  python3 tests/serve_listing_acceptance.py --data-dir "$instance" "$@" > "$server_log" 2>&1 &
  server_pid=$!
  url=""
  for _ in $(seq 1 60); do
    url=$(sed -n 's/^ACCEPTANCE_URL=//p' "$server_log" | head -1)
    [ -n "$url" ] && break
    kill -0 "$server_pid" 2>/dev/null || { cat "$server_log"; exit 1; }
    sleep 1
  done
  [ -n "$url" ] || { echo "验收服务 60 秒内没有就绪" >&2; cat "$server_log"; exit 1; }
}
step "启动固定样本验收服务"
start_server server
trap stop_server EXIT

fail() {
  echo "" >&2
  echo "✗ $1 未通过。截图与失败现场：${OBI_PREVIEW_SCREENSHOTS}" >&2
  echo "  服务日志：${server_log}    单独重跑：tools/browser_acceptance.sh" >&2
  exit 1
}
step "流转记录时间比例与撤销展开验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/history-interval-acceptance.mjs || fail "流转记录时间比例"
step "流转记录运输批次自动定位验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/shipment-focus-acceptance.mjs || fail "运输批次自动定位验收"
step "封面缓存跨重启与预取验收"
node web/tests/browser/cover-disk-acceptance.mjs || fail "封面持久化验收"
step "库存跨搜索多选验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/shelf-selection-acceptance.mjs || fail "库存跨搜索多选验收"
step "上架文案分行与复制验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/listing-copy-acceptance.mjs || fail "上架文案分行与复制验收"
step "上架记录与照片下载验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/listing-acceptance.mjs || fail "上架记录与照片下载验收"
step "商品入口与上架排序验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/listing-navigation-acceptance.mjs || fail "商品入口与上架排序验收"
step "库存录入顺序验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/shelf-sort-acceptance.mjs || fail "库存录入顺序验收"
step "库存长艺人名验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/shelf-artist-heading-acceptance.mjs || fail "库存长艺人名验收"
step "库存与委托清单导出验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/export-list-acceptance.mjs || fail "库存与委托清单导出验收"
step "委托与交易页封面飞入、检索词复制验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/cover-fly-acceptance.mjs || fail "委托与交易页封面飞入、检索词复制验收"
step "委托与想要封面放大和高清图回退验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/reserve-cover-acceptance.mjs || fail "委托与想要封面放大和高清图回退验收"
step "委托点圆圈记为找到、之后扫码入库验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/reserve-found-acceptance.mjs || fail "委托点圆圈记为找到、之后扫码入库验收"
step "库存交付、合并发出与回收站批量恢复验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/reserve-deliver-acceptance.mjs || fail "库存交付、合并发出与回收站批量恢复验收"
step "查询页按艺人搜索验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/lookup-artist-acceptance.mjs || fail "查询页按艺人搜索验收"
stop_server
step "OAuth 登录、审批、撤销与网页副本更正验收"
node web/tests/browser/mcp-choices-acceptance.mjs || fail "MCP 点选与确认卡片验收"
start_server oauth --oauth-fixture
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/oauth-acceptance.mjs || fail "OAuth 登录、审批、撤销与网页副本更正验收"
step "动态码自动登录与手机键盘视口验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/login-acceptance.mjs || fail "动态码自动登录与手机键盘视口验收"
stop_server
step "条码人工确认与本地复用验收"
start_server barcode --barcode-fixture
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/barcode-confirmation-acceptance.mjs || fail "条码人工确认与本地复用验收"
stop_server
step "录入快捷操作验收"
instance="${RUN}/shortcuts-instance"
copy_instance "$instance"
start_server shortcuts
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/entry-shortcuts-acceptance.mjs || fail "录入快捷操作验收"
stop_server
step "批量采购分摊及一次入账验收"
instance="${RUN}/batch-instance"
copy_instance "$instance"
start_server batch --barcode-fixture
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/batch-purchase-acceptance.mjs || fail "批量采购分摊及一次入账验收"
stop_server
step "同款库存数量验收"
instance="${RUN}/quantity-instance"
copy_instance "$instance"
python3 -c "import sys; from tools.seed_samples import seed_quantity_purchase_drafts; seed_quantity_purchase_drafts(sys.argv[1])" "$instance"
start_server quantity --barcode-fixture
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/stock-quantity-acceptance.mjs || fail "同款库存数量验收"
stop_server
step "发行版核对与地区纠错验收"
instance="${RUN}/release-instance"
copy_instance "$instance"
start_server release --release-fixture
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/release-identification-acceptance.mjs || fail "发行版核对与地区纠错验收"
step "销售费用行内币种与折算回读"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/inline-currency-acceptance.mjs || fail "销售费用行内币种"
step "未来日元运输与待折算验收"
LISTING_ACCEPTANCE_URL="$url" node web/tests/browser/future-shipment-acceptance.mjs || fail "未来日元运输"
printf '\n✓ 上架记录、照片下载、OAuth 与网页副本更正验收通过（截图：%s）\n' "$OBI_PREVIEW_SCREENSHOTS"
rm -rf "${RUN}/instance" "$instance"  # 通过后清掉复制的实例，失败时保留现场
