// 设置 · 高级 · 扩展 · MCP 服务（D-052、D-058）：一行概况（连接数、最近活动），点开是
// 连接方式（Claude Code 命令 / 其他客户端地址，可复制；已有连接时默认收起）→ 已连接与闲置列表（McpConnectionList）
// → 签发手工令牌（原地展开表单）、接入说明。本机模式（浏览器本机站点、安卓本机引擎）没有 MCP，不显示。
// 令牌只在签发和换令牌后显示一次；撤销要点两下确认。
import {Activity} from './Activity';
import {useState} from 'react';
import {isLocalSite} from '../../core/backend';
import {useFeedback} from '../../state/AppContext';
import {CopyButton} from '../CopyButton';
import {Collapse} from '../ui/Collapse';
import {Seg} from '../ui/Seg';
import {SettingsRow, SI} from '../SettingsList';
import {Chevron} from '../ui/Chevron';
import type {ConnActions} from './McpConnection';
import {McpConnectionList} from './McpConnectionList';
import {McpIssueForm} from './McpIssueForm';
import {McpTokenReveal} from './McpTokenReveal';
import {type Connection, ago, claudeCommand, connections} from './scopes';
import {useMcp} from './useMcp';
import './McpSettings.css';

const GUIDE = 'https://github.com/Kihara-Ri/obi/blob/main/docs/MCP%E6%8E%A5%E5%85%A5.md';
type Issued = {name: string; token: string};

export function McpSettings() {
  const app = useFeedback();
  const local = isLocalSite();
  const {state, error, setError, client} = useMcp(!local);
  const [busy, setBusy] = useState(false);
  const [adding, setAdding] = useState(false);
  const [issued, setIssued] = useState<Issued | null>(null);
  const [revealing, setRevealing] = useState(false);
  const [formKey, setFormKey] = useState(0);
  const [how, setHow] = useState('claude');
  const [guide, setGuide] = useState<boolean | null>(null); // null：没点过，按有没有连接决定
  if (local) return null;

  // 写操作统一处理忙碌和错误；成功返回结果，失败返回 null（错误显示在顶部）
  async function guard<T>(work: () => Promise<T>, done?: string): Promise<T | null> {
    setBusy(true); setError('');
    try { const out = await work(); if (done) app.toast(done); return out; }
    catch (e) { setError(e instanceof Error ? e.message : '操作失败，请重试'); return null; }
    finally { setBusy(false); }
  }
  const tokenOp = (path: string, body: object, done: string) => guard(async () => {
    const {issued: once, apply} = await client(path, body);
    if (once) { setIssued(once); setRevealing(true); }
    return apply;
  }, done);

  const update = async (path: string, body: object, done: string) => {
    const apply = await tokenOp(path, body, done);
    apply?.();
    return !!apply;
  };
  const actions = (c: Connection): ConnActions => c.kind === 'oauth'
    ? {revoke: () => tokenOp('revoke', {grantId: c.grant.id}, `已撤销「${c.name}」的授权`),
      scopes: c.grant.scopes.includes('mcp:connect')
        ? scopes => update('scopes', {grantId: c.grant.id, previous: c.scopes, scopes}, '已更新权限') : undefined}
    : {revoke: () => tokenOp('revoke', {name: c.name}, `已撤销「${c.name}」`),
      rotate: () => update('rotate', {name: c.name}, `已为「${c.name}」换新令牌，旧令牌立即失效`),
      scopes: scopes => update('scopes', {name: c.name, scopes}, `已更新「${c.name}」的权限`)};

  const ready = state?.available ? state : null;
  const url = ready ? window.location.origin + ready.path : '';
  const list = ready ? connections(ready.grants, ready.clients) : [];
  const idle = list.filter(c => c.idle).length;
  const latest = Math.max(0, ...list.map(c => c.lastUsed ?? 0));
  const sub = !ready ? '让 Agent 调用 Obi'
    : list.length ? `${list.length} 个连接${latest ? ` · ${ago(latest)}活动` : ''}${idle ? ` · ${idle} 个闲置` : ''}` : '还没有连接';
  const status = !state ? (error ? '' : '正在读取…') : !state.available ? state.reason : '';
  const showGuide = guide ?? !list.length;
  const copyText = how === 'claude' ? claudeCommand(url) : url;

  return <SettingsRow region="MCP 服务" icon={SI.plug} tone="blue" title="MCP 服务" sub={sub}
    pill={!state ? undefined : ready ? {text: '可用', tone: 'on'} : {text: '不可用', tone: 'off'}}>
    {status ? <p role="status">{status}</p> : null}
    {error ? <p className="error" role="alert">{error}</p> : null}
    {ready ? <>
      <Activity/>
      <button type="button" className="quiet mcp-sub mcp-how-head" aria-expanded={showGuide}
        onClick={() => setGuide(!showGuide)}>连接方式<Chevron open={showGuide}/></button>
      <Collapse open={showGuide} className="mcp-guide">
        <Seg className="mcp-how" ariaLabel="客户端" value={how} onValue={setHow}
          options={[{value: 'claude', label: 'Claude Code'}, {value: 'other', label: '其他客户端'}]}/>
        <div className="mcp-code"><code>{copyText}</code>
          <CopyButton text={copyText} label={how === 'claude' ? '复制连接命令' : '复制 MCP 地址'}/></div>
        <p className="mcp-hint">客户端第一次连接会打开 Obi 的审批页，你选好权限后才生效。</p>
      </Collapse>

      <h4 className="mcp-sub" aria-live="polite">{list.length ? `已连接 · ${list.length - idle}` : '还没有连接'}</h4>
      <Collapse open={revealing}>
        {issued ? <McpTokenReveal name={issued.name} token={issued.token} url={url} onDone={() => {
          setRevealing(false); window.setTimeout(() => setIssued(null), 400); // 收起后再清掉令牌
        }}/> : null}
      </Collapse>
      <McpConnectionList list={list} busy={busy} catalog={ready} actions={actions}
        revokeMany={keys => tokenOp('revoke', {connections: keys}, `已撤销 ${keys.length} 个连接`)}/>

      <Collapse open={adding} className="mcp-adding">
        <McpIssueForm key={formKey} busy={busy} catalog={ready} onCancel={() => setAdding(false)} onSubmit={(name, scopes) =>
          void tokenOp('issue', {name, scopes}, `已签发「${name}」`).then(a => { if (a) { a(); setAdding(false); } })}/>
      </Collapse>
      <div className="mcp-foot">
        {adding ? <span/> : <button type="button" className="quiet mcp-add" disabled={busy || revealing}
          onClick={() => { setFormKey(formKey + 1); setAdding(true); }}>+ 签发手工令牌</button>}
        <a href={GUIDE} target="_blank" rel="noopener noreferrer">接入说明 ↗</a>
      </div>
    </> : null}
  </SettingsRow>;
}
