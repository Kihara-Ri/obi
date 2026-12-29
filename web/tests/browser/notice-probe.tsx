// 单独挂载真实 Toast，在合成专辑详情页验收导航按钮、封面及安全区，不读取账本。
import {createRoot} from 'react-dom/client';
import {Toast} from '../../src/components/ui/Toast/Toast';
import '../../src/styles/tokens.css';
import '../../src/styles/base.css';

const params = new URLSearchParams(document.body.dataset.notice);
const text = params.get('text') || '编辑专辑 · Sample Album';
const action = params.has('undo') ? {label: '撤销', run: () => document.body.setAttribute('data-undone', 'true')} : undefined;
const root = createRoot(document.body.appendChild(document.createElement('div')));
root.render(<Toast kind={params.has('warn') ? 'warn' : 'ok'} text={text}
  action={action} onDone={() => root.unmount()}/>);
