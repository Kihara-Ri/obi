// 签发和调整连接共用同一等级选择器。自定义以当前选择为起点。
import {useState} from 'react';
import {Switch} from '../ui/Switch';
import {Collapse} from '../ui/Collapse';
import {type Catalog, levelFor} from './scopes';

export function McpIssueForm({busy, onSubmit, onCancel, initial, submit = '签发令牌', catalog}: {
  busy: boolean; onSubmit: (name: string, scopes: string[]) => void; onCancel: () => void;
  /** 改权限时传入：名称固定，不显示名称输入 */
  initial?: {name: string; scopes: string[]}; submit?: string; catalog: Catalog;
}) {
  const [name, setName] = useState(initial?.name ?? '');
  const {bundles, permissions} = catalog;
  const [scopes, setScopes] = useState(initial?.scopes ?? bundles.find(b => b.id === 'assist')?.scopes ?? []);
  const [custom, setCustom] = useState(() => !levelFor(scopes, bundles));
  const toggle = (s: string) => setScopes(scopes.includes(s) ? scopes.filter(x => x !== s) : [...scopes, s]);
  const same = !!initial && scopes.length === initial.scopes.length && scopes.every(s => initial.scopes.includes(s));
  const valid = !!name.trim() && scopes.length > 0 && !same;
  return <form className="mcp-form" onSubmit={e => { e.preventDefault(); if (valid && !busy) onSubmit(name.trim(), scopes); }}>
    {initial ? null : <label className="mcp-field"><span>名称</span>
      <input value={name} maxLength={40} placeholder="如：采购 Agent" onChange={e => setName(e.target.value)}/>
    </label>}
    <div className="mcp-bundles" role="group" aria-label="访问权限">
      {bundles.map(b => <button key={b.id} type="button" className="mcp-bundle"
        aria-pressed={!custom && levelFor(scopes, bundles)?.id === b.id}
        onClick={() => { setCustom(false); setScopes(b.scopes); }}>
        {b.label}{b.id === 'assist' && ' · 推荐'}<small>{b.summary}</small></button>)}
      <button type="button" className="mcp-bundle" aria-pressed={custom} aria-expanded={custom}
        onClick={() => setCustom(true)}>自定义权限</button>
    </div>
    <Collapse open={custom} className="mcp-custom">
      <div className="mcp-scopes" role="group" aria-label="权限">
        {permissions.map(p => <div key={p.id} className="mcp-scope">
          <span>{p.label}<small>{p.write ? '可写 · ' : '只读 · '}{p.effect}</small></span>
          <Switch on={scopes.includes(p.id)} onToggle={() => toggle(p.id)} label={p.label}/>
        </div>)}
      </div>
    </Collapse>
    <div className="inline-actions">
      <button type="submit" className="primary" disabled={!valid || busy}>{busy ? '正在保存…' : submit}</button>
      <button type="button" className="quiet" disabled={busy} onClick={onCancel}>取消</button>
    </div>
  </form>;
}
