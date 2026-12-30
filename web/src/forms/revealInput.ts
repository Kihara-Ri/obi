// 在同一次点击中展开并聚焦，保留触屏浏览器唤起键盘的机会。
import {flushSync} from 'react-dom';
import {focusInPlace} from '../components/ui/KeyboardFocus/useInPlaceFields';

export function revealInput(root: ParentNode, selector: string, show: () => void) {
  flushSync(show);
  const input = root.querySelector<HTMLInputElement>(selector);
  if (input && !input.disabled && !input.closest('[inert]')) focusInPlace(input);
}
