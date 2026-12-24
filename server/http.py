"""请求管线：安全响应头、Host/Origin 校验、登录检查与路由分发。

路由本身在 http_endpoints.py 的表里；本文件不出现任何具体接口。
"""
import gzip
import json
import tempfile
from http.server import BaseHTTPRequestHandler
from urllib.parse import urlsplit

from audit_actor import acting_as
from domain import ValidationError, ConflictError
from server.handlers import activity_http
from . import idempotency, routes, static_files, write_control
from .http_guard import RequestGuard

# img-src 含 blob:：详情页实物照片缩略图用本地 blob 地址显示，与保存预取共用一份下载（2026-12-09）
CSP = ("default-src 'self'; img-src 'self' data: blob: https://*.mzstatic.com https://archive.org "
       "https://*.archive.org https://coverartarchive.org https://*.dzcdn.net https://*.bcbits.com; style-src 'self'; "
       "script-src 'self' 'unsafe-eval'; worker-src 'self' blob:; connect-src 'self'; "
       "frame-ancestors 'none'; base-uri 'none'")
MAX_BODY = 50 * 1024 * 1024
TIMEOUT = 60  # 单次 socket 读超时（秒）：慢客户端不占住线程
COMPRESSIBLE = ('application/json', 'text/', 'application/javascript', 'image/svg+xml', 'model/gltf-binary')
_GZIP_MEMO = {}          # ETag → 压缩结果：插件里的 GLB 动辄数 MB，同一份不必每个请求重压
_GZIP_MEMO_LIMIT = 48 * 1024 * 1024


def _gzip(data, etag):
    if not etag: return gzip.compress(data, 6)
    hit = _GZIP_MEMO.get(etag)
    if hit is None:
        hit = gzip.compress(data, 6)
        if sum(len(v) for v in _GZIP_MEMO.values()) + len(hit) > _GZIP_MEMO_LIMIT: _GZIP_MEMO.clear()
        _GZIP_MEMO[etag] = hit
    return hit


def make_handler(svc):
    class Handler(RequestGuard, BaseHTTPRequestHandler):
        services = svc
        timeout = TIMEOUT
        protocol_version = 'HTTP/1.1'  # Content-Length 全程齐备，keep-alive 省去每请求重握手

        def handle_one_request(self):
            # HTTP keep-alive 会复用 Handler，每次请求重新确定审计调用方。
            self.app_actor = None
            activity_http.begin(self)
            super().handle_one_request()

        # ── 响应 ──
        def send(self, data, status=200, mime='application/json; charset=utf-8', filename=None,
                 headers=None, cache=None, etag=None):
            receipt_id = activity_http.finish(self, svc, data, status)
            if receipt_id:
                headers = {**(headers or {}), 'Obi-Receipt-Id': receipt_id}
            if not isinstance(data, bytes):
                data = json.dumps(data, ensure_ascii=False).encode() if 'json' in mime else str(data).encode()
            # 文本类大响应按客户端能力 gzip：state JSON 与构建产物是打开网页的主要流量
            if (len(data) >= 1024 and 'gzip' in self.headers.get('Accept-Encoding', '')
                    and mime.startswith(COMPRESSIBLE)):
                data = _gzip(data, etag)
                encoding = 'gzip'
            else:
                encoding = ''
            self.send_response(status)
            self.send_header('Content-Type', mime)
            self.send_header('Content-Length', str(len(data)))
            self.send_header('X-Content-Type-Options', 'nosniff')
            self.send_header('Cache-Control', cache or 'no-store')
            if etag: self.send_header('ETag', etag)
            if encoding:
                self.send_header('Content-Encoding', 'gzip')
                self.send_header('Vary', 'Accept-Encoding')
            self.send_header('Content-Security-Policy', CSP)
            if filename: self.send_header('Content-Disposition', f'attachment; filename="{filename}"')
            for k, v in (headers or {}).items(): self.send_header(k, v)
            self.end_headers(); self.wfile.write(data)

        def not_modified(self, etag, cache='no-store'):
            self.send_response(304)
            self.send_header('ETag', etag)
            self.send_header('Cache-Control', cache)
            self.end_headers()

        # ── 分发 ──
        def do_GET(self):
            if not self.trusted(): return
            path = urlsplit(self.path).path
            found = routes.resolve_get(path)
            if found or path.startswith('/api/'):
                if not found:
                    if self.authorized(allow_bearer=False):
                        return self.send({'error': '接口不存在'}, 404)
                    return
                fn, access = found
                if not routes.authorize(self, svc, access): return
                try:
                    write_control.recover(svc)
                    with acting_as(self.app_actor):
                        return fn(self, svc)
                except ConflictError as e:
                    return self.send({'error': str(e)}, 409)
                except (ValidationError, ValueError, TypeError, KeyError) as e:
                    return self.send({'error': str(e)}, 400)
                except Exception:
                    import traceback; traceback.print_exc()
                    return self.send({'error': '读取失败，请重试'}, 500)
            if path == '/mcp':   # 只做无状态 JSON 响应，不开 SSE 流（D-051）
                return self.send({'error': 'MCP 入口只接受 POST'}, 405, headers={'Allow': 'POST'})
            # 服务端登录门：未登录只放行登录页及其依赖（static_files.PUBLIC）
            if not self.logged_in() and path not in static_files.PUBLIC:
                return self.redirect_login()
            return static_files.serve(self, path, svc)

        def upload(self, fn, limit, access, length):
            """整文件上传（routes.UPLOAD）：先验来源与登录，再把请求体分块写进数据目录里的临时文件，交给处理函数。"""
            self.close_connection = True   # 出错时可能没读完请求体，不复用连接
            if not self.trusted() or not routes.authorize(self, svc, access): return
            # 只收非「简单请求」类型：跨站表单发不出来，和 JSON 接口同一道防线
            if self.headers.get('Content-Type', '').split(';')[0] not in ('application/zip', 'application/octet-stream'):
                return self.send({'error': '请使用二进制文件上传'}, 415)
            if not 0 < length <= limit:
                cap = f'{limit // 1024 ** 3} GB' if limit >= 1024 ** 3 else f'{limit // 1024 ** 2} MB'
                return self.send({'error': f'文件为空或超过 {cap}'}, 413)
            folder = svc.store.path.parent
            with tempfile.NamedTemporaryFile(prefix='.upload-', suffix='.zip', dir=folder) as f:
                left = length
                while left:
                    block = self.rfile.read(min(left, 1024 * 1024))
                    if not block: return self.send({'error': '上传中断，请重试'}, 400)
                    f.write(block); left -= len(block)
                f.flush()
                try:
                    write_control.recover(svc)
                    with acting_as(self.app_actor), write_control.WRITE_LOCK:
                        fn(self, svc, f.name)
                except ConflictError as e:
                    self.send({'error': str(e)}, 409)
                except (ValidationError, ValueError, TypeError, KeyError) as e:
                    self.send({'error': str(e)}, 400)
                except Exception:
                    import traceback; traceback.print_exc()
                    self.send({'error': '上传处理失败，请重试；输入内容仍保留'}, 500)

        def do_POST(self):
            # 先读完整请求体再分发：keep-alive 连接上未读的 body 字节会被误解析为下一个请求。
            # 无长度/超限的请求无法确定边界，读完响应即断开连接。
            try:
                length = int(self.headers.get('Content-Length', 0))
            except ValueError:
                length = -1
            path = urlsplit(self.path).path
            if path in routes.UPLOAD:
                return self.upload(*routes.UPLOAD[path], length)
            limit = routes.POST_LIMITS.get(path, MAX_BODY)
            raw = self.rfile.read(length) if 0 < length <= limit else None
            if raw is None: self.close_connection = True
            if not self.trusted(): return
            ctype = self.headers.get('Content-Type', '').split(';')[0]
            form = path in routes.FORM_POST
            if form and (ctype != 'application/x-www-form-urlencoded' or raw is None):
                return self.send({'error': 'invalid_request'}, 400, headers={'Pragma': 'no-cache'})
            if not form and ctype != 'application/json':
                return self.send({'error': '请使用 JSON 请求'}, 415)
            try:
                if raw is None: raise ValidationError('请求内容为空或超过允许大小')
                if form:
                    try:
                        body = routes.form_params(raw.decode('ascii'))
                    except ValueError:
                        return self.send({'error': 'invalid_request'}, 400, headers={'Pragma': 'no-cache'})
                else:
                    body = json.loads(raw)
                if not isinstance(body, dict): raise ValidationError('请求格式不正确')
                self.activity_body = body
                found = routes.resolve_post(path)
                if not found: return self.send({'error': '接口不存在'}, 404)
                fn, access, needs_lock = found
                if not routes.authorize(self, svc, access): return
                with acting_as(self.app_actor):
                    idempotency.dispatch(self, svc, path, raw, body, fn, needs_lock,
                                         session_json=access is True and not form)
            except Exception as e:
                idempotency.send_post_error(self, e)

        def log_request(self, code='-', size='-'):
            # OAuth state and signed downloads can occur in the query string.
            if str(code).startswith(('4', '5')):
                self.log_message('%s %s %s', self.command or '-', getattr(self, 'path', '-').partition('?')[0], code)
    return Handler
