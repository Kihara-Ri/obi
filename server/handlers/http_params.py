"""普通 HTTP 查询参数解码。"""
from urllib.parse import parse_qs, urlsplit


def query(h):
    """URL 查询串 → 首值字典。浏览器 fetch 总是百分号编码；裸 UTF-8（如 curl 直连）按原字节recover。"""
    out = {}
    for key, values in parse_qs(urlsplit(h.path).query).items():
        fixed = []
        for v in values:
            try:
                fixed.append(v.encode('latin-1').decode('utf-8'))
            except (UnicodeEncodeError, UnicodeDecodeError):
                fixed.append(v)
        out[key] = fixed[0]
    return out
