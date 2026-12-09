// 安卓应用的自动更新状态（只在安卓壳里显示）：更新由原生 Updater 在后台完成，这里只展示进度、手动检查，
// 以及在 Android 12+ 引导用户一次性允许「安装未知应用」，之后更新无需确认。
import {useEffect, useState} from 'react';
import {SettingsRow, SI} from '../SettingsList';

type Native = {updateStatus(): string; checkUpdate(): void; openInstallSettings(): void; installUpdate?(): void};
type Status = {state: string; version: string; latest: string; ready: string; error: string;
  checkedAt: number; silent: boolean; silentSupported: boolean; installable?: boolean; shell?: string};

function native(): Native | null {
  const bridge = (window as unknown as {ObiAndroid?: Partial<Native>}).ObiAndroid;
  return bridge && typeof bridge.updateStatus === 'function' ? bridge as Native : null;
}

function read(bridge: Native): Status | null {
  try { return JSON.parse(bridge.updateStatus()) as Status; } catch { return null; }
}

const tag = (v: string) => v.replace(/^v/, '');
const clock = (ms: number) => new Date(ms).toLocaleTimeString('zh-CN', {hour: '2-digit', minute: '2-digit'});

export function describeUpdate(s: Status): string {
  switch (s.state) {
    case 'checking': return '正在检查新版本…';
    case 'downloading': return '正在下载新版本…';
    case 'ready': return `新版本 ${tag(s.ready)} 已下载，点「安装」更新`;
    case 'installing': return '正在安装新版本…';
    case 'confirming': return '请在系统页面确认安装';
    case 'current': return `已是最新${s.checkedAt ? `（${clock(s.checkedAt)} 检查）` : ''}`;
    case 'error': return `暂未更新：${s.error || '检查失败'}`;
    default: return '尚未检查';
  }
}

const BUSY = new Set(['checking', 'downloading', 'installing']);

export function AppUpdateSection() {
  const bridge = native();
  const [status, setStatus] = useState<Status | null>(() => bridge && read(bridge));
  useEffect(() => {
    if (!bridge) return;
    const timer = window.setInterval(() => setStatus(read(bridge)), 1500);
    return () => window.clearInterval(timer);
  }, [bridge]);
  if (!bridge || !status) return null;
  const busy = BUSY.has(status.state);
  const pill = status.state === 'ready' ? {text: '可更新', tone: 'warn' as const} : status.state === 'error' ? {text: '未更新', tone: 'off' as const} : undefined;
  return <SettingsRow icon={SI.update} tone="gray" title="应用更新" sub={describeUpdate(status)} pill={pill}>
    <p role="status">当前版本 {status.version}{status.shell && status.shell !== tag(status.version) ? `（安装包 ${status.shell}）` : ''} · {describeUpdate(status)}</p>
    <p className="small-note">
      每 30 分钟检查一次，发现新版本自动下载；下载好后出现「安装」按钮，点了才安装，数据保留。
    </p>
    <div className="inline-actions">
      <button type="button" className="link-button" disabled={busy} aria-busy={busy}
              onClick={() => { bridge.checkUpdate(); setStatus({...status, state: 'checking'}); }}>检查更新</button>
      {status.state === 'ready' && status.installable && bridge.installUpdate
        ? <button type="button" className="link-button" onClick={() => bridge.installUpdate?.()}>安装 {tag(status.ready)}</button>
        : null}
      {status.silentSupported && !status.silent
        ? <button type="button" className="link-button" onClick={() => bridge.openInstallSettings()}>允许安装更新</button>
        : null}
    </div>
  </SettingsRow>;
}
