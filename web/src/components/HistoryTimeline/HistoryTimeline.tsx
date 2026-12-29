// 流转记录的时间线：一组一张卡片（入手、第 N 次售出），新的在上；数据来自 core/copy-history。
// 关键 props：groups（按发生先后）、showUndone（展开已撤销的步骤）、onOpen（点开对应的包裹或交易）。
// 只负责展示，不要在这里推算步骤。实心点是现在这一步，虚线点是接下来的，删除线是已撤销的。
import {currentStep} from '../../core/copy-history';
import type {HistoryGroup, HistoryStep, StepKind} from '../../core/copy-history';
import {dayText} from '../../core/format';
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

function Step({s, now, onOpen}: {s: HistoryStep; now: boolean; onOpen: Open}) {
  const link = !s.undone && !!(s.shipmentId || s.saleId);
  const body = <>
    <span className="history-dot" aria-hidden="true">{ICONS[s.kind]}</span>
    <span className="history-main">
      <b>{s.title}{s.undone ? <em>已撤销</em> : null}</b>
      {/* 每项内部不断开，只在两项之间换行 */}
      {s.details.length ? <small>{s.details.map((x, i) => <span key={i}>{i ? ' · ' : ''}<span className="nowrap">{x}</span></span>)}</small> : null}
    </span>
    <span className="history-date">{s.date ? dayText(s.date) : s.next ? '' : '日期待补'}{link ? <Chevron dir="right"/> : null}</span>
  </>;
  const cls = `history-step${now ? ' is-now' : ''}${s.next ? ' is-next' : ''}${s.undone ? ' is-undone' : ''}`;
  const current = now ? 'step' as const : undefined;
  return link ? <button type="button" className={cls} aria-current={current} onClick={() => onOpen(s)}>{body}</button>
    : <div className={cls} aria-current={current}>{body}</div>;
}

function Group({g, now, showUndone, onOpen}: {g: HistoryGroup; now?: HistoryStep; showUndone: boolean; onOpen: Open}) {
  const ref = useAmountTransition<HTMLElement>([g.note, ...g.steps.filter(s => !s.undone).map(s => s.title + s.date + s.details.join())].join('|'));
  return <section className="history-group" ref={ref}>
    <header><h3>{g.title}</h3><span>{g.note}</span></header>
    <ol>{[...g.steps].reverse().map(s => {
      const step = <Step s={s} now={s === now} onOpen={onOpen}/>;
      return <li key={`${s.kind}${s.title}${s.date}${s.undone ?? ''}${g.steps.indexOf(s)}`}>
        {s.undone ? <Collapse open={showUndone}>{step}</Collapse> : step}</li>;
    })}</ol>
  </section>;
}

export function HistoryTimeline({groups, showUndone, onOpen}: {groups: HistoryGroup[]; showUndone: boolean; onOpen: Open}) {
  const now = currentStep(groups);
  return <>{[...groups].reverse().map(g => <Group key={g.key} g={g} now={now} showUndone={showUndone} onOpen={onOpen}/>)}</>;
}
