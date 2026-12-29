// 设置 · 高级：三组列表。资料来源（查条码 / 唱片编号时会问到的资料库，各自状态一眼可见）、
// 扩展（Album Engine、MCP，点开在原地展开详细操作）、关于（版本、汇率缓存、应用更新、反馈）。
import {useRef} from 'react';
import {useApp} from '../../state/AppContext';
import {SettingsGroup, SettingsRow, SI} from '../../components/SettingsList';
import {DiscogsSettings} from '../../components/DiscogsSettings/DiscogsSettings';
import {AlbumEngineSettings} from '../../components/AlbumEngineSettings';
import {McpSettings} from '../../components/McpSettings';
import {AppUpdateSection} from '../../components/AppUpdateSection';
import {FeedbackSection} from '../../components/FeedbackSection';
import {dayText} from '../../core/format';

const ON = {text: '开启', tone: 'on'} as const;

export function AdvancedSettings() {
  const app = useApp(), {state} = app;
  // 临时（2026-12-02）：连点 5 下「版本」切换转屏日志，主屏幕应用里无法用 ?rotlog=1 开启（见 hooks/rotationLog.ts）
  const taps = useRef({n: 0, at: 0});
  const tapVersion = () => {
    const t = taps.current, now = Date.now();
    t.n = now - t.at < 1500 ? t.n + 1 : 1; t.at = now;
    if (t.n >= 5) { t.n = 0; app.toast(app.toggleRotLog() ? '转屏日志已开启' : '转屏日志已关闭'); }
  };
  const rate = state.rateService;
  return <>
    <SettingsGroup label="资料来源" note="添加专辑时输入条码或唱片编号，会依次查这些资料库；都不需要 AI 模型。">
      <SettingsRow icon={SI.musicbrainz} tone="violet" title="MusicBrainz" sub="条码匹配 · 曲目 · 封面" pill={ON}>
        <p>输入实物条形码，从 MusicBrainz 搜索 CD 发行版本。确认版本后自动填写专辑名、艺人、发行日期、厂牌和曲目，并记住该版本。</p>
        <p>展示封面优先用 iTunes 的干净数字封面，没有准确匹配时用已确认发行版的 Cover Art Archive 正面图。</p>
      </SettingsRow>
      <DiscogsSettings/>
      <SettingsRow icon={SI.note} tone="blue" title="iTunes · Deezer" sub="按条码补数字发行" pill={ON}/>
      <SettingsRow icon={SI.library} tone="gray" title="国会图书馆 NDL" sub="按唱片编号查日本 CD" pill={ON}/>
    </SettingsGroup>

    <SettingsGroup label="扩展">
      <AlbumEngineSettings/>
      <McpSettings/>
    </SettingsGroup>

    <SettingsGroup label="关于">
      <SettingsRow icon={SI.obi} tone="gray" title="版本" value={<span onClick={tapVersion}>{state.service?.version || 'dev'}</span>}/>
      {app.modules.acquisition ? <SettingsRow icon={SI.rate} tone="gray" title="汇率缓存" sub="日元成本按购买当天汇率折算"
        value={rate ? `${rate.days} 天 · ${dayText(rate.latest) || '—'}` : '不可用'}/> : null}
      <AppUpdateSection/>
      <FeedbackSection/>
    </SettingsGroup>
  </>;
}
