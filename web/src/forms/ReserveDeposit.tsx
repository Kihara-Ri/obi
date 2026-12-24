// 委托的逐张定金：行内「¥」输入（留空 = 还没定，价格没定的专辑先空着），以及编辑委托时逐张列出的定金表。
// 交付过的那张定金已抵扣，只读（✓ 已抵扣）。合计 = 逐张定金 + 旧版整次定金（core/reservations 的 orderDeposit 同口径）。
// 标题旁用徽标表示「N 张 · ¥合计 · N 未定」，不写成一句话；读屏读完整说法。
import type {ReserveItem} from '../core/reservations';
import {yuan} from '../core/format';
import {CheckIco} from '../components/icons';
import {AmountInput} from './fields';
import {useLedger} from '../state/AppContext';
import {ReserveArtRow} from './ReserveArtRow';
import {ArtistGroups} from './ReserveGroups';

export function DepositInput({value, onValue, label, locked = false}: {
  value: string; onValue: (v: string) => void; label: string; locked?: boolean;
}) {
  return <div className="reserve-deposit-input">

    <AmountInput exchange="CNY" value={value} onValue={onValue} zeroOnEmpty={false} placeholder="未定" min={0} step="0.01"
                 inputMode="decimal" disabled={locked} aria-label={`${label}的定金（可留空）`}/>
  </div>;
}

/** 标题旁的徽标：张数、已填定金合计、还没定的张数 */
export function DepositBadges({values, extra = 0, count}: {values: string[]; extra?: number; count?: number}) {
  const set = values.filter(v => v.trim() !== '');
  const total = Number(set.reduce((sum, v) => sum + (Number(v) || 0), extra).toFixed(2));
  const unset = values.length - set.length;
  return <span className="reserve-badges">
    {count ? <b className="reserve-badge">{count} 张</b> : null}
    {total || set.length ? <b className="reserve-badge is-money" aria-label={`定金合计 ${yuan(total)}`}>{yuan(total)}</b> : null}
    {unset ? <b className="reserve-badge is-unset" aria-label={`${unset} 张定金未定`}>{unset} 未定</b> : null}
  </span>;
}

/** 编辑委托：逐张定金。values 以条目 id 为键 */
export function OrderDeposits({items, values, onChange, legacy}: {
  items: ReserveItem[]; values: Record<string, string>; onChange: (id: string, v: string) => void; legacy: number;
}) {
  // 交付过而没有逐张定金的（旧版整次定金时代的）不算「未定」，也不再给输入框
  const app = useLedger();
  const val = (i: ReserveItem) => values[i.id] ?? '';
  const counted = items.filter(i => i.status !== 'delivered' || val(i)).map(val);
  return <div className="reserve-deposits">
    <h3 className="section-title form-group-title">每张定金<DepositBadges values={counted} extra={legacy}/></h3>
    <ul className="reserve-picked"><ArtistGroups items={items} row={(i, grouped) => {
      const done = i.status === 'delivered';
      return <ReserveArtRow kind="deposit" key={i.id} item={i} rec={i.recordId ? app.rec(i.recordId) : undefined}>
        <span className="reserve-item-text"><strong>{i.title || i.artist}</strong>
          {done ? <small className="reserve-done">{CheckIco}已交付 · 已抵扣</small>
            : <small>{[i.title && !grouped ? i.artist : '', i.year].filter(Boolean).join(' · ')}</small>}</span>
        {done && !val(i) ? null : <DepositInput value={val(i)} onValue={v => onChange(i.id, v)} label={`《${i.title || i.artist}》`} locked={done}/>}
      </ReserveArtRow>;
    }}/></ul>
  </div>;
}
