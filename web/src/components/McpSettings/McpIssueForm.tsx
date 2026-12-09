// MCP 服务 · 手工令牌的权限表单：签发新令牌（名称 + 权限开关），或给已有令牌改权限（只有开关）。
// 上面一排场景（盘点、采购…）一点开一组权限，再点收回；底下仍可逐项开关。至少开一项才能提交。
// 签发结果交给 McpTokenReveal 显示一次。
import {useState} from 'react';
import {Switch} from '../ui/Switch';
import {type Bundle, SCOPE_LABELS, SCOPE_ORDER, WRITE_SCOPES} from './scopes';

export function McpIssueForm({busy, onSubmit, onCancel, initial, submit = '签发令牌', bundles = []}: {
  busy: boolean; onSubmit: (name: string, scopes: string[]) => void; onCancel: () => void;
  /** 改权限时传入：名称固定，不显示名称输入 */
  initial?: {name: string; scopes: string[]}; submit?: string; bundles?: Bundle[];
}) {
  const [name, setName] = useState(initial?.name ?? '');
  const [scopes, setScopes] = useState<string[]>(initial?.scopes ?? []);
  const toggle = (s: string) => setScopes(scopes.includes(s) ? scopes.filter(x => x !== s) : [...scopes, s]);
  const covered = (b: Bundle) => b.scopes.every(s => scopes.includes(s));
  const pick = (b: Bundle) => setScopes(covered(b) ? scopes.filter(s => !b.scopes.includes(s))
    : [...scopes, ...b.scopes.filter(s => !scopes.includes(s))]);
  const same = !!initial && scopes.length === initial.scopes.length && scopes.every(s => initial.scopes.includes(s));
  const valid = !!name.trim() && scopes.length > 0 && !same;
  return <form className="mcp-form" onSubmit={e => { e.preventDefault(); if (valid && !busy) onSubmit(name.trim(), scopes); }}>
    {initial ? null : <label className="mcp-field"><span>名称</span>
      <input value={name} maxLength={40} placeholder="如：采购 Agent" onChange={e => setName(e.target.value)}/>
    </label>}
    {bundles.length ? <div className="mcp-bundles" role="group" aria-label="按场景选">
      {bundles.map(b => <button key={b.id} type="button" className="mcp-bundle" aria-pressed={covered(b)}
        onClick={() => pick(b)}>{b.label}</button>)}
    </div> : null}
    <div className="mcp-scopes" role="group" aria-label="权限">
      {SCOPE_ORDER.map(s => <div key={s} className="mcp-scope">
        <span>{SCOPE_LABELS[s]}<small>{WRITE_SCOPES.has(s) ? '可写 · ' : '只读 · '}{s}</small></span>
        <Switch on={scopes.includes(s)} onToggle={() => toggle(s)} label={SCOPE_LABELS[s]}/>
      </div>)}
    </div>
    <div className="inline-actions">
      <button type="submit" className="primary" disabled={!valid || busy}>{busy ? '正在保存…' : submit}</button>
      <button type="button" className="quiet" disabled={busy} onClick={onCancel}>取消</button>
    </div>
  </form>;
}
