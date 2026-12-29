// 页头（标题 / 描述 / 动作区）与侧栏账本。
import type {ReactNode} from 'react';
import {useLedger} from '../state/AppContext';
import {sum, yuan} from '../core/format';
import {ThemeToggle} from './ThemeToggle';
import {useShownRoute} from '../hooks/useHashRoute';
import {BACK_TARGET} from '../core/page-back';
import {isSettled} from '../core/sale-progress';

const BackIco = (
  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
    <polyline points="15 5 8 12 15 19"/>
  </svg>
);

export function PageHead({title, desc, actions, label, lead}: {
  title: ReactNode; desc?: ReactNode; actions?: ReactNode; label?: string;
  /** 手机顶栏左侧的操作（没有返回钮的页面才用，例如库存页的「选择」） */
  lead?: ReactNode;
}) {
  const back = BACK_TARGET[useShownRoute()];
  return (
    <header className="page-head">
      <div>
        {/* 手机顶栏的返回：只在「更多」的子页出现，按样稿是「‹ 上一级名」的文字钮；桌面有侧栏不显示 */}
        {back ? <a className="head-back" href={back.href} aria-label={`返回${back.label}`}>{BackIco}<span aria-hidden="true">{back.label}</span></a> : null}
        {!back && lead ? <span className="head-lead">{lead}</span> : null}
        {label ? <div className="eyebrow">{label}</div> : null}
        <h1>{title}</h1>
        {desc ? <p>{desc}</p> : null}
      </div>
      {/* 外观切换常驻右上角（手机端隐藏，改在「更多」页） */}
      <div className="head-actions">
        {actions}
        <ThemeToggle/>
      </div>
    </header>
  );
}

// 侧栏账本：口径与统计页一致（已实现利润只计成本已知的已完成交易）
export function Ledger() {
  const {state, modules} = useLedger();
  const inv = state.records.filter(r => ['overseas', 'transit', 'domestic'].includes(r.status));
  const known = inv.filter(r => r.cost !== null);
  const ks = state.sales.filter(isSettled).flatMap(s => s.items).filter(i => i.profit !== null);
  const profit = sum(ks, 'profit');
  const sold = sum(state.sales.filter(isSettled).flatMap(s => s.items), 'net');
  const unknownCount = inv.length - known.length;
  return (
    <div className="side-ledger" aria-label="账本概览">
      <div className="sl-title">{modules.acquisition || modules.trading ? '账本' : '收藏'}</div>
      <div className="sl-row"><span>在库</span><b>{inv.length} 张</b></div>
      {modules.acquisition ? <div className="sl-row">
        <span>投入成本</span>
        <b>
          {known.length ? yuan(sum(known, 'cost')) : '—'}
          {unknownCount ? <i className="hint">{unknownCount} 张成本待补</i> : null}
        </b>
      </div> : null}
      {modules.trading ? <div className="sl-row">
        <span>售出到手</span>
        <b>{yuan(sold)}</b>
      </div> : null}
      {modules.trading && modules.acquisition ? <div className="sl-row">
        <span>已实现利润</span>
        <b className={profit < 0 ? 'negative' : 'positive'}>{yuan(profit)}</b>
      </div> : null}
    </div>
  );
}
