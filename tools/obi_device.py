"""Mac client for Obi's HTTPS device profile. No redirects, secret arguments or HTTP debug output."""
import fcntl
import gzip
import hashlib
import http.client
import json
import os
import re
import stat
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import urlencode, urlsplit


class Failure(Exception):
    pass


def post(root, path, data, bearer=None):
    # Only retry explicitly selected local ledger reads. Never replay OAuth or a write.
    safe = (path == '/mcp' and bearer and data.get('method') == 'tools/call'
            and data.get('params', {}).get('name') in ('list_domestic_inventory', 'get_xianyu_sync_status'))
    if not safe:
        return _post(root, path, data, bearer)
    for attempt in range(2):
        try:
            return _post(root, path, data, bearer, fast=True)
        except (TimeoutError, ConnectionError, http.client.IncompleteRead) as exc:
            if attempt:
                raise Failure('只读查询连接失败，已重试一次，请稍后再查。') from exc
            time.sleep(0.25)


def _post(root, path, data, bearer, *, fast=False):
    mime = 'application/json' if bearer else 'application/x-www-form-urlencoded'
    headers = {'Content-Type': mime}
    if bearer:
        headers['Authorization'] = 'Bearer ' + bearer
    if fast:
        headers['Accept-Encoding'] = 'gzip'
    conn = http.client.HTTPSConnection(urlsplit(root).netloc, timeout=6 if fast else 90 if bearer else 15)
    try:
        conn.request('POST', path, json.dumps(data) if bearer else urlencode(data), headers)
        response = conn.getresponse()
        raw = response.read()
        if response.status == 403:
            raise Failure('该连接缺少所需权限，请核对版本和手机授权。')
        if response.status not in (200, 400, 429):
            raise Failure('请求失败，请检查 HTTPS 地址、Obi 版本与授权状态。')
        if response.getheader('Content-Encoding') == 'gzip':
            raw = gzip.decompress(raw)
        result = json.loads(raw) if raw else {}
        if response.status != 200 and not result.get('error'):
            raise Failure('请求未成功。')
        return result
    finally:
        conn.close()


class Client:
    def __init__(self, root, repair=False, library=False):
        self.root = root.removesuffix('/')
        if not re.fullmatch(r'https://[A-Za-z0-9.-]+(?::[0-9]{1,5})?', self.root):
            raise Failure('请输入 Obi 的 HTTPS 源地址。')
        key = hashlib.sha256(self.root.encode()).hexdigest()
        self.folder = Path.home() / '.obi-codex'
        self.library = library
        self.file = self.folder / (('library-' if library else '') + ('repair-' if repair else '') + key)
        self.params = dict(resource=self.root + '/mcp', client_id='obi-codex-' + key[:20])
        self.repair = repair
        self.scope = ('reserve:read catalog:read reserve:repair' if repair else
                      'reserve:read catalog:read reserve:add reserve:edit')

        if library:
            from server.auth.oauth_device import LIBRARY
            self.scope = LIBRARY

    @contextmanager
    def locked(self):
        self.folder.mkdir(mode=0o700, exist_ok=True)
        info = self.folder.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise Failure('请检查 ~/.obi-codex 目录所有者与权限（700）。')
        with self.file.with_suffix('.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            yield

    def save(self, data, *, renewing=False):
        allowed = [self.scope]
        if renewing and not self.repair and not self.library: allowed.append('reserve:read reserve:write')
        if data.get('scope') not in allowed or not data.get('access_token') or data.get('token_type') != 'Bearer':
            raise Failure('未取得所需授权，请重新登录。')
        data['until'] = time.time() + data['expires_in']
        with tempfile.NamedTemporaryFile(dir=self.folder, mode='w', delete=False) as f:
            try:
                json.dump(data, f)
                f.flush()
                os.fsync(f.fileno())
                os.replace(f.name, self.file)
            finally:
                Path(f.name).unlink(missing_ok=True)

    def login(self):
        start = time.monotonic()
        reply = post(self.root, '/oauth/device/start', dict(self.params, scope=self.scope))
        if reply.get('error'):
            raise Failure('申请失败，请检查服务器配置或稍后再试。')
        link, code = reply['verification_uri_complete'], reply['user_code']
        prefix = self.root + '/oauth/consent#device='
        if not re.fullmatch(re.escape(prefix) + r'[\w-]{43}', link, re.ASCII) or not re.fullmatch('[A-F0-9]{4}-[A-F0-9]{4}', code):
            raise Failure('审批链接或核对码无效。')
        print(f'请用 iPhone Safari 打开（10 分钟内有效）\n{link}\n核对码 {code}', flush=True)
        delay = max(5, reply['interval'])
        deadline = start + min(600, reply['expires_in'])
        while time.monotonic() + delay < deadline:
            time.sleep(delay)
            if time.monotonic() >= deadline:
                break
            try:
                result = post(self.root, '/oauth/device/poll', dict(self.params, device_code=reply['device_code']))
            except (OSError, http.client.HTTPException):
                delay = min(60, delay * 2)
                continue
            error = result.get('error')
            if not error:
                with self.locked():
                    self.save(result)
                print('Obi 账本授权已就绪。' if self.library else 'Obi 委托授权已就绪。')
                return
            if error == 'slow_down':
                delay += 5
            elif error == 'access_denied':
                raise Failure('手机已拒绝。')
            elif error != 'authorization_pending':
                raise Failure('申请已失效或已撤销。')
        raise Failure('申请超时，请重新发起。')

    def load(self):
        if not self.file.exists():
            raise Failure('请先在 Mac 发起 Obi 手机审批。')
        return json.loads(self.file.read_text())

    def access(self):
        with self.locked():
            data = self.load()
            if data['until'] <= time.time() + (15 if data.get('refresh_token') else 0):
                if not data.get('refresh_token'):
                    raise Failure('本次授权已到期，请重新审批。')
                data = post(self.root, '/oauth/token', dict(self.params, grant_type='refresh_token',
                                                           refresh_token=data['refresh_token']))
                self.save(data, renewing=True)
            return data['access_token']

    def logout(self):
        with self.locked():
            data = self.load()
            post_result = post(self.root, '/oauth/revoke', dict(self.params, token=data.get('refresh_token') or data['access_token']))
            if post_result:
                raise Failure('撤销失败，请在 Obi 设置中撤销。')
            self.file.unlink()
