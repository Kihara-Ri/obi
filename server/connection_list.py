"""「已连接」列表的分组与闲置判断。网页和 iOS 共用这一份结果，不各自推算。

group：同一客户端的多次授权。客户端名称是自报的，所以还要资源和已验证的回调来源都相同。
idle：'superseded' 同一客户端后来又批准了长期授权，且这条从那以后没再用过；
      'unused' 连续 IDLE_DAYS 天没有用过；空串表示在用。只作提示，撤销始终由本人决定。
"""
from datetime import datetime
from urllib.parse import urlsplit

from .oauth_resources import APP_RESOURCE
from .oauth_protocol import LOOPBACK

IDLE_DAYS = 30
MARKS = {'chatgpt.com': 'GPT', 'claude.ai': 'CL', 'claude.com': 'CL'}


def callback(uri):
    """回调来源：域名、本机，或应用自有协议名。端口不计，本机客户端每次授权端口都会变。"""
    parts = urlsplit(uri or '')
    if parts.hostname:
        return '本机' if parts.hostname in LOOPBACK else parts.hostname
    return parts.scheme or '本机'


def created(client):
    try:
        return int(datetime.fromisoformat((client.get('createdAt') or '').replace('Z', '+00:00')).timestamp())
    except ValueError:
        return 0


def _used(row, since):
    return max(row.get('lastUsed') or 0, since)


def _unused(used, now):
    return 'unused' if now - used >= IDLE_DAYS * 86400 else ''


def annotate(grants, clients, now):
    newest = {}
    for grant in grants:
        source = callback(grant['redirectUri'])
        app = grant['resource'].endswith(APP_RESOURCE)
        grant['source'] = source
        grant['mark'] = 'iOS' if app else MARKS.get(source) or ('>_' if source == '本机' else '')
        grant['group'] = '\n'.join((grant['name'] or '', grant['resource'], source))
        if grant['expiresAt'] is None:
            newest[grant['group']] = max(newest.get(grant['group'], 0), grant['createdAt'])
    for grant in grants:
        used = _used(grant, grant['createdAt'])
        if grant['expiresAt'] is not None:
            grant['idle'] = ''          # 仅本次的授权十几分钟后自行消失
        elif newest[grant['group']] > used:
            grant['idle'] = 'superseded'
        else:
            grant['idle'] = _unused(used, now)
    for client in clients:
        since = created(client)
        if (client.get('lastUsed') or 0) < since:
            client['lastUsed'] = None   # 换令牌或同名重签之前的记录，不算这枚令牌的
        client['idle'] = _unused(_used(client, since), now)
