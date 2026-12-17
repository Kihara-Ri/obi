"""只查询已购副本公开字段，购买金额只参与筛选。"""
import json
from contextlib import closing
from domain import number


def purchased_copies(store):
    """Read the purchase catalog without returning amounts or loading other ledger data."""
    with closing(store.connect()) as db:
        rows = db.execute('''
            SELECT json_object(
                'id', id, 'artist', json_extract(data, '$.artist'), 'title', json_extract(data, '$.title'),
                'revision', COALESCE(json_extract(data, '$.revision'), 1),
                'status', json_extract(data, '$.status'), 'version', json_extract(data, '$.version'),
                'pressing', json_extract(data, '$.pressing'), 'obi', json_extract(data, '$.obi'),
                'releaseInfo', json_object(
                    'catalogNumber', json_extract(data, '$.releaseInfo.catalogNumber'),
                    'barcode', json_extract(data, '$.releaseInfo.barcode'),
                    'country', json_extract(data, '$.releaseInfo.country'),
                    'edition', json_extract(data, '$.releaseInfo.edition'),
                    'format', COALESCE(NULLIF(json_extract(data, '$.releaseInfo.format'), ''),
                        (SELECT group_concat(NULLIF(json_extract(disc.value, '$.format'), ''), ' + ')
                         FROM json_each(data, '$.releaseInfo.media') AS disc))
                )
            ) AS copy, json_extract(data, '$.price') AS price, json_extract(data, '$.actual') AS actual
            FROM records ORDER BY rowid
        ''')
        # Date and shop can be filled by the new-copy form without a purchase.
        return [json.loads(row['copy']) for row in rows
                if number(row['price'], optional=True) or number(row['actual'], optional=True)]
