// 设置 · 高级 · 发行资料来源 · Discogs：填个人访问令牌即开启 Discogs 检索（server/discogs_settings）。
// 令牌先由服务端向 Discogs 核对再保存（credentials/discogs.token），之后只显示末四位；更换表单在 Collapse 里展开，移除点两下确认。
import {useEffect, useState} from 'react';
import {api} from '../../core/api';
import {useApp} from '../../state/AppContext';
import {Collapse} from '../ui/Collapse';
import './DiscogsSettings.css';

type State = {enabled: boolean; hint: string; from: '' | 'settings' | 'env'; username: string; editable: boolean};
const GENERATE = 'https://www.discogs.com/settings/developers';

export function DiscogsSettings() {
  const app = useApp();
  const [state, setState] = useState<State | null>(null);
  const [editing, setEditing] = useState(false);
  const [token, setToken] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [removing, setRemoving] = useState(false);

  useEffect(() => { api<State>('settings/discogs').then(setState, () => setError('读取失败')); }, []);
  if (!state && !error) return null;

  const send = async (value: string, done: string) => {
    setBusy(true); setError('');
    try {
      setState(await api<State>('settings/discogs', {token: value}));
      setEditing(false); setToken(''); setRemoving(false); app.toast(done);
    } catch (e) { setError(e instanceof Error ? e.message : '保存失败，请重试'); }
    finally { setBusy(false); }
  };
  const open = !state?.enabled || editing;
  const status = !state ? '' : state.enabled
    ? `已开启 · 令牌 …${state.hint}${state.username ? `（${state.username}）` : ''}${state.from === 'env' ? ' · 来自服务器环境变量' : ''}`
    : '未开启 · 条码和唱片编号查询暂不查 Discogs';

  return <section className="settings-section discogs-settings" aria-label="Discogs 检索">
    <h3>Discogs 检索</h3>
    <p className={'discogs-status' + (state?.enabled ? ' on' : '')} role="status">{status}</p>
    {error ? <p className="error" role="alert">{error}</p> : null}
    {state?.enabled && state.editable ? <div className="discogs-actions">
      <button type="button" className="quiet" aria-expanded={editing} onClick={() => { setEditing(!editing); setError(''); }}>
        {editing ? '取消' : '更换令牌'}</button>
      {state.from === 'settings' ? <button type="button" className={removing ? 'danger' : 'quiet'} disabled={busy}
        onClick={() => removing ? void send('', '已移除 Discogs 令牌') : setRemoving(true)}>{removing ? '确认移除' : '移除'}</button> : null}
    </div> : null}
    <Collapse open={!!state?.editable && open}>
      <form className="discogs-form" onSubmit={e => { e.preventDefault(); if (token.trim()) void send(token, 'Discogs 检索已开启'); }}>
        <label className="discogs-field"><span>个人访问令牌</span>
          <input type="password" value={token} onChange={e => setToken(e.target.value)} placeholder="粘贴 Discogs 令牌"
            autoComplete="off" autoCapitalize="off" spellCheck={false}/></label>
        <button type="submit" className="primary" disabled={busy || !token.trim()}>{busy ? '核对中…' : '核对并开启'}</button>
        <p className="small-note">在 Discogs 的 <a href={GENERATE} target="_blank" rel="noreferrer">Settings → Developers ↗</a> 点 Generate new token，复制过来。令牌存在服务器上，不进备份。</p>
      </form>
    </Collapse>
  </section>;
}
