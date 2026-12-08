"""找专辑展开一张专辑时的「这张是什么」：风格、评分、一段维基百科简介（2026-12-08 用户：不用列那么多版本，
换点能快速了解陌生专辑的信息）。

- MusicBrainz 专辑（release-group）：inc=genres+ratings+url-rels → 风格（按票数取前 5）、评分（5 分制与票数）、
  关联的 Wikidata / 维基百科链接。经全应用共用的 MusicBrainz 客户端（共用节流），限流短冷却时等一下再试，最多 3 次。
- 简介：有 Wikidata 就查它的维基站点链接，中文优先（zh-cn 简体），其次英文、日文；没有链接（含 Discogs 来源）时在英文维基
  按「专辑名 艺人 album」搜一次，只认描述里写明是这位艺人的专辑的那条，宁缺毋滥。
- 维基失败不算整体失败：有风格 / 评分就照常返回，complete=False 表示这次没读全（路由层不把残缺结果长期存盘）。
"""
import json
import time
from urllib.parse import quote, unquote, urlencode
from urllib.request import Request, urlopen

from musicbrainz import is_uuid

USER_AGENT = 'Obi/2.4 (personal CD catalog; local instance)'
WIKI_LANGS = ('zh', 'en', 'ja')
MAX_BODY = 1_000_000
EXTRACT_MAX = 600
GENRES_MAX = 5


def get_json(url, lang=None, timeout=8.0):
    headers = {'User-Agent': USER_AGENT, 'Accept': 'application/json'}
    if lang == 'zh': headers['Accept-Language'] = 'zh-cn'   # 中文维基按简体返回
    with urlopen(Request(url, headers=headers), timeout=timeout) as r:
        body = r.read(MAX_BODY + 1)
    if len(body) > MAX_BODY: raise ValueError('响应过大')
    return json.loads(body)


def _bare(s):
    words = str(s or '').casefold().split()
    return ' '.join(words[1:] if words[:1] == ['the'] else words)


def _mb_group(mb, ident, sleep=time.sleep):
    from musicbrainz import RateLimited
    for attempt in range(3):
        try:
            return mb.get('release-group/' + ident, {'inc': 'genres+ratings+url-rels', 'fmt': 'json'})
        except RateLimited:
            wait = mb.cooldown_remaining()
            if attempt == 2 or not 0 <= wait <= 6: raise
            sleep(wait + 0.3)


def _summary(lang, title, fetch):
    data = fetch(f'https://{lang}.wikipedia.org/api/rest_v1/page/summary/' + quote(title.replace(' ', '_'), safe=''), lang)
    text = str(data.get('extract') or '').strip()
    if not text or data.get('type') == 'disambiguation': return None
    if len(text) > EXTRACT_MAX: text = text[:EXTRACT_MAX].rsplit(' ', 1)[0].rstrip('，,。. ') + '…'
    url = ((data.get('content_urls') or {}).get('mobile') or {}).get('page') or f'https://{lang}.wikipedia.org/wiki/' + quote(title)
    return {'text': text, 'lang': lang, 'url': url}


def _from_wikidata(qid, fetch):
    data = fetch('https://www.wikidata.org/w/api.php?' + urlencode({
        'action': 'wbgetentities', 'ids': qid, 'props': 'sitelinks', 'format': 'json',
        'sitefilter': '|'.join(l + 'wiki' for l in WIKI_LANGS)}), None)
    links = ((data.get('entities') or {}).get(qid) or {}).get('sitelinks') or {}
    for lang in WIKI_LANGS:
        page = (links.get(lang + 'wiki') or {}).get('title')
        if page:
            found = _summary(lang, page, fetch)
            if found: return found
    return None


def _from_search(title, artist, fetch):
    if not title or not artist: return None
    data = fetch('https://en.wikipedia.org/w/rest.php/v1/search/page?' + urlencode({'q': f'{title} {artist} album', 'limit': 3}), 'en')
    for page in data.get('pages') or []:
        desc = _bare(page.get('description'))
        if 'album' in desc and _bare(artist) in desc and _bare(title) in _bare(page.get('title')):
            return _summary('en', page.get('key') or page.get('title') or '', fetch)
    return None


def album_about(mb, source, ident, title='', artist='', fetch=get_json, sleep=time.sleep):
    """→ {genres: [..], rating: {value, votes}|None, intro: {text, lang, url}|None, complete: bool}"""
    from musicbrainz import SourceUnavailable
    genres, rating, qid, wiki_url, complete = [], None, None, None, True
    if source == 'musicbrainz' and is_uuid(ident):
        try:
            g = _mb_group(mb, ident, sleep) or {}
        except SourceUnavailable:
            g, complete = {}, False
        ranked = sorted((x for x in g.get('genres') or [] if isinstance(x, dict) and x.get('name')),
                        key=lambda x: -int(x.get('count') or 0))
        genres = [str(x['name']) for x in ranked[:GENRES_MAX]]
        r = g.get('rating') or {}
        if isinstance(r.get('value'), (int, float)) and int(r.get('votes-count') or 0) > 0:
            rating = {'value': round(float(r['value']), 1), 'votes': int(r['votes-count'])}
        for rel in g.get('relations') or []:
            target = ((rel or {}).get('url') or {}).get('resource') or ''
            if rel.get('type') == 'wikidata' and '/wiki/Q' in target: qid = target.rsplit('/', 1)[-1]
            elif rel.get('type') == 'wikipedia' and 'wikipedia.org/wiki/' in target: wiki_url = target
    intro = None
    try:
        if qid: intro = _from_wikidata(qid, fetch)
        elif wiki_url:
            host, page = wiki_url.split('//', 1)[-1].split('/wiki/', 1)
            intro = _summary(host.split('.')[0], unquote(page), fetch)
        else: intro = _from_search(title, artist, fetch)
    except Exception:   # 维基一时连不上：只是少一段简介
        complete = False
    return {'genres': genres, 'rating': rating, 'intro': intro, 'complete': complete}
