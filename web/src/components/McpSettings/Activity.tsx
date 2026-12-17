// 只在展开时读取服务器活动。审批内容只在当前会话查看，不进入离线队列。
import {useId, useRef, useState} from 'react';
import {api} from '../../core/api';
import {Collapse} from '../ui/Collapse';
import './Activity.css';

type Entry = {id: string; at: number; source: string; actor: string; title: string; outcome: string;
  operation: string; detail: string; ms: number};
type Review = {id: string; title: string; actor: string; summary: string; expiresAt: number};
type Page = {items: Entry[]; pending: Review[]; next: string | null; incomplete: boolean};
const clock = (at: number) => new Date(at * 1000).toLocaleString('zh-CN', {hour12: false});

export function Activity({connection = ''}: {connection?: string}) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const [data, setData] = useState<Page>();
  const [expanded, setExpanded] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const scroll = useRef<HTMLDivElement>(null);
  const toggle = (key: string) => setExpanded(current => current === key ? '' : key);
  async function load(before = '', review?: {id: string; decision: string}) {
    setBusy(true);
    setMessage('');
    try {
      if (review) await api('clients/review', review);
      const query = new URLSearchParams({connection, before});
      const page = await api<Page>('clients/activity?' + query);
      setData(current => before && current ? {...page, pending: current.pending, items: [...current.items, ...page.items]} : page);
      if (!before) { setExpanded(''); scroll.current?.scrollTo(0, 0); }
      if (review) setMessage(review.decision === 'allow' ? '已允许，等待原连接提交' : '已拒绝');
    } catch {
      setMessage(review ? '审批结果未确认，请刷新核对' : '暂时无法读取，请刷新');
    } finally { setBusy(false); }
  }

  return <div className="op-log">
    <button type="button" className="quiet mcp-add" aria-expanded={open} aria-controls={id}
      onClick={() => { setOpen(!open); if (!open && !busy) void load(); }}>
      {open ? '收起活动' : connection ? '活动记录' : '全部活动'}</button>
    <Collapse open={open} id={id} className="op-log-panel">
      <div className="op-log-view">
        <div className="op-log-tools">
          <span role="status">{busy ? '读取中…' : message || (data?.incomplete ? '记录可能不完整' : '最近活动')}</span>
          <button type="button" className="quiet" disabled={busy} onClick={() => void load()}>刷新</button>
        </div>
        <div className="op-log-scroll" ref={scroll}>
          {data?.pending.map(row => <div key={row.id}>
            <button type="button" className="op-log-row" aria-expanded={expanded === row.id} onClick={() => toggle(row.id)}>
              <span>{row.title}<small>{row.actor} · {clock(row.expiresAt)} 前有效</small></span><b>待确认</b>
            </button>
            <Collapse open={expanded === row.id}>
              <div className="op-log-text">{row.summary}</div>
              <button type="button" className="quiet" disabled={busy} onClick={() => void load('', {id: row.id, decision:'deny'})}>拒绝</button>
              <button type="button" className="quiet" disabled={busy} onClick={() => void load('', {id: row.id, decision:'allow'})}>允许本次提交</button>
            </Collapse>
          </div>)}
          {data?.items.map(row => <div key={row.id}>
            <button type="button" className="op-log-row" aria-expanded={expanded === row.id} onClick={() => toggle(row.id)}>
              <span>{row.title}<small>{row.source} · <bdi>{row.actor}</bdi> · {clock(row.at)}</small></span>
              <b>{row.outcome}</b>
            </button>
            <Collapse open={expanded === row.id} className="op-detail">
              <div className="op-log-text">{row.operation} · {row.ms} ms<br/>{row.detail}</div>
            </Collapse>
          </div>)}
          {data && !data.items.length && !data.pending.length && <p>暂无活动</p>}
          {data?.next && <button className="quiet" type="button" disabled={busy} onClick={() => void load(data.next!)}>查看更多</button>}
        </div>
      </div>
    </Collapse>
  </div>;
}
