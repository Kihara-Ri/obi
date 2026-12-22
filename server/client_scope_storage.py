"""Keep pre-catalogue grants usable when an administrator rolls back the server.

Scopes newer than the running release's catalogue are stored apart (futureScopes / futureClients) so an older
release ignores them instead of rejecting the whole file: on rollback those grants simply fail closed.
v3.17 rejects unknown values even in futureScopes, so scopes added after it go to laterScopes / laterClients.
This release drops unknown values found there (a newer release's grant fails closed) instead of rejecting.
"""

LIBRARY_SCOPES = {
    'edition:write': ('核对实物版本', '读取副本资料并按证据补充发行、制造和品相信息。'),
    'copy:write': ('保存上架文案', '读取上架资料并保存或替换副本的公开文案，不发布商品。'),
    'ledger:read': ('账本分析', '查看库存、买入成本、包裹、销售、利润及缺失项。'),
    'purchase:write': ('买入入账', '将核对后的单张或整批买入直接记入库存，修改买入信息，丢弃买入草稿。'),
    'stock:write': ('管理库存', '调整副本所在地、手动上架与下架、移到回收站和恢复，含撤销。修改笔记、存放位置与实物照片。'),
    'shipment:write': ('管理包裹', '创建、修改、签收和取消包裹，分摊费用，撤销签收。'),
    'sale:write': ('管理销售', '登记多张销售、确认到账、修改费用、取消交易及处理退款，含撤销退款。'),
    'customer:write': ('客户与定金', '查询客户委托和定金，新增、修改和删除客户与委托，更新定金及配合销售交付。'),
    'library:write': ('整理收藏与设置', '确认艺人、关联作品、管理展示组和喜欢，调整功能模块与 3D 实体。'),
}
BASE_SCOPES = ('listing:read', 'trading:write', 'collection:read', 'insight:read')
FUTURE_SCOPES = ('record:correct',)
LATER_SCOPES = ('purchase:draft', 'reserve:read', 'reserve:write', 'catalog:read', 'reserve:add', 'reserve:edit', 'reserve:repair', 'listing:sync',
                *LIBRARY_SCOPES)
SCOPES = (*BASE_SCOPES, 'collection:list', 'inventory:read', *FUTURE_SCOPES, *LATER_SCOPES)


def decode_clients(data):
    extra_clients = data.pop('extendedClients', [])
    future_clients = data.pop('futureClients', [])
    future_scopes = data.pop('futureScopes', {})
    later_clients = data.pop('laterClients', [])
    later_scopes = data.pop('laterScopes', {})
    if not all(isinstance(x, list) for x in (extra_clients, future_clients, later_clients)) \
            or not isinstance(future_scopes, dict) or not isinstance(later_scopes, dict):
        raise ValueError('扩展调用方格式无效')
    newer = []                       # 更新版本签的权限：这里不认识的丢掉（失效），不拒绝整份清单
    for client in later_clients:
        if not isinstance(client, dict) or not isinstance(client.get('scopes'), list):
            raise ValueError('调用方权限无效')
        if known := [s for s in client['scopes'] if s in SCOPES]:
            newer.append(dict(client, scopes=known))
    clients = [*data['clients'], *extra_clients, *future_clients, *newer]
    for client in clients:
        if not isinstance(client, dict) or not isinstance(client.get('scopes'), list):
            raise ValueError('调用方权限无效')
        extra = client.pop('additionalScopes', [])
        if not isinstance(extra, list) or any(s not in SCOPES or s in BASE_SCOPES for s in extra):
            raise ValueError('扩展权限无效')
        later = future_scopes.get(client.get('name'), [])
        if not isinstance(later, list) or any(s not in FUTURE_SCOPES for s in later):
            raise ValueError('扩展权限无效')
        latest = later_scopes.get(client.get('name'), [])
        if not isinstance(latest, list):
            raise ValueError('扩展权限无效')
        added = [s for s in latest if s in SCOPES and s not in client['scopes']]
        client['scopes'] = [s for s in SCOPES if s in {*client['scopes'], *extra, *later, *added}]
    return clients


def encode_clients(data):
    # v3.16.0 fails closed for *all* clients on any unknown value in scopes.
    # Older releases ignore these optional fields and keep exactly their original grants.
    stored = {**data, 'clients': []}
    for client in data['clients']:
        latest = [s for s in client['scopes'] if s in LATER_SCOPES]
        if latest:
            rest = [s for s in client['scopes'] if s not in LATER_SCOPES]
            if not rest:          # 只有最新权限：v3.17 及更早整条忽略
                stored.setdefault('laterClients', []).append(client)
                continue
            stored.setdefault('laterScopes', {})[client['name']] = latest
            client = dict(client, scopes=rest)
        later = [s for s in client['scopes'] if s in FUTURE_SCOPES]
        known = [s for s in client['scopes'] if s not in FUTURE_SCOPES]
        if not known:   # 只有新权限：旧版本整条忽略
            stored.setdefault('futureClients', []).append(client)
            continue
        if later:
            stored.setdefault('futureScopes', {})[client['name']] = later
        base = [s for s in known if s in BASE_SCOPES]
        extra = [s for s in known if s not in BASE_SCOPES]
        if base:
            row = dict(client, scopes=base)
            if extra:
                row['additionalScopes'] = extra
            stored['clients'].append(row)
        else:
            stored.setdefault('extendedClients', []).append(dict(client, scopes=known))
    return stored
