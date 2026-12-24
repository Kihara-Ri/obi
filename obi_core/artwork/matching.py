"""艺人匹配与专辑去重。"""
import re
import unicodedata
from difflib import SequenceMatcher
from cjkvariants import T2S


def normalized(text):
    # T→S 折叠让简体输入能对上繁体目录（周杰伦/周杰倫）；两侧同变换，只增容不改语义
    return ''.join(c for c in unicodedata.normalize('NFKC', text).casefold().translate(T2S) if c.isalnum())


def similarity(a, b):
    return SequenceMatcher(None, normalized(a), normalized(b)).ratio()


def artist_variants(artist):
    """Name forms worth trying: CV roles stripped, ＆/and members split, punctuation shed."""
    import re as _re
    base = unicodedata.normalize('NFKC', str(artist)).strip()
    out = [base]
    no_cv = _re.sub(r'\((?:CV\.?|cv)[:：]?\s*[^)]*\)', '', base)
    no_cv = _re.sub(r'\s+', ' ', no_cv).strip()
    if no_cv and no_cv != base: out.append(no_cv)
    for form in (no_cv or base, base):
        members = _re.split(r'[＆&]|※|、|/| x |×| X ', form)
        members = [m.strip() for m in members if m.strip()]
        if len(members) > 1:
            out.extend(members)
            out.append(' '.join(members))
    for v in list(out):
        shed = v.replace('!', '').replace('！', '').strip()
        if shed and shed not in out: out.append(shed)
    return [v for v in out if v]


def artist_matches(artist, who, loose=False):
    """Exact normalized equality, or fuzzy ≥ threshold against any variant."""
    who_n = normalized(who)
    if not who_n: return False
    threshold = 0.82 if loose else 0.9
    for v in artist_variants(artist):
        if normalized(v) == who_n: return True
        if similarity(v, who) >= threshold: return True
    return False


def album_key(title):
    """Ignore format/remaster labels, but preserve live/remix/deluxe identity."""
    title=re.sub(r'\s+-\s+(?:EP|Single)$','',title,flags=re.I)
    title=re.sub(r'\s*[\[(](?:(?:\d{4}\s+)?Remaster(?:ed)?(?:\s+\d{4})?)[\])]','',title,flags=re.I)
    return normalized(title)
