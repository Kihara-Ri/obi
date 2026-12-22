// MCP 服务 · 同一客户端的多个在用授权收成一行「名称 · N 个授权」，点开逐个查看。
// 是否同一客户端由服务端判断（名称、资源和已验证的回调来源都相同），见 server/connection_list.py。
import {type ReactNode, useEffect, useId, useState} from 'react';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';
import {type Connection, ago} from './scopes';

export function McpGroup({conns, leaving, children}: {conns: Connection[]; leaving: boolean; children: ReactNode}) {
  const id = useId();
  const [shown, setShown] = useState(false);
  const [open, setOpen] = useState(false);
  useEffect(() => { const f = requestAnimationFrame(() => setShown(true)); return () => cancelAnimationFrame(f); }, []);
  const [first] = conns;
  const seen = ago(Math.max(0, ...conns.map(c => c.lastUsed ?? 0)));
  return <Collapse open={shown && !leaving} className="mcp-group">
    <button type="button" className="mcp-conn-head" aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>
      <span className="mcp-avatar is-oauth" aria-hidden="true">{first.mark}</span>
      <span className="mcp-conn-text"><strong><bdi>{first.name}</bdi></strong>
        <small>{conns.length} 个授权{seen ? ` · ${seen}` : ''}</small></span>
      <Chevron dir="right" open={open}/>
    </button>
    <Collapse open={open} id={id}><div className="mcp-group-items">{children}</div></Collapse>
  </Collapse>;
}
