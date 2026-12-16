// MCP 权限的中文名、只读 / 可写之分，连接列表的数据形状与时间文字。
// 手工令牌可签发的权限顺序沿用服务端 SCOPES（D-050）。
export const SCOPE_LABELS: Record<string, string> = {
  'edition:write': '核对实物版本',
  'copy:write': '保存上架文案',
  'ledger:read': '账本分析',
  'purchase:write': '买入入账',
  'shipment:write': '管理包裹',
  'sale:write': '管理销售',
  'customer:write': '客户与定金',
  'mcp:connect': '连接 Obi',
  'app:ledger': '完整使用账本',
  'insight:read': '采购评估',
  'collection:read': '查已购',
  'collection:list': '全库 CD 目录',
  'inventory:read': '国内实物库存',
  'listing:read': '上架资料',
  'trading:write': '交易入账',
  'record:correct': '更正副本标题和版号',
  'purchase:draft': '记待确认买入',
  'catalog:read': '查公开目录',
  'reserve:add': '添加委托专辑',
  'reserve:edit': '提交委托修改建议',
  'reserve:repair': '修复委托资料',
  'reserve:read': '查委托',
  'reserve:write': '改委托',
};

/** 连接卡片上的短标签 */
const SHORT: Record<string, string> = {'inventory:read': '国内库存', 'record:correct': '更正副本', 'collection:list': 'CD 目录', 'purchase:draft': '买入草稿', 'reserve:read': '查委托', 'reserve:write': '改委托'};
export const WRITE_SCOPES = new Set(['app:ledger', 'trading:write', 'record:correct', 'purchase:draft', 'reserve:write', 'reserve:add', 'reserve:edit', 'reserve:repair',
  'edition:write', 'copy:write', 'purchase:write', 'shipment:write', 'sale:write', 'customer:write']);
export const SCOPE_ORDER = ['insight:read', 'collection:read', 'collection:list', 'inventory:read', 'listing:read', 'trading:write',
  'record:correct', 'purchase:draft', 'reserve:read', 'reserve:write', 'catalog:read', 'reserve:add', 'reserve:edit', 'reserve:repair',
  'edition:write', 'copy:write', 'ledger:read', 'purchase:write', 'shipment:write', 'sale:write', 'customer:write'];

export type Bundle = {id: string; label: string; scopes: string[]};
export type McpClient = {name: string; scopes: string[]; createdAt?: string; lastUsed?: number | null};
export type McpState =
  | {available: false; reason: string}
  | {available: true; path: string; scopes: string[]; clients: McpClient[]; bundles?: Bundle[]};
export type Issued = McpState & {token: string; name: string};
export type Grant = {id: string; clientId: string; name: string | null; redirectUri: string; resource?: string;
  scopes: string[]; createdAt: number; expiresAt: number | null; lastUsed?: number | null};

/** 网页授权与手工令牌合成一张列表 */
export type Connection =
  | {key: string; kind: 'oauth'; name: string; scopes: string[]; createdAt: number; lastUsed: number | null; grant: Grant}
  | {key: string; kind: 'token'; name: string; scopes: string[]; createdAt: number; lastUsed: number | null};

export function connections(grants: Grant[], clients: McpClient[]): Connection[] {
  const list: Connection[] = [
    ...grants.map(g => ({key: 'grant:' + g.id, kind: 'oauth' as const, name: g.name || '未署名的客户端',
      scopes: g.scopes.filter(s => s !== 'mcp:connect'), createdAt: g.createdAt, lastUsed: g.lastUsed ?? null, grant: g})),
    ...clients.map(c => ({key: 'client:' + c.name, kind: 'token' as const, name: c.name, scopes: c.scopes,
      createdAt: c.createdAt ? Date.parse(c.createdAt) / 1000 : 0, lastUsed: c.lastUsed ?? null})),
  ];
  return list.sort((a, b) => (b.lastUsed ?? b.createdAt) - (a.lastUsed ?? a.createdAt));
}

export const scopeLabel = (s: string) => SCOPE_LABELS[s] ?? s;
export const scopeShort = (s: string) => SHORT[s] ?? scopeLabel(s);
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
