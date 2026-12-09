"""MCP 连接的最近活动时间：每次 /mcp 鉴权通过时记一下，设置页显示「几分钟前」。

只放内存（服务重启后清空），不为每个请求写盘。网页授权另有令牌签发时间兜底（见 oauth_store.grants）。
键：手工令牌 'client:<名称>'，网页授权 'grant:<授权 id>'。
"""
import threading
import time

_SEEN = {}
_LOCK = threading.Lock()


def seen(key, clock=time.time):
    with _LOCK:
        _SEEN[key] = int(clock())


def last(key):
    with _LOCK:
        return _SEEN.get(key)
