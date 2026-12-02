// 中文名覆盖网页授权；手工令牌的签发顺序沿用服务端 SCOPES（D-050）。
export const SCOPE_LABELS: Record<string, string> = {
  'mcp:connect': '连接 Obi',
  'insight:read': '采购评估',
  'collection:read': '查已购',
  'collection:list': '全库 CD 目录',
  'inventory:read': '国内实物库存',
  'listing:read': '上架资料',
  'trading:write': '交易入账',
  'record:correct': '更正副本标题和版号',
};

export const SCOPE_ORDER = ['insight:read', 'collection:read', 'collection:list', 'inventory:read', 'listing:read', 'trading:write'];

export type McpClient = {name: string; scopes: string[]; createdAt?: string};
export type McpState =
  | {available: false; reason: string}
  | {available: true; path: string; scopes: string[]; clients: McpClient[]; legacy: string[]};
export type Issued = McpState & {token: string; name: string};

export const scopeText = (scopes: string[]) =>
  scopes.map(s => SCOPE_LABELS[s] ?? s).join(' · ');

export const connectCommand = (url: string, token: string) =>
  `claude mcp add --transport http obi ${url} --header "Authorization: Bearer ${token}"`;
