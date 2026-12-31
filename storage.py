"""SQLite persistence. All multi-record writes are transactional.

Record status: overseas (held in Japan; optional `listed` mark, e.g. Mercari)
/ transit (in a shipment package) / domestic (home; same optional `listed`
mark, e.g. Xianyu) / shipping (sold, on the way to buyer) / sold / trash.

Shipments group albums sent in one package: creating one stamps an equal
share of the postage onto each album's fees (part of acquisition cost); it
can be rolled back at any step while albums haven't moved on.
Sales start at 'shipping'; only 确认收货 turns them into realized cash ('sold').
"""
import json, os, sqlite3, uuid, base64, hashlib, re, shutil, threading, time
from pathlib import Path
from datetime import datetime
from contextlib import closing, contextmanager
from domain import ValidationError, ConflictError, clean_record, clean_release_info, clean_modules, clean_start_page, clean_showcase_group, clean_showcase_groups, clean_listing, validate_packaging_photos, MODULE_NAMES, cost, number, money, day, allocate, ship_share, sale_prices, set_sale_amount, set_return_postage, STATUSES
from domain import clean_listing_details, ModuleDisabledError, NotFoundError, batch_code, copy_label, label_order
from decimal import Decimal
import twins
import financial_rates
import domain_trade_sync as trade_sync
import audit_actor
import domain_copy_moves as copy_moves
import op_receipt
from domain_listing import clean_listing_preparation
import domain_reservations as reservations
import domain_reservation_ops as reservation_ops
import domain_sale_progress as sale_progress
from photo_uploads import staged_bytes
from twins import TWIN_KEY, SKILL_VERSION, ID as TWIN_ID, ASSET as TWIN_ASSET, UUID as TWIN_RELEASE_ID, appearance, same_appearance, clean_barcode, clean_registry, image_type, entity_assets

SCHEMA = 4; RETIRED_META = ('rym-links', 'rym-token')  # 已退役功能留下的设置键：启动迁移删除，恢复备份时丢弃
# 随 /api/state 下发的设置：前端只读展示分组（core/gallery.ts）。新增前端读取的设置要在这里登记。
DRAFT_KEY = 'purchase-drafts-v1'
STATE_SETTINGS = ('showcase-groups-v1', 'reservations-v1', DRAFT_KEY)
# Metadata-only editor contract; never accepts purchase/status/derived money.
RECORD_METADATA_FIELDS = ('title', 'artist', 'cover', 'coverSource', 'version', 'packaging',
                          'pressing', 'obi', 'note', 'noteAlbum', 'storage', 'releaseInfo', 'vinyl')


def metadata_update(data):
    if not isinstance(data, dict) or not data.get('id') or 'revision' not in data:
        raise ValidationError('编辑专辑需要现有记录与版本号')
    if set(data) - {'id', 'revision', 'photos', *RECORD_METADATA_FIELDS}:
        raise ValidationError('编辑专辑仅保存资料和照片；买入信息请在管理中修改')
    return dict(data)


SHIPMENT_STATUSES = ('transit', 'arrived', 'cancelled')
SALE_STATUSES = ('shipping', 'complete', 'cancelled', 'returned', 'refunded')
RECORD_STATUS_NAMES = {'overseas': '海外库存', 'transit': '海外在途', 'domestic': '国内库存', 'shipping': '售出中', 'sold': '已售出', 'trash': '回收站'}
PHOTO_RE = re.compile(r'^data:image/(jpeg|png|webp);base64,')
MBID_RE = re.compile(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
RECORD_ID_RE = re.compile(r'^[0-9a-f]{32}$')
IDENTITY_METHODS = ('manual', 'corroborated', 'single', 'release-credit')

def clean_artist_identities(value):
    """备份恢复校验：artist-identities-v1 映射结构；字段不全或类型不对即拒绝。"""
    if not isinstance(value, dict): raise ValidationError('备份的艺人绑定无效')
    out = {}
    for name, ident in value.items():
        if not isinstance(name, str) or not 1 <= len(name) <= 500: raise ValidationError('备份的艺人绑定无效')
        if not isinstance(ident, dict) or not isinstance(ident.get('artistMbid'), str) or not MBID_RE.match(ident['artistMbid']):
            raise ValidationError('备份的艺人绑定无效')
        if not isinstance(ident.get('sourceName'), str) or not 1 <= len(ident['sourceName']) <= 500:
            raise ValidationError('备份的艺人绑定无效')
        if ident.get('method') not in IDENTITY_METHODS: raise ValidationError('备份的艺人绑定无效')
        if not isinstance(ident.get('confirmedAt'), str) or not 1 <= len(ident['confirmedAt']) <= 40:
            raise ValidationError('备份的艺人绑定无效')
        out[name] = {'artistMbid': ident['artistMbid'], 'sourceName': ident['sourceName'],
                     'method': ident['method'], 'confirmedAt': ident['confirmedAt']}
    return out

def clean_work_links(value):
    """备份恢复校验：record-work-links-v1 映射结构；不存在的记录 ID 在读取时忽略。"""
    if not isinstance(value, dict): raise ValidationError('备份的作品关联无效')
    out = {}
    for rid, link in value.items():
        if not isinstance(rid, str) or not RECORD_ID_RE.match(rid): raise ValidationError('备份的作品关联无效')
        if not isinstance(link, dict) or not isinstance(link.get('artistMbid'), str) or not MBID_RE.match(link['artistMbid']):
            raise ValidationError('备份的作品关联无效')
        if not isinstance(link.get('releaseGroupMbid'), str) or not MBID_RE.match(link['releaseGroupMbid']):
            raise ValidationError('备份的作品关联无效')
        for k in ('recordArtist', 'recordTitle'):
            if not isinstance(link.get(k), str) or not 1 <= len(link[k]) <= 500:
                raise ValidationError('备份的作品关联无效')
        if link.get('method') not in ('manual', 'corroborated'): raise ValidationError('备份的作品关联无效')
        if not isinstance(link.get('confirmedAt'), str) or not 1 <= len(link['confirmedAt']) <= 40:
            raise ValidationError('备份的作品关联无效')
        out[rid] = {k: link[k] for k in ('artistMbid', 'releaseGroupMbid', 'recordArtist',
                                         'recordTitle', 'method', 'confirmedAt')}
    return out

PHOTO_MIME = {'jpeg': '.jpg', 'png': '.png', 'webp': '.webp'}
MAX_PHOTOS = 9

def _strip_cover_blobs(x):
    """递归剔除 data-URL 形式的封面快照（audit 里的纯体积）；返回是否有剔除。"""
    hit = False
    if isinstance(x, dict):
        for k in [k for k, v in x.items() if k == 'cover' and isinstance(v, str) and v.startswith('data:image/')]:
            x.pop(k); hit = True
        for v in x.values(): hit = _strip_cover_blobs(v) or hit
    elif isinstance(x, list):
        for v in x: hit = _strip_cover_blobs(v) or hit
    return hit

def _strip_listing_copy(value):
    """Discard the retired copy, keeping the historical photo selection and other preparation facts."""
    changed = False
    if isinstance(value, dict):
        changed = 'listingDescription' in value or 'listingDraft' in value
        value.pop('listingDescription', None)
        draft = value.pop('listingDraft', None)
        if isinstance(draft, dict):
            preparation = {key: item for key, item in draft.items() if key not in ('title', 'description')}
            if preparation:
                existing = value.get('listingPreparation')
                if isinstance(existing, dict):
                    preparation.update(existing)
                value['listingPreparation'] = preparation
        preparation = value.get('listingPreparation')
        if isinstance(preparation, dict):
            for key in ('title', 'description'):
                if key in preparation:
                    del preparation[key]
                    changed = True
        children = value.values()
    elif isinstance(value, list):
        children = value
    else:
        return False
    for child in children:
        changed = _strip_listing_copy(child) or changed
    return changed

def _without_listing_copy(raw):
    try:
        document = json.loads(raw)
    except (TypeError, ValueError):
        return raw
    return dumps(document) if _strip_listing_copy(document) else raw

def uid(): return op_receipt.next_id() or uuid.uuid4().hex

def now(): return (op_receipt.occurred_at() or datetime.now()).isoformat(timespec='seconds')

def dumps(x): return json.dumps(x, ensure_ascii=False)

def default_status(currency): return 'domestic' if currency == 'CNY' else 'overseas'


def _mark_listed(record, listing):
    if record['status'] not in ('overseas', 'domestic'):
        raise ValidationError('只有库存中的专辑能标记上架')
    record['listed'] = True
    if listing is not None:
        record.update(listing)


def _xianyu_order_status(sale):
    complete = sale['status'] == 'complete'
    facts = sale.get('xianyuSettlement', {})
    settled_date = (sale.get('receivedDate') or None) if complete else facts.get('settledDate')
    return {'saleId': sale['id'], 'orderId': str(sale['orderId']).strip(), 'status': sale['status'],
            'buyerReceived': complete or facts.get('buyerReceived', False),
            'settledDate': settled_date}


@contextmanager
def _discard_staged(staged):
    """Remove staged photo sets when the surrounding ledger transaction does not commit."""
    try: yield
    except BaseException:
        for _, d in staged: shutil.rmtree(d, ignore_errors=True)
        raise

class Store:
    def __init__(self, path, rates=None):
        self.path = Path(path); self.path.parent.mkdir(parents=True, exist_ok=True)
        self.photos_dir = self.path.parent / 'photos'
        self.covers_dir = self.path.parent / 'covers'
        self.rates = rates
        self._archive_pending = True
        with closing(self.connect()) as db, db:
            db.executescript('''CREATE TABLE IF NOT EXISTS records(id TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS sales(id TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS shipments(id TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY, at TEXT, action TEXT, data TEXT);
            CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS op_receipts(key TEXT PRIMARY KEY, path TEXT, body_hash TEXT,
                at TEXT, status INTEGER, response TEXT);
            CREATE INDEX IF NOT EXISTS op_receipts_at ON op_receipts(at);''')
        self.migrate()
        self.finish_archive_restore()
        self.finish_photo_swaps()  # 上次进程在照片切换途中退出：按日志补完
    def connect(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        return db

    def reader(self):
        """Read without committing any implicit transaction on exit."""
        return closing(self.connect())

    @contextmanager
    def transaction(self, *, immediate=False):
        with self.reader() as db, db:
            if immediate:
                db.execute('BEGIN IMMEDIATE')
            yield db

    @contextmanager
    def snapshot(self):
        """Pin all reads to the same SQLite snapshot, starting at the first SELECT."""
        with self.transaction() as db:
            db.execute('BEGIN')
            yield db

    def check_connection(self):
        with self.reader() as db:
            db.execute('SELECT 1').fetchone()

    def meta_exists(self, db, key):
        return db.execute('SELECT 1 FROM meta WHERE key=?', (key,)).fetchone() is not None

    def has_records(self, db):
        return db.execute('SELECT 1 FROM records LIMIT 1').fetchone() is not None

    def meta_values(self, db, prefix):
        rows = db.execute('SELECT data FROM meta WHERE substr(key,1,?)=?', (len(prefix), prefix))
        return [json.loads(row['data']) for row in rows]

    def plan_rows(self, db, ignored):
        """Return raw stored text in stable order for the plan fingerprint."""
        for table in ('records', 'sales', 'shipments'):
            for row in db.execute(f'SELECT id, data FROM {table} ORDER BY id'):
                yield (table, *row)
        marks = ','.join('?' * len(ignored))
        for row in db.execute(f'SELECT key, data FROM meta WHERE key NOT IN ({marks}) ORDER BY key', ignored):
            yield ('meta', *row)

    def record_names(self, db, ids):
        """Fetch only public names, staying below SQLite's legacy parameter limit."""
        keys = list(dict.fromkeys(ids))
        names = {}
        for start in range(0, len(keys), 500):
            batch = keys[start:start + 500]
            marks = ','.join('?' * len(batch))
            rows = db.execute("SELECT id, json_extract(data,'$.title'), json_extract(data,'$.artist') "
                              f"FROM records WHERE id IN ({marks})", batch)
            for rid, title, artist in rows:
                names[rid] = {'title': title, 'artist': artist}
        return names

    def purchase_candidates(self, db):
        """Return public copy JSON plus the two private amounts needed for filtering."""
        return db.execute('''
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

    def meta_put(self, db, key, value):
        db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (key, json.dumps(value, ensure_ascii=False)))

    def fingerprint(self):
        """Changes on every committed write from any connection: SQLite's header change
        counter (rollback-journal mode, see I-010) plus the file's size and mtime."""
        with open(self.path, 'rb') as f:
            f.seek(24); counter = f.read(4)
        st = self.path.stat()
        return f'{counter.hex()}-{st.st_size}-{st.st_mtime_ns}'
    def rows(self, db, table):
        # 同日副本沿用既有行顺序；备份也按此顺序写出，恢复后保持相对位置。
        order = ' ORDER BY rowid' if table == 'records' else ''
        return [json.loads(r['data']) for r in db.execute(f'SELECT data FROM {table}{order}')]
    def confirmed_barcode_records(self, barcode, twin):
        """Read only copies with an explicitly confirmed barcode that have not been trashed."""
        with closing(self.connect()) as db:
            rows = db.execute("""
                SELECT data FROM records WHERE json_extract(data, '$.releaseInfo.barcode') IN (?,?)
                AND json_extract(data, '$.releaseInfo.barcodeConfirmedByUser') = '1'
                AND json_extract(data, '$.status') != 'trash' ORDER BY rowid DESC
                """, (barcode, twin or None))
            return [json.loads(row['data']) for row in rows]
    def get(self, db, table, id):
        row = db.execute(f'SELECT data FROM {table} WHERE id=?',(id,)).fetchone()
        if not row: raise NotFoundError('记录不存在，请刷新页面')
        return json.loads(row['data'])
    def put(self, db, table, r):
        # REPLACE 会删除旧行再插入，使同日记录在全量刷新后移到末尾。
        sql = ('INSERT INTO records(id,data) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data'
               if table == 'records' else f'INSERT OR REPLACE INTO {table}(id,data) VALUES(?,?)')
        db.execute(sql,(r['id'],dumps(r)))
    def audit(self, db, action, data):
        db.execute('INSERT INTO audit(at,action,data) VALUES(?,?,?)',(now(),action,dumps(audit_actor.tag(data))))
        op_receipt.record(db)
    def operation_receipt(self, key):
        with closing(self.connect()) as db:
            return db.execute(f'SELECT * FROM op_receipts WHERE key=? AND at > {op_receipt.EXPIRY}',
                              (key,)).fetchone()
    def save_operation_response(self, operation, status, response):
        with closing(self.connect()) as db, db:
            updated = db.execute('''UPDATE op_receipts SET status=?, response=?
                WHERE key=? AND status=0 AND response=?''',
                (status, response, operation.key, operation.marker))
            return updated.rowcount == 1
    def _retire_listing_copy(self, db):
        changed = False
        for table in ('records', 'audit'):
            rows = db.execute(
                f"SELECT id, data FROM {table} WHERE EXISTS (SELECT 1 FROM "
                "json_tree(CASE WHEN json_valid(data) THEN data END) "
                "WHERE key IN ('listingDescription', 'listingDraft'))").fetchall()
            for ident, raw in rows:
                cleaned = _without_listing_copy(raw)
                if cleaned != raw:
                    db.execute(f'UPDATE {table} SET data=? WHERE id=?', (cleaned, ident))
                    changed = True
        return changed
    def migrate(self):
        """Apply idempotent JSON cleanup and older schema upgrades."""
        with closing(self.connect()) as db, db:
            db.execute(f"DELETE FROM meta WHERE key IN {RETIRED_META}")  # 退役的 RYM 直达：历史绑定与令牌每次启动都清掉
            changed = self._retire_listing_copy(db)
            version = db.execute("SELECT data FROM meta WHERE key='schema'").fetchone()
            if not version or json.loads(version[0]) < SCHEMA:
                for r in self.rows(db,'records'):
                    touched = False
                    if r.get('status') == 'review':
                        r['status'] = 'domestic'; touched = True
                    if r.get('previousStatus') == 'review':
                        r['previousStatus'] = 'domestic'; touched = True
                    for k in ('rate','rateSource'):
                        if k in r: r.pop(k); touched = True
                    if isinstance(r.get('cover'),str) and r['cover'].startswith('data:image/'):
                        self.stash_cover(r); touched = True
                    if touched: self.put(db,'records',r); changed = True
                # 历史审计行里的封面快照是纯体积（base64 整图），只删数据 URL 形式的值
                for aid,data in db.execute('SELECT id,data FROM audit').fetchall():
                    try: blob=json.loads(data)
                    except Exception: continue
                    if _strip_cover_blobs(blob):
                        db.execute('UPDATE audit SET data=? WHERE id=?',(dumps(blob),aid)); changed = True
                db.execute("INSERT OR REPLACE INTO meta VALUES('schema',?)",(dumps(SCHEMA),))
        if changed: self.vacuum()
    def vacuum(self):
        db = sqlite3.connect(self.path, isolation_level=None)
        db.execute('VACUUM'); db.close()
    def backup(self):
        """业务完整快照（checkpoint / 导出用），操作回执仅留在工作库。"""
        with closing(self.connect()) as db, db:
            rows=[dict(r) for r in db.execute('SELECT * FROM audit')]
            return {'format':'album-ledger','schema':SCHEMA,'createdAt':now(),
                'records':self.rows(db,'records'),'sales':self.rows(db,'sales'),
                'shipments':self.rows(db,'shipments'),
                'audit':rows,
                'settings':{r['key']:json.loads(r['data']) for r in db.execute('SELECT * FROM meta')}}
    def checkpoint(self):
        folder=self.path.parent/'backups';folder.mkdir(exist_ok=True)
        name=folder/(datetime.now().strftime('%Y%m%d-%H%M%S-%f')+'.json')
        name.write_text(dumps(self.backup()),encoding='utf-8')
    def rate_days(self, records):
        return {r['date'] for r in records if r.get('currency') == 'JPY' and r.get('date')
                and r.get('price') not in ('', None) and r.get('actual', '') == ''}
    def record_quotes(self, records):
        # A ledger read never fetches. Missing quotes are prepared through a separate endpoint.
        return self.rates.snapshot(self.rate_days(records)) if self.rates else {}
    def listing_marks(self, db):
        """Yield initial listing marks newest first, ignoring edits to active marks."""
        events = db.execute(
            "SELECT id, at, action, data FROM audit WHERE action IN "
            "('list', '保存并标记上架', '登记闲鱼上架回执') AND json_valid(data) ORDER BY id DESC")
        for audit_id, at, action, raw in events:
            event = json.loads(raw)
            if not isinstance(event, dict):
                continue
            before = event.get('before')
            if action == 'list' and isinstance(before, dict) and before.get('listed'):
                continue
            # 平台或链接更正属于同一次上架，仍沿用当时核实的时间。
            stamp = event.get('verifiedAt') if action == '登记闲鱼上架回执' else at
            yield audit_id, event.get('id'), stamp

    def _listing_order(self, db, records):
        """Rank active marks from the full audit, which also travels with backups."""
        pending = {r['id']: r for r in records if r.get('listed')}
        if not pending:
            return
        dated = []
        for audit_id, record_id, at in self.listing_marks(db):
            if not isinstance(record_id, str) or record_id not in pending:
                continue
            record = pending[record_id]
            try:
                timestamp = datetime.fromisoformat(at).timestamp()
            except (TypeError, ValueError, OverflowError, OSError):
                continue
            dated.append((timestamp, audit_id, record))
            del pending[record_id]
            if not pending:
                break
        for index, (_, _, record) in enumerate(sorted(dated), 1):
            record['listingOrder'] = index

    def state(self):
        """前端的账本状态：三张表、最近 100 条 audit、前端要读的设置（STATE_SETTINGS），加上派生的成本与利润。

        其余 meta（实体目录、艺人身份、商家缓存、任务注册表、令牌等）不下发，各走自己的接口。
        """
        keys = (*STATE_SETTINGS, 'modules-v1', 'start-page-v1', 'setup-pending')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN')  # Read each copy and its listing events in the same snapshot.
            audit = [dict(r) for r in db.execute('SELECT * FROM audit ORDER BY id DESC LIMIT 100')]
            audit.reverse()  # 保持与全量一致的时间正序
            meta = {r['key']: json.loads(r['data']) for r in
                    db.execute(f'SELECT key, data FROM meta WHERE key IN ({",".join("?" * len(keys))})', keys)}
            b = {'format': 'album-ledger', 'schema': SCHEMA,
                 'records': self.rows(db, 'records'), 'sales': self.rows(db, 'sales'),
                 'shipments': self.rows(db, 'shipments'), 'audit': audit,
                 'settings': {k: meta[k] for k in STATE_SETTINGS if k in meta}}
            if reservations.KEY in b['settings']:   # 旧版预定（定金挂在人身上）下发前转成委托
                b['settings'][reservations.KEY] = reservations.clean(b['settings'][reservations.KEY])
            for record in b['records']:
                record.pop('listingOrder', None)
                record.pop('xianyuItemId', None)
                record.pop('listingPreparation', None)
                item_id = trade_sync.listing_item_id(record)
                if item_id:
                    record['xianyuItemId'] = item_id
            self._listing_order(db, b['records'])
            copy_moves.attach(db, b['records'])
        enabled = meta.get('modules-v1')
        b['modules'] = {'enabled': clean_modules(enabled) if enabled is not None else {k: k != 'showcase' for k in MODULE_NAMES},
                        'configured': enabled is not None,
                        'startPage': clean_start_page(meta.get('start-page-v1', 'domestic')),
                        # 新实例只有起步示例时仍需引导（setup-pending 由 server/starter_albums 写入）
                        'needsSetup': enabled is None and (meta.get('setup-pending') is True
                                                           or not any(b[k] for k in ('records', 'sales', 'shipments')))}
        quotes = self.record_quotes(b['records'])
        pending = [s for s in b['shipments'] if financial_rates.pending(s)]
        unpriced = {i['recordId'] for s in pending for i in s['items']}
        rates = {d: q['rate'] for d, q in quotes.items()}
        for r in b['records']:
            rate = rates.get(r.get('date')) if r.get('currency')=='JPY' and r.get('date') and r.get('actual','')=='' else None
            if rate: r['rate']=str(rate)
            c=None if r['id'] in unpriced else cost(r, rate)
            r['cost']=money(c) if c is not None else None
            # 运费还没汇率时整张成本仍缺失（不进合计），另给不含运费的买入成本供单张显示
            buy=cost(r, rate) if r['id'] in unpriced else None
            if buy is not None: r['buyCost']=money(buy)
            else: r.pop('buyCost',None)
            r.pop('original',None)
        costs={r['id']:r['cost'] for r in b['records']}
        for s in b['sales']:
            for item in s['items']:
                c=Decimal(costs[item['recordId']]) if costs.get(item['recordId']) not in (None,'') else None
                net=Decimal(item['gross'])-Decimal(item['fees'])-Decimal(item.get('postage','0'))-Decimal(item.get('packing','0'))-Decimal(item.get('refund','0'))-Decimal(item.get('returnPostage','0'))
                item['net']=money(net)
                # Returned stock retains its acquisition cost; sale shows only residual loss.
                p=net if s['status']=='returned' or s.get('unshipped') else (net-c if c is not None else None)
                item['profit']=money(p) if p is not None else None
                # 收货后才退款：到账当月按原来的到手和利润算，差额记在退款当月，已经过去的月份不变
                if s.get('receivedDate') and s['status'] in ('returned','refunded'):
                    before=net+Decimal(item.get('refund','0'))+Decimal(item.get('returnPostage','0'))
                    item['netBefore']=money(before);item['profitBefore']=money(before-c) if c is not None else None
        if self.rates:
            b['rateService'] = self.rates.status()
            b['rateService']['neededDates'] = sorted(
                {d for d, q in quotes.items() if q['status'] == 'pending'} |
                {s['date'] for s in pending if s['date'] <= self.rates.today()})
            for r in b['records']:
                if r['currency'] == 'JPY' and r['date'] in quotes and r.get('actual', '') == '':
                    r['rateQuote'] = quotes[r['date']]
        return b
    @staticmethod
    def album_identity(record):
        """One album, however many copies/editions are held. Not a copy flag.

        An explicit release group is not required for old imports, which often
        have title/artist only. Normalize editorial title brackets and spacing.
        """
        import unicodedata
        def norm(value):
            text = unicodedata.normalize('NFKC', str(value or '')).strip()
            if text.startswith('[') and text.endswith(']') and text.count('[') == 1:
                text = text[1:-1].strip()
            return ' '.join(text.split()).casefold()
        return norm(record.get('artist')) + '\u001f' + norm(record.get('title'))

    @staticmethod
    def _valid_work_group(record, work_links):
        link = work_links.get(record['id'])
        if not isinstance(link, dict): return None
        group = link.get('releaseGroupMbid')
        if (not isinstance(group,str) or not MBID_RE.fullmatch(group)
                or link.get('recordArtist') != record.get('artist')
                or link.get('recordTitle') != record.get('title')):
            return None
        return group.lower()

    def _album_catalog(self, db, *, persist=True):
        """Idempotent Album entity/relation reconciliation, entirely transactional.

        Album IDs are permanent once assigned; editable titles are display data.
        Confirmed release groups override an ambiguous title match. Legacy
        favorite flags migrate only once and are preserved when groups split.
        """
        records = self.rows(db, 'records')
        existing_entities = self.meta_get(db, 'album-entities-v1')
        entities = existing_entities if existing_entities is not None else {}
        membership = self.meta_get(db, 'album-copy-links-v1') or {}
        old_likes = (self.meta_get(db, 'album-favorites-v1') or {}) if existing_entities is None else {}
        work_links = self.meta_get(db, 'record-work-links-v1') or {}
        if not isinstance(entities, dict) or not isinstance(membership, dict):
            raise ValidationError('专辑归档数据无效')
        entities = {k:dict(v) for k,v in entities.items()}
        membership = dict(membership)
        by_id = {r['id']:r for r in records}
        # Only valid, current snapshot work associations may control an identity.
        rgs = {r['id']:self._valid_work_group(r,work_links) for r in records}
        groups_by_name = {}
        for r in records:
            if rgs[r['id']]:
                groups_by_name.setdefault(self.album_identity(r),set()).add(rgs[r['id']])
        changed = False
        # Keep existing name-group associations on edits, except a newly
        # verified RG disambiguates it. Never merge two verified RGs.
        def create(record, rg=None, favorite=False):
            # A read-only preview and later reconciliation must assign the same ID.
            # Copy IDs already contain independent instance-local randomness.
            aid = uuid.uuid5(uuid.NAMESPACE_URL, f'obi:album:{record["id"]}:{rg or ""}').hex
            while aid in entities:
                aid = uuid.uuid5(uuid.NAMESPACE_URL, aid).hex
            entities[aid] = {'id':aid,'title':record['title'],'artist':record['artist'],
                             'musicBrainzReleaseGroupId':rg,'liked':bool(favorite),
                             'createdAt':now()}
            return aid
        def find_rg(rg):
            return next((k for k,v in entities.items()
                         if v.get('musicBrainzReleaseGroupId') == rg),None)
        def find_name(r):
            key = self.album_identity(r)
            # If exactly one verified release group has this name, an unlinked
            # old record can tentatively share it. Ambiguity stays separate.
            unique = groups_by_name.get(key,set())
            if len(unique) == 1:
                candidate = find_rg(next(iter(unique)))
                if candidate: return candidate
            return next((k for k,v in entities.items()
                         if not v.get('musicBrainzReleaseGroupId') and
                         self.album_identity(v) == key),None)
        # Snapshot group conflicts before changing any copy assignment:
        # otherwise processing one RG first could make another appear safe
        # to reuse the old name-only Album entity.
        original_group_ids = {}
        for rid, aid in membership.items():
            if rid in rgs and rgs[rid]:
                original_group_ids.setdefault(aid, set()).add(rgs[rid])
        # Process verified records first so legacy unlinked copies can join a
        # unique group but never conflate two different release groups.
        sorted_records = sorted(records,key=lambda r:rgs[r['id']] is None)
        for r in sorted_records:
            rid=r['id']; rg=rgs[rid]; old_id=membership.get(rid)
            old_album = entities.get(old_id)
            target = None
            if rg:
                if old_album and old_album.get('musicBrainzReleaseGroupId') == rg:
                    target=old_id
                else:
                    target=find_rg(rg)
                    if not target and old_album and not old_album.get('musicBrainzReleaseGroupId'):
                        # Reuse an old album ID only when no other copy has a
                        # different confirmed group; preserve its liked flag.
                        if original_group_ids.get(old_id,set()) <= {rg}:
                            target = old_id
                            old_album['musicBrainzReleaseGroupId'] = rg
                            changed=True
                if not target:
                    old_favorite = bool(old_album and old_album.get('liked'))
                    target=create(r,rg,old_favorite or self.album_identity(r) in old_likes)
                    changed=True
            else:
                if old_album:
                    # If this unlinked record belongs to a *verified* different
                    # work by title, don't silently assign it to another work.
                    target=old_id
                else:
                    target=find_name(r)
                if not target:
                    target=create(r,None,self.album_identity(r) in old_likes)
                    changed=True
            if membership.get(rid) != target:
                membership[rid]=target
                changed=True
        # An edition title correction never changes albumId. Update the
        # descriptive label when all its extant copies now agree.
        members={}
        for r in records:
            members.setdefault(membership[r['id']],[]).append(r)
        for aid,copies in members.items():
            names={self.album_identity(r) for r in copies}
            if len(names)==1:
                display=copies[0]
                if (entities[aid].get('title'),entities[aid].get('artist')) != (
                        display['title'],display['artist']):
                    entities[aid]['title']=display['title']
                    entities[aid]['artist']=display['artist']
                    changed=True
        # Prune removed copy references, preserve orphan album entities for
        # backups and future restoration; preference is never lost by deletion.
        for rid in list(membership):
            if rid not in by_id:
                del membership[rid]; changed=True
        if persist and (changed or existing_entities is None):
            db.execute('INSERT OR REPLACE INTO meta(key,data) VALUES(?,?)',
                       ('album-entities-v1',dumps(entities)))
            db.execute('INSERT OR REPLACE INTO meta(key,data) VALUES(?,?)',
                       ('album-copy-links-v1',dumps(membership)))
            # Legacy title-keyed favorites have now been folded into stable
            # Album IDs. Retaining that old preference key could incorrectly
            # re-apply 'liked' to a newly split or explicitly unliked album.
            if existing_entities is None:
                db.execute("DELETE FROM meta WHERE key='album-favorites-v1'")
        return entities,membership,records

    def album_catalog_snapshot(self):
        with closing(self.connect()) as db, db:
            db.execute('BEGIN')
            return self._album_catalog(db, persist=False)

    def album_favorites(self):
        """Compatibility view plus durable Album entities and copy relationships."""
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            entities,links,records = self._album_catalog(db)
        dates = {}
        for r in records:
            date=r.get('date') or ''
            album_id=links[r['id']]
            if isinstance(date,str) and re.fullmatch(r'\d{4}-\d{2}-\d{2}',date):
                if album_id not in dates or date<dates[album_id]:
                    dates[album_id]=date
        return {'albums':entities,'recordAlbumIds':links,
                'favorites':{rid:True for rid,aid in links.items() if entities[aid].get('liked') is True},
                'collectedAt':{rid:dates[aid] for rid,aid in links.items() if aid in dates}}

    def set_album_favorite(self, body):
        if not isinstance(body,dict) or set(body) != {'recordId','liked'}:
            raise ValidationError('专辑喜好请求格式不正确')
        if not isinstance(body['recordId'],str) or not RECORD_ID_RE.fullmatch(body['recordId']):
            raise ValidationError('专辑记录编号无效')
        if type(body['liked']) is not bool:
            raise ValidationError('我喜欢只能是开或关')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            entities,links,records = self._album_catalog(db)
            if body['recordId'] not in links:
                raise NotFoundError('记录不存在，请刷新页面')
            aid=links[body['recordId']]
            album=entities[aid]
            if album.get('liked') is not body['liked']:
                album['liked']=body['liked']
                db.execute('INSERT OR REPLACE INTO meta(key,data) VALUES(?,?)',
                           ('album-entities-v1',dumps(entities)))
                self.audit(db,'设置专辑喜欢状态',
                           {'recordId':body['recordId'],'albumId':aid,'liked':body['liked']})
            else:
                op_receipt.record(db)  # 喜好未变时仍可能补齐旧库的专辑关联。
        return self.album_favorites()

    def set_modules(self, enabled, start_page=None):
        enabled = clean_modules(enabled)
        if start_page is not None: start_page = clean_start_page(start_page)
        with closing(self.connect()) as db, db:
            before = self.meta_get(db, 'modules-v1')
            before_start_page = self.meta_get(db, 'start-page-v1')
            saved_start_page = start_page if start_page is not None else clean_start_page(
                before_start_page if before_start_page is not None else 'domestic')
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('modules-v1', dumps(enabled)))
            if start_page is not None:
                db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('start-page-v1', dumps(start_page)))
            self.audit(db, '调整功能模块', {'before': before, 'after': enabled,
                                          'beforeStartPage': before_start_page, 'afterStartPage': saved_start_page})
        return {'ok': True, 'enabled': enabled, 'startPage': saved_start_page}
    def require_module(self, name, db=None):
        if db is None:
            with closing(self.connect()) as conn:
                enabled = self.meta_get(conn, 'modules-v1')
        else:
            enabled = self.meta_get(db, 'modules-v1')
        enabled = clean_modules(enabled) if enabled is not None else {k: k != 'showcase' for k in MODULE_NAMES}
        if not enabled[name]:
            label = {'acquisition': '购入记录', 'trading': '二手交易', 'circulation': '海外周转', 'showcase': '收藏展示'}[name]
            raise ModuleDisabledError(f'请先在设置中启用「{label}」模块')

    def change_showcase_groups(self, data):
        """手动组 CRUD；全清单版本避免两台设备静默覆盖，组内顺序原样保存。"""
        if not isinstance(data, dict): raise ValidationError('展示组请求格式不正确')
        action = data.get('action')
        fields = {'create': {'action', 'expectedRevision', 'name', 'recordIds'},
                  'update': {'action', 'expectedRevision', 'id', 'name', 'recordIds'},
                  'delete': {'action', 'expectedRevision', 'id'}}
        if not isinstance(action, str) or action not in fields or set(data) != fields[action]:
            raise ValidationError('展示组操作或字段不正确')
        expected = data['expectedRevision']
        if type(expected) is not int or expected < 0:
            raise ValidationError('请提供有效的展示组版本')
        ident = uid() if action == 'create' else data['id']
        if not isinstance(ident, str) or not RECORD_ID_RE.fullmatch(ident):
            raise ValidationError('展示组编号不正确')
        incoming = None if action == 'delete' else clean_showcase_group(
            {'id': ident, 'name': data['name'], 'recordIds': data['recordIds']})
        with closing(self.connect()) as db, db:
            # 先取得写事务再读版本，直接调用 Store 时也不允许两次旧版本写入都成功。
            db.execute('BEGIN IMMEDIATE')
            self.require_module('showcase', db)
            stored = self.meta_get(db, 'showcase-groups-v1')
            before = clean_showcase_groups(stored) if stored is not None else {'revision': 0, 'groups': []}
            if before['revision'] != expected:
                raise ConflictError('展示组已在其他设备修改，请刷新后重试')
            groups = before['groups']
            position = next((i for i, group in enumerate(groups) if group['id'] == ident), None)
            if action != 'create' and position is None:
                raise ValidationError('展示组不存在，请刷新后重试')
            old = groups[position] if position is not None else None
            if incoming is not None:
                existing = {row['id'] for row in db.execute('SELECT id FROM records')}
                retained = set(old['recordIds']) if old is not None else set()
                if any(rid not in existing and rid not in retained for rid in incoming['recordIds']):
                    raise ValidationError('所选副本不存在，请刷新后重新选择')
            if action == 'create': groups.append(incoming)
            elif action == 'update': groups[position] = incoming
            else: groups.pop(position)
            after = clean_showcase_groups({'revision': before['revision'] + 1, 'groups': groups})
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('showcase-groups-v1', dumps(after)))
            self.audit(db, {'create': '创建展示组', 'update': '修改展示组', 'delete': '删除展示组'}[action],
                       {'groupId': ident, 'before': old, 'after': incoming,
                        'beforeRevision': before['revision'], 'afterRevision': after['revision']})
        return {'ok': True, **after}

    def _reservations(self, db):
        stored = self.meta_get(db, reservations.KEY)
        return reservations.clean(stored) if stored is not None else reservations.empty()

    def _put_reservations(self, db, doc):
        doc['revision'] += 1
        db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (reservations.KEY, dumps(doc)))

    def _check_not_reserved(self, db, ids):
        held = reservations.reserved_ids(self._reservations(db))
        name = next((held[i] for i in ids if i in held), None)
        if name is not None: raise ValidationError(f'这张专辑是「{name}」的预定，不能上架')

    def wanted_text_reviewed(self, item_id):
        """Do not let historical cleanup erase a later manual edit, even with a fresh revision."""
        with closing(self.connect()) as db:
            for row in db.execute("SELECT data FROM audit WHERE action IN ('修改预定条目','手机确认修改委托','直接修改委托')"):
                req = json.loads(row[0]).get('request', {})
                if req.get('item', {}).get('id') == item_id or any(d['id'] == item_id for d in req.get('changes', [])):
                    return True
        return False

    def change_reservations(self, data, *, planned=None):
        """预定单 CRUD 与「找到了」关联；全清单版本避免两台设备静默覆盖（同展示组）。"""
        if not isinstance(data, dict): raise ValidationError('预定请求格式不正确')
        expected = data.get('expectedRevision')
        if type(expected) is not int or expected < 0: raise ValidationError('请提供有效的预定单版本')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            self.require_module('trading', db)
            doc = self._reservations(db)
            if doc['revision'] != expected: raise ConflictError('预定单已在其他设备修改，请刷新后重试')
            before = json.loads(dumps(doc))
            def apply(request):
                return reservation_ops.apply(doc, request, new_id=uid, created_at=now())
            if planned is None:
                label, record_id = apply(data)
            else:
                # Internal only. No JSON action exposes a patch or an undo capability.
                label, data = planned(doc, apply)
                if not label: return {'ok': True, **doc}
                doc = reservations.clean(doc)
                record_id = None
            if record_id is not None:
                record = self.get(db, 'records', record_id)
                if record['status'] not in ('overseas', 'domestic', 'transit'):
                    raise ValidationError('只有库存或在途的专辑能记为已找到')
                if record.get('listed') and data.get('personId') != reservations.ME:   # 自己想要的不挡上架
                    raise ValidationError('这张专辑已上架，请先下架再记为预定')
            self._put_reservations(db, doc)
            if self._reservations(db) != doc:
                raise ConflictError('委托回读不一致')
            self.audit(db, label, {'request': data, 'beforeRevision': before['revision'],
                                   'afterRevision': doc['revision']})
        return {'ok': True, **doc}

    def prepare_photos(self, rid, entries):
        """Validate photo entries against the current set; returns [(ext, bytes | Path)].

        Entries are indexes into the existing photo set (keep, as its Path) or data URLs (new).
        Raises before any filesystem change, so save() can roll back cleanly.
        """
        if not isinstance(entries, list): raise ValidationError('照片数据不正确')
        d = self.photos_dir / rid
        existing = sorted([p for p in d.iterdir() if p.is_file()], key=lambda p: int(p.stem)) if d.exists() else []
        # 已超限的旧副本仍可编辑资料或逐步删减照片。
        if len(entries) > MAX_PHOTOS and not (
            len(entries) <= len(existing)
            and all(type(e) is int for e in entries)
            and len(set(entries)) == len(entries)
        ):
            raise ValidationError(f'每个副本最多可上传 {MAX_PHOTOS} 张实物照片')
        plan = []
        for e in entries:
            if isinstance(e, int) and not isinstance(e, bool):
                if not 0 <= e < len(existing): raise ValidationError('照片序号不存在，请刷新页面后重试')
                plan.append((existing[e].suffix, existing[e]))
            elif isinstance(e, str):
                m = PHOTO_RE.match(e)
                if not m: raise ValidationError('照片格式不正确，请使用 JPG/PNG/WebP 图片')
                try: raw = base64.b64decode(e[m.end():], validate=True)
                except Exception: raise ValidationError('照片数据损坏，请重新选择图片')
                if len(raw) > 8 * 1024 * 1024: raise ValidationError('单张照片过大，请重拍或压缩后再上传')
                plan.append((PHOTO_MIME[m.group(1)], raw))
            elif isinstance(e, dict) and set(e) == {'upload'}:
                plan.append(staged_bytes(self.path.parent, e['upload']))
            else: raise ValidationError('照片数据不正确')
        return plan
    def stage_photos(self, plan):
        """Write a complete photo set beside the live folders before the ledger commits.

        Kept photos are hard-linked (copied where links are unsupported, e.g. the browser build),
        so a save never holds the whole set in memory. Leftovers older than a week are pruned;
        newer ones are kept as evidence should a swap ever be interrupted.
        """
        root = self.path.parent / '.photo-swap'
        root.mkdir(exist_ok=True)
        for old in root.iterdir():
            if old.is_dir() and not old.is_symlink() and old.stat().st_mtime < time.time() - 7 * 86400:
                shutil.rmtree(old, ignore_errors=True)
        d = root / uuid.uuid4().hex
        d.mkdir()
        for i, (ext, src) in enumerate(plan):
            target = d / f'{i}{ext}'
            if isinstance(src, Path):
                try: os.link(src, target)
                except OSError: shutil.copyfile(src, target)
            else: target.write_bytes(src)
        return d
    def apply_photos(self, rid, staged):
        """Swap a staged set in with two renames, so a record's folder is never a mix of two sets.

        Idempotent: re-running after an interruption at any step finishes the swap
        (staged gone = already moved in; only the old set may still need removing).
        """
        d = self.photos_dir / rid
        old = staged.with_name(staged.name + '.old')
        if staged.exists():
            if d.exists() and not old.exists(): d.rename(old)
            if any(staged.iterdir()):
                self.photos_dir.mkdir(parents=True, exist_ok=True)
                staged.rename(d)
            else: staged.rmdir()
        shutil.rmtree(old, ignore_errors=True)
    def finish_photo_swaps(self, keys=None):
        """Apply photo swaps journaled in committed transactions, then drop their journal rows.

        Each save journals its swaps as meta rows `photo-swap:<staged dir>` inside the ledger
        transaction, so the commit is the single point where new photos take effect: a crash
        after it is rolled forward here on the next start. keys=None recovers every row.
        """
        root = self.path.parent / '.photo-swap'
        with closing(self.connect()) as db:
            if keys is None: keys = [r[0] for r in db.execute("SELECT key FROM meta WHERE key LIKE 'photo-swap:%'")]
            for key in keys:
                row = db.execute('SELECT data FROM meta WHERE key=?', (key,)).fetchone()
                if row: self.apply_photos(json.loads(row[0]), root / key.split(':', 1)[1])
            if keys:
                with db: db.executemany('DELETE FROM meta WHERE key=?', [(k,) for k in keys])
    def stash_cover(self, r):
        """封面 data URL → data/covers/<内容哈希>.<ext>，记录只留 /api/cover/ 引用。

        内容寻址：同一张图全库共用一个文件，换封面自然得到新 URL，浏览器缓存随之失效。
        非 data URL（空串或已是 /api/cover/ 引用）原样放行。
        """
        cover = r.get('cover')
        if not isinstance(cover, str) or not cover.startswith('data:image/'): return r
        m = PHOTO_RE.match(cover)
        if not m: raise ValidationError('封面格式不正确，请使用 JPG/PNG/WebP 图片')
        if len(cover) > 3000000: raise ValidationError('封面数据过大')
        try: raw = base64.b64decode(cover[m.end():], validate=True)
        except Exception: raise ValidationError('封面数据损坏，请重新选择图片')
        if not raw: raise ValidationError('封面数据为空')
        digest = hashlib.sha256(raw).hexdigest()[:16]
        ext = PHOTO_MIME[m.group(1)]
        self.covers_dir.mkdir(parents=True, exist_ok=True)
        (self.covers_dir / (digest + ext)).write_bytes(raw)
        r['cover'] = f'/api/cover/{digest}{ext}'
        return r
    def pending_drafts(self, db):
        return list((self.meta_get(db, DRAFT_KEY) or {}).get('drafts', []))


    def _take_draft(self, db, draft_id):
        """Store.save 的同一事务里调用：取走草稿，已不在时报冲突。"""
        drafts = self.pending_drafts(db)
        draft = next((d for d in drafts if d['id'] == draft_id), None)
        if draft is None:
            raise ConflictError('这张买入草稿已经入账或被丢弃，请关闭表单')
        self.meta_put(db, DRAFT_KEY, {'drafts': [d for d in drafts if d['id'] != draft_id]})
        return draft


    def _link_found(self, db, item_id, record_id):
        """待确认买入入账时（Store.save 的同一事务）：草稿关联的委托条目若还在待找，记为已找到并关联这张。"""
        try: self.require_module('trading', db)
        except ValidationError: return None
        doc = self._reservations(db)
        try: owner, _, item = reservation_ops.find(doc, item_id)
        except ValidationError: return None
        if item['status'] != 'wanted' or record_id in reservations.linked_ids(doc): return None
        item['status'] = 'found'; item['recordId'] = record_id; item.pop('lastRecordId', None)
        before = doc['revision']
        self._put_reservations(db, doc)
        self.audit(db, '想要的专辑已入手' if owner['kind'] == 'mine' else '预定已找到',
                    {'itemId': item_id, 'recordId': record_id, 'from': 'purchaseDraft', 'beforeRevision': before,
                     'afterRevision': doc['revision']})
        return owner['name']

    def save(self, data, *, metadata_only=False, agent_fields=False):
        if metadata_only: data = metadata_update(data)
        items=data.get('items')
        if items is None: items=[data]
        if not items or len(items)>500: raise ValidationError('一次可录入 1–500 张专辑')
        if 'batchFees' in data:
            shares=allocate(number(data['batchFees'],'整批额外费用'), [number(i.get('price'),'买入金额', optional=True) or 1 for i in items] if data.get('allocation')=='price' else [1]*len(items))
            items=[{**i,'fees':f} for i,f in zip(items,shares)]
        staged=[]
        # 新照片在提交前完整写进暂存目录，切换日志随账本一起提交；提交后只剩目录改名。事务或暂存失败则丢弃暂存，账本与照片都保持原样
        with _discard_staged(staged), closing(self.connect()) as db, db:
            result=[];plans=[]
            modules = self.meta_get(db, 'modules-v1')
            for item in items:
                photos=item.pop('photos',None);item.pop('photoCount',None)
                draft_id=item.pop('purchaseDraft',None)   # 从「待确认买入」打开的新增：同一事务里取走草稿
                self.stash_cover(item)  # 封面 data URL 落盘换引用，base64 不进库也不进审计
                if item.get('id'):
                    old=self.get(db,'records',item['id'])
                    if item.get('revision')!=old['revision']: raise ValidationError('记录已变更，请关闭详情并重新打开')
                    r=clean_record({**old,**item})
                    for k in ('id','status','sourceId','original','saleId','shipmentId','label','previousStatus','createdAt','listed','listingChannel','listingUrl','listingPreparation'):
                        if k in old: r[k]=old[k]
                        else: r.pop(k,None)
                    r['revision']=old['revision']+1
                    self.audit(db,'修改专辑',{'id':r['id'],'before':old})
                else:
                    r=clean_record({'currency': 'CNY', **item} if modules is not None and not modules['circulation'] else item)
                    status=r.get('status') if r.get('status') in ('overseas','domestic') else default_status(r['currency'])
                    if modules is not None and not modules['circulation']:
                        if item.get('status') == 'overseas':
                            raise ValidationError('请先在设置中启用「海外周转」模块')
                        status = 'domestic'
                    r.update(id=uid(),status=status,revision=1,createdAt=now())
                    draft=None
                    if draft_id is not None:
                        draft=self._take_draft(db,str(draft_id))
                        if draft.get('wantedItemId'):   # 为委托找的：那条若还在待找，同一事务里记为已找到
                            self._link_found(db,draft['wantedItemId'],r['id'])
                    self.audit(db,'添加专辑' if modules is not None and not modules['acquisition'] else '记录买入',
                               {'id':r['id'],'title':r['title'],**({'draft':draft['id'],'draftVia':draft.get('via')} if draft else {})})
                    if db.execute('SELECT 1 FROM records WHERE id=?',(r['id'],)).fetchone():
                        # 编号由操作标识推导：回执过期后重发同一操作，不能覆盖已入库并改过的副本。
                        # 审计已登记回执，并发重发会先在那里认出原操作。
                        raise ConflictError('这张专辑已经入库，请同步账本后核对')
                if photos is not None:
                    plan=self.prepare_photos(r['id'],photos)
                    plans.append((r['id'],plan))
                    r['photoCount']=len(plan)
                    if not item.get('id') or photos != list(range(old.get('photoCount', 0))):
                        r['photoRevision'] = old.get('photoRevision', 0) + 1 if item.get('id') else 1
                    elif 'photoRevision' in old: r['photoRevision'] = old['photoRevision']
                    # Clients updating photos without packaging retain the same physical
                    # photo identity. Explicit maps already address the new photo order.
                    if 'packaging' not in item and r.get('packaging', {}).get('photos'):
                        role_map = {}
                        for role, old_index in r['packaging']['photos'].items():
                            matches = [i for i, entry in enumerate(photos) if type(entry) is int and entry == old_index]
                            if matches: role_map[role] = matches[0]
                        packaging = {**r['packaging'], 'photos': role_map}
                        if 'photoRegions' in packaging:
                            packaging['photoRegions'] = {
                                role: region for role, region in packaging['photoRegions'].items()
                                if role in role_map or role == 'front' and role not in r['packaging']['photos']
                            }
                        r['packaging'] = packaging
                elif item.get('id'):
                    r['photoCount']=old.get('photoCount',0)
                    if 'photoRevision' in old: r['photoRevision'] = old['photoRevision']
                else: r['photoCount']=0
                validate_packaging_photos(r)
                for key in ('editionEvidence', 'manufacturedIn', 'salesCopy'):
                    if not agent_fields:
                        r.pop(key, None)
                        if item.get('id') and key in old: r[key] = old[key]
                _strip_listing_copy(r)
                self.put(db,'records',r);result.append(r['id'])
                # 专辑笔记在同专辑所有副本间共享：保存时传播给同名同艺人的其他记录
                if item.get('id') and 'noteAlbum' in item:
                    cur=db.execute("UPDATE records SET data=json_set(data,'$.noteAlbum',?) WHERE id!=? AND json_extract(data,'$.title')=? AND json_extract(data,'$.artist')=?",(r.get('noteAlbum',''),r['id'],r['title'],r['artist']))
                    if cur.rowcount:self.audit(db,'同步专辑笔记',{'id':r['id'],'title':r['title'],'siblings':cur.rowcount})
            # Persist Album entities alongside newly added/edited copies.
            # Editing a copy's title does not rekey an existing album.
            self._album_catalog(db)
            for rid,plan in plans: staged.append((rid,self.stage_photos(plan)))
            # 切换日志与账本同一事务：提交即生效，提交后进程退出也会在下次启动补完（finish_photo_swaps）
            db.executemany('INSERT INTO meta(key,data) VALUES(?,?)', [('photo-swap:'+d.name, dumps(rid)) for rid,d in staged])
        if staged: self.finish_photo_swaps(['photo-swap:'+d.name for _,d in staged])
        if metadata_only:
            # Return canonical editor fields (including shared notes), not state():
            # state() invokes the rate service and derives the entire ledger.
            with closing(self.connect()) as db:
                saved = self.get(db, 'records', result[0])
                affected = [r for r in self.rows(db, 'records') if r['id'] == saved['id'] or
                            'noteAlbum' in data and (r['title'], r['artist']) == (saved['title'], saved['artist'])]
                fields = ('id', 'revision', 'photoCount', 'photoRevision', *RECORD_METADATA_FIELDS)
                records = [{k: r[k] for k in fields if k in r} for r in affected]
                audit = [dict(r) for r in db.execute('SELECT * FROM audit ORDER BY id DESC LIMIT 100')][::-1]
            return {'ids': result, 'records': records, 'audit': audit}
        return {'ids':result}

    def correct_record_metadata(self, data):
        """Correct stored copy fields without normalizing or re-matching the release."""
        fields = {'title': ('专辑名', 500), 'catalogNumber': ('唱片编号', 5000)}
        if not isinstance(data, dict) or data.keys() - {'id', 'revision', *fields} or not (data.keys() & fields.keys()):
            raise ValidationError('更正只接受副本编号、版本号、专辑名和唱片编号，至少填写一项更正')
        rid, revision = data.get('id'), data.get('revision')
        if not isinstance(rid, str) or not rid.strip() or type(revision) is not int or revision < 1:
            raise ValidationError('更正需要有效的副本编号和版本号')
        values = {}
        for key, (label, limit) in fields.items():
            if key not in data:
                continue
            value = data[key]
            if not isinstance(value, str) or len(value) > limit:
                raise ValidationError(f'{label}须为不超过 {limit} 字的文字')
            values[key] = value.strip()
        if values.get('title') == '':
            raise ValidationError('请填写专辑名')

        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            record = self.get(db, 'records', rid)
            if record['revision'] != revision:
                raise ConflictError('副本已变更，请重新读取后再更正')
            before = {}
            if 'title' in values and values['title'] != record['title']:
                before['title'] = record['title']
                record['title'] = values['title']
            if 'catalogNumber' in values:
                info = record.get('releaseInfo')
                if info is None:
                    info = {}
                if not isinstance(info, dict):
                    raise ValidationError('副本的发行资料格式不正确，请先核对')
                if values['catalogNumber'] != (info.get('catalogNumber') or ''):
                    before['catalogNumber'] = info.get('catalogNumber')
                    record['releaseInfo'] = {**info, 'catalogNumber': values['catalogNumber']}
            if not before:
                op_receipt.record(db)
                return {'id': rid, 'revision': revision, 'changed': False}, []
            record['revision'] += 1
            self.put(db, 'records', record)
            after = {key: values[key] for key in before}
            self.audit(db, '更正副本资料', {'id': rid, 'before': before, 'after': after})
            event = db.execute('SELECT * FROM audit ORDER BY id DESC LIMIT 1').fetchone()
            return {'id': rid, 'revision': record['revision'], 'changed': True, **after}, [dict(event)]

    def _xianyu_listing_copy(self, db, item_id):
        copies = [r for r in self.rows(db, 'records') if trade_sync.listing_item_id(r) == item_id]
        if not copies:
            return None
        receipt = self.meta_get(db, trade_sync.RECEIPT_PREFIX + item_id)
        if len(copies) > 1 or (receipt is not None and receipt['id'] != copies[0]['id']):
            raise ConflictError('该闲鱼商品已关联其他副本，请核对上架资料')
        return copies[0]

    def record_xianyu_listing(self, data):
        receipt = trade_sync.clean_listing_receipt(data)
        revision = receipt.pop('revision')
        item_id = receipt['itemId']
        url = trade_sync.listing_url(item_id)
        key = trade_sync.RECEIPT_PREFIX + item_id
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            self.require_module('trading', db)
            record = self.get(db, 'records', receipt['id'])
            previous = self.meta_get(db, key)
            if previous is not None:
                if receipt != previous:
                    raise ConflictError('该闲鱼商品已有不同的发布回执，请核对副本及回执')
            else:
                owned = self._xianyu_listing_copy(db, item_id)
                if owned is not None and owned['id'] != record['id']:
                    raise ConflictError('该闲鱼商品已关联其他副本，请核对上架资料')
                if record['revision'] != revision:
                    raise ConflictError('副本已变更，请重新读取并核对这条回执')
                channel = record.get('listingChannel')
                has_other_link = record.get('listingUrl') and trade_sync.listing_item_id(record) != item_id
                if record.get('listed') and (has_other_link or channel and not trade_sync.xianyu_channel(channel)):
                    raise ConflictError('这张副本已有不同的上架资料，请先核对原商品')
                if not record.get('listed'): self._check_not_reserved(db, [record['id']])
                _mark_listed(record, clean_listing({'channel': trade_sync.CHANNEL, 'url': url}))
                record['revision'] += 1
                self.put(db, 'records', record)
                db.execute('INSERT INTO meta VALUES(?,?)', (key, dumps(receipt)))
                self.audit(db, '登记闲鱼上架回执', receipt)
            listed = bool(record.get('listed')) and trade_sync.listing_item_id(record) == item_id
            return {**receipt, 'revision': record['revision'], 'url': url, 'listed': listed}

    def last_audit(self, db, action, id):
        for (raw,) in db.execute("SELECT data FROM audit WHERE action=? ORDER BY id DESC LIMIT 500", (action,)):
            d=json.loads(raw)
            if d.get('id')==id: return d.get('before')
        return None

    def last_to_overseas(self, db, id):
        return self.last_audit(db,'to_overseas',id)

    def save_listing_details(self, data):
        mode, entries = clean_listing_details(data)
        editing = mode == 'edit'
        self.checkpoint()
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            self.require_module('trading', db)
            for record_id, (revision, listing) in entries.items():
                record = self.get(db, 'records', record_id)
                if record['revision'] != revision or bool(record.get('listed')) != editing:
                    raise ConflictError('专辑的上架状态或资料已变更，请重新打开表单')
                before = dict(record)
                if not editing: self._check_not_reserved(db, [record_id])
                _mark_listed(record, listing)
                if editing and all(before.get(key, '') == value for key, value in listing.items()):
                    continue
                item_id = trade_sync.listing_item_id(record)
                if item_id and (not editing or trade_sync.listing_item_id(before) != item_id):
                    owner = self._xianyu_listing_copy(db, item_id)
                    receipt = self.meta_get(db, trade_sync.RECEIPT_PREFIX + item_id)
                    if (owner and owner['id'] != record_id) or (receipt and receipt['id'] != record_id):
                        raise ConflictError('该闲鱼商品已关联其他副本，请核对上架资料')
                record['revision'] += 1
                self.put(db, 'records', record)
                self.audit(db, '修改上架信息' if editing else 'list', {'id': record_id, 'before': before})
            op_receipt.record(db)  # 已上架资料全未变化时不会写审计。
        return {'count': len(entries)}

    def bulk(self, data):
        ids=list(dict.fromkeys(data.get('ids',[])));action=data.get('action')
        if not ids: raise ValidationError('请先选择专辑')
        if action in ('list', 'unlist'): self.require_module('trading')
        if action in ('to_overseas', 'undo_to_overseas', 'to_domestic', 'undo_to_domestic'): self.require_module('circulation')
        listing = data.get('listing')
        if listing is not None:
            if action != 'list' or not isinstance(listing, dict): raise ValidationError('上架资料格式不正确')
            listing = clean_listing(listing)
        self.checkpoint()
        with closing(self.connect()) as db, db:
            for id in ids:
                r=self.get(db,'records',id);old=dict(r)
                if action=='to_overseas':
                    if r['status']!='domestic': raise ValidationError('只有国内库存的专辑能调回海外')
                    r['status']='overseas';r.pop('shipmentId',None);r.pop('listed',None);r.pop('label',None)
                elif action=='undo_to_overseas':
                    # 撤销「调回海外」：按审计里最近一次该专辑的调回记录还原包裹关联与上架标记；
                    # 之后记录若又被改过（revision 不连续）就拒绝，避免覆盖更新的修改
                    before=self.last_to_overseas(db,id)
                    if not before or r['status']!='overseas' or r['revision']!=before['revision']+1:
                        raise ValidationError('这张专辑之后又有变动，无法撤销；请手动处理')
                    r['status']='domestic'
                    if before.get('shipmentId'): r['shipmentId']=before['shipmentId']
                    if before.get('label'):
                        batch = self.get(db,'shipments',r['shipmentId']).get('batch')
                        if batch: r['label'] = batch + '-' + before['label'].split('-')[-1]
                    if before.get('listed'): r['listed']=before['listed']
                elif action=='to_domestic':
                    # 手动标为国内库存（不走包裹：例如自己带回、本就在国内买的）；运费分摊等钱的记录不动
                    if r['status']!='overseas': raise ValidationError('只有海外库存的专辑能手动标为国内库存')
                    r['status']='domestic'
                elif action=='undo_to_domestic':
                    before=self.last_audit(db,'to_domestic',id)
                    if not before or r['status']!='domestic' or r['revision']!=before['revision']+1:
                        raise ValidationError('这张专辑之后又有变动，无法撤销；请手动处理')
                    r['status']='overseas'
                elif action=='list':
                    self._check_not_reserved(db, [r['id']])
                    _mark_listed(r, listing)
                elif action=='unlist':
                    if r['status'] not in ('overseas','domestic'): raise ValidationError('只有库存中的专辑能取消上架')
                    r.pop('listed',None)
                elif action=='delete':
                    if r['status'] not in ('overseas','domestic'): raise ValidationError('在途或已售的专辑不能移除；请先处理包裹或交易')
                    r['previousStatus']=r['status'];r['status']='trash'
                elif action=='restore':
                    if r['status']!='trash': raise ValidationError('只能恢复回收站记录')
                    r['status']=r.get('previousStatus','domestic')
                else: raise ValidationError('不支持的操作')
                r['revision']+=1;self.put(db,'records',r);self.audit(db,action,{'id':id,'before':old})
        return {'count':len(ids)}
    # ── shipments (打包运输) ──
    def _split_shipment(self, db, s, charges, prepared=None):
        """每项分别平摊。待报价时只保留原金额，整包在同一次事务入账。"""
        weights = [1] * len(s['items'])
        pending = prepared.get('pending') if prepared else s.get('ratePending')
        if pending: s['ratePending'] = True
        else: s.pop('ratePending', None)
        if prepared:
            if prepared['quote']: s['rateQuote'] = prepared['quote']
            else: s.pop('rateQuote', None)
        shares = [{} for _ in weights]
        for key, unit, label in financial_rates.CHARGES:
            currency, original = charges[key]
            if key == 'packing' and currency == s['currency']: s.pop(unit, None)
            elif key == 'duty' and not original and currency == 'CNY':
                for k in ('duty', 'dutyOriginal', 'dutyCurrency'): s.pop(k, None)
                continue
            else: s[unit] = currency
            if prepared and not (prepared.get('keepYen') and currency == 'JPY' and original):
                s[key] = None if pending else money(self.to_cny(original, currency, s['date'], label, prepared['quote']))
            if currency == 'JPY' or pending: s[key+'Original'] = money(original)
            else: s.pop(key+'Original', None)
            name = 'fee' if key == 'cost' else key
            converted = [None]*len(weights) if pending else allocate(Decimal(s.get(key) or 0), weights)
            for part, value, raw in zip(shares, converted, allocate(original, weights)):
                part[name], part[name+'Original'] = value, raw
        for item, part in zip(s['items'], shares):
            r = self.get(db, 'records', item['recordId'])
            r['fees'] = money(Decimal(r.get('fees') or 0) - ship_share(item) + ship_share(part))
            r['revision'] += 1
            self.put(db, 'records', r)
            item.pop('duty', None); item.pop('dutyOriginal', None)
            item.update(part)
    def prepare_financial(self, kind, data):
        return financial_rates.prepare(self, kind, data)
    def to_cny(self, amount, currency, date, label='金额', quote=None):
        if currency == 'CNY' or amount == 0: return amount
        if not financial_rates.valid_basis(quote, date):
            raise ValidationError(f'暂无可靠汇率，无法折算日元{label}；可直接填人民币金额')
        return Decimal(str(amount)) * Decimal(quote['rate']) / 100
    def _shipment_batch(self, db, date, shipment=None):
        # 旧标签可能已打印。历史批次号只允许原包裹改回当天时复用。
        base = batch_code(date, set())
        own = (shipment or {}).get('previousBatches', [])
        for code in own:
            if code[:6] == base: return code
        rows = self.rows(db, 'shipments')
        taken = {s.get('batch') for s in rows}
        taken.update(code for s in rows for code in s.get('previousBatches', []))
        return batch_code(date, taken)

    def _sync_shipment_batch(self, db, s):
        old = s.get('batch')
        if not old or old[:6] == batch_code(s['date'], set()): return
        new = self._shipment_batch(db, s['date'], s)
        s['previousBatches'] = [b for b in s.get('previousBatches', []) if b != new] + [old]
        s['batch'] = new
        for item in s['items']:
            r = self.get(db, 'records', item['recordId'])
            if r.get('shipmentId') != s['id']: continue
            prefix, _, suffix = r.get('label', '').partition('-')
            if prefix != old or not suffix.isdigit(): raise ValidationError('包裹内的副本编号异常，无法改期')
            r['label'] = new + '-' + suffix
            r['revision'] += 1
            self.put(db, 'records', r)

    def ship(self,data, *, prepared=None):
        prepared = prepared or self.prepare_financial('ship', data)
        self.require_module('circulation')
        ids=list(dict.fromkeys(data.get('ids',[])))
        if not ids: raise ValidationError('请选择要运输的专辑')
        currency=data.get('currency') or 'CNY'
        if currency not in ('CNY','JPY'): raise ValidationError('币种不支持')
        _, _, charges = financial_rates.shipment_money({}, data)
        method=str(data.get('method','')).strip()
        if not method or len(method)>50: raise ValidationError('请填写运输方式')
        date=day(data.get('date'),'发货日期')
        s={'id':uid(),'method':method,'date':date,'currency':currency,
            'note':str(data.get('note','')),'status':'transit','arrivedDate':'','createdAt':now(),
            'items':[]}
        if currency == 'JPY' and prepared['quote']: s['rateQuote'] = prepared['quote']
        with closing(self.connect()) as db, db:
            financial_rates.check(self, prepared)
            rs=[self.get(db,'records',id) for id in ids]
            if any(r['status']!='overseas' for r in rs): raise ValidationError('只有海外库存的专辑能打包运输')
            rs=label_order(rs)
            s['batch']=self._shipment_batch(db,date);s['nextLabel']=len(rs)+1
            s['items']=[{'recordId':r['id'],'fee':'0.00','feeOriginal':'0.00'} for r in rs]
            for n,r in enumerate(rs,1):
                r['previousStatus']='overseas';r['status']='transit';r['shipmentId']=s['id'];r['label']=copy_label(s['batch'],n)
                self.put(db,'records',r)
            self._split_shipment(db,s,charges,prepared)
            self.put(db,'shipments',s);self.audit(db,'打包运输',{'id':s['id'],'count':len(rs),'cost':s['cost'],'packing':s['packing'],**({'duty':s['duty']} if 'duty' in s else {})})
        return {'id':s['id']}
    def shipment_action(self,data):
        self.require_module('circulation')
        with closing(self.connect()) as db, db:
            s=self.get(db,'shipments',data.get('id'));old=json.loads(dumps(s));action=data.get('action')
            if action=='arrive':
                if s['status']!='transit': raise ValidationError('只有在途包裹能签收')
                s['status']='arrived';s['arrivedDate']=day(data.get('date'),'签收日期')
                for item in s['items']:
                    r=self.get(db,'records',item['recordId'])
                    if r['status']!='transit': raise ValidationError('包裹状态与专辑不一致，请刷新页面')
                    r['status']='domestic';r['revision']+=1;self.put(db,'records',r)
            elif action=='undo_arrive':
                if s['status']!='arrived': raise ValidationError('只有已签收的包裹能回滚')
                # 只拦此刻不在国内库存的专辑（售出后已退货的已回到国内库存，不拦）；报错点名每一张和它现在的位置
                stuck=[r for r in (self.get(db,'records',item['recordId']) for item in s['items']) if r['status']!='domestic']
                if stuck:
                    names='、'.join(f"《{r.get('title') or '未命名'}》（{RECORD_STATUS_NAMES.get(r['status'],r['status'])}）" for r in stuck[:5])
                    more=f' 等 {len(stuck)} 张' if len(stuck)>5 else ''
                    raise ValidationError(f'{names}{more}不在国内库存，无法回滚；请先处理这些专辑')
                s['status']='transit';s['arrivedDate']=''
                for item in s['items']:
                    r=self.get(db,'records',item['recordId']);r['status']='transit';r['revision']+=1;self.put(db,'records',r)
            elif action=='cancel':
                if s['status']!='transit': raise ValidationError('包裹已签收，不能撤销运输')
                for item in s['items']:
                    r=self.get(db,'records',item['recordId'])
                    if r['status']=='transit':
                        r['fees']=money(max(Decimal(r.get('fees') or 0)-ship_share(item),Decimal('0')))
                        r['status']='overseas';r.pop('shipmentId',None);r.pop('label',None);r['revision']+=1;self.put(db,'records',r)
                s['status']='cancelled'
            else: raise ValidationError('不支持的操作')
            self.put(db,'shipments',s);self.audit(db,'运输 '+action,{'before':old,'after':s})
        return {'ok':True}
    def update_shipment(self,data, *, prepared=None):
        prepared = prepared or self.prepare_financial('update_shipment', data)
        self.require_module('circulation')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            s=self.get(db,'shipments',data.get('id'));old=json.loads(dumps(s))
            financial_rates.check(self, prepared, s)
            if s['status']=='cancelled': raise ValidationError('已撤销的包裹不能修改')
            if 'method' in data:
                m=str(data['method']).strip()
                if not m or len(m)>50: raise ValidationError('请填写运输方式')
                s['method']=m
            if 'note' in data: s['note']=str(data['note'])
            if 'date' in data: s['date']=day(data['date'],'发货日期')
            drop=list(dict.fromkeys(data.get('remove') or []));add=list(dict.fromkeys(data.get('add') or []))
            if (drop or add) and s['status']!='transit': raise ValidationError('只有在途包裹能增减专辑；已签收的请先回滚签收')
            have={i['recordId'] for i in s['items']}
            if any(x not in have for x in drop): raise ValidationError('要移出的专辑不在这个包裹里，请刷新页面')
            if any(x in have for x in add): raise ValidationError('要添加的专辑已在包裹里，请刷新页面')
            for rid in drop:
                item=next(i for i in s['items'] if i['recordId']==rid);r=self.get(db,'records',rid)
                r['fees']=money(max(Decimal(r.get('fees') or 0)-ship_share(item),Decimal('0')))
                r['status']='overseas';r.pop('shipmentId',None);r.pop('label',None);r['revision']+=1;self.put(db,'records',r)
                s['items'].remove(item)
            if 'date' in data: self._sync_shipment_batch(db,s)
            for r in label_order([self.get(db,'records',rid) for rid in add]):
                rid=r['id']
                if r['status']!='overseas': raise ValidationError('只有海外库存的专辑能加入包裹')
                r['previousStatus']='overseas';r['status']='transit';r['shipmentId']=s['id'];r['revision']+=1
                if s.get('batch'):   # 旧包裹（编号上线前）没有批次号，不补
                    r['label']=copy_label(s['batch'],s['nextLabel']);s['nextLabel']+=1
                self.put(db,'records',r)
                s['items'].append({'recordId':rid,'fee':'0.00','feeOriginal':'0.00','packing':'0.00','packingOriginal':'0.00'})
            if not s['items']: raise ValidationError('包裹至少留一张专辑；要清空请撤销这个包裹')
            _, reprice, charges = financial_rates.shipment_money(old, data)
            if reprice or drop or add:
                self._split_shipment(db, s, charges, prepared if reprice else None)
            self.put(db,'shipments',s);self.audit(db,'修改运输',{'before':old,'after':s})
        return {'ok':True}
    # ── sales ──
    def sell(self,data, *, prepared=None):
        prepared = prepared or self.prepare_financial('sell', data)
        self.require_module('trading')
        person_id = data.get('reservation')
        with closing(self.connect()) as db, db:
            if person_id is not None or data.get('shipWith'): db.execute('BEGIN IMMEDIATE')
            sale = self._write_sale(db, data, prepared=prepared)
            if person_id is not None:
                # 预定交付：本单里该客户已找到的专辑记为已交付，抵扣这几张的定金（及旧版整次定金；只记在单上，不改成交价）
                doc = self._reservations(db)
                used = reservation_ops.deliver(doc, person_id, {i['recordId'] for i in sale['items']}, sale['id'])
                person = reservations.find_person(doc, person_id)
                sale['reservation'] = {'personId': person_id, 'name': person['name'], 'deposit': used}
                self.put(db, 'sales', sale); self._put_reservations(db, doc)
                self.audit(db, '预定交付', {'saleId': sale['id'], 'personId': person_id})
            terms = {k: data[k] for k in sale_progress.FIELDS if k in data}
            mates = data.get('shipWith') or []
            if mates: terms['awaitingShip'] = True   # 先记成待发货，再和其余几笔一起发出
            if terms:
                sale_progress.set_terms(sale, terms, self._customer_name(db))
                self.put(db, 'sales', sale)
            if mates:
                postage = sum((Decimal(self.get(db, 'sales', i).get('postage') or '0') for i in mates), Decimal(sale['postage']))
                self._ship_sales(db, [sale['id'], *mates], data.get('shippedDate') or sale['date'], postage)
        return {'id': sale['id']}

    def _customer_name(self, db):
        return lambda pid: reservations.find_person(self._reservations(db), pid)['name']

    def _ship_sales(self, db, ids, date, postage):
        """登记发货；多笔是同一位客户合并发出，在一个事务里一起改（全成或全不成）。"""
        if not isinstance(ids, list) or not ids: raise ValidationError('请选择要发货的交易')
        sales = [self.get(db, 'sales', i) for i in dict.fromkeys(ids)]
        before = json.loads(dumps(sales))
        sale_progress.ship(sales, date, postage, uid())
        for old, sale in zip(before, sales):
            self.put(db, 'sales', sale); self.audit(db, '销售 ship', {'before': old, 'after': sale})

    def _write_sale(self, db, data, *, prepared=None, xianyu_order=None):
        ids=list(dict.fromkeys(data.get('ids',[])))
        if not ids: raise ValidationError('请选择要出售的专辑')
        currency=data.get('currency') or 'CNY'
        if currency not in ('CNY','JPY'): raise ValidationError('币种不支持')
        # 逐件定价（2026-12-03）：prices 给出每张成交价，总价为其合计；未给时沿用旧口径「总价按张数平摊」
        prices=sale_prices(data.get('prices'),ids)
        gross=sum(prices,Decimal(0)) if prices is not None else number(data.get('gross'),'成交价')
        fees=number(data.get('fees',0),'平台扣费')
        postage=number(data.get('postage',0),'寄出运费')
        packing=number(data.get('packing',0),'打包费')
        date=day(data.get('date'),'售出日期')
        if data.get('status') not in (None,'shipping'): raise ValidationError('售出后需买家确认收货才到账')
        address=str(data.get('address','')).strip()
        if len(address)>500: raise ValidationError('地址过长')
        # 日元按售出日汇率折算人民币入账，原币金额与分摊留存（同运费口径）
        quote = prepared['quote'] if prepared is not None else None
        if prepared is not None:
            financial_rates.check(self, prepared)
        rs=[self.get(db,'records',id) for id in ids]
        if any(r['status'] not in ('overseas','domestic') for r in rs): raise ValidationError('其中有专辑不能出售，请刷新列表')
        s={'id':uid(),'date':date,'status':'shipping','receivedDate':'','currency':currency,'address':address,
            'note':str(data.get('note','')),'channel':str(data.get('channel','闲鱼')),'orderId':str(data.get('orderId','')),
            'createdAt':now(),'items':[{'recordId':r['id'],'refund':'0.00'} for r in rs]}
        # 成交价按逐件价格分（总额不变）；平台扣费、寄出运费、打包费是整单共享，按张数平摊
        set_sale_amount(s,'gross',gross,self.to_cny(gross,currency,date,quote=quote),prices)
        for key,value in (('fees',fees),('postage',postage),('packing',packing)):
            set_sale_amount(s,key,value,self.to_cny(value,currency,date,quote=quote))
        if currency == 'JPY' and quote: s['rateQuote'] = quote
        if xianyu_order is not None: s['xianyuOrder'] = xianyu_order
        for r in rs:
            r['previousStatus']=r['status'];r['status']='shipping';r['saleId']=s['id'];r['revision']+=1;self.put(db,'records',r)
        self.put(db,'sales',s);self.audit(db,'记录售出',s)
        return s

    def _xianyu_sale(self, db, order_id):
        sales = [sale for sale in self.rows(db, 'sales') if trade_sync.xianyu_channel(sale.get('channel'))
                 and str(sale.get('orderId') or '').strip() == order_id]
        if len(sales) > 1:
            raise ConflictError('有多笔销售单使用该闲鱼订单号，请先核对')
        return sales[0] if sales else None

    def record_xianyu_order(self, data):
        order = trade_sync.clean_paid_order(data)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            self.require_module('trading', db)
            sale = self._xianyu_sale(db, order['orderId'])
            if sale and 'xianyuOrder' in sale:
                if sale['xianyuOrder'] != order:
                    raise ConflictError('该闲鱼订单已按不同内容登记，请核对订单')
            else:
                record = self._xianyu_listing_copy(db, order['itemId'])
                if sale:
                    if (not record or [i['recordId'] for i in sale['items']] != [record['id']]
                            or (sale.get('currency') or 'CNY') != 'CNY'
                            or (sale['date'], sale['gross']) != (order['date'], order['gross'])):
                        raise ConflictError('该闲鱼订单与已有销售单不一致，请核对')
                else:
                    if not record or not record.get('listed') or record['status'] not in ('domestic', 'overseas'):
                        raise ConflictError('请先将闲鱼商品关联到已上架的库存副本')
                    sale = self._write_sale(db, {**order, 'ids': [record['id']], 'currency': 'CNY',
                                                 'channel': trade_sync.CHANNEL}, xianyu_order=order)
            return _xianyu_order_status(sale)

    def _receive_sale(self, db, sale, date):
        sale['status'] = 'complete'
        sale['receivedDate'] = day(date, '到账日期')
        sale_progress.settle(sale, sale['receivedDate'])
        for item in sale['items']:
            record = self.get(db, 'records', item['recordId'])
            record['status'] = 'sold'
            record['revision'] += 1
            self.put(db, 'records', record)

    def record_xianyu_settlement(self, data):
        event = trade_sync.clean_settlement(data)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            self.require_module('trading', db)
            sale = self._xianyu_sale(db, event['orderId'])
            if sale is None:
                raise ConflictError('找不到该闲鱼订单，请先登记付款')
            if sale['status'] not in ('shipping', 'complete'):
                raise ConflictError('该订单已退款、退货或撤销，请核对后处理')
            status = _xianyu_order_status(sale)
            new_date = event['settledDate']
            old_date = status['settledDate']
            if new_date and (new_date < sale['date'] or old_date and new_date != old_date):
                raise ConflictError('到账日期早于付款日期或与已登记日期不一致，请核对')
            if sale['status'] == 'complete':
                if new_date and not old_date:
                    raise ConflictError('销售单已交易，请核对已记录的到账日期')
                return status
            facts = {'buyerReceived': status['buyerReceived'] or event['buyerReceived'],
                     'settledDate': old_date or new_date}
            if all(status[key] == value for key, value in facts.items()):
                return status
            before = dict(sale)
            sale['xianyuSettlement'] = facts
            if facts['buyerReceived'] and facts['settledDate']:
                self._receive_sale(db, sale, facts['settledDate'])
            self.put(db, 'sales', sale)
            action = '销售 receive' if sale['status'] == 'complete' else '同步闲鱼订单进度'
            self.audit(db, action, {'before': before, 'after': sale})
            return _xianyu_order_status(sale)

    def update_sale(self,data, *, prepared=None):
        """补录/修正共享费用（平台扣费、寄出运费、打包费）与逐件成交价，不改变币种、到账日期或生命周期。"""
        prepared = prepared or self.prepare_financial('update_sale', data)
        self.require_module('trading')
        with closing(self.connect()) as db, db:
            before=self.get(db,'sales',data.get('id'))
        if before['status'] not in ('shipping','complete'):
            raise ValidationError('只有售出中或已确认收货的销售单能修改费用')
        currency=before.get('currency') or 'CNY'
        suffix='Original' if currency=='JPY' else ''
        changes={}
        for key,label in (('fees','平台扣费'),('postage','寄出运费'),('packing','打包费')):
            if key not in data: continue
            orig=number(data[key],label)
            previous=before.get(key+suffix, None if currency=='JPY' and key!='packing' else '0')
            if previous is not None and orig==Decimal(previous): continue
            # 汇率查询在数据库事务之外；沿用售出日折算口径。
            changes[key]=(orig,self.to_cny(orig,currency,before['date'],label,prepared['quote']),None)
        prices=sale_prices(data.get('prices'),[i['recordId'] for i in before['items']])
        if prices is not None and prices!=[Decimal(i.get('gross'+suffix) or i['gross']) for i in before['items']]:
            # 闲鱼同步的订单成交价来自订单事实，重试幂等依赖它，不在这里改
            if 'xianyuOrder' in before: raise ValidationError('闲鱼同步的订单成交价以订单为准，不能修改')
            total=sum(prices,Decimal(0))
            changes['gross']=(total,self.to_cny(total,currency,before['date'],'成交价',prepared['quote']),prices)
        with closing(self.connect()) as db, db:
            s=self.get(db,'sales',data.get('id'));old=json.loads(dumps(s))
            financial_rates.check(self, prepared, s)
            if s!=before: raise ValidationError('销售单已变化，请刷新后重试')
            for key,(orig,cny,weights) in changes.items():
                set_sale_amount(s,key,orig,cny,weights)
            if 'gross' in changes: sale_progress.check(s)
            if changes and currency == 'JPY' and prepared['quote']: s['rateQuote'] = prepared['quote']
            self.put(db,'sales',s);self.audit(db,'修改销售费用',{'before':old,'after':s})
        return {'ok':True}
    def sale_action(self,data):
        self.require_module('trading')
        with closing(self.connect()) as db, db:
            action=data.get('action')
            if action=='ship':
                db.execute('BEGIN IMMEDIATE')
                self._ship_sales(db, data.get('ids'), data.get('date'), data.get('postage'))
                return {'ok':True}
            s=self.get(db,'sales',data.get('id'));old=json.loads(dumps(s))
            if action=='undo_refund':
                # 撤销退款 / 退货：纠正误操作，交易回到退款前（售出中或已售出）；审计保留前后。
                if s['status'] not in ('refunded','returned'): raise ValidationError('只有已退款或已退货的交易能撤销退款')
                settled=bool(s.get('receivedDate'))   # 收货后才退的，撤销后回到「已售出」
                if s['status']=='returned' or s.get('unshipped'):
                    recs=[self.get(db,'records',item['recordId']) for item in s['items']]
                    if any(r['status'] not in ('overseas','domestic') or r.get('saleId') for r in recs):
                        raise ValidationError('退回的专辑已再次售出、移动或删除，不能撤销')
                    for r in recs: r['status']='sold' if settled else 'shipping';r['saleId']=s['id'];r['revision']+=1;self.put(db,'records',r)
                # 未发货退款清零过的平台扣费、寄出运费原样恢复
                kept=s.pop('refundKeptCosts',None)
                if kept:
                    for k,v in kept['sale'].items(): s[k]=v
                    for item,costs in zip(s['items'],kept['items']): item.update(costs)
                s['status']='complete' if settled else 'shipping';s.pop('refundDate',None);s.pop('unshipped',None);set_return_postage(s,0)
                for item in s['items']: item.pop('refund',None)
                self.put(db,'sales',s);self.audit(db,'销售 undo_refund',{'before':old,'after':s})
                return {'ok':True}
            if action=='return_postage':
                # 已退货后补填 / 修改自己承担的寄回运费（人民币），计入这笔交易的损失
                if s['status']!='returned': raise ValidationError('只有已退货的交易能填寄回运费')
                set_return_postage(s,number(data.get('returnPostage') or 0,'寄回运费'))
                self.put(db,'sales',s);self.audit(db,'修改寄回运费',{'before':old,'after':s})
                return {'ok':True}
            settled=s['status']=='complete'
            if settled and action!='refund': raise ValidationError('已确认收货，只能修改销售费用或登记退款、退货')
            if s['status'] not in ('shipping','complete'): raise ValidationError('这笔交易已处理，不能重复操作')
            if action=='terms': sale_progress.set_terms(s, data, self._customer_name(db))
            elif action=='pay_balance': sale_progress.pay_balance(s, data.get('date'))
            elif action=='receive':
                if s.get('awaitingShip'): raise ValidationError('这笔交易还没登记发货，请先登记发货')
                self._receive_sale(db, s, data.get('date'))
            elif action=='cancel':
                s['status']='cancelled'
                doc=self._reservations(db)
                if reservation_ops.undeliver(doc, s['id']): self._put_reservations(db, doc)
                s.pop('xianyuSettlement', None)
                for item in s['items']:
                    r=self.get(db,'records',item['recordId']);r['status']=r.get('previousStatus') if r.get('previousStatus') in ('overseas','domestic') else 'domestic';r.pop('saleId',None);r['revision']+=1;self.put(db,'records',r)
            elif action=='refund':
                refund=number(data.get('refund'),'退款总额')
                if refund>Decimal(s['gross']): raise ValidationError('退款不能超过买家支付总额')
                shares=allocate(refund,[Decimal(i['gross']) for i in s['items']])
                # 两种场景：unshipped = 还没发货就退款（专辑没离手，回到售出前的位置，平台扣费与运费没发生、清零，撤销时恢复）；
                # returned = 已发货、买家退回（专辑回国内库存，平台扣费、寄出运费与自己承担的寄回运费记为损失）。
                # 两者都不传 = 仅退款，买家留着专辑（收货后的售后补偿，以及旧版单）
                unshipped=data.get('unshipped') is True;returned=data.get('returned') is True and not unshipped
                if settled:
                    if unshipped: raise ValidationError('买家已经收货，请选择退货或仅退款')
                    if not s.get('receivedDate'): s['receivedDate']=s['date']   # 旧单没记到账日，沿用统计口径
                    if day(data.get('date'),'退款日期')<s['receivedDate']: raise ValidationError('退款日期不能早于到账日期')
                s['status']='returned' if returned else 'refunded';s['refundDate']=day(data.get('date'),'退款日期')
                if not settled: s.pop('xianyuSettlement', None)
                if returned: set_return_postage(s,number(data.get('returnPostage') or 0,'寄回运费'))
                if unshipped:
                    keys=('fees','postage','packing','feesOriginal','postageOriginal','packingOriginal')
                    s['unshipped']=True
                    s['refundKeptCosts']={'sale':{k:s[k] for k in keys if k in s},'items':[{k:i[k] for k in keys if k in i} for i in s['items']]}
                    for obj in (s,*s['items']):
                        for k in keys:
                            if k in obj: obj[k]='0.00'
                for item,share in zip(s['items'],shares):
                    item['refund']=share
                    if returned or unshipped:
                        r=self.get(db,'records',item['recordId'])
                        r['status']=r.get('previousStatus') if unshipped and r.get('previousStatus') in ('overseas','domestic') else 'domestic'
                        r.pop('saleId',None);r['revision']+=1;self.put(db,'records',r)
            else: raise ValidationError('不支持的操作')
            self.put(db,'sales',s);self.audit(db,'销售 '+action,{'before':old,'after':s})
        return {'ok':True}
    def finish_archive_restore(self):
        """Roll forward a committed full restore before accepting more requests (D-040)."""
        if not self._archive_pending: return
        with closing(self.connect()) as db:
            name = self.meta_get(db, 'archive-restore-v1')
        if name is None:
            self._archive_pending = False
            return
        if not isinstance(name, str) or not re.fullmatch(r'\.archive-restore-[0-9a-f]{32}', name):
            raise ValidationError('备份恢复日志无效，请保留数据目录并检查')
        staged = self.path.parent / name
        if not staged.is_dir() or staged.is_symlink():
            raise ValidationError('备份恢复暂存目录缺失，请保留数据目录并检查')
        previous = staged / 'previous'
        for folder in ('photos', 'covers', 'digital-twins', 'engine-models'):
            source, target = staged / folder, self.path.parent / folder
            if source.exists():
                if target.exists():
                    previous.mkdir(exist_ok=True)
                    target.rename(previous / folder)
                source.rename(target)
        # An empty previous directory also records a restore into an empty instance.
        if previous.exists():
            keep = self.path.parent / 'backups' / 'pre-restore'
            if keep.exists(): shutil.rmtree(keep)
            keep.parent.mkdir(exist_ok=True)
            previous.rename(keep)
        with closing(self.connect()) as db, db:
            db.execute("DELETE FROM meta WHERE key='archive-restore-v1'")
        self._archive_pending = False
        shutil.rmtree(staged, ignore_errors=True)

    def restore_backup(self,b, *, archive_stage=None):
        self.finish_archive_restore()
        if not isinstance(b,dict) or b.get('format')!='album-ledger': raise ValidationError('不是兼容的完整备份文件')
        if not isinstance(b.get('records'),list) or not isinstance(b.get('sales'),list): raise ValidationError('备份内容不完整')
        if not isinstance(b.get('settings', {}), dict): raise ValidationError('备份的设置无效')
        settings = dict(b.get('settings', {}))
        # Recovery instructions are local, never imported from an untrusted backup.
        settings = {k: v for k, v in settings.items()
                    if k != 'archive-restore-v1' and not k.startswith('photo-swap:')}
        if archive_stage is not None:
            staged = Path(archive_stage)
            if (staged.parent != self.path.parent or staged.is_symlink() or not staged.is_dir()
                    or not re.fullmatch(r'\.archive-restore-[0-9a-f]{32}', staged.name)):
                raise ValidationError('备份恢复暂存目录无效')
        if 'modules-v1' in settings: settings['modules-v1'] = clean_modules(settings['modules-v1'])
        if 'start-page-v1' in settings: settings['start-page-v1'] = clean_start_page(settings['start-page-v1'])
        if 'listing-preferences-v1' in settings:
            from domain_listing import clean_preferences
            settings['listing-preferences-v1'] = clean_preferences(settings['listing-preferences-v1'])
        if 'album-favorites-v1' in settings:
            likes = settings['album-favorites-v1']
            if (not isinstance(likes,dict) or len(likes)>50000 or any(
                not isinstance(k,str) or len(k)>1200 or '\u001f' not in k or v is not True
                for k,v in likes.items())):
                raise ValidationError('备份的专辑喜好数据无效')
        if 'album-entities-v1' in settings:
            albums=settings['album-entities-v1']
            if (not isinstance(albums,dict) or len(albums)>100000 or any(
                not isinstance(aid,str) or not re.fullmatch(r'[0-9a-f]{32}',aid)
                or not isinstance(album,dict) or album.get('id') != aid
                or not isinstance(album.get('title'),str) or len(album['title'])>500
                or not isinstance(album.get('artist'),str) or len(album['artist'])>500
                or type(album.get('liked')) is not bool
                or not isinstance(album.get('createdAt'),str) or len(album['createdAt'])>40
                or (album.get('musicBrainzReleaseGroupId') is not None and (
                    not isinstance(album['musicBrainzReleaseGroupId'],str)
                    or not MBID_RE.fullmatch(album['musicBrainzReleaseGroupId'])))
                for aid,album in albums.items())):
                raise ValidationError('备份的专辑实体数据无效')
        if 'album-copy-links-v1' in settings:
            links=settings['album-copy-links-v1']
            if (not isinstance(links,dict) or len(links)>100000 or any(
                not isinstance(rid,str) or not RECORD_ID_RE.fullmatch(rid)
                or not isinstance(aid,str) or not re.fullmatch(r'[0-9a-f]{32}',aid)
                for rid,aid in links.items())):
                raise ValidationError('备份的专辑副本关联无效')
            if 'album-entities-v1' in settings and any(
                    aid not in settings['album-entities-v1'] for aid in links.values()):
                raise ValidationError('备份的专辑副本关联无效')
        if 'showcase-groups-v1' in settings:
            settings['showcase-groups-v1'] = clean_showcase_groups(settings['showcase-groups-v1'])
        if 'twin-model-assets-v1' in settings:
            self._validate_model_manifests(settings['twin-model-assets-v1'])
        settings.pop('album-engine-plugin-v1', None)
        if TWIN_KEY in settings:
            registry = clean_registry(settings[TWIN_KEY])
            registry['epoch'] = uid(); registry['revision'] += 1
            for job in registry['jobs'].values():
                if job['status'] in ('queued', 'running'):
                    job.update(status='interrupted', error='备份中的生成任务未继续执行，请手动重试', leaseUntil=0)
                    job.pop('claim', None); job['seq'] += 1
        # 新键只验结构与类型；恢复可能带来不存在的记录 ID / 过期关联，读取时再忽略或标待核对。
        if 'artist-identities-v1' in b.get('settings', {}):
            clean_artist_identities(b['settings']['artist-identities-v1'])
        if 'record-work-links-v1' in b.get('settings', {}):
            clean_work_links(b['settings']['record-work-links-v1'])
        # Old (schema-1/2) backups are upgraded on the fly so they stay restorable.
        for r in b['records']:
            if r.get('status')=='review': r['status']='domestic'
            if r.get('previousStatus')=='review': r['previousStatus']='domestic'
            for k in ('rate','rateSource'): r.pop(k,None)
        for s in b['sales']:
            if s.get('status')=='pending':
                s['status']='complete';s['date']=s.get('receivedDate') or s.get('date')
            s.setdefault('postage','0.00');s.setdefault('address','');s.setdefault('orderId','')
        shipments=b.get('shipments')
        if shipments is None: shipments=[]
        if not isinstance(shipments,list): raise ValidationError('备份的运输数据无效')
        ids=set()
        for r in b['records']:
            _strip_listing_copy(r)
            normalized=clean_record(r)
            if 'listingPreparation' in r:
                clean_listing_preparation(r['listingPreparation'])
            validate_packaging_photos(normalized)
            if 'packaging' in r:
                if 'packaging' in normalized: r['packaging'] = normalized['packaging']
                else: r.pop('packaging')
            if r.get('listingChannel') or r.get('listingUrl'):
                clean_listing({'channel': r.get('listingChannel', ''), 'url': r.get('listingUrl', '')})
            if any(normalized.get(k)!=r.get(k) for k in ('title','artist','date','price','currency','fees','actual','cover')):
                raise ValidationError('备份中的专辑字段不完整或格式不正确')
            if not isinstance(r.get('revision'),int) or r['revision']<1: raise ValidationError('备份缺少记录版本')
            if not r.get('id') or r['id'] in ids or r.get('status') not in STATUSES: raise ValidationError('备份记录无效')
            ids.add(r['id'])
        shipment_ids=set()
        for sh in shipments:
            if sh.get('id') in shipment_ids or sh.get('status') not in SHIPMENT_STATUSES: raise ValidationError('备份的运输状态或 ID 无效')
            shipment_ids.add(sh['id'])
            day(sh.get('date'),'发货日期')
            financial_rates.shipment_money(sh, {})
            if sh.get('ratePending'):
                if not any(sh.get(k) == 'JPY' for _, k, _ in financial_rates.CHARGES) or sh.get('cost') is not None or sh.get('packing') is not None:
                    raise ValidationError('待折算包裹金额无效')
                number(sh.get('costOriginal'),'运费')
                number(sh.get('packingOriginal'),'打包费')
            else: number(sh.get('cost',0),'运费')
            if not sh.get('items') or any(i.get('recordId') not in ids for i in sh['items']): raise ValidationError('备份的运输关联不完整')
        sale_ids=set()
        for s in b['sales']:
            if s.get('id') in sale_ids or s.get('status') not in SALE_STATUSES: raise ValidationError('备份的销售状态或 ID 无效')
            sale_ids.add(s.get('id'))
            day(s.get('date'),'销售日期')
            number(s.get('gross'),'销售总额');number(s.get('fees'),'销售费用')
            sale_progress.check(s)
            if not s.get('id') or not s.get('items') or any(i.get('recordId') not in ids for i in s['items']): raise ValidationError('备份的销售关联不完整')
            for i in s['items']:
                for k in ('gross','fees','refund','returnPostage'): number(i.get(k,0),k)
        for r in b['records']:
            if r['status'] in ('sold','shipping'):
                want='complete' if r['status']=='sold' else 'shipping'
                matches=[s for s in b['sales'] if s['id']==r.get('saleId') and s['status'] in (want,'refunded') and any(i['recordId']==r['id'] for i in s['items'])]
                if len(matches)!=1: raise ValidationError('备份中的售出记录缺少有效销售单')
        for r in b['records']: self.stash_cover(r)  # 旧备份里的 data URL 封面一并落盘
        self.checkpoint()
        with closing(self.connect()) as db, db:
            plugin_state = self.meta_get(db, 'album-engine-plugin-v1')
            if plugin_state:
                settings['album-engine-plugin-v1'] = {**plugin_state, 'revision':plugin_state['revision'] + 1}
            for table in ('records','sales','shipments','audit','meta'): db.execute(f'DELETE FROM {table}')
            for r in b['records']: self.put(db,'records',r)
            for s in b['sales']: self.put(db,'sales',s)
            for sh in shipments: self.put(db,'shipments',sh)
            for a in b.get('audit',[]):
                db.execute('INSERT INTO audit(at,action,data) VALUES(?,?,?)',
                           (a['at'],a['action'],_without_listing_copy(a['data'])))
            for k,v in settings.items():
                if k!='schema' and k not in RETIRED_META: db.execute('INSERT INTO meta VALUES(?,?)',(k,dumps(v)))
            db.execute("INSERT OR REPLACE INTO meta VALUES('schema',?)",(dumps(SCHEMA),))
            self.audit(db,'恢复完整备份',{'from':b.get('createdAt')})
            if archive_stage is not None:
                db.execute("INSERT INTO meta VALUES('archive-restore-v1',?)", (dumps(staged.name),))
                self._archive_pending = True
        return {'ok':True}

    # ── 通用 meta 读取：模块开关与艺人绑定/作品关联等都走这里 ──
    def meta_get(self, db, key):
        row = db.execute('SELECT data FROM meta WHERE key=?',(key,)).fetchone()
        return json.loads(row['data']) if row else None

    # Plugin state is executable installation metadata, independent of entities.
    def plugin_state(self):
        with closing(self.connect()) as db:
            return self.meta_get(db, 'album-engine-plugin-v1') or {'version': None, 'revision': 0}

    @staticmethod
    def check_plugin_revision(state, expected):
        if expected is not None and (type(expected) is not int or expected != state['revision']):
            raise ConflictError('插件状态已在另一窗口更新，请刷新后重试')

    def twin_busy(self, db=None):
        if db is None:
            with closing(self.connect()) as conn: return self.twin_busy(conn)
        registry = self.meta_get(db, TWIN_KEY) or {}
        return any(job.get('status') in ('queued', 'running') for job in registry.get('jobs', {}).values())

    def change_plugin_state(self, version, expected_revision=None):
        if version is not None and (not isinstance(version, str) or not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version)):
            raise ValidationError('插件版本无效')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            state = self.meta_get(db, 'album-engine-plugin-v1') or {'version': None, 'revision': 0}
            self.check_plugin_revision(state, expected_revision)
            if self.twin_busy(db): raise ConflictError('数字实体任务正在排队或生成，请等待完成后再更改插件')
            state = {'version': version, 'revision': state['revision'] + 1}
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('album-engine-plugin-v1', dumps(state)))
            self.audit(db, '安装唱片实体引擎' if version else '卸载唱片实体引擎', {'version': version})
            return state

    def _pin_twin_models(self, db, ident, snapshot):
        manifests = self.meta_get(db, 'twin-model-assets-v1') or {}
        # Published jobs retain their exact model bytes across engine upgrades.
        if ident in manifests: return manifests[ident]
        files = {}
        root = self.path.parent / 'engine-models'
        root.mkdir(parents=True, exist_ok=True)
        for name, source in snapshot['files'].items():
            if not isinstance(name, str) or not re.fullmatch(r'[a-zA-Z0-9_.-]+', name):
                raise ValidationError('模型文件名无效')
            raw = Path(source).read_bytes()
            digest = hashlib.sha256(raw).hexdigest()
            target = root / digest
            if not target.exists():
                temp = root / ('.' + uid())
                temp.write_bytes(raw)
                temp.replace(target)
            elif hashlib.sha256(target.read_bytes()).hexdigest() != digest:
                raise ValidationError('用户模型资源校验失败，请恢复备份')
            files[name] = {'sha256': digest, 'url': f'/api/twin-model-assets/{ident}/{name}'}
        if not files: raise ValidationError('模型资源不完整')
        result = {'version':snapshot['version'], 'modelSet':snapshot['modelSet'], 'files':files}
        manifests[ident] = result
        db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('twin-model-assets-v1', dumps(manifests)))
        return result

    def interrupt_twin_tasks_on_startup(self):
        """Recover a stopped process without replaying work or retaining claims.

        The caller owns the per-data-directory application lifetime lock. That
        lock prevents a second active application from interrupting its peer.
        """
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            registry = self.meta_get(db, TWIN_KEY)
            if not registry: return 0
            count = 0
            for job in registry.get('jobs', {}).values():
                if job.get('status') in ('queued', 'running'):
                    job.update(status='interrupted', error='生成服务中断，任务未继续执行；请手动重试', leaseUntil=0)
                    job.pop('claim', None)
                    self._write_twins(db, registry, job)
                    count += 1
            if count: self.audit(db, '恢复中断的数字实体任务', {'count':count})
            return count

    def published_twins_have_models(self):
        with closing(self.connect()) as db:
            registry = self.meta_get(db, TWIN_KEY) or {}
            manifests = self.meta_get(db, 'twin-model-assets-v1') or {}
            return all(ident in manifests for ident, job in registry.get('jobs', {}).items() if job.get('status') == 'succeeded')

    def pin_published_twin_models(self, snapshot):
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            registry = self.meta_get(db, TWIN_KEY) or {}
            existing = self.meta_get(db, 'twin-model-assets-v1') or {}
            for ident, job in registry.get('jobs', {}).items():
                if job.get('status') == 'succeeded' and ident not in existing:
                    self._pin_twin_models(db, ident, snapshot)
                    self._write_twins(db, registry, job)

    @staticmethod
    def _validate_model_manifests(manifests):
        if not isinstance(manifests, dict) or len(manifests) > 100000: raise ValidationError('备份模型资源清单无效')
        for ident, manifest in manifests.items():
            if not isinstance(ident, str) or not TWIN_ID.fullmatch(ident) or not isinstance(manifest, dict): raise ValidationError('备份模型资源清单无效')
            if not isinstance(manifest.get('version'), str) or not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', manifest['version']) or manifest.get('modelSet') != 'album-rig-1': raise ValidationError('备份模型版本无效')
            files = manifest.get('files')
            if not isinstance(files, dict) or not 1 <= len(files) <= 100: raise ValidationError('备份模型资源清单无效')
            for name, item in files.items():
                if not isinstance(name, str) or not re.fullmatch(r'[a-zA-Z0-9_.-]+', name) or not isinstance(item, dict) or not isinstance(item.get('sha256'), str) or not re.fullmatch(r'[0-9a-f]{64}', item['sha256']) or item.get('url') != f'/api/twin-model-assets/{ident}/{name}': raise ValidationError('备份模型资源清单无效')

    def published_twin_model_asset(self, ident, name):
        if not isinstance(ident, str) or not TWIN_ID.fullmatch(ident): raise ValidationError('生成任务编号无效')
        with closing(self.connect()) as db:
            registry = self.meta_get(db, TWIN_KEY) or {}
            job = registry.get('jobs', {}).get(ident)
            manifest = (self.meta_get(db, 'twin-model-assets-v1') or {}).get(ident, {})
            item = manifest.get('files', {}).get(name)
            if not job or job.get('status') != 'succeeded' or not item: raise ValidationError('模型资源不存在')
            digest = item.get('sha256')
            if not isinstance(digest, str) or not re.fullmatch(r'[0-9a-f]{64}', digest): raise ValidationError('模型资源清单无效')
            path = self.path.parent / 'engine-models' / digest
            if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
                raise ValidationError('模型资源文件缺失或损坏，请恢复数据目录')
            return path

    # ── 数字实体任务：BEGIN IMMEDIATE 是跨请求/进程的唯一性与发布闸门 ──
    def _twins(self, db):
        return self.meta_get(db, TWIN_KEY) or {'epoch': uid(), 'revision': 0, 'jobs': {}, 'latest': {}}

    def _write_twins(self, db, registry, job=None):
        registry['revision'] += 1
        if job is not None: job['seq'] += 1; job['updatedAt'] = now()
        db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (TWIN_KEY, dumps(registry)))

    def _twin_folder(self, ident):
        if not isinstance(ident, str) or not TWIN_ID.fullmatch(ident): raise ValidationError('生成任务编号无效')
        return self.path.parent / 'digital-twins' / ident

    def _public_twin(self, job, record=None, db=None):
        result = {k: job.get(k) for k in ('id', 'recordId', 'status', 'phase', 'message', 'error', 'seq', 'createdAt', 'updatedAt', 'candidates', 'entity', 'instructions', 'releaseId', 'barcode', 'barcodeSource', 'generationMode')}
        if db is None:
            with closing(self.connect()) as model_db:
                result['models'] = (self.meta_get(model_db, 'twin-model-assets-v1') or {}).get(job['id'])
        else:
            result['models'] = (self.meta_get(db, 'twin-model-assets-v1') or {}).get(job['id'])
        if record is not None and not same_appearance(record, job['input']):
            result.update(status='stale', error='包装、照片或发行资料已变更，请按当前资料重新生成', entity=None)
        elif job['status'] == 'succeeded':
            folder = self._twin_folder(job['id'])
            if not all((folder / name).is_file() for name in entity_assets(job.get('entity', {}))):
                result.update(status='interrupted', error='数字实体原图文件缺失，请恢复数据目录或重新生成', entity=None)
        return result

    def twin_index(self):
        with closing(self.connect()) as db:
            registry = self.meta_get(db, TWIN_KEY)
            if registry is None: return {'epoch': '', 'revision': 0, 'jobs': {}}
            records = {r['id']: r for r in self.rows(db, 'records')}
            jobs = {rid: self._public_twin(registry['jobs'][jid], records[rid], db=db)
                    for rid, jid in registry['latest'].items() if rid in records}
            return {'epoch': registry['epoch'], 'revision': registry['revision'], 'jobs': jobs}

    def start_twin(self, body):
        if not isinstance(body, dict): raise ValidationError('生成请求无效')
        rid, request_id = body.get('recordId'), body.get('requestId')
        if not isinstance(rid, str) or not TWIN_ID.fullmatch(rid) or not isinstance(request_id, str) or not TWIN_ID.fullmatch(request_id):
            raise ValidationError('请提供副本编号和生成请求编号')
        if type(body.get('recordRevision')) is not int: raise ValidationError('请提供有效的副本版本')
        if body.get('mode', 'ai') not in ('ai', 'guided'): raise ValidationError('数字实体生成方式无效')
        if body.get('barcode') not in (None, ''):
            raise ValidationError('条码只能在专辑编辑页修改并验证；生成数字实体不得另传条码')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); self.require_module('showcase', db)
            record = self.get(db, 'records', rid)
            if record['status'] not in ('domestic', 'overseas', 'transit'): raise ValidationError('只能为当前收藏副本生成数字实体')
            # A confirmed MusicBrainz edition belongs to the copy, not to a transient twin job.
            release_info = record.get('releaseInfo') or {}
            selected_release = release_info.get('musicBrainzReleaseId') or ''
            from twins import UUID
            if not UUID.fullmatch(selected_release):
                raise ValidationError('请先在专辑编辑页通过条码或唱片编号确认 MusicBrainz 发行版本')
            barcode = clean_barcode(release_info.get('barcode', ''))
            registry = self._twins(db)
            # A lost HTTP response cannot turn the same accepted request into another task.
            receipt = next((j for j in registry['jobs'].values() if j['recordId'] == rid and j['requestId'] == request_id), None)
            if receipt: return {'epoch': registry['epoch'], 'revision': registry['revision'], 'job': self._public_twin(receipt, record, db=db)}
            latest_id = registry['latest'].get(rid); latest = registry['jobs'].get(latest_id)
            if latest is None and body.get('expectedJobId') is not None:
                raise ConflictError('任务历史已变化，请刷新状态后重新发起')
            if latest:
                shown = self._public_twin(latest, record, db=db)
                changed_input = shown['status'] == 'stale' and body.get('expectedJobId') == latest_id
                if latest['status'] in ('queued', 'running') and changed_input:
                    latest.update(status='stale', error='副本资料已变化，旧生成已停止', leaseUntil=0)
                    latest.pop('claim', None); latest['seq'] += 1
                elif latest['status'] in ('queued', 'running') or shown['status'] == 'succeeded' or body.get('expectedJobId') != latest_id:
                    return {'epoch': registry['epoch'], 'revision': registry['revision'], 'job': shown}
            if body.get('recordRevision') != record['revision']: raise ConflictError('副本已在其他窗口修改，请刷新后再生成')
            ident = uid(); folder = self._twin_folder(ident); folder.mkdir(parents=True)
            sources = {}
            # Freeze photo identity before the worker or subsequent edits can reorder it.
            for index in range(record.get('photoCount', 0)):
                found = sorted((self.photos_dir / rid).glob(str(index) + '.*'))
                if not found: raise ConflictError('实物照片未保存完整，请稍后重试')
                ext, mime = image_type(found[0].read_bytes()); name = f'photo-{index}.{ext}'
                shutil.copyfile(found[0], folder / name)
                sources['photo:' + str(index)] = {'asset': name, 'mime': mime, 'origin': 'record-photo', 'sourceUrl': ''}
            cover_name = record.get('cover', '').split('/')[-1]
            if re.fullmatch(r'[0-9a-f]{16}\.(jpg|png|webp)', cover_name) and (self.covers_dir / cover_name).is_file():
                raw = (self.covers_dir / cover_name).read_bytes(); ext, mime = image_type(raw); name = 'cover.' + ext
                (folder / name).write_bytes(raw); sources['cover'] = {'asset': name, 'mime': mime, 'origin': 'record-cover', 'sourceUrl': ''}
            job = {'id': ident, 'recordId': rid, 'requestId': request_id, 'skill': SKILL_VERSION,
                   'status': 'queued', 'phase': 'locating_release', 'message': '等待核对发行版', 'error': '', 'seq': 0,
                   'input': appearance(record), 'inputRevision': record['revision'], 'instructions': '',
                   'workflow': 'confirmed-release', 'generationMode': 'guided' if body.get('mode') == 'guided' else 'ai', 'barcode': barcode, 'barcodeSource': 'record',
                   'selectedReleaseId': selected_release,
                   'releaseId': '', 'sources': sources, 'createdAt': now(), 'updatedAt': now(), 'leaseUntil': 0}
            registry['jobs'][ident] = job; registry['latest'][rid] = ident
            self._write_twins(db, registry, job); self.audit(db, '请求生成数字实体', {'id': rid, 'taskId': ident, 'skill': SKILL_VERSION})
            return {'epoch': registry['epoch'], 'revision': registry['revision'], 'job': self._public_twin(job, record, db=db)}

    def claim_twin(self, owner, stamp=None):
        stamp = time.time() if stamp is None else stamp
        # 插件 worker 每 2 秒轮询一次；无排队/运行任务时只读返回，不占写锁。
        with closing(self.connect()) as db:
            registry = self.meta_get(db, TWIN_KEY)
        if not registry or not any(j['status'] in ('queued', 'running') for j in registry['jobs'].values()):
            return None
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); registry = self.meta_get(db, TWIN_KEY)
            if not registry: return None
            try: self.require_module('showcase', db)
            except ValidationError: return None
            changed = False
            for job in registry['jobs'].values():
                if job['status'] == 'running' and job.get('leaseUntil', 0) <= stamp:
                    job.update(status='interrupted', error='生成服务中断，结果未发布；请手动重试', leaseUntil=0)
                    job.pop('claim', None); job['seq'] += 1; changed = True
            selected = next((j for j in registry['jobs'].values() if j['status'] == 'queued'), None)
            if selected:
                record = self.get(db, 'records', selected['recordId'])
                if not same_appearance(record, selected['input']): selected.update(status='stale', error='生成前副本资料已变化')
                elif selected.get('workflow') != 'confirmed-release': selected.update(status='interrupted', error='旧条码识别任务已停用，请从专辑编辑页面确认发行版后重新生成')
                else: selected.update(status='running', owner=owner, claim=uid(), leaseUntil=stamp + 90)
                self._write_twins(db, registry, selected)
                return selected if selected['status'] == 'running' else None
            if changed: self._write_twins(db, registry)
            return None

    def heartbeat_twin(self, ident, claim, stamp=None):
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); registry = self._twins(db); job = registry['jobs'].get(ident)
            if not job or job['status'] != 'running' or job.get('claim') != claim: return False
            job['leaseUntil'] = (time.time() if stamp is None else stamp) + 90
            # Heartbeats do not change the public version or emit fake progress.
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (TWIN_KEY, dumps(registry)))
            return True

    def update_twin(self, ident, claim, **patch):
        allowed = {'phase', 'message', 'status', 'error', 'candidates', 'entity', 'barcode', 'barcodeSource', 'releaseData', 'artData', 'releaseId', 'confirmedRelease', 'confirmedCatalog'}
        if set(patch) - allowed: raise ValidationError('生成任务更新字段无效')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); registry = self._twins(db); job = registry['jobs'].get(ident)
            if not job or job['status'] != 'running' or job.get('claim') != claim: return False
            if patch.get('status') == 'succeeded':
                self.require_module('showcase', db); record = self.get(db, 'records', job['recordId'])
                if not same_appearance(record, job['input']): patch = {'status': 'stale', 'error': '生成期间副本资料已修改，旧结果未发布'}
                else:
                    patch['entity'] = twins.prepare_publication(patch['entity'], ident, record['title'], context='generation')
                    folder = self._twin_folder(ident)
                    if not all((folder / name).is_file() for name in entity_assets(patch['entity'])):
                        raise ValidationError('生成资源不完整，结果未发布')
                    provider = getattr(self, 'model_snapshot_provider', None)
                    if provider: self._pin_twin_models(db, ident, provider())
                    self.audit(db, '完成数字实体', {'id': job['recordId'], 'taskId': ident})
            job.update(patch)
            if job['status'] != 'running': job.pop('claim', None); job['leaseUntil'] = 0
            self._write_twins(db, registry, job); return True

    def cancel_twin(self, ident):
        if not isinstance(ident, str) or not TWIN_ID.fullmatch(ident): raise ValidationError('生成任务编号无效')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); self.require_module('showcase', db); registry = self._twins(db)
            job = registry['jobs'].get(ident)
            if not job: raise ValidationError('生成任务不存在')
            if job['status'] in ('queued', 'running', 'needs_input'):
                job.update(status='cancelled', error='', message='已取消生成', leaseUntil=0); job.pop('claim', None)
                self._write_twins(db, registry, job)
            return {'epoch': registry['epoch'], 'revision': registry['revision'], 'job': self._public_twin(job, db=db)}

    def set_twin_accessories(self, ident, selected, downloaded):
        """Publish replacement accessory list while preserving existing main surfaces."""
        from twins import clean_accessories
        if not isinstance(ident, str) or not TWIN_ID.fullmatch(ident):
            raise ValidationError('附件所属数字实体无效')
        sources = {sid:meta for sid,(meta,raw) in downloaded.items()}
        parts = clean_accessories(selected, sources)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); self.require_module('showcase', db)
            registry = self._twins(db)
            job = registry['jobs'].get(ident)
            if not job or job['status'] != 'succeeded' or registry['latest'].get(job['recordId']) != ident:
                raise ConflictError('数字实体已更新，附件编辑没有保存')
            record = self.get(db,'records',job['recordId'])
            if not same_appearance(record, job['input']):
                raise ConflictError('实体对应的实物资料已发生变化')
            from twins import image_type
            folder = self._twin_folder(ident)
            for source,(meta,raw) in downloaded.items():
                name = meta['asset']
                if not TWIN_ASSET.fullmatch(name) or len(raw)>24*1024*1024:
                    raise ValidationError('附件图片无效或过大')
                image_type(raw)
                path = folder/name
                if not path.is_file():
                    temp = path.with_suffix('.tmp'); temp.write_bytes(raw); temp.replace(path)
            if parts: job['entity']['components'] = parts
            else: job['entity'].pop('components',None)
            job['entity'] = twins.prepare_publication(job['entity'], ident, record['title'], context='update')
            if not all((folder/name).is_file() for name in entity_assets(job['entity'])):
                raise ValidationError('附件图片写入失败，实体未修改')
            self._write_twins(db,registry,job)
            self.audit(db,'更新数字实体附件',{'id':job['recordId'],'taskId':ident,'count':len(parts)})
            return {'epoch':registry['epoch'],'revision':registry['revision'],
                    'job':self._public_twin(job,record,db=db)}

    def set_twin_disc_calibration(self, body):
        from twins import clean_disc_calibration
        if not isinstance(body, dict): raise ValidationError('盘面校准请求无效')
        ident, role = body.get('id'), body.get('role')
        if not isinstance(ident, str) or not TWIN_ID.fullmatch(ident) or role not in ('disc', 'disc2', 'disc3', 'disc4'):
            raise ValidationError('数字实体或盘面编号无效')
        value = body.get('calibration')
        calibration = None if value is None else clean_disc_calibration(value)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); self.require_module('showcase', db)
            registry = self._twins(db)
            job = registry['jobs'].get(ident)
            if not job or job['status'] != 'succeeded' or registry['latest'].get(job['recordId']) != ident:
                raise ValidationError('只能校准已生成且当前有效的数字实体')
            record = self.get(db, 'records', job['recordId'])
            if not same_appearance(record, job['input']): raise ValidationError('数字实体资料已发生变化')
            surface = (job.get('entity') or {}).get('surfaces', {}).get(role)
            if not isinstance(surface, dict) or not surface.get('asset'):
                raise ValidationError('当前光盘没有可校准的原始贴图')
            if calibration is None: surface.pop('discCalibration', None)
            else: surface['discCalibration'] = calibration
            job['entity'] = twins.prepare_publication(job['entity'], ident, record['title'], context='update')
            self._write_twins(db, registry, job)
            self.audit(db, '校准数字实体盘面', {'id': job['recordId'], 'taskId': ident, 'role': role})
            return {'epoch': registry['epoch'], 'revision': registry['revision'], 'job': self._public_twin(job, record, db=db)}

    def twin_source(self, ident, name):
        if not isinstance(name, str) or not TWIN_ASSET.fullmatch(name): raise ValidationError('数字实体资源名无效')
        path = self._twin_folder(ident) / name
        if not path.is_file(): raise ValidationError('数字实体资源不存在')
        return path

    def write_twin_source(self, ident, claim, name, raw):
        if not isinstance(name, str) or not TWIN_ASSET.fullmatch(name) or len(raw) > 24 * 1024 * 1024:
            raise ValidationError('数字实体图片过大或文件名无效')
        image_type(raw)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE'); registry = self._twins(db); job = registry['jobs'].get(ident)
            if not job or job['status'] != 'running' or job.get('claim') != claim: raise ConflictError('生成任务已停止')
            path = self._twin_folder(ident) / name
            temp = path.with_suffix('.tmp'); temp.write_bytes(raw); temp.replace(path)
        return path

    def published_twin_asset(self, ident, name):
        with closing(self.connect()) as db:
            registry = self._twins(db); job = registry['jobs'].get(ident)
            if not job or job['status'] != 'succeeded' or name not in entity_assets(job['entity']):
                raise ValidationError('数字实体资源尚未发布')
        return self.twin_source(ident, name)

    def review_twin_asset(self, ident, name):
        with closing(self.connect()) as db:
            registry = self._twins(db); job = registry['jobs'].get(ident)
            if not job or not any(name == image.get('previewAsset') for candidate in job.get('candidates', [])
                                  for image in candidate.get('artwork', [])):
                raise ValidationError('发行资料预览不存在')
        return self.twin_source(ident, name)

    # ── 艺人身份绑定与副本-作品关联（meta 持久化；调用方先完成外部核验，
    #    这里在单事务内重读当前值并校验预期，竞争失败抛 ConflictError → 409）──
    def artist_identities(self):
        with closing(self.connect()) as db, db:
            return self.meta_get(db, 'artist-identities-v1') or {}

    def bind_artist_identity(self, artist, mbid, source_name, method, expected_mbid):
        """保存确认过的 MusicBrainz 艺人身份；expected_mbid 为调用方读到的当前绑定（未绑定为 None）。"""
        if not isinstance(artist, str) or not 1 <= len(artist.strip()) <= 500: raise ValidationError('艺人名不正确')
        artist = artist.strip()
        if not isinstance(mbid, str) or not MBID_RE.match(mbid): raise ValidationError('艺人编号不正确')
        if method not in IDENTITY_METHODS: raise ValidationError('绑定方式不正确')
        if not isinstance(source_name, str) or not 1 <= len(source_name.strip()) <= 500: raise ValidationError('资料名称不正确')
        source_name = source_name.strip()
        if expected_mbid is not None and (not isinstance(expected_mbid, str) or not MBID_RE.match(expected_mbid)):
            raise ValidationError('预期绑定不正确')
        with closing(self.connect()) as db, db:
            identities = self.meta_get(db, 'artist-identities-v1') or {}
            current = identities.get(artist)
            current_mbid = current.get('artistMbid') if isinstance(current, dict) else None
            if current_mbid != expected_mbid: raise ConflictError('当前绑定已被修改，请刷新后重新确认')
            identities[artist] = {'artistMbid': mbid, 'sourceName': source_name,
                                  'method': method, 'confirmedAt': now()}
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('artist-identities-v1', dumps(identities)))
            self.audit(db, '更换艺人' if current_mbid and current_mbid != mbid else '确认艺人',
                       {'artist': artist, 'artistMbid': mbid, 'method': method})
        return identities[artist]

    def record_work_links(self):
        with closing(self.connect()) as db, db:
            return self.meta_get(db, 'record-work-links-v1') or {}

    def link_record_work(self, record_id, artist_mbid, rg_mbid, expected_rg, record_artist, record_title):
        """把一张实物副本关联到一个作品（release-group）；快照与预期不符时拒绝。"""
        if not isinstance(record_id, str) or not RECORD_ID_RE.match(record_id): raise ValidationError('记录编号不正确')
        if not isinstance(artist_mbid, str) or not MBID_RE.match(artist_mbid): raise ValidationError('艺人编号不正确')
        if not isinstance(rg_mbid, str) or not MBID_RE.match(rg_mbid): raise ValidationError('作品编号不正确')
        if expected_rg is not None and (not isinstance(expected_rg, str) or not MBID_RE.match(expected_rg)):
            raise ValidationError('预期关联不正确')
        for value, label in ((record_artist, '副本艺人'), (record_title, '副本标题')):
            if not isinstance(value, str) or not 1 <= len(value.strip()) <= 500: raise ValidationError(label + '不正确')
        record_artist, record_title = record_artist.strip(), record_title.strip()
        with closing(self.connect()) as db, db:
            r = self.get(db, 'records', record_id)  # 记录必须存在；同时读取快照核对
            if r['artist'] != record_artist or r['title'] != record_title:
                raise ConflictError('这张副本刚被修改，请刷新后重新关联')
            links = self.meta_get(db, 'record-work-links-v1') or {}
            current = links.get(record_id)
            current_rg = current.get('releaseGroupMbid') if isinstance(current, dict) else None
            if current_rg != expected_rg: raise ConflictError('关联已被修改，请刷新后重试')
            links[record_id] = {'artistMbid': artist_mbid, 'releaseGroupMbid': rg_mbid,
                                'recordArtist': record_artist, 'recordTitle': record_title,
                                'method': 'manual', 'confirmedAt': now()}
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('record-work-links-v1', dumps(links)))
            self.audit(db, '关联作品', {'recordId': record_id, 'releaseGroupMbid': rg_mbid})
        return links[record_id]

    def unlink_record_work(self, record_id, expected_rg):
        """只删除该条关联，不动副本本身；预期不符拒绝。"""
        if not isinstance(record_id, str) or not RECORD_ID_RE.match(record_id): raise ValidationError('记录编号不正确')
        if not isinstance(expected_rg, str) or not MBID_RE.match(expected_rg): raise ValidationError('预期关联不正确')
        with closing(self.connect()) as db, db:
            links = self.meta_get(db, 'record-work-links-v1') or {}
            current = links.get(record_id)
            current_rg = current.get('releaseGroupMbid') if isinstance(current, dict) else None
            if current_rg != expected_rg: raise ConflictError('关联已被修改，请刷新后重试')
            links.pop(record_id, None)
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('record-work-links-v1', dumps(links)))
            self.audit(db, '取消作品关联', {'recordId': record_id, 'releaseGroupMbid': expected_rg})
        return {'ok': True}
