// MCP 服务 · 一个连接（网页授权或手工令牌）：头像 + 名称 + 来源 / 最近活动 + 权限标签，点开在原地展开详情和操作。
// 详情先放操作（改权限、换令牌、两步撤销），再是活动、权限（McpScopes）、时间和回调来源。
// inGroup：在同一客户端的分组里，标题改用批准时间来区分。leaving：批量撤销时由上层先收起。
// 整行出现 / 移除都走 Collapse：新行挂载后展开；撤销成功先收起，再把列表换成新数据。
import {useEffect, useId, useRef, useState} from 'react';
import {Activity} from './Activity';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';
import {McpIssueForm} from './McpIssueForm';
import {McpScopes} from './McpScopes';
import {type Catalog, type Connection, ago, day, grantSource, remaining, accessLabel, levelGap, stamp} from './scopes';

export const LEAVE_MS = 320;

export type ConnActions = {
  /** 成功时返回 apply（行收起后再换数据）；失败返回 null，错误由上层显示 */
  revoke: () => Promise<(() => void) | null>;
  rotate?: () => Promise<boolean>;
  scopes?: (scopes: string[]) => Promise<boolean>;
};

export function McpConnection({conn, busy, act, catalog, inGroup = false, leaving = false}: {
  conn: Connection; busy: boolean; act: ConnActions; catalog: Catalog; inGroup?: boolean; leaving?: boolean;
}) {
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
  const gap = act.scopes ? levelGap(conn.scopes, catalog.bundles) : null;
  const lack = gap ? `比${gap.level.label}少：${gap.missing.map(s => permission(s)?.label ?? s).join('、')}` : '';
  const lastLack = useRef('');   // 补齐后提示收起时仍留着原文字
  if (lack) lastLack.current = lack;
  const [full, setFull] = useState(false);
  const revoke = async () => {
    const apply = await act.revoke();
    setConfirm(false);
    if (!apply) return;
    setShown(false);
    window.setTimeout(apply, LEAVE_MS);
  };

  return <Collapse open={shown && !leaving} className="mcp-conn-wrap">
    <div className={'mcp-conn' + (open ? ' is-open' : '')}>
      <button type="button" className="mcp-conn-head" aria-expanded={open} aria-controls={id}
        onClick={() => { setOpen(!open); setConfirm(false); setEditing(false); }}>
        <span className={`mcp-avatar is-${conn.kind}`} aria-hidden="true">{conn.mark}</span>
        <span className="mcp-conn-text">
          <strong>{inGroup ? `${stamp(conn.createdAt)} 批准` : <bdi>{conn.name}</bdi>}</strong>
          <small>{conn.idle === 'superseded' ? '已有更新的授权' : source}{seen ? ` · ${seen}` : conn.idle ? ' · 未见使用' : ''}</small>
          <span className="mcp-chips"><i className={conn.scopes.some(canWrite) ? 'is-write' : ''}>
            {accessLabel(conn.scopes, catalog.bundles)}</i></span>
        </span>
        <Chevron dir="right" open={open}/>
      </button>
      <Collapse open={open} id={id}>
        <div className="mcp-conn-body">
          <div className="mcp-conn-actions">
            {act.scopes && !editing ? <button type="button" disabled={busy} onClick={() => { setFormKey(formKey + 1); setEditing(true); }}>改权限</button> : null}
            {gap ? <button type="button" disabled={busy} aria-label={`补齐为${gap.level.label}，加上${gap.missing.map(s => permission(s)?.label ?? s).join('、')}`}
              onClick={() => void act.scopes!(gap.level.scopes)}>补齐 {gap.missing.length} 项</button> : null}
            {act.rotate ? <button type="button" disabled={busy} onClick={() => void act.rotate!()}>换令牌</button> : null}
            <button type="button" className={confirm ? 'danger' : 'quiet mcp-danger'} disabled={busy}
              onClick={() => confirm ? void revoke() : setConfirm(true)}>
              {confirm ? '确认撤销' : conn.kind === 'oauth' ? '撤销授权' : '撤销令牌'}</button>
          </div>
          <Collapse open={!!gap}><p className="mcp-hint">{lastLack.current}</p></Collapse>
          <Collapse open={editing}>
            {act.scopes ? <McpIssueForm key={formKey} busy={busy} catalog={catalog} submit="保存权限" initial={{name: conn.name, scopes: conn.scopes}}
              onCancel={() => setEditing(false)} onSubmit={(_, scopes) => void act.scopes!(scopes).then(ok => { if (ok) setEditing(false); })}/> : null}
          </Collapse>
          <Activity connection={conn.key}/>
          <McpScopes scopes={conn.scopes} label={s => permission(s)?.label ?? (s === 'app:ledger' ? '完整使用账本' : s)} canWrite={s => !!canWrite(s)}/>
          <dl className="mcp-kv">
            <div><dt>{conn.kind === 'oauth' ? '批准于' : '签发于'}</dt><dd>{conn.createdAt ? stamp(conn.createdAt) : '—'}</dd></div>
            <div><dt>最近活动</dt><dd>{seen || '暂无记录'}</dd></div>
            {conn.kind === 'oauth' ? <>
              <div><dt>有效期</dt><dd>{once ? `仅本次 · ${remaining(conn.grant.expiresAt!)}` : '允许至撤销'}</dd></div>
              <div><dt>回调来源</dt><dd><button type="button" className="quiet mcp-more" aria-expanded={full} onClick={() => setFull(!full)}>
                <bdi>{conn.grant.source ?? '查看'}</bdi><Chevron open={full}/></button></dd></div>
            </> : null}
          </dl>
          {conn.kind === 'oauth' ? <Collapse open={full}><p className="mcp-mono mcp-callback"><bdi>{conn.grant.redirectUri}</bdi></p></Collapse> : null}
        </div>
      </Collapse>
    </div>
  </Collapse>;
}
