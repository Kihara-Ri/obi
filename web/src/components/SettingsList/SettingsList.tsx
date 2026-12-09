// 设置页的分组列表：组 = 小标题 + 圆角容器；行 = 彩色图标块 + 标题 / 副标题 + 右侧（状态标签、数值、箭头）。
// 一行可以是链接（href）、按钮（onClick）、文件选择（file），或可展开（children：详细内容在行下方的 Collapse 里原地展开）。
// 状态靠标签颜色表达（on 绿 / warn 橙 / off 灰），说明文字收进展开内容，主区只留一行一件事。
import {useId, useState, type ReactNode} from 'react';
import {Chevron} from '../ui/Chevron';
import {Collapse} from '../ui/Collapse';
import './SettingsList.css';

export type Tone = 'yellow' | 'green' | 'blue' | 'violet' | 'red' | 'gray';
export type Pill = {text: string; tone: 'on' | 'warn' | 'off'};

export function SettingsGroup({label, note, children, ariaLabel}: {label?: string; note?: ReactNode; children: ReactNode; ariaLabel?: string}) {
  return <section className="sg-group" aria-label={ariaLabel ?? label}>
    {label ? <h3 className="sg-label">{label}</h3> : null}
    <div className="sg-box">{children}</div>
    {note ? <p className="sg-note">{note}</p> : null}
  </section>;
}

type RowProps = {
  icon?: ReactNode; tone?: Tone; title: ReactNode; sub?: ReactNode; value?: ReactNode; pill?: Pill;
  /** 给整行（含展开内容）一个可访问的区域名 */
  region?: string;
  danger?: boolean; href?: string; external?: boolean; onClick?: () => void; ariaLabel?: string;
  /** 文件选择行：点整行选文件 */
  file?: {accept: string; label: string; onFile: (f: File) => void};
  /** 可展开内容；defaultOpen 决定初始是否展开 */
  children?: ReactNode; defaultOpen?: boolean;
};

export function SettingsRow(p: RowProps) {
  const [open, setOpen] = useState(!!p.defaultOpen);
  const id = useId();
  const head = <>
    {p.icon ? <span className={`sg-icon tone-${p.danger ? 'red' : p.tone ?? 'gray'}`} aria-hidden="true">{p.icon}</span> : null}
    <span className="sg-text"><span className="sg-title">{p.title}</span>{p.sub ? <span className="sg-sub">{p.sub}</span> : null}</span>
    {p.value !== undefined && p.value !== '' ? <span className="sg-value">{p.value}</span> : null}
    {p.pill ? <span className={`sg-pill is-${p.pill.tone}`}>{p.pill.text}</span> : null}
    {p.children ? <Chevron dir="right" open={open}/> : p.external ? <span className="sg-out" aria-hidden="true">↗</span>
      : p.href || p.onClick || p.file ? <Chevron dir="right"/> : null}
  </>;
  const cls = 'sg-row' + (p.danger ? ' is-danger' : '');
  if (p.children) {
    const Wrap = p.region ? 'section' : 'div';
    return <Wrap className={'sg-item' + (open ? ' is-open' : '')} aria-label={p.region}>
      <button type="button" className={cls} aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>{head}</button>
      <Collapse open={open} id={id} className="collapse-overflow"><div className="sg-body">{p.children}</div></Collapse>
    </Wrap>;
  }
  if (p.href) return <a className={cls} href={p.href} aria-label={p.ariaLabel}
    {...(p.external ? {target: '_blank', rel: 'noopener noreferrer'} : {})}>{head}</a>;
  if (p.file) return <label className={cls}>{head}
    <input type="file" accept={p.file.accept} aria-label={p.file.label} hidden
      onChange={e => { const f = e.target.files?.[0]; if (f) p.file?.onFile(f); e.target.value = ''; }}/></label>;
  if (p.onClick) return <button type="button" className={cls} aria-label={p.ariaLabel} onClick={p.onClick}>{head}</button>;
  return <div className={cls}>{head}</div>;
}
