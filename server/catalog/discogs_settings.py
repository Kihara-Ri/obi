"""Discogs 访问令牌（设置 · 高级 · 发行资料来源）。

Discogs 的检索接口必须带个人访问令牌；令牌存在数据目录 credentials/discogs.token（0600），
不进账本库、导出和备份。环境变量 DISCOGS_TOKEN 也可提供（优先用设置里存的）。
保存前先用令牌调 Discogs /oauth/identity 核对，核对通过才写入；接口只回状态和末四位，令牌不回传。
"""
import json
import os
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request

from domain import ValidationError

FILENAME = 'discogs.token'


def token_path(data_dir): return Path(data_dir) / 'credentials' / FILENAME


def load_token(data_dir):
    """设置里存的令牌，没有就用环境变量；都没有返回空串。"""
    try:
        saved = token_path(data_dir).read_text().strip() if data_dir else ''
    except OSError:
        saved = ''
    return saved or (os.environ.get('DISCOGS_TOKEN') or '').strip()


def _save(data_dir, token):
    path = token_path(data_dir)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix('.tmp')
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w') as f: f.write(token)
    os.replace(tmp, path)


def _identity(discogs, token):
    """用令牌问 Discogs 这是谁；令牌无效报错，网络不通也报错（不保存没核对过的令牌）。"""
    request = Request('https://api.discogs.com/oauth/identity', headers={
        'User-Agent': discogs.user_agent, 'Accept': 'application/json', 'Authorization': f'Discogs token={token}'})
    try:
        with discogs.opener.open(request, timeout=10) as response:
            data = json.loads(response.read(64 * 1024))
    except HTTPError as exc:
        raise ValidationError('Discogs 不认这个令牌，请检查是否复制完整' if exc.code in (401, 403)
                              else 'Discogs 暂时不可用，稍后再试') from None
    except (URLError, TimeoutError, OSError, ValueError):
        raise ValidationError('连不上 Discogs，令牌没有保存') from None
    return str(data.get('username') or '') if isinstance(data, dict) else ''


def _data_dir(svc):
    store = getattr(svc, 'store', None)
    return Path(store.path).parent if store is not None and getattr(store, 'path', None) else None


def status(svc):
    discogs = getattr(svc.releases, 'discogs', None)
    token = getattr(discogs, 'token', '') if discogs else ''
    data_dir = _data_dir(svc)
    saved = bool(data_dir) and token_path(data_dir).exists()
    return {'enabled': bool(token), 'hint': token[-4:] if token else '',
            'from': 'settings' if saved else ('env' if token else ''),
            'username': getattr(discogs, 'username', '') if discogs else '',
            'editable': bool(data_dir)}


def api_discogs(h, svc): h.send(status(svc))


def api_discogs_token(h, svc, body):
    """{token: '…'} 核对后保存并立即生效；{token: ''} 移除设置里存的令牌。"""
    discogs = getattr(svc.releases, 'discogs', None)
    data_dir = _data_dir(svc)
    if not discogs or not data_dir: raise ValidationError('这个版本不能在设置里配置 Discogs')
    token = body.get('token')
    if not isinstance(token, str) or len(token) > 200: raise ValidationError('令牌格式不对')
    token = token.strip()
    if token:
        if not token.isalnum(): raise ValidationError('令牌只含字母和数字，请检查是否复制完整')
        discogs.username = _identity(discogs, token)
        _save(data_dir, token)
    else:
        try: token_path(data_dir).unlink()
        except FileNotFoundError: pass
        discogs.username = ''
    discogs.set_token(load_token(data_dir))
    h.send(status(svc))
