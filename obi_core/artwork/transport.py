"""封面安全跳转、按主机限流与响应缓存。"""
from contextlib import closing
import sqlite3
from urllib.error import HTTPError
import json
import threading
import time
from urllib.parse import urlsplit
from urllib.request import Request, HTTPRedirectHandler
from domain import ValidationError
from musicbrainz import SourceUnavailable as MBSourceUnavailable, BadSource as MBBadSource


def artwork_url(url):
    p = urlsplit(url)
    hosts = ('archive.org', 'coverartarchive.org', 'cdn-images.dzcdn.net')
    allowed = (p.hostname and (p.hostname.endswith('.mzstatic.com') or p.hostname.endswith('.archive.org')
               or p.hostname.endswith('.bcbits.com') or p.hostname in hosts))
    if p.scheme != 'https' or not p.hostname or not allowed or p.username or p.password or p.port not in (None,443):
        raise ValidationError('封面来源不是受支持的图片地址')
    return url


class SafeRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if urlsplit(req.full_url).hostname in ('itunes.apple.com','musicbrainz.org'):
            if urlsplit(newurl).hostname != urlsplit(req.full_url).hostname or urlsplit(newurl).scheme != 'https':
                raise ValidationError('封面服务返回了不支持的跳转')
        else:
            artwork_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class CoverTransport:
    def read(self, url, limit):
        try:
            with self.opener.open(Request(url, headers={'User-Agent':'AlbumLedger/1.1 (personal local album inventory)','Accept':'application/json,image/*'}), timeout=12) as response:
                data = response.read(limit + 1)
                if len(data) > limit: raise ValidationError('封面文件过大，请改用手动上传')
                return data
        except HTTPError as exc:
            if exc.code == 404 and urlsplit(url).hostname == 'coverartarchive.org': return b'{}'
            raise ValidationError('封面资料库暂时不可用，请稍后重试') from exc
        except ValidationError:
            raise
        except Exception as exc:
            raise ValidationError('暂时无法连接封面服务，请稍后重试或手动上传') from exc

    def host_lock(self, host):
        with self.host_locks_guard:
            return self.host_locks.setdefault(host, threading.Lock())

    def cached_response(self, url):
        with self.cache_lock:
            hit = self.responses.get(url)
            if not hit and self.cache_path:
                with closing(sqlite3.connect(self.cache_path)) as db, db:
                    row = db.execute('SELECT at,data FROM responses WHERE url=?',(url,)).fetchone()
                    if row: hit = (row[0],json.loads(row[1]))
            if hit and time.time()-hit[0] < 7*86400: return hit[1]
        return None

    def metadata(self, url):
        """Cache source responses across albums/restarts; pace real network calls per source host,
        so iTunes and MusicBrainz / Cover Art Archive requests can run in parallel."""
        hit = self.cached_response(url)
        if hit is not None: return hit
        host=urlsplit(url).hostname
        with self.host_lock(host):
            hit = self.cached_response(url)   # 排队期间别的线程可能已取回同一资源
            if hit is not None: return hit
            if self.mb is not None and host == 'musicbrainz.org':
                # MusicBrainz 的节流交给共用客户端（含 429/503 冷却），本服务不再自行计时
                try:
                    result = self.mb.get_url(url)
                    if not isinstance(result, dict): raise MBBadSource('封面资料库返回了无效数据')
                except MBSourceUnavailable as exc:
                    raise ValidationError('封面资料库暂时不可用，请稍后重试') from exc
                except MBBadSource as exc:
                    raise ValidationError('封面资料库返回了无效数据') from exc
            else:
                interval=3.1 if host=='itunes.apple.com' else 1.1
                time.sleep(max(0,interval-(time.monotonic()-self.last_request.get(host,0))))
                self.last_request[host]=time.monotonic()
                try:
                    result=json.loads(self.read(url,4*1024*1024))
                    if not isinstance(result,dict): raise ValueError()
                except ValidationError:
                    raise
                except (ValueError,TypeError) as exc:
                    raise ValidationError('封面资料库返回了无效数据') from exc
        with self.cache_lock:
            self.responses[url]=(time.time(),result)
            if self.cache_path:
                with closing(sqlite3.connect(self.cache_path)) as db, db:
                    db.execute('INSERT OR REPLACE INTO responses VALUES(?,?,?)',(url,time.time(),json.dumps(result)))
        return result
