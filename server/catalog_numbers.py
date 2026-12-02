"""Query spellings and exact comparison for release catalog numbers."""
import re
from unicodedata import normalize


_DASHES = str.maketrans(dict.fromkeys('‐‑‒–—―−', '-'))
_SIMPLE_NUMBER = re.compile(r'([A-Z]{1,8})(?: *- *)? *([0-9]{1,10})')


def catalog_number_text(value):
    """Fold keyboard typography without changing the displayed catalog number."""
    return ' '.join(normalize('NFKC', str(value or '')).translate(_DASHES).split())


def catalog_number_key(value):
    return re.sub(r'[^\w]', '', catalog_number_text(value)).casefold()


def catalog_number_keys(value):
    return {catalog_number_key(part) for part in str(value or '').split(' / ')} - {''}


def catalog_number_queries(value):
    text = catalog_number_text(value)
    canonical = text.upper()
    simple = _SIMPLE_NUMBER.fullmatch(canonical)
    if simple:
        prefix, digits = simple.groups()
        with_dash = f'{prefix}-{digits}'
        compact = prefix + digits
        spaced = f'{prefix} {digits}'
        if len(prefix) == 4 and len(digits) <= 5:
            return with_dash, compact, spaced
        return tuple(dict.fromkeys((re.sub(r' *- *', '-', canonical), with_dash, compact, spaced)))
    return tuple(dict.fromkeys((re.sub(r' *- *', '-', canonical), canonical, text)))
