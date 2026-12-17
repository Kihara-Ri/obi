"""所有者调整可选权限的 MCP 连接。授权和有效访问令牌在同一事务更新。"""
from domain import ValidationError
from .oauth_protocol import CONNECT_SCOPE
from .oauth_resources import RESOURCE


def change_scopes(store, cookie, base, grant, before, scopes):
    with store.database(write=True) as db:
        owner = store.auth.oauth_owner(db, cookie)
        row = db.execute('''SELECT scopes FROM oauth_grants WHERE id=? AND owner=? AND resource=?
                            AND (expires IS NULL OR expires>?)''', (grant, owner, base + RESOURCE, store.clock())).fetchone()
        if not row or CONNECT_SCOPE not in row['scopes'].split():
            raise ValidationError('此连接需要重新授权')
        previous = row['scopes']
        if (not isinstance(before, list) or any(not isinstance(s, str) for s in before)
                or set(previous.split()) != {CONNECT_SCOPE, *before}):
            raise ValidationError('授权已变化，请刷新后重试')
        updated = ' '.join([CONNECT_SCOPE, *scopes])
        db.execute('UPDATE oauth_grants SET scopes=? WHERE id=?', (updated, grant))
        for token in db.execute('SELECT digest,scopes FROM oauth_access WHERE grant_id=?', (grant,)).fetchall():
            # 续期时单独缩小过范围的访问令牌只做交集。
            current = token['scopes']
            allowed = updated if current == previous else ' '.join(s for s in current.split() if s in updated.split())
            db.execute('UPDATE oauth_access SET scopes=? WHERE digest=?', (allowed, token['digest']))
