// 入口：按层顺序加载样式（tokens → base → 布局 → 组件 → 各页面模块），挂载应用。
import './styles/tokens.css';
import './styles/base.css';
import './components/ui';   // 单元组件各自带样式，须先于页面样式加载
import './styles/layout.css';
import './styles/pagetransition.css';
import './styles/components.css';
import './styles/album-summary.css';
import './styles/shelf.css';
import './styles/shelf-results.css';
import './styles/sales.css';
import './styles/shipments.css';
import './styles/settings.css';
import './styles/more.css';
import './components/ui/Drawer.css';
import './forms/fields.css';
import './forms/DetailDrawer.css';
import './styles/photos.css';
import './styles/tracklist.css';
import './styles/artists.css';
import './styles/artist-entry.css';
import './styles/gallery.css';
import './styles/gallery-roaming.css';
import './styles/gallery-picker.css';
import './styles/gallery-stage.css';
import './styles/gallery-orbit.css';
import './styles/gallery-fan.css';
import './styles/gallery-continuous.css';
import './styles/gallery-film-navigator.css';
import './styles/gallery-groups.css';
import './styles/gallery-focus.css';
import './styles/album-flip-card.css';
import './styles/album-back-cover.css';
import './styles/album-obi.css';
import './styles/gallery-focus-caption.css';
import './styles/gallery-case.css';
import './styles/album-model.css';
import './styles/digital-twins.css';
import './styles/gallery-viewport.css';
import {StrictMode} from 'react';
import {createRoot} from 'react-dom/client';
import App from './App';
import {ensureBackend} from './core/backend';
import {installImageReveal} from './core/image-reveal';

installImageReveal();   // 全站图片读完时统一「模糊到清晰」显现

// 静态站点要先启动本机引擎；服务器部署 ensureBackend 立即返回，渲染时机不变
ensureBackend().then(() => {
  createRoot(document.getElementById('root')!).render(
    <StrictMode>
      <App/>
    </StrictMode>,
  );
}).catch(() => { /* 原因已显示在启动页 */ });

// iOS Safari 无视 viewport 的 user-scalable=no，双指缩放只能靠拦 gesturestart（WebKit 私有事件）；
// 缩放会让布局错位、fixed 抽屉抽搐。灯箱的捏合缩放走 pointer 事件，不受影响
document.addEventListener('gesturestart', e => e.preventDefault());
