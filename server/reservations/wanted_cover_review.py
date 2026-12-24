"""Agent follow-up for missing catalogue artwork. Only accept connection-bound search results."""
from concurrent.futures import wait
from covers import album_key, normalized
from domain import ValidationError
from domain_reservations import _text
from server.cover_store import source
from .wanted_artwork import _FRONT, _WORKERS

GUIDE = ('委托或想要缺图、图片不可读或返回 coverFollowUp 时，由你主动 search_covers，换原文、别名及 JP/US 区域重查。'
         '必要时用公开网页查唱片公司、艺人官网、MusicBrainz 或 Discogs，只搜公开作品信息。看实际正面图，对照用户原图、艺人、专辑、年份，排除现场、同名异作与错误版图。'
         '在已授权的登记或补图范围内，可靠命中后用 repair_wanted_metadata 的 expected、coverCandidate、coverEvidence 预览，仅封面符合时提交 plan 并回读。'
         '年份不同须说明再版等差异，核实同作品且图案相符才可选。暂时不可读先复查，不覆盖好图。没有把握则留空或保留原图。向用户说明自动取图问题、补查来源、选择依据、是否已保存，未解决时说明原因并给出可核实的候选链接。不要写入备注。')


def probe(cache, url):
    try:
        return 'ok' if cache.get(url) else 'not_found'
    except Exception:
        return 'unverified'


def check_urls(svc, items, timeout=4):
    # No network under the global write lock. Check the exact URLs frozen in the plan.
    cache = getattr(svc, 'cover_store', None)
    urls = {row['cover'] for row in items if row.get('cover')}
    if not cache or not getattr(svc, 'covers', None):
        return {url: 'unverified' for url in urls}
    tasks = {_WORKERS.submit(probe, cache, url): url for url in urls}
    if not tasks: return {}
    done, pending = wait(tasks, timeout=timeout)
    for job in pending: job.cancel()
    return {url: job.result() if job in done else 'unverified' for job, url in tasks.items()}


def follow_up(plan, rows):
    tasks = []
    for row in rows:
        url = row.get('cover')
        state = plan.get('artChecks', {}).get(url, 'unverified') if url else 'missing'
        if state != 'ok':
            tasks.append(dict(id=row['id'], artist=row['artist'], title=row['title'],
                              year=row.get('year'), reason=state))
    return dict(items=tasks, instructions=GUIDE) if tasks else None


def reviewed(h, svc, item, request):
    if 'catalog:read' not in h.mcp_caller[1]:
        raise ValidationError('补封面需要 catalog:read')
    if set(request) != {'expected', 'coverCandidate', 'coverEvidence'}:
        raise ValidationError('选图只传 expected、coverCandidate 和 coverEvidence')
    evidence = _text(request['coverEvidence'], '封面核对依据', 400, True)
    ref = svc.operation_refs.read(h.operation_principal, 'art', request['coverCandidate'])
    art = ref['value']
    if not (art.get('exact') and normalized(item['artist']) and album_key(item['title'])
            and normalized(item['artist']) == normalized(art.get('artist', ''))
            and album_key(item['title']) == album_key(art.get('title', ''))):
        raise ValidationError('封面作品或艺人不符，请重新核对')
    cache = svc.cover_store
    if not cache: raise ValidationError('当前无法验证图片')
    old = item.get('cover')
    if old:
        canonical = f"https://coverartarchive.org/release-group/{item.get('albumId')}/front-250"
        if (item.get('source') != 'musicbrainz' or old != canonical
                or request['expected'].get('cover') != old or probe(cache, old) != 'not_found'):
            raise ValidationError('保留原封面，仅可替换已确认无图的默认作品地址')
    url = art.get('thumbnail') or ''
    if match := _FRONT.fullmatch(url):
        url = f'https://coverartarchive.org/release/{match[1]}/front-500'
    if not url or len(url) > 500 or url == old or probe(cache, source(url)) != 'ok':
        raise ValidationError('候选封面无法读取，请另选已核实的图片')
    proof = {key: art.get(key) for key in ('provider', 'artist', 'title', 'year')}
    return url, dict(proof, evidence=evidence)
