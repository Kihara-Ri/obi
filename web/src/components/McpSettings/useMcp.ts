// MCP 服务的数据：手工令牌清单（/api/clients）和网页授权（/api/oauth/grants）一起读，合成一张连接列表。
// 窗口重新获得焦点时刷新（客户端可能刚在别处完成审批）。当前地址不提供网页授权（404）时只列手工令牌。
import {useCallback, useEffect, useState} from 'react';
import {api, ApiError} from '../../core/api';
import {type Grant, type Issued, type McpState} from './scopes';

export function useMcp(enabled: boolean) {
  const [state, setState] = useState<McpState | null>(null);
  const [grants, setGrants] = useState<Grant[]>([]);
  const [error, setError] = useState('');

  const load = useCallback(async (signal?: AbortSignal) => {
    const [clients, granted] = await Promise.all([
      api<McpState>('clients', undefined, {signal}),
      api<{grants: Grant[]}>('oauth/grants', undefined, {signal}).then(r => r.grants, (e: unknown) => {
        if (e instanceof ApiError && e.status === 404) return [];
        throw e;
      }),
    ]);
    setState(clients); setGrants(granted); setError('');
  }, []);

  useEffect(() => {
    if (!enabled) return;
    const controller = new AbortController();
    const refresh = () => void load(controller.signal).catch(e => {
      if (!controller.signal.aborted) setError(e instanceof Error ? e.message : '读取失败');
    });
    refresh();
    window.addEventListener('focus', refresh);
    return () => { controller.abort(); window.removeEventListener('focus', refresh); };
  }, [enabled, load]);

  // 写操作先等服务器确认，返回 apply：调用方让该行先收起再 apply，列表变化就有过渡。
  /** 手工令牌操作：issue / rotate / scopes / revoke；签发和换令牌带回一次性令牌 */
  const client = async (path: string, body: object) => {
    const next = await api<McpState | Issued>('clients/' + path, body);
    return {issued: 'token' in next ? {name: next.name, token: next.token} : null, apply: () => setState(next)};
  };
  const revokeGrant = async (id: string) => {
    const {grants: next} = await api<{grants: Grant[]}>('oauth/grants/revoke', {id});
    return () => setGrants(next);
  };
  return {state, grants, error, setError, client, revokeGrant};
}
