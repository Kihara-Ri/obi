"""Keep pre-catalogue grants usable when an administrator rolls back the server.

Scopes newer than the running release's catalogue are stored apart (futureScopes / futureClients) so an older
release ignores them instead of rejecting the whole file: on rollback those grants simply fail closed.
"""

BASE_SCOPES = ('listing:read', 'trading:write', 'collection:read', 'insight:read')
FUTURE_SCOPES = ('record:correct',)
SCOPES = (*BASE_SCOPES, 'collection:list', 'inventory:read', *FUTURE_SCOPES)


def decode_clients(data):
    extra_clients = data.pop('extendedClients', [])
    future_clients = data.pop('futureClients', [])
    future_scopes = data.pop('futureScopes', {})
    if not isinstance(extra_clients, list) or not isinstance(future_clients, list) or not isinstance(future_scopes, dict):
        raise ValueError('扩展调用方格式无效')
    clients = [*data['clients'], *extra_clients, *future_clients]
    for client in clients:
        if not isinstance(client, dict) or not isinstance(client.get('scopes'), list):
            raise ValueError('调用方权限无效')
        extra = client.pop('additionalScopes', [])
        if not isinstance(extra, list) or any(s not in SCOPES or s in BASE_SCOPES for s in extra):
            raise ValueError('扩展权限无效')
        later = future_scopes.get(client.get('name'), [])
        if not isinstance(later, list) or any(s not in FUTURE_SCOPES for s in later):
            raise ValueError('扩展权限无效')
        client['scopes'] = [*client['scopes'], *extra, *later]
    return clients


def encode_clients(data):
    # v3.16.0 fails closed for *all* clients on any unknown value in scopes.
    # Older releases ignore these optional fields and keep exactly their original grants.
    stored = {**data, 'clients': []}
    for client in data['clients']:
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
