"""副本的手动流转记录：调库、移除，以及撤销过的退款和签收（流转记录页用，2026-12-29）。

包裹与销售单上已经有的日期由两端直接读，不在这里重复。这里只补那些单据上看不出来的步骤，
从 audit 推出、不落库：state() 给有记录的副本附上 moves。被撤销的步骤带 undone，界面默认收起；of 是它原来所在的单据。
iOS 本机账本同口径，见 ObiLocal/LocalMoves.swift。
"""
import json

MOVES = {'to_overseas': 'overseas', 'to_domestic': 'domestic', 'delete': 'trash'}
UNDO = {'undo_to_overseas': 'overseas', 'undo_to_domestic': 'domestic', 'restore': 'trash'}
REVERTED = ('销售 undo_refund', '运输 undo_arrive')
ACTIONS = (*MOVES, *UNDO, *REVERTED)


def _undo(moves, kind):
    """撤销只针对最近那一次；更早的同类操作已经成立。"""
    last = next((m for m in reversed(moves) if m['kind'] == kind and not m.get('undone')), None)
    if last: last['undone'] = True


def _reverted(before):
    """撤销退款、回滚签收会清掉单据上的日期，从操作前的样子取回。"""
    if 'arrivedDate' in before: return 'arrived', before['arrivedDate']
    return ('returned' if before.get('status') == 'returned' else 'refunded'), before.get('refundDate')


def collect(events):
    """events 是按先后排列的 (at, action, data 文本)，返回 {副本 id: [{kind, at, undone?, of?}]}。"""
    found = {}
    for at, action, raw in events:
        try: data = json.loads(raw)
        except ValueError: continue
        if not isinstance(data, dict): continue
        if action in REVERTED:
            before = data.get('before')
            if not isinstance(before, dict): continue
            kind, date = _reverted(before)
            for item in before.get('items', []):
                found.setdefault(item['recordId'], []).append(
                    {'kind': kind, 'at': date or at, 'undone': True, 'of': before['id']})
        elif action in MOVES: found.setdefault(data.get('id'), []).append({'kind': MOVES[action], 'at': at})
        else: _undo(found.get(data.get('id'), []), UNDO[action])
    return found


def attach(db, records):
    marks = ','.join('?' * len(ACTIONS))
    found = collect(tuple(row) for row in db.execute(
        f'SELECT at, action, data FROM audit WHERE action IN ({marks}) ORDER BY id', ACTIONS))
    for record in records:
        record.pop('moves', None)
        if record['id'] in found: record['moves'] = found[record['id']]
