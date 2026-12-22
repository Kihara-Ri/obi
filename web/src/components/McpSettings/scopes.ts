// 等级和权限目录、分组与闲置判断都由服务端统一提供。
export type Bundle = {id: string; label: string; summary: string; scopes: string[]};
export type Permission = {id: string; label: string; effect: string; write: boolean};
export type Catalog = {bundles: Bundle[]; permissions: Permission[]};
export function levelFor(scopes: string[], levels: Bundle[]) {
  return levels.find(b => b.scopes.length === scopes.length && b.scopes.every(key => scopes.includes(key)));
}
export function accessLabel(scopes: string[], levels: Bundle[]) {
  if (scopes.includes('app:ledger')) return '完整使用账本';
  const gap = levelGap(scopes, levels);
  return levelFor(scopes, levels)?.label ?? (gap ? `${gap.level.label} · 少 ${gap.missing.length} 项`
    : scopes.length ? '自定义权限' : '仅连接');
}
const GAP_MAX = 3;
/** 只比某一等级少几项（通常是后来新增的权限）。多出任何一项都不算，标签不会说小实际权限。 */
export function levelGap(scopes: string[], levels: Bundle[]) {
  if (levelFor(scopes, levels)) return null;
  for (const level of levels) {
    const missing = level.scopes.filter(s => !scopes.includes(s));
    if (missing.length <= GAP_MAX && scopes.length > missing.length && scopes.every(s => level.scopes.includes(s))) return {level, missing};
  }
  return null;
}
/** 'superseded' 同一客户端已有更新的授权且这条没再用过；'unused' 很久没用；空串为在用 */
export type Idle = '' | 'superseded' | 'unused';
export type McpClient = {idle?: Idle; mcpOnly?: boolean | null; name: string; scopes: string[]; createdAt?: string; lastUsed?: number | null};
export type McpState =
  | {available: false; reason: string}
  | (Catalog & {available: true; path: string; grants: Grant[]; clients: McpClient[]});
export type Issued = McpState & {token: string; name: string};
export type Grant = {idle?: Idle; group?: string; mark?: string; source?: string; id: string; clientId: string; name: string | null; redirectUri: string; resource?: string;
  scopes: string[]; createdAt: number; expiresAt: number | null; lastUsed?: number | null};

/** 网页授权与手工令牌合成一张列表 */
export type Connection = {idle: Idle; group: string; mark: string} & (
  | {key: string; kind: 'oauth'; name: string; scopes: string[]; createdAt: number; lastUsed: number | null; grant: Grant}
  | {key: string; kind: 'token'; mcpOnly?: boolean | null; name: string; scopes: string[]; createdAt: number; lastUsed: number | null});

export function connections(grants: Grant[], clients: McpClient[]): Connection[] {
  const list: Connection[] = [
    ...grants.map(g => ({key: 'grant:' + g.id, kind: 'oauth' as const, name: g.name || '未署名的客户端',
      scopes: g.scopes.filter(s => s !== 'mcp:connect'), createdAt: g.createdAt, lastUsed: g.lastUsed ?? null, grant: g,
      idle: g.idle ?? '' as const, group: g.group ?? 'grant:' + g.id, mark: g.mark || initial(g.name || '未')})),
    ...clients.map(c => ({key: 'client:' + c.name, kind: 'token' as const, mcpOnly: c.mcpOnly, name: c.name, scopes: c.scopes,
      createdAt: c.createdAt ? Date.parse(c.createdAt) / 1000 : 0, lastUsed: c.lastUsed ?? null,
      idle: c.idle ?? '' as const, group: 'client:' + c.name, mark: initial(c.name)})),
  ];
  return list.sort((a, b) => (b.lastUsed ?? b.createdAt) - (a.lastUsed ?? a.createdAt));
}

const initial = (name: string) => [...name][0]?.toUpperCase() ?? '';

/** 在用的连接按客户端归组，组的先后沿用列表顺序（最近用过的在前） */
export function grouped(list: Connection[]): {key: string; conns: Connection[]}[] {
  const groups = new Map<string, Connection[]>();
  for (const c of list) groups.set(c.group, [...groups.get(c.group) ?? [], c]);
  return [...groups].map(([key, conns]) => ({key, conns}));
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

/** 「11-20 09:05」 */
export function stamp(seconds: number) {
  const d = new Date(seconds * 1000);
  return `${day(seconds)} ${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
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
