// MCP 连接详情里的权限：「可写 N 项」「只读 N 项」两行，默认收起，点开看逐项名称。没有的那类不显示。
import {useId, useState} from 'react';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';

export function McpScopes({scopes, label, canWrite}: {
  scopes: string[]; label: (scope: string) => string; canWrite: (scope: string) => boolean;
}) {
  return <div className="mcp-perms">
    <ScopeRow title="可写" write items={scopes.filter(canWrite).map(label)}/>
    <ScopeRow title="只读" items={scopes.filter(s => !canWrite(s)).map(label)}/>
  </div>;
}

function ScopeRow({title, items, write = false}: {title: string; items: string[]; write?: boolean}) {
  const id = useId();
  const [open, setOpen] = useState(false);
  if (!items.length) return null;
  return <div className={write ? 'is-write' : ''}>
    <button type="button" className="quiet" aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>
      <span>{title}</span><b>{items.length} 项</b><Chevron open={open}/></button>
    <Collapse open={open} id={id}><ul>{items.map(name => <li key={name}>{name}</li>)}</ul></Collapse>
  </div>;
}
