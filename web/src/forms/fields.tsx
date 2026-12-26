// 表单字段构造：受控 input / 自动长高 textarea / 币种金额组（买入金额同款）/
// 日期快捷行（今天 / 昨天 / 选日期，记录售出与确认表单共用）。
import {useEffect, useLayoutEffect, useRef, useState} from 'react';
import type {ChangeEvent, FocusEvent, InputHTMLAttributes, MouseEvent} from 'react';
import {AutoTextarea} from '../components/ui/AutoTextarea';
import {CurrencySeg, useExchange} from './ExchangeInput';
import {Collapse} from '../components/ui/Collapse';
import {useLatched} from '../hooks/useLatched';
import type {Currency, RateQuote} from '../types';
import {today, yesterday} from '../core/format';
import {MOBILE_QUERY} from '../core/media';

// 金额输入：清空后回到 0（费用类金额 0 是合法值），聚焦时整体选中，直接输入即覆盖，不用先删掉原来的数。
// 已在编辑时再点一下照常移动光标，可以只改其中一位。
// 成本/买入价「未知 = null」的字段传 zeroOnEmpty={false}，保持可留空。
type AmountProps = Omit<InputHTMLAttributes<HTMLInputElement>, 'value' | 'onChange' | 'type'> &
  {exchange?: Currency; currency?: Currency; compactUnit?: boolean; onCurrency?: (unit: Currency) => void; currencyLabel?: string; day?: string; frozen?: RateQuote; value: string; onValue: (v: string) => void; integer?: boolean; zeroOnEmpty?: boolean};

export function AmountInput({exchange, compactUnit = false, day, frozen, currency, onCurrency, currencyLabel, value, onValue,
                             integer = false, zeroOnEmpty = true, ...rest}: AmountProps) {
  const x = useExchange(value, onValue, rest.disabled ? undefined : exchange, day, integer, frozen, rest.max);
  const whole = x.foreign ? x.source === 'JPY' : integer;
  const hint = useLatched(x.hint, !!x.hint);
  const measure = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const input = x.input.current, digits = measure.current;
    if (!input || !digits || !x.hint) return;
    // 按输入框的实际字体测量，包含小数点和边距。折叠时保留原来的起点。
    const align = () => {
      const style = getComputedStyle(input);
      digits.style.font = [style.fontWeight, style.fontSize, style.fontFamily].join(' ');
      digits.style.fontVariantNumeric = style.fontVariantNumeric;
      digits.style.letterSpacing = style.letterSpacing;
      const inset = input.clientWidth - parseFloat(style.paddingRight) + input.clientLeft
        - digits.getBoundingClientRect().width;
      digits.parentElement?.style.setProperty('--hint-inset', Math.max(0, inset) + 'px');
    };
    align();
    const observer = new ResizeObserver(align);
    observer.observe(input);
    observer.observe(digits);
    return () => observer.disconnect();
  }, [x.input, x.raw, x.hint]);
  // 等一帧：点按会在聚焦之后再放光标。期间焦点已移走就不选，免得把焦点抢回来。
  const selectAll = (el: HTMLInputElement) => requestAnimationFrame(() => {
    if (document.activeElement === el) el.select();
  });
  const change = (e: ChangeEvent<HTMLInputElement>) => {
    const el = e.currentTarget;
    let raw = whole ? el.value.split('.')[0].replace(/[^\d]/g, '') : el.value;
    // 输入到一半（如「1.」「-」）时 value 为空但并非用户清空，不能当成清空重置
    if (raw === '' && el.validity.badInput) return;
    if (raw === '' && zeroOnEmpty) raw = '0';
    else raw = raw.replace(/^0+(?=\d)/, '');
    x.change(raw);
    if (raw === '0') selectAll(el);
  };
  // 手机抽屉里也是就地输入：键盘与对齐由 Drawer 的 useInPlaceFields 负责（2026-12-07 用户定案）
  const field = <input {...rest} ref={x.input} type="number" value={x.raw} onChange={change}
    max={x.foreign ? undefined : rest.max} step={x.foreign ? (whole ? '1' : '0.01') : rest.step}
    inputMode={x.foreign ? (whole ? 'numeric' : 'decimal') : rest.inputMode}
    onFocus={(e: FocusEvent<HTMLInputElement>) => { selectAll(e.currentTarget); rest.onFocus?.(e); }}/>;
  const unit = currency ?? x.source;
  if (!unit) return field;
  if (rest.disabled) return <>{field}<span className="unit">{unit === 'JPY' ? '円' : '元'}</span></>;
  const controls = <>{field}<CurrencySeg value={unit} label={currencyLabel ?? rest['aria-label']} compact={compactUnit}
    onValue={onCurrency ?? x.select}/></>;
  if (!exchange) return controls;
  return <div className="money-control">
    {controls}
    <span className="money-measure" ref={measure} aria-hidden="true">{x.raw}</span>
    <Collapse open={!!x.hint}><small className="money-hint" aria-live="polite">{hint}</small></Collapse>
  </div>;
}

export function MoneyRow({label, ...props}: AmountProps & {label: string}) {
  return <div className="row amount-row">
    <label htmlFor={props.id}>{label}</label>
    <div className="row-value amount"><AmountInput currencyLabel={label+'币种'} {...props}/></div>
  </div>;
}

export function useSheet() {
  const q = MOBILE_QUERY;
  const [m, setM] = useState(() => window.matchMedia(q).matches);
  useEffect(() => {
    const mq = window.matchMedia(q);
    const f = () => setM(mq.matches);
    mq.addEventListener('change', f);
    return () => mq.removeEventListener('change', f);
  }, []);
  return m;
}

type FieldProps = InputHTMLAttributes<HTMLInputElement> & {label: string; name: string};

export function Field({label, name, exchange, ...rest}: FieldProps & {exchange?: (x: string) => void}) {
  return (
    <div className="field">
      <label htmlFor={`f-${name}`}>{label}</label>
      {!exchange ? <input id={`f-${name}`} name={name} {...rest}/> : <AmountInput
        id={`f-${name}`} name={name} exchange="CNY" currencyLabel={label+'币种'} min="0" step="0.01" inputMode="decimal"
        value={String(rest.value ?? '')} onValue={exchange} placeholder={rest.placeholder} zeroOnEmpty={false}/> }
    </div>
  );
}

// 币种分段 + 金额输入（与专辑「买入金额」同一组件）：切到日元时金额取整。
export function TextareaField({label, name, value, onChange, className = ''}: {
  label: string; name: string; value: string;
  onChange: (v: string) => void; className?: string;
}) {
  return (
    <div className={`field full ${className}`.trim()}>
      <label htmlFor={`f-${name}`}>{label}</label>
      <AutoTextarea id={`f-${name}`} name={name} value={value}
                    onChange={e => onChange(e.target.value)}/>
    </div>
  );
}

// 日期快捷行（row-group 行形态）：今天 / 昨天 / 选日期，点按即弹系统选择器。
// 隐形日期输入铺满「选日期」块，iOS/桌面一致；自定义日期显示为「N月N日」。
export function DateChipsRow({label, value, onChange}: {
  label: string; value: string; onChange: (v: string) => void;
}) {
  const dToday = today();
  const dYesterday = yesterday();
  const preset = value === dToday ? 'today' : value === dYesterday ? 'yesterday' : 'custom';
  const pickDate = (e: MouseEvent<HTMLLabelElement>) => {
    const inp = e.currentTarget.querySelector<HTMLInputElement>('input[type=date]');
    if (!inp) return;
    try { inp.showPicker(); } catch { /* 旧浏览器退回 label 激活 */ }
  };
  return (
    <div className="row">
      <label>{label}</label>
      <div className="row-value chips" role="group" aria-label={label}>
        <button type="button" className={`chip${preset === 'today' ? ' on' : ''}`}
                onClick={() => onChange(dToday)}>今天</button>
        <button type="button" className={`chip${preset === 'yesterday' ? ' on' : ''}`}
                onClick={() => onChange(dYesterday)}>昨天</button>
        <label className={`chip${preset === 'custom' ? ' on' : ''}`} onClick={pickDate}>
          {preset === 'custom' ? `${Number(value.slice(5, 7))}月${Number(value.slice(8, 10))}日` : '选日期'}
          <input className="vh-date" type="date" value={value}
                 onChange={e => e.target.value && onChange(e.target.value)}/>
        </label>
      </div>
    </div>
  );
}
