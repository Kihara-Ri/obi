// 设置 · 账户：登录与安全（动态码状态、退出登录）与安装到主屏幕，同一套分组列表。
import {api} from '../../core/api';
import {clearCoverCache} from '../../core/cover-cache';
import {useLedger} from '../../state/AppContext';
import {SettingsGroup, SettingsRow, SI} from '../../components/SettingsList';

// 已从主屏幕启动（PWA）或本身就是安卓应用时不再提示安装
const installed = () => 'ObiAndroid' in window || window.matchMedia('(display-mode: standalone)').matches
  || (navigator as Navigator & {standalone?: boolean}).standalone === true;

export function AccountSettings() {
  const app = useLedger();
  const loginOn = !!app.state.service?.login;

  const logout = async () => {
    await api('logout', {});
    await clearCoverCache();
    location.replace('/login');
  };

  return <>
    <SettingsGroup label="登录与安全">
      {loginOn ? <>
        <SettingsRow icon={SI.shield} tone="green" title="动态码登录" sub="Google Authenticator" pill={{text: '已启用', tone: 'on'}}/>
        <SettingsRow icon={SI.exit} danger title="退出登录" sub="同时清除本机缓存的封面" onClick={() => void logout()}/>
      </> : <SettingsRow icon={SI.shield} title="本机模式" sub="数据只在这台设备上，未启用登录" pill={{text: '未启用', tone: 'off'}}/>}
    </SettingsGroup>

    {installed() ? null : <SettingsGroup label="安装">
      <SettingsRow icon={SI.phone} tone="yellow" title="添加到主屏幕" sub="之后像普通应用一样打开">
        <p>在手机浏览器的分享或菜单里选择「添加到主屏幕」。iPhone 用 Safari 底部的分享按钮，安卓用浏览器右上角菜单。</p>
      </SettingsRow>
    </SettingsGroup>}
  </>;
}
