// 记录售出的金额行：合单显示成交合计，单张直接填成交价。
// 有按定金成交的专辑时币种固定人民币（定金只记人民币），不给切换。
import type {Currency} from '../types';
import {yuan} from '../core/format';
import {CurrencySeg} from './ExchangeInput';
import {AmountInput, MoneyRow} from './fields';
import {PaidPrice} from './PaidPrice';
import type {Prices} from './SalePrices';

export function SaleAmountRow({ids, prices, paid, due, gross, day, currency, onPrice, onCurrency}: {
  ids: string[]; prices: Prices; /** 价格已定的几张 */ paid: Prices; due?: Prices; gross: string; day: string;
  currency: Currency; onPrice: (id: string, value: string) => void; onCurrency: (c: Currency) => void;
}) {
  const locked = Object.keys(paid).length > 0, id = ids[0], jpy = currency === 'JPY';
  if (ids.length > 1) return <div className="row amount-row">
    <label>成交合计</label>
    <div className="row-value amount">
      <output className="sale-total">{gross === '' ? '—' : locked ? yuan(Number(gross)) : gross}</output>
      {locked ? null : <CurrencySeg value={currency} onValue={onCurrency}/>}
    </div>
  </div>;
  const input = {id: 'f-gross', name: 'gross', required: true, min: '0', step: jpy ? 'any' : '0.01',
    inputMode: jpy ? 'numeric' as const : 'decimal' as const, placeholder: jpy ? '0' : '0.00',
    value: prices[id] ?? '', zeroOnEmpty: false, onValue: (x: string) => onPrice(id, x)};
  if (!locked) return <MoneyRow label="成交价" {...input} currency={currency} onCurrency={onCurrency}/>;
  return <div className="row amount-row">
    <label htmlFor="f-gross">成交价</label>
    <div className="row-value amount">
      <PaidPrice amount={paid[id]} due={due?.[id]} title="成交价"><AmountInput {...input} exchange="CNY" day={day} currencyLabel="成交价币种"/></PaidPrice>
    </div>
  </div>;
}
