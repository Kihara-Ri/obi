// 固定记账币种只做数值换算，币种和输入框由公共金额组件渲染。
import {useLayoutEffect, useRef, useState} from 'react';
import {Seg} from '../components/ui/Seg';
import {useRate} from '../core/use-rate';
import {quoteText} from '../core/rates';
import type {Currency, RateQuote} from '../types';
import './ExchangeInput.css';

const options = [{value: 'JPY', label: '円'}, {value: 'CNY', label: '元'}];
/** compact：只显示当前单位的一颗小按钮，点一下换成另一种（2026-12-26，导出清单里一屏多个金额时不再一排排分段控件）。读屏仍按「币种」朗读。 */
export function CurrencySeg({value, label = '币种', onValue, compact = false}: {
  value: Currency; label?: string; onValue: (unit: Currency) => void; compact?: boolean;
}) {
  if (compact) {
    const other: Currency = value === 'JPY' ? 'CNY' : 'JPY', name = (c: Currency) => c === 'JPY' ? '円' : '元';
    return <button type="button" className="cur-chip" aria-label={`${label}：${name(value)}，点按改用${name(other)}`}
                   onClick={() => onValue(other)}>
      <span key={value} className="cur-chip-unit">{name(value)}</span>
      <svg viewBox="0 0 12 12" aria-hidden="true" focusable="false"><path d="M3.5 4.5 6 2l2.5 2.5M3.5 7.5 6 10l2.5-2.5"/></svg>
    </button>;
  }
  return <Seg className="seg-cur" ariaLabel={label} options={options}
    value={value} onValue={unit => onValue(unit as Currency)}/>;
}

// 用整数分子、分母做一次四舍五入，避免浮点误差。
export function convertInput(text: string, rate: string, target: Currency, whole: boolean) {
  if (!/^\d{1,10}(\.\d{1,2})?$/.test(text) || !/^\d+(\.\d+)?$/.test(rate)) return null;
  const yen = target === 'CNY';
  if (yen && text.includes('.')) return null;
  const [major, minor = ''] = text.split('.');
  const raw = BigInt(major + minor.padEnd(2, '0'));
  const scale = 10n ** BigInt(rate.split('.')[1]?.length ?? 0);
  const quote = BigInt(rate.replace('.', ''));
  if (!quote) return null;
  const numerator = yen ? raw * quote : raw * scale;
  const denominator = yen ? 100n * scale * (whole ? 100n : 1n) : quote;
  const result = (numerator + denominator / 2n) / denominator;
  if (!yen || whole) return String(result);
  return String(result / 100n) + '.' + String(result % 100n).padStart(2, '0');
}


// 只在换币期间保留输入原文。报价按日期匹配，异步结果不能覆盖外部重置。
export function useExchange(value: string, apply: (amount: string) => void, target?: Currency,
                            day = '', integer = false, frozen?: RateQuote, max?: string | number) {
  const [draft, setDraft] = useState<{raw: string; target: Currency}>();
  const previous = useRef(value);
  const input = useRef<HTMLInputElement>(null);
  const foreign = !!target && draft?.target === target;
  const raw = foreign ? draft.raw : value;
  const source: Currency | undefined = !foreign ? target : target === 'JPY' ? 'CNY' : 'JPY';
  const needs = foreign && raw !== '' && !/^0+(?:\.0+)?$/.test(raw);
  const live = useRate(day, needs && !frozen?.rate);
  const quote = frozen?.rate ? frozen : live.quote;
  const booked = !needs ? raw : !target || !quote?.rate ? null : convertInput(raw, quote.rate, target, integer);
  const message = booked === null ? quote?.rate ? '请检查金额精度' : quoteText(quote)
    : foreign && max != null && Number(booked) > Number(max) ? `折合金额不能超过 ${max} 元` : '';
  useLayoutEffect(() => {
    input.current?.setCustomValidity(message);
    if (previous.current !== value || draft && !foreign) {
      previous.current = value;
      setDraft(undefined);
    } else if (foreign && booked !== null && booked !== value) {
      previous.current = booked;
      apply(booked);
    }
  }, [booked, value, message, foreign, draft, apply]);
  const change = (text: string) => {
    if (foreign) setDraft({raw: text, target});
    else { previous.current = text; apply(text); }
  };
  const select = (next: Currency) => {
    if (!target || source === next) return;
    const whole = next === 'JPY' || (integer && next === target);
    const text = whole && raw !== '' ? String(Math.round(Number(raw))) : raw;
    if (next !== target) setDraft({raw: text, target});
    else { setDraft(undefined); previous.current = text; apply(text); }
  };
  const hint = message || (needs ? '≈ ' + booked + (target === 'JPY' ? ' 円' : ' 元') : '');
  return {source, foreign, raw, change, select, input, hint};
}
