// CopyField：「这一张」分组列表里的一行。左边项目名（下方一行小字提示），右边当前值；
// 两种形态：
// - 展开式（默认）：整行是按钮，点开在下方平滑展开选择器（Collapse）。没填的必填项默认展开，选定后自动收起；
//   用户手动点开的行，换了值也会收起（值变化即回到默认）。open / onOpenChange 可改为受控。
// - 行内式（inline）：控件直接放在行右侧（文本框、下拉），没有展开。
// 行与行之间的分隔线、外框由 CopyFields 容器负责。
import {useEffect, useId, useState, type ReactNode} from 'react';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';
import './CopyField.css';

export interface CopyFieldProps {
  id?: string;
  label: string;
  hint?: string;
  /** 当前值的显示文字；空串表示未填 */
  value?: string;
  /** 未填时右侧显示的字（必选项「必选」，选填项「选填」） */
  empty?: string;
  inline?: boolean;
  /** 行内式：label 关联的控件 id */
  labelFor?: string;
  open?: boolean;
  onOpenChange?: (open: boolean) => void;
  className?: string;
  children: ReactNode;
}

export function CopyField({id, label, hint, value = '', empty = '必选', inline, labelFor, open, onOpenChange, className = '', children}: CopyFieldProps) {
  const [forced, setForced] = useState<boolean | null>(null);
  const bodyId = useId();
  useEffect(() => { setForced(null); }, [value]);
  const required = empty === '必选';
  const head = <span className="copy-field-label">
    {inline && labelFor ? <label htmlFor={labelFor}>{label}</label> : <strong>{label}</strong>}
    {hint ? <small key={hint}>{hint}</small> : null}
  </span>;
  if (inline) {
    return <section id={id} className={`copy-field is-inline ${className}`.trim()} tabIndex={-1}>
      <div className="copy-field-head">{head}<div className="copy-field-control">{children}</div></div>
    </section>;
  }
  const shown = open ?? forced ?? !value;
  const toggle = () => { if (onOpenChange) onOpenChange(!shown); else setForced(!shown); };
  return <section id={id} className={`copy-field${shown ? ' is-open' : ''} ${className}`.trim()} tabIndex={-1}>
    <button type="button" className="copy-field-head" aria-expanded={shown} aria-controls={bodyId} onClick={toggle}>
      {head}
      <span className={'copy-field-value' + (value ? '' : required ? ' is-required' : ' is-empty')} key={value || empty}>{value || empty}</span>
      <Chevron open={shown}/>
    </button>
    <Collapse open={shown}><div id={bodyId} className="copy-field-body">{children}</div></Collapse>
  </section>;
}

/** 分组外框：圆角卡片，行间细线。 */
export function CopyFields({children, label}: {children: ReactNode; label?: string}) {
  return <div className="copy-fields" role="group" aria-label={label}>{children}</div>;
}
