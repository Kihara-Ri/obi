"""Financial command preparation: fetch before locks; immutable quote basis at commit."""
from contextlib import closing
from datetime import date
from decimal import Decimal, InvalidOperation
from domain import ValidationError, day, number


def valid_basis(quote, requested):
    try:
        return (quote.get('requestedDate') == requested and requested <= date.today().isoformat()
                and quote.get('status') in ('exact', 'previous')
                and 0 <= (date.fromisoformat(requested) - date.fromisoformat(quote['quoteDate'])).days <= 14
                and Decimal(quote['rate']).is_finite() and Decimal(quote['rate']) > 0)
    except (AttributeError, KeyError, TypeError, ValueError, InvalidOperation): return False


CHARGES = (('cost', 'currency', '运费'), ('packing', 'packingCurrency', '打包费'), ('duty', 'dutyCurrency', '关税'))


def shipment_money(before, data):
    when = day(data.get('date', before.get('date')), '发货日期')
    freight = data.get('currency') or before.get('currency') or 'CNY'
    charges = {}
    reprice = not before
    for key, unit, label in CHARGES:
        default = 'CNY' if key == 'duty' else freight
        currency = data.get(unit, before.get(unit, default))
        if currency not in ('CNY', 'JPY'): raise ValidationError('币种不支持')
        value = number(data.get(key, before.get(key+'Original') or before.get(key) or 0), label)
        charges[key] = (currency, value)
        reprice |= key in data or unit in data or (currency == 'JPY' and when != before.get('date'))
    return when, reprice, charges


def prepare(store, kind, data):
    store.require_module('circulation' if kind in ('ship', 'update_shipment') else 'trading')
    before, basis = None, None
    if kind in ('update_shipment', 'update_sale'):
        table = 'shipments' if kind == 'update_shipment' else 'sales'
        with closing(store.connect()) as db: before = store.get(db, table, data.get('id'))
    if kind in ('ship', 'update_shipment'):
        when, reprice, charges = shipment_money(before or {}, data)
        currency = 'JPY' if any(c == 'JPY' and v for c, v in charges.values()) else 'CNY'
        needs = reprice
        # 补录人民币关税时沿用已经入账的日元费用，包括没有报价快照的旧包裹。
        if needs and before and not before.get('ratePending') and when == before['date'] and currency == 'JPY':
            _, _, old = shipment_money(before, {})
            if all(c != 'JPY' or not v or old[key] == (c, v) for key, (c, v) in charges.items()):
                return {'before': before, 'quote': before.get('rateQuote'), 'frozen': True, 'keepYen': True}
    elif kind == 'sell':
        currency, when = data.get('currency') or 'CNY', day(data.get('date'), '售出日期')
        prices = data.get('prices')
        amounts = list(prices.values()) if isinstance(prices, dict) else [data.get('gross', 0)]
        needs = any(number(v if v not in ('', None) else 0, '成交价') != 0 for v in amounts) or \
            any(number(data.get(k, 0), k) != 0 for k in ('fees', 'postage', 'packing'))
    else:
        currency, when = before.get('currency') or 'CNY', before['date']
        suffix = 'Original' if currency == 'JPY' else ''
        needs = any(k in data and number(data[k], k) != Decimal(str(before.get(k + suffix) or 0))
                    for k in ('fees', 'postage', 'packing'))
        prices = data.get('prices')
        if isinstance(prices, dict):
            needs = needs or any(i['recordId'] in prices and number(prices[i['recordId']], '成交价')
                                 != Decimal(str(i.get('gross' + suffix) or i['gross'])) for i in before['items'])
        if valid_basis(before.get('rateQuote'), when): basis = before['rateQuote']
    if currency not in ('CNY', 'JPY'): raise ValidationError('币种不支持')
    if currency == 'JPY' and needs:
        shipment = kind in ('ship', 'update_shipment')
        if shipment and when > date.today().isoformat():
            return {'before': before, 'quote': None, 'pending': True}
        if when > date.today().isoformat(): raise ValidationError('未来日期汇率未知，不能自动折算日元金额')
        if basis is None and store.rates: basis = store.rates.resolve(when)
        if shipment and before and before.get('ratePending') and when == before['date'] and not ready(basis, when):
            return {'before': before, 'quote': None, 'pending': True}
        if not valid_basis(basis, when): raise ValidationError('暂无可靠汇率，无法折算日元金额；可直接填人民币金额')
    return {'before': before, 'quote': basis, 'frozen': bool(before and basis is before.get('rateQuote'))}


def check(store, prepared, current=None):
    if prepared['before'] is not None and current != prepared['before']:
        raise ValidationError('单据已变更，请重新打开后保存')
    basis = prepared['quote']
    if basis and not prepared['frozen']:
        live = store.rates.quote(basis['requestedDate'])
        if live != basis: raise ValidationError('汇率已更新或过期，请重试；输入内容仍保留')


def ready(quote, when):
    # A recent previous-day rate may simply mean today's ECB publication is still outstanding.
    return valid_basis(quote, when) and (quote['quoteDate'] == when or not quote.get('provisional'))


def pending(s):
    return s.get('ratePending') and s['status'] != 'cancelled' and any(s.get(unit) == 'JPY' for _, unit, _ in CHARGES)


def settle(store, lock, *, fetch=True):
    """Read pending snapshots, prepare outside locks, revalidate at write time."""
    if not store.rates: return
    with closing(store.connect()) as db:
        due = [s for s in store.rows(db, 'shipments') if pending(s) and s['date'] <= store.rates.today()]
    if fetch and due: store.rates.warm({s['date'] for s in due})
    for s in due:
        basis = store.rates.quote(s['date'])
        if not ready(basis, s['date']): continue
        try:
            with lock:
                store.update_shipment({'id': s['id'], 'cost': s['costOriginal']},
                                      prepared={'before': s, 'quote': basis, 'frozen': False})
        except ValidationError:
            # Concurrent edit, cancellation or expired quote. Next pass reads a fresh snapshot.
            continue


def run_settlement(store, lock, stop):
    import logging
    while not stop.is_set():
        try: settle(store, lock)
        except Exception: logging.exception('运输汇率补算失败')
        stop.wait(300)
