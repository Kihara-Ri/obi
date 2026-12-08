# 2026-12-08 · 监听队列从 5 放大到 128（委托打勾验收时好时坏）

- **作者**：Claude
- **范围**：`server/listener.py`（新）、`server/__init__.py`、`app.py`、`tests/serve_listing_acceptance.py`、`tests/test_listener.py`（新）

## 改了什么
正式服务与浏览器验收服务都改用 `server.Server`（`ThreadingHTTPServer` 的子类，`request_queue_size = 128`）。

## 出现的问题
- 「委托点圆圈记为找到、之后扫码入库验收」时好时坏，撤掉当天改动跑也是三次挂两次；失败现场整页停在「加载中」。
- 记录每个请求的耗时后看到：`reload` 后 `index.js` / `index.css` 报 `ERR_CONNECTION_RESET`（应用起不来）；第一次加载的二十来个模块请求、`POST /api/reservations` 等了 8 秒仍未返回——静态文件本该是毫秒级。
- 根因：标准库 `ThreadingHTTPServer` 的 listen 队列只有 5。浏览器一次发出二十来个连接，超出队列的被丢弃（客户端几秒后才重发 SYN）或被重置。正式服务 `app.py` 用的是同一个默认值。

## 怎么解决的
- 新建 `server/listener.py` 的 `Server`，等待队列 128（macOS `kern.ipc.somaxconn` 也是 128），`app.py` 与验收服务共用。
- `tests/test_listener.py`：服务开始 accept 之前先排进 40 个连接，全部要拿到 200；队列改回 5 时这个测试失败。
- 修复后该验收单独连跑 8 次全过（修复前约三次过一次），完整 `tools/browser_acceptance.sh` 12 套一次跑完通过。
- 放弃的方案：在测试里加等待 / 重试（掩盖问题，正式服务照样有）。

## 可能带来的新问题
- 只是放宽排队上限，不增加并发处理线程，没有额外资源占用；系统上限低于 128 时内核自动截断。
- 服务器前面有 nginx 反代时，nginx 本身会排队，线上之前未必触发；直接暴露端口（Docker 直连、本机模式以外的局域网访问）时可能偶发打不开或卡在加载中，这次一并消除。

## 过渡检查
- 不涉及界面与容器变化。
