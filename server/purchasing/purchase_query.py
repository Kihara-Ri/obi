"""只查询已购副本公开字段，购买金额只参与筛选。"""
import json
from domain import number


def purchased_copies(store):
    """Read the purchase catalog without returning amounts or loading other ledger data."""
    with store.reader() as db:
        rows = store.purchase_candidates(db)
        # Date and shop can be filled by the new-copy form without a purchase.
        return [json.loads(row['copy']) for row in rows
                if number(row['price'], optional=True) or number(row['actual'], optional=True)]
