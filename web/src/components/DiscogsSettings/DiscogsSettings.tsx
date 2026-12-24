// 设置 · 高级 · 资料来源 · Discogs：一行状态（开启 / 未开启），点开填个人访问令牌（server/discogs_settings）。
// 令牌先由服务端向 Discogs 核对再保存（credentials/discogs.token），之后只显示末四位；移除点两下确认。
import {useEffect, useState} from 'react';
import {api} from '../../core/api';
import {useFeedback} from '../../state/AppContext';
import {SettingsRow, SI} from '../SettingsList';
import './DiscogsSettings.css';

type State = {enabled: boolean; hint: string; from: '' | 'settings' | 'env'; username: string; editable: boolean};
const GENERATE = 'https://www.discogs.com/settings/developers';

export function DiscogsSettings() {
  const app = useFeedback();
  const [state, setState] = useState<State | null>(null);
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
      setToken(''); setRemoving(false); app.toast(done);
    } catch (e) { setError(e instanceof Error ? e.message : '保存失败，请重试'); }
    finally { setBusy(false); }
  };
  const on = !!state?.enabled;
  const sub = on ? `令牌 …${state?.hint}${state?.username ? ` · ${state.username}` : ''}` : '填访问令牌后开启 · 条码与编号';

  return <SettingsRow region="Discogs 检索" icon={SI.discogs} tone="yellow" title="Discogs" sub={sub}
    pill={on ? {text: '开启', tone: 'on'} : {text: '未开启', tone: 'off'}}>
    <p role="status">{on ? `已开启${state?.from === 'env' ? ' · 令牌来自服务器环境变量' : ''}。条码和唱片编号查询会一起查 Discogs。`
      : '未开启。条码和唱片编号查询暂不查 Discogs。'}</p>
    {error ? <p className="error" role="alert">{error}</p> : null}
    {state?.editable ? <form className="discogs-form" onSubmit={e => { e.preventDefault(); if (token.trim()) void send(token, 'Discogs 检索已开启'); }}>
      <label className="discogs-field"><span>{on ? '更换个人访问令牌' : '个人访问令牌'}</span>
        <input type="password" value={token} onChange={e => setToken(e.target.value)} placeholder="粘贴 Discogs 令牌"
          autoComplete="off" autoCapitalize="off" spellCheck={false}/></label>
      <div className="discogs-actions">
        <button type="submit" className="primary" disabled={busy || !token.trim()}>{busy ? '核对中…' : on ? '核对并更换' : '核对并开启'}</button>
        {on && state.from === 'settings' ? <button type="button" className={removing ? 'danger' : 'quiet'} disabled={busy}
          onClick={() => removing ? void send('', '已移除 Discogs 令牌') : setRemoving(true)}>{removing ? '确认移除' : '移除令牌'}</button> : null}
      </div>
      <p className="small-note">在 Discogs 的 <a href={GENERATE} target="_blank" rel="noreferrer">Settings → Developers ↗</a> 点 Generate new token，复制过来。令牌存在服务器上，不进备份。</p>
    </form> : null}
  </SettingsRow>;
}
