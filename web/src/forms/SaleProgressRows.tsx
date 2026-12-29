// 发货与定金的共用输入行：记录售出（SaleForm）与「定金与发货」（SaleProgressForm）共用。
// 选「还没发货」才出现尾款、归属客户；委托交付（fixed）的定金和客户以委托为准，这里不再填。
import {Collapse} from '../components/ui/Collapse';
import {Seg} from '../components/ui/Seg';
import {today} from '../core/format';
import type {ReservePerson} from '../core/reservations';
import {DateChipsRow, MoneyRow} from './fields';

export interface SaleProgressValue {
  awaitingShip: boolean; shippedDate: string; deposit: string; due: string; balancePaid: string; buyer: string;
}

export const emptyProgress = (): SaleProgressValue =>
  ({awaitingShip: false, shippedDate: '', deposit: '', due: '', balancePaid: '', buyer: ''});

/** 新记录售出时要带的字段；选「已发货」就把售出日记为发货日，流转记录里才有这一步 */
export function newSaleProgress(v: SaleProgressValue, shipWith: string[], fixed: boolean, cny: boolean, day: string) {
  const {awaitingShip, deposit, due, buyer} = v;
  const held = !fixed && cny && Number(deposit || 0) > 0;
  return {
    ...(awaitingShip ? {awaitingShip} : shipWith.length ? {shipWith} : {awaitingShip, shippedDate: day}),
    ...(held ? {deposit, ...(awaitingShip && due ? {due} : {})} : {}),
    ...(awaitingShip && !fixed && buyer ? {buyer} : {}),
  };
}

/** 约定日期：空着就是没约定，可清空 */
export function DueRow({value, onValue}: {value: string; onValue: (v: string) => void}) {
  return <div className="row">
    <label htmlFor="f-sale-due">尾款日</label>
    <div className="row-value sale-due">
      <input id="f-sale-due" name="due" type="date" value={value} onChange={e => onValue(e.target.value)}/>
    </div>
  </div>;
}

export function SaleProgressRows({value: v, onValue, day, people, fixed = false, cny = true, showShipped = false}: {
  value: SaleProgressValue; onValue: (patch: Partial<SaleProgressValue>) => void;
  /** 金额换算用的日期 */ day: string;
  people: ReservePerson[]; fixed?: boolean;
  /** 日元单不记定金 */ cny?: boolean;
  /** 已有的单改成「已发货」时要填日期；新记录时就是售出日期 */ showShipped?: boolean;
}) {
  const hasDeposit = cny && Number(v.deposit || 0) > 0;
  return <>
    <div className="row">
      <label>发货</label>
      <div className="row-value">
        <Seg ariaLabel="发货状态" value={v.awaitingShip ? 'wait' : 'sent'}
             onValue={x => onValue({awaitingShip: x === 'wait', ...(x === 'sent' && !v.shippedDate ? {shippedDate: today()} : {})})}
             options={[{value: 'sent', label: '已发货'}, {value: 'wait', label: '还没发货'}]}/>
      </div>
    </div>
    {showShipped ? <Collapse className="row-collapse" open={!v.awaitingShip}>
      <DateChipsRow label="发货日期" value={v.shippedDate} onChange={d => onValue({shippedDate: d})}/>
    </Collapse> : null}
    {fixed ? null : <>
      <Collapse className="row-collapse" open={cny && (v.awaitingShip || hasDeposit)}>
        <MoneyRow label="已收定金" exchange="CNY" day={day} id="f-sale-deposit" name="deposit" min="0" step="0.01"
                  inputMode="decimal" placeholder="没有就留空" value={v.deposit} zeroOnEmpty={false}
                  onValue={x => onValue({deposit: x})}/>
      </Collapse>
      <Collapse className="row-collapse" open={v.awaitingShip && hasDeposit && !v.balancePaid}>
        <DueRow value={v.due} onValue={x => onValue({due: x})}/>
      </Collapse>
      {people.length ? <Collapse className="row-collapse" open={v.awaitingShip}>
        <div className="row">
          <label>一起发给</label>
          <div className="row-value chips" role="group" aria-label="一起发给哪位客户">
            {people.map(p => <button type="button" key={p.id} className={`chip${v.buyer === p.id ? ' on' : ''}`}
              aria-pressed={v.buyer === p.id} onClick={() => onValue({buyer: v.buyer === p.id ? '' : p.id})}>{p.name}</button>)}
          </div>
        </div>
      </Collapse> : null}
    </>}
  </>;
}
