"""HTTP 请求的来源检查、Cookie 会话与应用 Bearer 鉴权。"""
import re
from urllib.parse import urlsplit

from server.mcp import mcp_activity
from . import routes, static_files
from server.auth.oauth_protocol import APP_SCOPE
from server.auth.oauth_resources import APP_METADATA, APP_RESOURCE, challenge, ready


class RequestGuard:
    def trusted(self):
        """只认本机回环地址与（可选的）公网源；挡跨站脚本伪造与错误 Host。

        回环主机（127.0.0.1/localhost/::1）允许任意端口——Docker 端口映射时浏览器
        Host 是宿主机端口、容器内是另一端口。跨站防护不依赖这一条：Origin 必须
        命中白名单或与当前 Host 完全一致，Sec-Fetch-Site 挡跨站。
        """
        host = self.headers.get('Host', '')
        port = self.server.server_port
        origins = {f'http://127.0.0.1:{port}', f'http://localhost:{port}'}
        if self.services.public_origin: origins.add(self.services.public_origin)
        hostname = (urlsplit(f'//{host}').hostname or '').lower()
        loopback = hostname in ('127.0.0.1', 'localhost', '::1')
        allowed = {urlsplit(o).netloc for o in origins}
        if loopback: allowed.add(host)
        if host not in allowed:
            self.send({'error': '访问地址未配置'}, 403); return False
        origin = self.headers.get('Origin')
        if origin:
            onetloc = urlsplit(origin).netloc
            if onetloc not in allowed and not (loopback and onetloc == host):
                self.send({'error': '不允许跨站请求'}, 403); return False
        if self.headers.get('Sec-Fetch-Site') == 'cross-site':
            # Following an external link is a normal *top-level page navigation*,
            # not a cross-site API call. Keep the exception narrow: only the
            # two HTML entry points, GET, no Origin, and browser navigation
            # metadata. POST and every /api/ request remain CSRF-protected.
            page_navigation = (self.command == 'GET' and not origin
                and urlsplit(self.path).path in (static_files.ALIASES.keys() | routes.NAVIGATION_GET)
                and self.headers.get('Sec-Fetch-Mode') == 'navigate'
                and self.headers.get('Sec-Fetch-Dest') == 'document')
            if not page_navigation:
                self.send({'error': '不允许跨站请求'}, 403); return False
        return True

    def logged_in(self):
        return not self.services.auth or self.services.auth.valid(self.headers.get('Cookie'))

    def authorized(self, *, allow_bearer=True):
        if allow_bearer and urlsplit(self.path).path.startswith('/api/'):
            fields = self.headers.get_all('Authorization', [])
            if any(re.match(r'Bearer(?:[\s,]|$)', field, re.I | re.ASCII) for field in fields):
                return self.authorize_app(fields)
        if not self.logged_in():
            self.send({'error': '请登录后继续操作'}, 401)
            return False
        self.source, self.actor = '网页', '登录会话' if self.services.auth else '本机'
        return True

    def authorize_app(self, fields):
        svc = self.services
        root = svc.public_origin and ready(self, svc)
        token = re.fullmatch(r'Bearer +([A-Za-z0-9_-]{43})', fields[0], re.I | re.ASCII) if len(fields) == 1 else None
        grant = svc.oauth.access(token[1], root + APP_RESOURCE) if root and token else None
        if grant and APP_SCOPE in grant['scopes'].split():
            self.app_actor = f"iPhone · {grant['name'] or '未命名客户端'}"
            self.source, self.actor, self.connection = '原生应用', grant['name'] or 'iPhone', 'grant:' + grant['id']
            mcp_activity.seen('grant:' + grant['id'], clock=svc.oauth.clock, store=svc.oauth)
            return True
        self.send({'error': '需要有效的应用访问令牌'}, 401,
                  headers=challenge(root, 'invalid_token', metadata=APP_METADATA))
        return False

    def redirect_login(self, *, discard_fragment=False):
        # 页面与静态资源未登录走 302，由静态页模块选择绑定或登录入口；API 走 authorized() 的 401
        self.send_response(302)
        suffix = '#' if discard_fragment else ''
        self.send_header('Location', static_files.auth_page(self.services) + suffix)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', '0')
        self.end_headers()

    def session_cookie(self, token, logout=False):
        # 服务端会话 30 天滑动续期（security.valid）才是真正的门；cookie 寿命给足
        # 余量，避免仍在使用的设备因 cookie 先到期而被迫重新登录。
        return ('album_session=' + token + '; Path=/; HttpOnly; SameSite=Strict; Max-Age='
                + ('0' if logout else str(180 * 86400))
                + ('; Secure' if self.services.public_origin else ''))
