"""副本 → 作品（release-group）的精确对应：先看 MusicBrainz 发行版 ID，没有再看条码。

一个 MusicBrainz 发行版只属于一个作品：副本存了发行版 ID，就能不看标题地确定它是哪部作品。
没有发行版 ID（Discogs / 手动录入）但有条码的，在 MusicBrainz 按条码查发行版：码完全相同
（12 位 UPC-A 与补零的 13 位 EAN 视为同一个码）的发行版都属于同一部作品才算对上；分属多部作品
或查不到的，交给用户确认（2026-11-30 用户定案）。只有唱片编号的不查。
对应关系只缓存在 artist-cache/release-groups-of-releases.json（可随时重建，不进备份），不写账本。
"""
import re
import time

from musicbrainz import BadSource, RateLimited, SourceNotFound, SourceUnavailable, is_uuid

CACHE_NAME = 'release-groups-of-releases.json'
MISS_TTL = 30 * 86400   # 来源查无结果 / 对到多部作品：30 天后再核对一次
CHECK_LIMIT = 10        # 每次请求最多向来源核对的标识数（节流 1.1s/次，约 11 秒）
COOLDOWN_WAITS = 3      # 来源限流冷却很短（常见约 1 秒）：同一次核对里最多等几回冷却再继续
COOLDOWN_MAX = 5.0      # 冷却超过这个秒数就不等了，返回错误交给界面稍后重试


def release_id_of(record):
    info = record.get('releaseInfo') or {}
    rid = info.get('musicBrainzReleaseId') if isinstance(info, dict) else None
    return rid.lower() if is_uuid(rid) else None


def barcode_of(record):
    """条码去掉非数字和前导零（UPC-A 与补零的 EAN-13 归为同一个码）；8–14 位才算。"""
    info = record.get('releaseInfo') or {}
    digits = re.sub(r'\D', '', str(info.get('barcode') or '')) if isinstance(info, dict) else ''
    return digits.lstrip('0') if 8 <= len(digits) <= 14 else None


def identity_of(record):
    """缓存键：发行版 ID 原样；没有发行版 ID 时用 'barcode:<码>'；都没有为 None。"""
    rid = release_id_of(record)
    if rid: return rid
    code = barcode_of(record)
    return 'barcode:' + code if code else None


class ReleaseGroupIndex:
    """标识 → 作品 ID 的文件缓存；读写都经 ArtistService 的 JSON 工具。"""

    def __init__(self, service):
        self.svc = service
        self.path = service.cache_dir / CACHE_NAME

    def _load(self):
        data = self.svc._read_json_file(self.path) or {}
        entries = data.get('releases')
        return entries if isinstance(entries, dict) else {}

    def _known(self, entry):
        if not isinstance(entry, dict): return False
        if is_uuid(entry.get('rg')): return True
        return entry.get('rg') is None and self.svc._fresh(entry, MISS_TTL)

    def groups(self, records):
        """{副本 ID: 作品 ID}，只含已核对且唯一对上作品的副本。"""
        entries = self._load()
        out = {}
        for r in records:
            key = identity_of(r)
            entry = entries.get(key) if key else None
            if self._known(entry) and entry.get('rg'):
                out[r['id']] = entry['rg'].lower()
        return out

    def states(self, records):
        """{副本 ID: 核对状态}：unchecked 待核对 / matched 已对上 / ambiguous 条码对到多部作品 /
        unmatched 来源查不到 / none 没有发行版 ID 也没有条码。给界面说明「为什么待确认」。"""
        entries = self._load()
        out = {}
        for r in records:
            key = identity_of(r)
            entry = entries.get(key) if key else None
            if not key: out[r['id']] = 'none'
            elif not self._known(entry): out[r['id']] = 'unchecked'
            elif entry.get('rg'): out[r['id']] = 'matched'
            else: out[r['id']] = 'ambiguous' if entry.get('groups') else 'unmatched'
        return out

    def pending(self, records):
        """尚未核对的标识（去重、保序）。"""
        entries = self._load()
        seen = []
        for r in records:
            key = identity_of(r)
            if key and key not in seen and not self._known(entries.get(key)):
                seen.append(key)
        return seen

    def _lookup(self, key):
        if not key.startswith('barcode:'):
            data = self.svc._single('release-rg:' + key, lambda: self.svc.mb.get(
                'release/' + key, {'inc': 'release-groups', 'fmt': 'json'}))
            group = data.get('release-group') if isinstance(data, dict) else None
            rg = group.get('id') if isinstance(group, dict) else None
            return {'rg': rg.lower() if is_uuid(rg) else None}
        code = key.split(':', 1)[1]
        twins = [code.zfill(12), code.zfill(13)] if len(code) <= 13 else [code]
        query = 'barcode:(' + ' OR '.join(dict.fromkeys(twins)) + ')'
        data = self.svc._single('barcode-rg:' + code, lambda: self.svc.mb.get(
            'release', {'query': query, 'fmt': 'json', 'limit': '100'}))
        groups = []
        for rel in (data.get('releases') if isinstance(data, dict) else None) or []:
            if not isinstance(rel, dict): continue
            if re.sub(r'\D', '', str(rel.get('barcode') or '')).lstrip('0') != code: continue  # 检索是模糊的：只认同码
            group = rel.get('release-group')
            rg = group.get('id').lower() if isinstance(group, dict) and is_uuid(group.get('id')) else None
            if rg and rg not in groups: groups.append(rg)
        if len(groups) == 1: return {'rg': groups[0]}
        return {'rg': None, 'groups': groups} if groups else {'rg': None}

    def check(self, records, limit=CHECK_LIMIT):
        """向来源核对至多 limit 个未知标识；返回 (剩余未核对数, 错误文字或 None)。"""
        todo = self.pending(records)
        error = None
        done = {}
        waits = 0
        queue = list(todo[:limit])
        while queue:
            key = queue[0]
            try:
                entry = self._lookup(key)
            except SourceNotFound:
                entry = {'rg': None}
            except RateLimited as exc:
                # 打开艺人页时作品目录也在读同一来源，常撞上 503 的短冷却：等过去再试，不当失败
                remaining = self.svc.mb.cooldown_remaining()
                if waits < COOLDOWN_WAITS and remaining <= COOLDOWN_MAX:
                    waits += 1
                    time.sleep(remaining + 0.2)
                    continue
                error = str(exc)
                break
            except (SourceUnavailable, BadSource) as exc:
                error = str(exc)
                break
            queue.pop(0)
            done[key] = {**entry, 'ts': self.svc._wall()}
        if done:
            entries = self._load()
            entries.update(done)
            self.svc._write_json_file(self.path, {'releases': entries})
        return len(todo) - len(done), error
