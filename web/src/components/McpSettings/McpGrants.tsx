// Approved OAuth clients stay visible until their authorization expires or is revoked.
import {useEffect, useLayoutEffect, useRef, useState} from 'react';
import {api, ApiError} from '../../core/api';
import {scopeText} from './scopes';

type Grant = {id: string; clientId: string; name: string; redirectUri: string;
  scopes: string[]; createdAt: number; expiresAt: number | null};
type Grants = {grants: Grant[]};

export function McpGrants() {
  const [grants, setGrants] = useState<Grant[]>([]);
  const [status, setStatus] = useState('读取授权…');
  const [error, setError] = useState('');
  const [confirm, setConfirm] = useState('');
  const [busy, setBusy] = useState(false);
  const listRef = useRef<HTMLDivElement>(null);
  const height = useRef<number | null>(null);
  const animation = useRef<Animation | null>(null);

  useLayoutEffect(() => {
    const list = listRef.current;
    const content = list?.firstElementChild;
    if (!list || !content) return;
    const from = animation.current ? list.getBoundingClientRect().height : height.current;
    animation.current?.cancel();
    animation.current = null;
    const to = content.getBoundingClientRect().height;
    height.current = to;
    if (from !== null && Math.abs(from - to) > 1 && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
      const next = list.animate([{height: `${from}px`}, {height: `${to}px`}],
        {duration: 220, easing: 'cubic-bezier(.2,.8,.3,1)'});
      animation.current = next;
      void next.finished.then(() => { if (animation.current === next) animation.current = null; }, () => undefined);
    }
    const observer = new ResizeObserver(() => {
      const natural = content.getBoundingClientRect().height;
      if (natural === height.current) return;
      // Width changes should follow the viewport without retaining a measured height.
      height.current = natural;
      animation.current?.cancel();
      animation.current = null;
    });
    observer.observe(content);
    return () => observer.disconnect();
  }, [grants]);
  useEffect(() => () => animation.current?.cancel(), []);

  useEffect(() => {
    const controller = new AbortController();
    const refresh = () => void api<Grants>('oauth/grants', undefined, {signal: controller.signal})
      .then(({grants}) => { setGrants(grants); setStatus(''); setError(''); }, error => {
        if (controller.signal.aborted) return;
        if (error instanceof ApiError && error.status === 404) setStatus('当前地址不提供网页授权');
        else { setStatus(''); setError('授权列表读取失败'); }
      });
    refresh();
    window.addEventListener('focus', refresh);
    return () => { controller.abort(); window.removeEventListener('focus', refresh); };
  }, []);

  async function revoke(id: string) {
    setBusy(true); setError('');
    try {
      const {grants} = await api<Grants>('oauth/grants/revoke', {id});
      setGrants(grants);
    } catch {
      setError('撤销失败，请刷新后重试');
    } finally { setBusy(false); setConfirm(''); }
  }

  return <div aria-label="已批准的客户端">
    <p role="status">{status || (grants.length ? `${grants.length} 项有效授权` : '暂无已批准的客户端')}</p>
    {error ? <p className="error" role="alert">{error}</p> : null}
    <div className="mcp-grant-list" ref={listRef}><div>
    {grants.length ? <ul className="mcp-clients">
      {grants.map(grant => <li key={grant.id}>
        <div className="mcp-client-text">
          <strong>{grant.name ? <><bdi>{grant.name}</bdi>（自报）</> : '客户端'}</strong>
          <small><bdi>{grant.redirectUri}</bdi> · <bdi>{grant.clientId}</bdi></small>
          <small>{scopeText(grant.scopes)}</small>
          <small>{grant.expiresAt === null ? '允许至撤销' : `有效至 ${new Date(grant.expiresAt * 1000).toLocaleString()}`}</small>
        </div>
        <button type="button" className={confirm === grant.id ? 'danger' : 'quiet'} disabled={busy}
          onClick={() => confirm === grant.id ? void revoke(grant.id) : setConfirm(grant.id)}>
          {confirm === grant.id ? '确认撤销' : '撤销授权'}</button>
      </li>)}
    </ul> : null}
    </div></div>
  </div>;
}
