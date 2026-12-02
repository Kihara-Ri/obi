// 购买渠道的店名输入框（新店铺 / 新分店共用）。手机上抽屉里的输入框由聚焦输入层接管（useFloatingFields），
// 所以不靠失焦收尾：回车（输入层会转发）或原生 change（桌面失焦、输入层点「完成」时补发）才算提交。
// 聚焦由调用方在点按手势里 flushSync 打开后直接调 ref.focus()，iOS 才会弹出键盘。
import {useEffect, useRef} from 'react';
import type {Ref} from 'react';
import {isPlainEnter} from '../core/ime';

export function ShopNameInput({inputRef, value, label, placeholder, className, onDraft, onCommit}: {
  inputRef: Ref<HTMLInputElement>;
  value: string;
  label: string;
  placeholder: string;
  className?: string;
  onDraft: (v: string) => void;
  onCommit: () => void;
}) {
  const own = useRef<HTMLInputElement | null>(null);
  const commit = useRef(onCommit);
  commit.current = onCommit;
  useEffect(() => {
    const el = own.current;
    if (!el) return;
    const done = () => commit.current();
    el.addEventListener('change', done);
    return () => el.removeEventListener('change', done);
  }, []);
  const setRef = (el: HTMLInputElement | null) => {
    own.current = el;
    if (typeof inputRef === 'function') inputRef(el);
    else if (inputRef) (inputRef as {current: HTMLInputElement | null}).current = el;
  };
  return <input ref={setRef} className={className} value={value} autoComplete="off" enterKeyHint="done" placeholder={placeholder}
    aria-label={label} onChange={e => onDraft(e.target.value)}
    onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); onCommit(); } }}/>;
}
