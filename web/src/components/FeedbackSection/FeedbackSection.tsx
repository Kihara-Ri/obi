// 反馈问题：打开 GitHub 的新建 issue 页，只预填版本与运行环境（不带任何账本数据），用户在 GitHub 上核对后再提交。
import {isLocalSite} from '../../core/backend';
import {useLedger} from '../../state/AppContext';
import {SettingsRow, SI} from '../SettingsList';

export const ISSUES_URL = 'https://github.com/Kihara-Ri/obi/issues';

export function runtimeLabel(): string {
  if ('ObiAndroid' in window) return '安卓应用';
  return isLocalSite() ? '本机模式（浏览器）' : '服务器';
}

export function issueUrl(version: string): string {
  const body = [
    '## 发生了什么', '', '', '## 期望的结果', '', '', '## 复现步骤', '1. ', '',
    '## 环境', `- 版本：${version}`, `- 运行方式：${runtimeLabel()}`, `- 浏览器：${navigator.userAgent}`,
  ].join('\n');
  return `${ISSUES_URL}/new?body=${encodeURIComponent(body)}`;
}

export function FeedbackSection() {
  const {state} = useLedger();
  return <>
    <SettingsRow icon={SI.bubble} tone="gray" title="反馈问题" sub="在 GitHub 提交 · 只预填版本与运行环境" external
      href={issueUrl(state.service?.version || 'dev')}/>
    <SettingsRow icon={SI.list} tone="gray" title="已有问题" external href={ISSUES_URL}/>
  </>;
}
