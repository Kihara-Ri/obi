// 设置页：分段标签页（功能 / 数据 / 高级 / 账户），一次只看一类。各页用 SettingsList 的分组列表：一行一件事，详细说明点开才看。
import {useSessionState} from '../core/useSessionState';
import {useApp} from '../state/AppContext';
import {PageHead} from '../components/PageHead';
import {ModuleChooser} from '../components/ModuleChooser';
import {Seg} from '../components/ui/Seg';
import {TabPanel} from '../components/ui/TabPanel';
import {AccountSettings} from './settings/AccountSettings';
import {DataSettings} from './settings/DataSettings';
import {AdvancedSettings} from './settings/AdvancedSettings';

type Tab = 'modules' | 'data' | 'advanced' | 'account';
const TABS = [
  {value: 'modules', label: '功能'},
  {value: 'data', label: '数据'},
  {value: 'advanced', label: '高级'},
  {value: 'account', label: '账户'},
];

export function SettingsPage() {
  const app = useApp();
  const {state} = app;
  // 标签记在会话里：进回收站等子页再返回，仍停在原来的标签（原来是组件内 useState，卸载后回到「功能」）
  const [tab, setTab] = useSessionState<Tab>('settings-tab', 'modules', TABS.map(t => t.value as Tab));
  return (
    <>
      <PageHead title="设置与备份" label="KEEP IT IN ORDER"/>
      <Seg className="settings-tabs" persistKey="settings-tabs" ariaLabel="设置分类" options={TABS} value={tab} onValue={v => setTab(v as Tab)}/>

      <TabPanel value={tab} order={TABS.map(t => t.value)}>
      {tab === 'modules' ? (
        <section className="settings-section">
          {state.modules ? <ModuleChooser/> : <p className="small-note">当前后端仍是旧版本。重启 Obi 服务后，即可选择功能模块；原有账本可以继续使用。</p>}
        </section>
      ) : null}

      {tab === 'data' ? <DataSettings/> : null}

      {tab === 'advanced' ? <AdvancedSettings/> : null}

      {tab === 'account' ? <AccountSettings/> : null}
      </TabPanel>
    </>
  );
}
