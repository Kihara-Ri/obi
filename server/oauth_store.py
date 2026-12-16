"""OAuth 客户端与授权存在认证库中，独立于账本和手工令牌。"""
import hashlib
import json
import secrets
import sqlite3
import time
from contextlib import closing, contextmanager

ACCESS_TTL = 900
REQUEST_TTL = 600
CODE_TTL = 90


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


class OAuthError(ValueError):
    def __init__(self, code, description='', status=400):
        super().__init__(description)
        self.code, self.status = code, status


SCHEMA = '''
CREATE TABLE IF NOT EXISTS oauth_clients (
    id TEXT PRIMARY KEY, issuer TEXT NOT NULL, metadata TEXT NOT NULL, secret TEXT
);
CREATE TABLE IF NOT EXISTS oauth_pending (
    id TEXT PRIMARY KEY, owner TEXT NOT NULL, request TEXT NOT NULL, expires INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS oauth_grants (
    id TEXT PRIMARY KEY, owner TEXT NOT NULL, client TEXT NOT NULL REFERENCES oauth_clients(id),
    resource TEXT NOT NULL, scopes TEXT NOT NULL, redirect TEXT NOT NULL,
    created INTEGER NOT NULL, expires INTEGER
);
CREATE TABLE IF NOT EXISTS oauth_device (
    poll TEXT PRIMARY KEY, handle TEXT UNIQUE NOT NULL, owner TEXT NOT NULL,
    resource TEXT NOT NULL, created INTEGER NOT NULL, expires INTEGER NOT NULL,
    next_poll INTEGER NOT NULL, delay INTEGER NOT NULL, state TEXT NOT NULL,
    grant_id TEXT REFERENCES oauth_grants(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS oauth_codes (
    digest TEXT PRIMARY KEY, grant_id TEXT NOT NULL REFERENCES oauth_grants(id) ON DELETE CASCADE,
    challenge TEXT NOT NULL, expires INTEGER NOT NULL, used INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS oauth_access (
    digest TEXT PRIMARY KEY, grant_id TEXT NOT NULL REFERENCES oauth_grants(id) ON DELETE CASCADE,
    scopes TEXT NOT NULL, expires INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS oauth_refresh (
    digest TEXT PRIMARY KEY, grant_id TEXT NOT NULL REFERENCES oauth_grants(id) ON DELETE CASCADE,
    used INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS oauth_codes_grant ON oauth_codes(grant_id);
CREATE INDEX IF NOT EXISTS oauth_access_grant ON oauth_access(grant_id);
CREATE INDEX IF NOT EXISTS oauth_refresh_grant ON oauth_refresh(grant_id);
'''


class OAuthStore:
    def __init__(self, auth, clock=time.time):
        self.auth, self.clock = auth, clock
        with self.database() as db:
            db.executescript(SCHEMA)

    @contextmanager
    def database(self, *, write=False):
        with closing(sqlite3.connect(self.auth.path)) as db, db:
            db.row_factory = sqlite3.Row
            db.execute('PRAGMA foreign_keys=ON')
            if write:
                db.execute('BEGIN IMMEDIATE')
            yield db

    def client(self, issuer, client_id):
        with self.database() as db:
            row = db.execute('SELECT * FROM oauth_clients WHERE id=? AND issuer=?', (client_id, issuer)).fetchone()
        return (json.loads(row['metadata']), row['secret']) if row else (None, None)

    def register(self, issuer, meta):
        client_id = secrets.token_urlsafe(24)
        secret = secrets.token_urlsafe(32) if meta['token_endpoint_auth_method'] != 'none' else None
        with self.database(write=True) as db:
            db.execute('INSERT INTO oauth_clients VALUES (?,?,?,?)',
                       (client_id, issuer, json.dumps(meta), digest(secret) if secret else None))
        return {**meta, 'client_id': client_id, 'client_id_issued_at': int(self.clock()),
                **({'client_secret': secret, 'client_secret_expires_at': 0} if secret else {})}

    def begin(self, request):
        pending = secrets.token_urlsafe(32)
        now = int(self.clock())
        with self.database(write=True) as db:
            owner = self.auth.oauth_owner(db)
            if not owner:
                raise OAuthError('temporarily_unavailable', '请先绑定 Obi 动态码', 503)
            db.execute('DELETE FROM oauth_pending WHERE expires<=? OR owner!=?', (now, owner))
            db.execute('INSERT INTO oauth_pending VALUES (?,?,?,?)', (digest(pending), owner,
                       json.dumps(request), now + REQUEST_TTL))
        return pending

    def pending(self, db, pending, resources, cookie):
        owner = self.auth.oauth_owner(db, cookie)
        if not owner:
            raise OAuthError('access_denied', '请先登录 Obi', 401)
        row = db.execute('SELECT * FROM oauth_pending WHERE id=? AND owner=? AND expires>?',
                         (digest(pending), owner, self.clock())).fetchone()
        request = json.loads(row['request']) if row else None
        if not request or request['resource'] not in resources:
            raise OAuthError('invalid_request', '申请已过期或已处理')
        return owner, request

    def decide(self, pending, resources, cookie, decision, groups=None):
        now = int(self.clock())
        with self.database(write=True) as db:
            owner, request = self.pending(db, pending, resources, cookie)
            if decision == 'remember' and not request['renewable']:
                raise OAuthError('invalid_request', '客户端未声明支持续期')
            db.execute('DELETE FROM oauth_pending WHERE id=?', (digest(pending),))
            if decision == 'deny':
                return request, None
            if groups is not None and groups != []:
                from .oauth_protocol import CONNECT_GROUPS, CONNECT_SCOPE
                from .oauth_resources import RESOURCE
                if (request['scope'] != CONNECT_SCOPE or not request['resource'].endswith(RESOURCE)
                        or not isinstance(groups, list) or len(groups) > len(CONNECT_GROUPS)
                        or any(not isinstance(g, str) or g not in CONNECT_GROUPS for g in groups)
                        or len(set(groups)) != len(groups)):
                    raise OAuthError('invalid_scope')
                request['scope'] = ' '.join(dict.fromkeys([CONNECT_SCOPE, *(s for g in groups for s in CONNECT_GROUPS[g][1])]))
            code, grant = secrets.token_urlsafe(32), secrets.token_urlsafe(24)
            expires = now + ACCESS_TTL if decision == 'once' else None
            db.execute('DELETE FROM oauth_grants WHERE owner!=? OR expires<=?', (owner, now))
            db.execute('DELETE FROM oauth_codes WHERE expires<=?', (now,))
            db.execute('INSERT INTO oauth_grants VALUES (?,?,?,?,?,?,?,?)',
                       (grant, owner, request['client_id'], request['resource'], request['scope'],
                        request['redirect_uri'], now, expires))
            db.execute('INSERT INTO oauth_codes VALUES (?,?,?,?,0)', (digest(code), grant, request['challenge'], now + CODE_TTL))
        return request, code

    def grants(self, resources, cookie, revoke=None):
        slots = ','.join('?' for _ in resources)
        with self.database(write=revoke is not None) as db:
            owner = self.auth.oauth_owner(db, cookie)
            if not owner:
                raise OAuthError('access_denied', '请先登录 Obi', 401)
            if revoke is not None:
                db.execute(f'DELETE FROM oauth_grants WHERE id=? AND owner=? AND resource IN ({slots})',
                           (revoke, owner, *resources))
            rows = db.execute(f'''SELECT g.*,c.metadata,(SELECT MAX(a.expires) FROM oauth_access a WHERE a.grant_id=g.id) AS issued
                               FROM oauth_grants g JOIN oauth_clients c ON g.client=c.id
                               WHERE owner=? AND resource IN ({slots}) AND (expires IS NULL OR expires>?)
                               AND NOT EXISTS (SELECT 1 FROM oauth_device d WHERE d.grant_id=g.id AND d.expires<=?)
                               ORDER BY created DESC, g.id''', (owner, *resources, self.clock(), self.clock()))
            return [{'id': row['id'], 'clientId': row['client'], 'redirectUri': row['redirect'],
                     'name': json.loads(row['metadata']).get('client_name'), 'scopes': row['scopes'].split(),
                     'resource': row['resource'],
                     'createdAt': row['created'], 'expiresAt': row['expires'],
                     'lastUsed': _last_used(row['id'], row['issued'])} for row in rows]

    def access(self, token, resource):
        with self.database() as db:
            owner = self.auth.oauth_owner(db)
            return db.execute('''SELECT g.id,g.client,g.redirect,a.scopes,json_extract(c.metadata,'$.client_name') AS name
                FROM oauth_access a JOIN oauth_grants g ON a.grant_id=g.id JOIN oauth_clients c ON g.client=c.id WHERE a.digest=? AND g.resource=? AND g.owner=? AND a.expires>?''',
                (digest(token), resource, owner, self.clock())).fetchone()

    def grant_active(self, grant, resource, scope):
        with self.database() as db:
            owner = self.auth.oauth_owner(db)
            row = db.execute('''SELECT scopes FROM oauth_grants WHERE id=? AND resource=? AND owner=?
                AND (expires IS NULL OR expires>?)''', (grant, resource, owner, self.clock())).fetchone()
            return bool(row and scope in row['scopes'].split())


def _last_used(grant, issued):
    """最近活动：本进程见到的最近一次已授权请求，或最近一次签发访问令牌（到期时间减有效期）。"""
    from .mcp_activity import last
    times = [t for t in (last('grant:' + grant), issued - ACCESS_TTL if issued else None) if t]
    return max(times) if times else None
