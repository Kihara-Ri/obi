"""The listing queue starts from physical copies, independently of purchases or releases."""
import re
from contextlib import closing
from urllib.parse import parse_qs, urlsplit

from domain import ValidationError
from .agent_auth import scope_guard

PATH = '/api/inventory/domestic'
SCOPE = 'inventory:read'
PAGE_SIZE = 50
authorize_inventory = scope_guard(SCOPE, '国内实物库存')


def _copy(record):
    info = record.get('releaseInfo') or {}
    return {
        **{key: record[key] for key in ('id', 'artist', 'title', 'status')},
        'catalogNumber': info.get('catalogNumber'), 'format': info.get('format'),
        'listed': bool(record.get('listed')), 'photoCount': record.get('photoCount', 0),
        'photoRevision': record.get('photoRevision', 0),
    }


def domestic_inventory(store, offset):
    with closing(store.connect()) as db, db:
        db.execute('BEGIN')
        copies = [_copy(row) for row in store.rows(db, 'records') if row['status'] == 'domestic']
    copies.sort(key=lambda row: (row['artist'].casefold(), row['title'].casefold(), row['id']))
    end = offset + PAGE_SIZE
    return {'copies': copies[offset:end], 'totalCopies': len(copies),
            'unlistedCopies': sum(not row['listed'] for row in copies),
            'nextOffset': end if end < len(copies) else None}


def api_domestic_inventory(h, svc):
    params = parse_qs(urlsplit(h.path).query, keep_blank_values=True, max_num_fields=2)
    offsets = params.get('offset', ['0'])
    if params.keys() - {'offset'} or len(offsets) != 1 or not re.fullmatch(r'[0-9]{1,15}', offsets[0]):
        raise ValidationError('只接受非负整数 offset')
    h.send(domestic_inventory(svc.store, int(offsets[0])))
