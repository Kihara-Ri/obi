// 抽屉里的大封面：打开时从页面上的来源封面飞进来，整个抽屉关闭时飞回去（core/cover-fly）。
// 专辑详情（key = 副本 id）与委托 / 想要条目表单（key = item:条目 id）共用。只在首次挂载时飞入；
// 抽屉发出 drawer-closing 时，若这一页是当前顶层（可见）才飞回。
import {useEffect, useLayoutEffect, type RefObject} from 'react';
import {flyIn, flyOut} from '../core/cover-fly';

export function useCoverFly(key: string, ref: RefObject<HTMLElement | null>) {
  useLayoutEffect(() => { if (ref.current) flyIn(key, ref.current); }, [key]);
  useEffect(() => {
    const onClosing = () => { if (ref.current) flyOut(key, ref.current); };
    window.addEventListener('drawer-closing', onClosing);
    return () => window.removeEventListener('drawer-closing', onClosing);
  }, [key]);
}
