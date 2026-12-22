// MCP 服务 · 「已连接」与「闲置」。在用的按客户端归组（McpGroup），闲置的收进一行，点开后可多选一起撤销。
// 闲置只是提示：默认不勾选，撤销要点两下。撤销成功先收起选中的行，再换成新数据。
import {useId, useRef, useState} from 'react';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';
import {type ConnActions, LEAVE_MS, McpConnection} from './McpConnection';
import {McpGroup} from './McpGroup';
import {type Catalog, type Connection, grouped} from './scopes';

type Apply = () => void;

export function McpConnectionList({list, busy, catalog, actions, revokeMany}: {
  list: Connection[]; busy: boolean; catalog: Catalog; actions: (conn: Connection) => ConnActions;
  /** 成功时返回 apply；失败返回 null，错误由上层显示 */
  revokeMany: (keys: string[]) => Promise<Apply | null>;
}) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const [picked, setPicked] = useState<string[]>([]);
  const [confirm, setConfirm] = useState(false);
  const [leaving, setLeaving] = useState<string[]>([]);
  // 出现过多个授权的客户端一直按组显示，撤到只剩一个时不会突然换成另一种行
  const multiple = useRef(new Set<string>());
  const groups = grouped(list.filter(c => !c.idle));
  groups.forEach(g => { if (g.conns.length > 1) multiple.current.add(g.key); });
  const idle = list.filter(c => c.idle);
  const chosen = idle.filter(c => picked.includes(c.key)).map(c => c.key);
  const pick = (keys: string[]) => { setPicked(keys); setConfirm(false); };

  const leave = (keys: string[], apply: Apply) => {
    setLeaving(keys);
    window.setTimeout(() => { apply(); setLeaving([]); }, LEAVE_MS);
  };
  const revokeChosen = async () => {
    const apply = await revokeMany(chosen);
    setConfirm(false);
    if (apply) { leave(chosen, apply); setPicked([]); }
  };
  // 单个撤销时，外层的组或闲置区若因此变空，也一起收起
  const row = (conn: Connection, inGroup = false) => {
    const act = actions(conn);
    return <McpConnection key={conn.key} conn={conn} busy={busy} catalog={catalog} inGroup={inGroup} leaving={leaving.includes(conn.key)}
      act={{...act, revoke: async () => {
        const apply = await act.revoke();
        if (apply) setLeaving([conn.key]);
        return apply && (() => { apply(); setLeaving([]); });
      }}}/>;
  };
  const gone = (conns: Connection[]) => conns.every(c => leaving.includes(c.key));

  return <>
    <div className="mcp-conns">
      {groups.map(g => multiple.current.has(g.key)
        ? <McpGroup key={g.key} conns={g.conns} leaving={gone(g.conns)}>{g.conns.map(c => row(c, true))}</McpGroup>
        : row(g.conns[0]))}
    </div>
    <Collapse open={!gone(idle)} className="mcp-idle">
      <button type="button" className="quiet mcp-idle-head" aria-expanded={open} aria-controls={id}
        onClick={() => { setOpen(!open); setConfirm(false); }}>闲置 · {idle.length}<Chevron open={open}/></button>
      <Collapse open={open} id={id}>
        <p className="mcp-hint">已有更新的授权，或 30 天没用过。</p>
        <div className="mcp-conns">
          {idle.map(c => <div key={c.key} className="mcp-pick">
            <label><input type="checkbox" checked={picked.includes(c.key)} disabled={busy} aria-label={`选择 ${c.name}`}
              onChange={() => pick(picked.includes(c.key) ? picked.filter(k => k !== c.key) : [...picked, c.key])}/></label>
            {row(c)}
          </div>)}
        </div>
        <div className="mcp-conn-actions mcp-idle-actions">
          <button type="button" disabled={busy} onClick={() => pick(chosen.length === idle.length ? [] : idle.map(c => c.key))}>
            {idle.length > 0 && chosen.length === idle.length ? '全不选' : '全选'}</button>
          <button type="button" className={confirm ? 'danger' : 'quiet mcp-danger'} disabled={busy || !chosen.length}
            onClick={() => confirm ? void revokeChosen() : setConfirm(true)}>
            {confirm ? `确认撤销 ${chosen.length} 个` : chosen.length ? `撤销所选 ${chosen.length} 个` : '撤销所选'}</button>
        </div>
      </Collapse>
    </Collapse>
  </>;
}
