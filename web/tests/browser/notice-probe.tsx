// 单独挂载真实 Toast，以独立页面复现主屏幕 App 的安全区，不需要写入账本。
import {createRoot} from 'react-dom/client';
import {Toast} from '../../src/components/ui/Toast/Toast';
import '../../src/styles/tokens.css';

const root = createRoot(document.body.appendChild(document.createElement('div')));
root.render(<Toast kind="ok" text="编辑专辑 · Sample Album"
  action={{label: '撤销', run: () => document.body.setAttribute('data-undone', 'true')}}
  onDone={() => root.unmount()}/>);
