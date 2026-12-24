// 已连接客户端的圆形标志：iOS 应用、Claude、ChatGPT 用各自的图标，其他来源显示服务端给的短标记。
// 只认服务端按已验证回调来源得出的 mark，不按自报的名称配图标，免得别的客户端冒用。
import {SI} from '../SettingsList';
import type {Connection} from './scopes';

const LOGOS: Record<string, typeof SI.apple> = {iOS: SI.apple, CL: SI.claude, GPT: SI.openai};

export function McpMark({conn}: {conn: Connection}) {
  return <span className={`mcp-avatar is-${conn.kind}`} aria-hidden="true">
    {(conn.kind === 'oauth' && LOGOS[conn.mark]) || conn.mark}</span>;
}
