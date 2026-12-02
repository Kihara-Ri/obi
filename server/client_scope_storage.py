"""Keep pre-catalogue grants usable when an administrator rolls back the server."""

BASE_SCOPES = ('listing:read', 'trading:write', 'collection:read', 'insight:read')
SCOPES = (*BASE_SCOPES, 'collection:list', 'inventory:read')


def decode_clients(data):
    extra_clients = data.pop('extendedClients', [])
    if not isinstance(extra_clients, list):
        raise ValueError('扩展调用方格式无效')
    clients = [*data['clients'], *extra_clients]
    for client in clients:
        if not isinstance(client, dict) or not isinstance(client.get('scopes'), list):
            raise ValueError('调用方权限无效')
        extra = client.pop('additionalScopes', [])
        if not isinstance(extra, list) or any(s not in SCOPES or s in BASE_SCOPES for s in extra):
            raise ValueError('扩展权限无效')
        client['scopes'] = [*client['scopes'], *extra]
    return clients


def encode_clients(data):
    # v3.16.0 fails closed for *all* clients on any unknown value in scopes.
    # Older releases ignore these optional fields and keep exactly their original grants.
    stored = {**data, 'clients': []}
    for client in data['clients']:
        base = [s for s in client['scopes'] if s in BASE_SCOPES]
        extra = [s for s in client['scopes'] if s not in BASE_SCOPES]
        if base:
            row = dict(client, scopes=base)
            if extra:
                row['additionalScopes'] = extra
            stored['clients'].append(row)
        else:
            stored.setdefault('extendedClients', []).append(client)
    return stored
