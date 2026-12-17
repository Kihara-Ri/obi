// 等级和权限目录由服务端统一提供。等级必须与实际授予的集合完全一致。
export type Bundle = {id: string; label: string; summary: string; scopes: string[]};
export type Permission = {id: string; label: string; effect: string; write: boolean};
export type Catalog = {bundles: Bundle[]; permissions: Permission[]};
export function levelFor(scopes: string[], levels: Bundle[]) {
  return levels.find(b => b.scopes.length === scopes.length && b.scopes.every(key => scopes.includes(key)));
}
export function accessLabel(scopes: string[], levels: Bundle[]) {
  if (scopes.includes('app:ledger')) return '完整使用账本';
  return levelFor(scopes, levels)?.label ?? (scopes.length ? '自定义权限' : '仅连接');
}
export type McpClient = {mcpOnly?: boolean | null; name: string; scopes: string[]; createdAt?: string; lastUsed?: number | null};
export type McpState =
  | {available: false; reason: string}
  | (Catalog & {available: true; path: string; grants: Grant[]; clients: McpClient[]});
export type Issued = McpState & {token: string; name: string};
export type Grant = {id: string; clientId: string; name: string | null; redirectUri: string; resource?: string;
  scopes: string[]; createdAt: number; expiresAt: number | null; lastUsed?: number | null};

/** 网页授权与手工令牌合成一张列表 */
export type Connection =
  | {key: string; kind: 'oauth'; name: string; scopes: string[]; createdAt: number; lastUsed: number | null; grant: Grant}
  | {key: string; kind: 'token'; mcpOnly?: boolean | null; name: string; scopes: string[]; createdAt: number; lastUsed: number | null};

export function connections(grants: Grant[], clients: McpClient[]): Connection[] {
  const list: Connection[] = [
    ...grants.map(g => ({key: 'grant:' + g.id, kind: 'oauth' as const, name: g.name || '未署名的客户端',
      scopes: g.scopes.filter(s => s !== 'mcp:connect'), createdAt: g.createdAt, lastUsed: g.lastUsed ?? null, grant: g})),
    ...clients.map(c => ({key: 'client:' + c.name, kind: 'token' as const, mcpOnly: c.mcpOnly, name: c.name, scopes: c.scopes,
      createdAt: c.createdAt ? Date.parse(c.createdAt) / 1000 : 0, lastUsed: c.lastUsed ?? null})),
  ];
  return list.sort((a, b) => (b.lastUsed ?? b.createdAt) - (a.lastUsed ?? a.createdAt));
}

export const grantSource = (grant: Pick<Grant, 'resource'>) => grant.resource?.endsWith('/api') ? 'iOS 应用' : '网页授权';

/** 「刚刚 / 5 分钟前 / 3 小时前 / 2 天前 / 11-20」 */
export function ago(seconds: number | null | undefined, now = Date.now() / 1000): string {
  if (!seconds) return '';
  const d = Math.max(0, now - seconds);
  if (d < 60) return '刚刚';
  if (d < 3600) return `${Math.floor(d / 60)} 分钟前`;
  if (d < 86400) return `${Math.floor(d / 3600)} 小时前`;
  if (d < 86400 * 7) return `${Math.floor(d / 86400)} 天前`;
  return day(seconds);
}

/** 「11-20」；跨年写全「2025-11-20」 */
export function day(seconds: number): string {
  const iso = new Date(seconds * 1000 - new Date().getTimezoneOffset() * 60000).toISOString();
  return iso.slice(0, 4) === String(new Date().getFullYear()) ? iso.slice(5, 10) : iso.slice(0, 10);
}

/** 本次授权剩多久：「还剩 12 分钟」 */
export function remaining(expiresAt: number, now = Date.now() / 1000): string {
  const m = Math.max(0, Math.ceil((expiresAt - now) / 60));
  return m >= 60 ? `还剩 ${Math.round(m / 60)} 小时` : `还剩 ${m} 分钟`;
}

export const claudeCommand = (url: string) => `claude mcp add --transport http obi ${url}`;

export const tokenCommand = (url: string, token: string) =>
  `claude mcp add --transport http obi ${url} --header "Authorization: Bearer ${token}"`;
