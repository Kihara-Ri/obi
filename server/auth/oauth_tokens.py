"""Authorization-code exchange and rotating refresh families, serialized in SQLite."""
import hmac
import secrets

from .oauth_store import ACCESS_TTL, OAuthError, digest


def _row(db, table, token, client_id, resource, owner):
    return db.execute(f'''SELECT g.id,g.expires AS grant_expires,g.scopes AS granted_scopes,g.redirect,t.*
        FROM {table} t JOIN oauth_grants g ON g.id=t.grant_id
        WHERE t.digest=? AND g.client=? AND g.resource=? AND g.owner=?''',
        (digest(token), client_id, resource, owner)).fetchone()


def _issue(db, grant, authorized, now, renewable):
    access = secrets.token_urlsafe(32)
    expires = min(now + ACCESS_TTL, grant['grant_expires'] or now + ACCESS_TTL)
    db.execute('DELETE FROM oauth_access WHERE expires<=?', (now,))
    db.execute('INSERT INTO oauth_access VALUES (?,?,?,?)', (digest(access), grant['id'], authorized, expires))
    result = {'access_token': access, 'token_type': 'Bearer', 'expires_in': expires - now, 'scope': authorized}
    if renewable:
        refresh = secrets.token_urlsafe(32)
        db.execute('INSERT INTO oauth_refresh VALUES (?,?,0)', (digest(refresh), grant['id']))
        result['refresh_token'] = refresh
    return result


def exchange(store, client_id, resource, code, redirect, challenge, renewable):
    now = int(store.clock())
    with store.database(write=True) as db:
        owner = store.auth.oauth_owner(db)
        row = _row(db, 'oauth_codes', code, client_id, resource, owner)
        if (not row or row['expires'] <= now or (row['grant_expires'] is not None and row['grant_expires'] <= now)
                or row['redirect'] != redirect or not hmac.compare_digest(row['challenge'], challenge)):
            raise OAuthError('invalid_grant')
        if row['used']:
            db.execute('DELETE FROM oauth_grants WHERE id=?', (row['id'],))
            db.commit()
            raise OAuthError('invalid_grant')
        db.execute('UPDATE oauth_codes SET used=1 WHERE digest=?', (digest(code),))
        return _issue(db, row, row['granted_scopes'], now, renewable and row['grant_expires'] is None)


def renew(store, client_id, resource, token, scope=None):
    now = int(store.clock())
    with store.database(write=True) as db:
        owner = store.auth.oauth_owner(db)
        row = _row(db, 'oauth_refresh', token, client_id, resource, owner)
        if not row or row['grant_expires'] is not None:
            raise OAuthError('invalid_grant')
        if row['used']:
            # A replay means a second party may possess this family; revoke both access and refresh.
            db.execute('DELETE FROM oauth_grants WHERE id=?', (row['id'],))
            db.commit()
            raise OAuthError('invalid_grant')
        allowed = set(row['granted_scopes'].split())
        if scope is not None and not set(scope.split()) <= allowed:
            raise OAuthError('invalid_scope')
        db.execute('UPDATE oauth_refresh SET used=1 WHERE digest=?', (digest(token),))
        return _issue(db, row, scope if scope is not None else row['granted_scopes'], now, True)


def revoke(store, client_id, resources, token):
    """按客户端和令牌撤销整组授权，资源范围由服务端决定。"""
    with store.database(write=True) as db:
        owner = store.auth.oauth_owner(db)
        for resource in resources:
            row = (_row(db, 'oauth_refresh', token, client_id, resource, owner)
                   or _row(db, 'oauth_access', token, client_id, resource, owner))
            if row:
                db.execute('DELETE FROM oauth_grants WHERE id=?', (row['id'],))
                return
