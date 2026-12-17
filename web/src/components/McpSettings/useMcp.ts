// 连接和权限目录使用同一份服务器响应。
import {useCallback, useEffect, useState} from 'react';
import {api} from '../../core/api';
import {type Issued, type McpState} from './scopes';

export function useMcp(enabled: boolean) {
  const [state, setState] = useState<McpState | null>(null);
  const [error, setError] = useState('');

  const load = useCallback(async (signal?: AbortSignal) => {
    const clients = await api<McpState>('clients', undefined, {signal});
    setState(clients); setError('');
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
  return {state, error, setError, client};
}
