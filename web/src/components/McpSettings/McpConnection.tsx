// MCP 服务 · 一个连接（网页授权或手工令牌）：头像 + 名称 + 来源 / 最近活动 + 权限标签，点开在原地展开详情和操作。
// 网页授权：权限（只读 / 可写）、批准时间、最近活动、回调地址、两步撤销。
// 手工令牌：权限、签发时间、最近活动；改权限（原地表单）、换令牌、两步撤销。
// 整行出现 / 移除都走 Collapse：新行挂载后展开；撤销成功先收起，再把列表换成新数据。
import {useEffect, useId, useState} from 'react';
import {Activity} from './Activity';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';
import {McpIssueForm} from './McpIssueForm';
import {type Catalog, type Connection, ago, day, grantSource, remaining, accessLabel} from './scopes';

const LEAVE_MS = 320;

export type ConnActions = {
  /** 成功时返回 apply（行收起后再换数据）；失败返回 null，错误由上层显示 */
  revoke: () => Promise<(() => void) | null>;
  rotate?: () => Promise<boolean>;
  scopes?: (scopes: string[]) => Promise<boolean>;
};

export function McpConnection({conn, busy, act, catalog}: {conn: Connection; busy: boolean; act: ConnActions; catalog: Catalog}) {
  const [shown, setShown] = useState(false);
  const [open, setOpen] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [editing, setEditing] = useState(false);
  const [formKey, setFormKey] = useState(0);
  const id = useId();
  useEffect(() => { const f = requestAnimationFrame(() => setShown(true)); return () => cancelAnimationFrame(f); }, []);

  const permission = (id: string) => catalog.permissions.find(p => p.id === id);
  const canWrite = (id: string) => id === 'app:ledger' || permission(id)?.write;
  const once = conn.kind === 'oauth' && conn.grant.expiresAt !== null;
  const source = conn.kind === 'oauth' ? `${grantSource(conn.grant)} · ${once ? remaining(conn.grant.expiresAt!) : '长期'}`
    : `${conn.mcpOnly ? '仅 MCP' : 'MCP 与 API'} · 签发于 ${day(conn.createdAt)}`;
  const seen = ago(conn.lastUsed);
  const revoke = async () => {
    const apply = await act.revoke();
    setConfirm(false);
    if (!apply) return;
    setShown(false);
    window.setTimeout(apply, LEAVE_MS);
  };

  return <Collapse open={shown} className="mcp-conn-wrap">
    <div className={'mcp-conn' + (open ? ' is-open' : '')}>
      <button type="button" className="mcp-conn-head" aria-expanded={open} aria-controls={id}
        onClick={() => { setOpen(!open); setConfirm(false); setEditing(false); }}>
        <span className={`mcp-avatar is-${conn.kind}`} aria-hidden="true">{[...conn.name][0]?.toUpperCase()}</span>
        <span className="mcp-conn-text">
          <strong><bdi>{conn.name}</bdi></strong>
          <small>{source}{seen ? ` · ${seen}` : ''}</small>
          <span className="mcp-chips"><i className={conn.scopes.some(canWrite) ? 'is-write' : ''}>
            {accessLabel(conn.scopes, catalog.bundles)}</i></span>
        </span>
        <Chevron dir="right" open={open}/>
      </button>
      <Collapse open={open} id={id}>
        <div className="mcp-conn-body">
          <Activity connection={conn.key}/>
          <dl className="mcp-kv">
            {conn.scopes.map(s => <div key={s}><dt>{permission(s)?.label ?? (s === 'app:ledger' ? '完整使用账本' : s)}</dt>
              <dd className={canWrite(s) ? 'is-write' : ''}>{canWrite(s) ? '可写' : '只读'}</dd></div>)}
          </dl>
          <dl className="mcp-kv">
            <div><dt>{conn.kind === 'oauth' ? '批准于' : '签发于'}</dt><dd>{conn.createdAt ? stamp(conn.createdAt) : '—'}</dd></div>
            <div><dt>最近活动</dt><dd>{seen || '暂无记录'}</dd></div>
            {conn.kind === 'oauth' ? <>
              <div><dt>有效期</dt><dd>{once ? `仅本次 · ${remaining(conn.grant.expiresAt!)}` : '允许至撤销'}</dd></div>
              <div><dt>回调地址</dt><dd className="mcp-mono"><bdi>{conn.grant.redirectUri}</bdi></dd></div>
            </> : null}
          </dl>
          <Collapse open={editing}>
            {act.scopes ? <McpIssueForm key={formKey} busy={busy} catalog={catalog} submit="保存权限" initial={{name: conn.name, scopes: conn.scopes}}
              onCancel={() => setEditing(false)} onSubmit={(_, scopes) => void act.scopes!(scopes).then(ok => { if (ok) setEditing(false); })}/> : null}
          </Collapse>
          <div className="mcp-conn-actions">
            {act.scopes && !editing ? <button type="button" disabled={busy} onClick={() => { setFormKey(formKey + 1); setEditing(true); }}>改权限</button> : null}
            {act.rotate ? <button type="button" disabled={busy} onClick={() => void act.rotate!()}>换令牌</button> : null}
            <button type="button" className={confirm ? 'danger' : 'quiet mcp-danger'} disabled={busy}
              onClick={() => confirm ? void revoke() : setConfirm(true)}>
              {confirm ? '确认撤销' : conn.kind === 'oauth' ? '撤销授权' : '撤销令牌'}</button>
          </div>
        </div>
      </Collapse>
    </div>
  </Collapse>;
}

function stamp(seconds: number) {
  const d = new Date(seconds * 1000);
  return `${day(seconds)} ${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}
