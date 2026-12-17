"""Cross-device consent. The browser handle and the Mac polling secret are independent."""
import json
import secrets

from .oauth_store import ACCESS_TTL, REQUEST_TTL, OAuthError, digest
from .oauth_tokens import _issue

SCOPE = 'reserve:read catalog:read reserve:add reserve:edit'
REPAIR = 'reserve:read catalog:read reserve:repair'
LIBRARY = ('collection:read collection:list inventory:read insight:read listing:read listing:sync trading:write record:correct '
           'purchase:draft reserve:read reserve:write catalog:read reserve:add reserve:edit edition:write copy:write '
           'ledger:read purchase:write shipment:write sale:write customer:write')
PENDING = {'pending-library': LIBRARY, 'pending-v2': SCOPE, 'pending-repair': REPAIR}
INTERVAL = 5
NAME = 'Codex · Mac 委托适配器'


def client_id(root):
    return 'obi-codex-' + digest(root)[:20]


def check_code(handle):
    value = digest('obi-device:' + handle)[:8].upper()
    return value[:4] + '-' + value[4:]


def start(store, root, body):
    resource = root + '/mcp'
    if body.get('resource') != resource:
        raise OAuthError('invalid_target')
    if body.get('scope') not in PENDING.values():
        raise OAuthError('invalid_scope')
    if body.get('client_id') != client_id(root):
        raise OAuthError('invalid_client')
    handle, poll = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
    with store.database(write=True) as db:
        now = int(store.clock())
        owner = store.auth.oauth_owner(db)
        if not owner:
            raise OAuthError('access_denied')
        # Remove abandoned approvals before their parent rows disappear.
        db.execute("""DELETE FROM oauth_grants WHERE id IN (SELECT grant_id FROM oauth_device
                      WHERE state IN ('approved','approved-v2') AND (expires<=? OR owner!=?))""", (now, owner))
        db.execute('DELETE FROM oauth_grants WHERE expires<=?', (now,))
        db.execute('DELETE FROM oauth_device WHERE expires<=? OR owner!=?', (now, owner))
        if db.execute('SELECT count(*) FROM oauth_device WHERE created>?', (now - 60,)).fetchone()[0] >= 10:
            raise OAuthError('slow_down', status=429)
        meta = dict(client_name=NAME, token_endpoint_auth_method='none', grant_types=['refresh_token'],
                    application_type='native', redirect_uris=[])
        db.execute('INSERT OR IGNORE INTO oauth_clients VALUES (?,?,?,NULL)',
                   (client_id(root), root, json.dumps(meta)))
        db.execute("""INSERT INTO oauth_device VALUES (?,?,?,?,?,?,?,?,?,NULL)""",
                   (digest(poll), digest(handle), owner, resource, now, now + REQUEST_TTL, now + INTERVAL, INTERVAL,
                    next(k for k, v in PENDING.items() if v == body['scope'])))
    return dict(device_code=poll, user_code=check_code(handle), interval=INTERVAL, expires_in=REQUEST_TTL,
                verification_uri_complete=root + '/oauth/consent#device=' + handle)


def review(store, root, handle, cookie, decision=None):
    with store.database(write=decision is not None) as db:
        owner = store.auth.oauth_owner(db, cookie)
        if not owner:
            raise OAuthError('access_denied', '请先登录 Obi', 401)
        now = int(store.clock())
        row = db.execute("""SELECT * FROM oauth_device WHERE handle=? AND owner=? AND resource=?
                            AND state IN ('pending-v2','pending-repair','pending-library') AND expires>?""",
                         (digest(handle), owner, root + '/mcp', now)).fetchone()
        if not row:
            raise OAuthError('invalid_request', '申请已过期或已处理')
        if decision is None:
            return row['expires'], PENDING[row['state']]
        grant = None
        if decision != 'deny':
            grant = secrets.token_urlsafe(24)
            expires = now + ACCESS_TTL if decision == 'once' else None
            db.execute('INSERT INTO oauth_grants VALUES (?,?,?,?,?,?,?,?)',
                       (grant, owner, client_id(root), row['resource'], PENDING[row['state']], '无（手机审批）', now, expires))
        db.execute('UPDATE oauth_device SET state=?,grant_id=? WHERE handle=?',
                   ('approved-v2' if grant else 'denied', grant, digest(handle)))


def poll(store, root, body):
    if body.get('client_id') != client_id(root) or body.get('resource') != root + '/mcp':
        raise OAuthError('invalid_grant')
    key = digest(body['device_code'])
    with store.database(write=True) as db:
        now = int(store.clock())
        owner = store.auth.oauth_owner(db)
        row = db.execute('SELECT * FROM oauth_device WHERE poll=? AND owner=? AND resource=?',
                         (key, owner, root + '/mcp')).fetchone()
        if not row or row['state'] == 'used':
            raise OAuthError('invalid_grant')
        if row['expires'] <= now:
            raise OAuthError('expired_token')
        if now < row['next_poll'] or row['state'] in PENDING:
            early = now < row['next_poll']
            delay = row['delay'] + (5 if early else 0)
            db.execute('UPDATE oauth_device SET next_poll=?, delay=? WHERE poll=?', (now + delay, delay, key))
            error = 'slow_down' if early else 'authorization_pending'
        else:
            db.execute("UPDATE oauth_device SET state='used',grant_id=NULL WHERE poll=?", (key,))
            if row['state'] in ('approved', 'approved-v2'):
                grant = db.execute('SELECT id,scopes,expires AS grant_expires FROM oauth_grants WHERE id=?',
                                   (row['grant_id'],)).fetchone()
                return _issue(db, grant, grant['scopes'], now, grant['grant_expires'] is None)
            error = 'access_denied'
    # Commit the used marker or backoff even on OAuth errors.
    raise OAuthError(error)
