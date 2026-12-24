"""MusicBrainz 发行目录的 HTTP 请求与错误转换。"""
import json
from urllib.error import HTTPError, URLError
from urllib.request import Request, build_opener, HTTPRedirectHandler
from domain import ValidationError


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def read_json(url, timeout=35):
    headers = {'User-Agent':'Obi/1.0 (personal CD catalog)', 'Accept':'application/json'}
    try:
        with build_opener(NoRedirect()).open(Request(url, None, headers), timeout=timeout) as response:
            body = response.read(2 * 1024 * 1024 + 1)
        if len(body) > 2 * 1024 * 1024: raise ValidationError('服务响应过大')
        return json.loads(body)
    except HTTPError as exc:
        labels = {429:'服务限流，请稍后重试'}
        raise ValidationError(labels.get(exc.code, f'服务返回 HTTP {exc.code}')) from None
    except (URLError, TimeoutError, OSError):
        raise ValidationError('无法连接服务或请求超时，请检查网络后重试') from None
    except (ValueError, UnicodeError):
        raise ValidationError('服务没有返回有效 JSON') from None
