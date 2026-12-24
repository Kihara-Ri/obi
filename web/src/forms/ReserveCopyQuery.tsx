// 预定条目表单里的检索词整行复制（「艺人 专辑名 CD」）：左边是要复制的字，右边一颗黄色圆钮（只有图标）。
// 复制成功时整块像被点亮（2026-12-08 用户）：边框转黄并发光、一道光从左扫到右，黄圆钮退去、只留一个绿色对勾，像笔一样一笔画出来，1.6 秒后熄灭。
// 整行都是按钮；视觉上没有「已复制」字样，读屏通过 role=status 播报。样式见同目录 ReserveCopyQuery.css。
import {useEffect, useRef, useState} from 'react';
import {CopyIco} from '../components/icons';
import {copyText} from '../core/clipboard';
import {useFeedback} from '../state/AppContext';
import './ReserveCopyQuery.css';

/** 对勾用一条折线、pathLength=1，CSS 用描边偏移从起笔画到收笔（和 icons 里的 CheckIco 同形） */
const DrawnCheck = <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round"
  strokeLinejoin="round" aria-hidden="true" focusable="false"><path className="reserve-copy-stroke" pathLength={1} d="M5 12.5 10 17.5 19 7"/></svg>;

export function ReserveCopyQuery({text}: {text: string}) {
  const app = useFeedback();
  const [done, setDone] = useState(0);   // 每次复制 +1，用作 key 让动画重播；0 = 未复制 / 已熄灭
  const timer = useRef(0);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const copy = async () => {
    if (!await copyText(text)) { app.toast('复制失败，请长按文字手动复制', 'warn'); return; }
    setDone(n => n + 1);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setDone(0), 1600);
  };
  const on = done > 0;
  return <button type="button" className={`reserve-copy-query${on ? ' is-done' : ''}`} onClick={() => void copy()}
                 aria-label={`复制检索词：${text}`}>
    {on ? <span className="reserve-copy-sweep" key={done} aria-hidden="true"/> : null}
    <span className="reserve-copy-text">{text}</span>
    <span className="reserve-copy-act" aria-hidden="true">
      <span className="reserve-copy-ico" key={on ? `on${done}` : 'off'}>{on ? DrawnCheck : CopyIco}</span>
    </span>
    <span className="reserve-copy-status" role="status">{on ? '已复制' : ''}</span>
  </button>;
}
