"""Reuse barcodes explicitly confirmed against NDL releases in this ledger."""
from domain import release_medium
from .ndl_catalog import API_HOST, IDENT, REPOSITORY
from .release_catalog import barcode_twin


def local_barcode_candidates(store, barcode, medium='auto'):
    if store is None or medium not in ('auto', 'cd'):
        return []
    editions = {}
    for record in store.confirmed_barcode_records(barcode, barcode_twin(barcode)):
        info = record['releaseInfo']
        bib = info.get('ndlBibId', '')
        ident = 'ndl-' + bib
        if not IDENT.fullmatch(ident) or release_medium(info) not in ('cd', ''):
            continue
        saved = editions.get(ident)
        if saved and (saved['releaseInfo'].get('tracklist') or saved['releaseInfo'].get('media')):
            continue
        shared = {k: v for k, v in info.items() if k not in ('matrix', 'extras', 'observations', 'countryOverride')}
        editions[ident] = {
            'id': ident, 'source': 'ndl', 'identifierMatch': True,
            'title': record['title'], 'artist': record['artist'],
            'url': f'https://{API_HOST}/books/{REPOSITORY}{bib}',
            'releaseInfo': shared,
        }
    return list(editions.values())
