// 操作记录的来源：外部 Agent 经 MCP 写入时，服务端在 audit 数据里记下 via（如「MCP · 上架Agent」）。
// 网页端操作没有 via，返回 null。数据不是 JSON 对象时也返回 null，不影响列表显示。
export function auditVia(data: string | undefined): string | null {
  if (!data || !data.includes('"via"')) return null;
  try {
    const parsed: unknown = JSON.parse(data);
    const via = parsed && typeof parsed === 'object' ? (parsed as {via?: unknown}).via : null;
    return typeof via === 'string' && via ? via : null;
  } catch {
    return null;
  }
}
