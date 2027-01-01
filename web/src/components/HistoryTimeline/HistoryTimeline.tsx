// 流转记录的时间线：一组一张卡片（入手、第 N 次售出），新的在上；数据来自 core/copy-history。
// 关键 props：groups（按发生先后）、showUndone（展开已撤销的步骤）、onOpen（点开对应的包裹或交易）。
// 只负责展示，不要在这里推算步骤。实心点是现在这一步，虚线点是接下来的，删除线是已撤销的。
import {useEffect, useState} from 'react';
import type {AlbumRecord} from '../../types';
import {currentStep, historyIntervals, holdingDuration} from '../../core/copy-history';
import type {HistoryInterval, HistoryGroup, HistoryStep, StepKind} from '../../core/copy-history';
import {dayText, today} from '../../core/format';
import {useAmountTransition} from '../../hooks/useAmountTransition';
import {BoxIco, CheckIco, RefundIco, TrashIco, UndoIco} from '../icons';
import {ModuleIcon} from '../moduleIcons';
import {Collapse} from '../ui/Collapse';
import {Chevron} from '../ui/Chevron';
import './HistoryTimeline.css';

const ICONS: Record<StepKind, React.ReactNode> = {
  buy: <ModuleIcon name="receipt"/>, send: <ModuleIcon name="plane"/>, arrive: BoxIco, move: BoxIco, trash: TrashIco,
  sold: <ModuleIcon name="tag"/>, ship: <ModuleIcon name="truck"/>, received: CheckIco, back: RefundIco, refund: UndoIco, wait: CheckIco,
};

type Open = (step: HistoryStep) => void;

function Step({s, day, gap, now, onOpen}: {s: HistoryStep; day: string; gap?: HistoryInterval; now: boolean; onOpen: Open}) {
  const link = !s.undone && !!(s.shipmentId || s.saleId);
  const body = <>
    <span className="history-dot" aria-hidden="true">{ICONS[s.kind]}</span>
    <span className="history-main">
      <b>{s.title}{s.undone ? <em>已撤销</em> : null}</b>
    </span>
    <span className="history-date">{s.next ? (gap?.label ?? '') : s.date ? dayText(s.date, day) : '日期待补'}{link ? <Chevron dir="right"/> : null}</span>
    {!gap?.transit && s.details.length ? <small className="history-details">
      {s.details.map((x, i) => <span key={i}>{x}</span>)}
    </small> : null}
    {gap && s.next ? <span className="history-wait" aria-hidden="true">
      <svg width="4" height={gap.length}><line x1="2" x2="2" y2="100%" strokeWidth="4" strokeDasharray="5 3"/></svg>
    </span> : gap ? <span className="history-interval">
      <svg width="4" height={gap.length} aria-hidden="true"><rect width="4" height="100%" rx="2"/></svg>
      {gap.label}
    </span> : null}
  </>;
  const cls = `history-step${gap ? ' has-interval' : ''}${now ? ' is-now' : ''}${s.next ? ' is-next' : ''}${s.undone ? ' is-undone' : ''}`;
  const current = now ? 'step' as const : undefined;
  return link ? <button type="button" className={cls} aria-current={current} onClick={() => onOpen(s)}>{body}</button>
    : <div className={cls} aria-current={current}>{body}</div>;
}

function Group({g, day, gaps, now, showUndone, onOpen}: {g: HistoryGroup; day: string; gaps: Map<HistoryStep, HistoryInterval>; now?: HistoryStep; showUndone: boolean; onOpen: Open}) {
  const ref = useAmountTransition<HTMLElement>([g.note, ...g.steps.filter(s => !s.undone).map(s => s.title + s.date + s.details.join() + (s.waitingSince ?? ''))].join('|'));
  return <section className="history-group" ref={ref}>
    <header><h3>{g.title}</h3><span>{g.note}</span></header>
    <ol>{[...g.steps].reverse().map(s => {
      const step = <Step s={s} day={day} gap={gaps.get(s)} now={s === now} onOpen={onOpen}/>;
      return <li key={`${s.kind}${s.title}${s.date}${s.undone ?? ''}${g.steps.indexOf(s)}`}>
        {s.undone ? <Collapse open={showUndone}>{step}</Collapse> : step}</li>;
    })}</ol>
  </section>;
}

export function HistoryTimeline({groups, purchase, showUndone, onOpen}: {groups: HistoryGroup[]; purchase?: AlbumRecord; showUndone: boolean; onOpen: Open}) {
  const [day, setDay] = useState(today);
  useEffect(() => {
    let timer: number;
    function refresh() {
      window.clearTimeout(timer);
      setDay(today());
      const midnight = new Date().setHours(24, 0, 0, 0);
      timer = window.setTimeout(refresh, Math.max(1, midnight - Date.now()));
    }
    refresh();
    document.addEventListener('visibilitychange', refresh);
    window.addEventListener('pageshow', refresh);
    return () => {
      window.clearTimeout(timer);
      document.removeEventListener('visibilitychange', refresh);
      window.removeEventListener('pageshow', refresh);
    };
  }, []);
  const now = currentStep(groups), gaps = historyIntervals(groups, day);
  const total = purchase && holdingDuration(purchase, groups, day);
  const ref = useAmountTransition<HTMLDivElement>(JSON.stringify(total) ?? '');
  return <>
    <Collapse open={!!total} className="history-total-wrap">
      <div ref={ref} className="history-total">
        {total && <>
          <div>
            <b>{total.sale ? '买入到售出' : '已持有'}</b>
            <small>{dayText(total.purchase, day)} → {total.sale ? dayText(total.sale, day) : '今天'}</small>
          </div>
          <strong key={total.days}>{total.days} <span>天</span></strong>
        </>}
      </div>
    </Collapse>
    {[...groups].reverse().map(g => <Group key={g.key} g={g} day={day} gaps={gaps} now={now} showUndone={showUndone} onOpen={onOpen}/>)}</>;
}
