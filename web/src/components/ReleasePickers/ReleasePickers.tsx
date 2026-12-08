// 发行资料里有固定格式的几项，用选择代替手打，存下的文字格式统一（读写规则在 core/release-fields）：
// - ReleaseDatePicker：年 / 月 / 日三个下拉，月、日可「不详」（资料库常只有年份）
// - EditionPicker：常用版本标签多选 + 一行补充文字
// - DiscStepper：碟数 − n + 步进
import {useState} from 'react';
import {Dropdown} from '../ui/Dropdown';
import {
  daysIn, DISC_MAX, discCountOf, EDITION_TAGS, formatReleaseDate, joinEdition, parseEdition, parseReleaseDate, releaseYears,
} from '../../core/release-fields';
import './ReleasePickers.css';

const UNKNOWN = {value: '', label: '不详'};
const MONTHS = [UNKNOWN, ...Array.from({length: 12}, (_, i) => ({value: String(i + 1).padStart(2, '0'), label: `${i + 1} 月`}))];

export function ReleaseDatePicker({value, onChange, id = 'release-date'}: {value: string; onChange: (value: string) => void; id?: string}) {
  const parts = parseReleaseDate(value);
  const years = [UNKNOWN, ...releaseYears().map(y => ({value: y, label: y + ' 年'}))];
  const days = [UNKNOWN, ...Array.from({length: daysIn(parts.y, parts.m)}, (_, i) => ({value: String(i + 1).padStart(2, '0'), label: `${i + 1} 日`}))];
  const pick = (patch: Partial<typeof parts>) => onChange(formatReleaseDate({...parts, ...patch}));
  return <div className="rp-date" role="group" aria-label="发行日期">
    <Dropdown id={id + '-y'} className="rp-dd" label="年份" value={parts.y} options={years} onPick={y => pick(y ? {y} : {y: '', m: '', d: ''})}/>
    <Dropdown id={id + '-m'} className="rp-dd" label="月份" value={parts.m} options={MONTHS} disabled={!parts.y}
      onPick={m => pick(m ? {m} : {m: '', d: ''})}/>
    <Dropdown id={id + '-d'} className="rp-dd" label="日" value={parts.d} options={days} disabled={!parts.m} onPick={d => pick({d})}/>
  </div>;
}

export function EditionPicker({value, onChange, id = 'f-edition'}: {value: string; onChange: (value: string) => void; id?: string}) {
  const {tags, extra} = parseEdition(value);
  // 补充文字在输入中保留原样（含末尾的「、」），失焦再规范
  const [draft, setDraft] = useState<string | null>(null);
  const toggle = (label: string) => onChange(joinEdition(tags.includes(label) ? tags.filter(t => t !== label) : [...tags, label], extra));
  return <div className="rp-edition">
    <div className="rp-tags" role="group" aria-label="版本标签">
      {EDITION_TAGS.map(t => <button type="button" key={t.label} className={'chip' + (tags.includes(t.label) ? ' on' : '')}
        aria-pressed={tags.includes(t.label)} onClick={() => toggle(t.label)}>{t.label}</button>)}
    </div>
    <input type="text" id={id} className="rp-extra" placeholder="其他说明，如 SHM-CD" autoComplete="off"
      value={draft ?? extra} onChange={e => { setDraft(e.target.value); onChange(joinEdition(tags, e.target.value)); }}
      onBlur={() => setDraft(null)}/>
  </div>;
}

export function DiscStepper({value, onChange, label = '碟数'}: {value: string; onChange: (value: string) => void; label?: string}) {
  const n = discCountOf(value);
  const set = (next: number) => onChange(String(Math.min(DISC_MAX, Math.max(1, next))));
  return <div className="rp-stepper" role="group" aria-label={label}>
    <button type="button" aria-label={`${label}减一`} disabled={n <= 1} onClick={() => set((n || 1) - 1)}>−</button>
    <output aria-live="polite" key={n} className={n ? '' : 'is-empty'}>{n || '—'}</output>
    <button type="button" aria-label={`${label}加一`} disabled={n >= DISC_MAX} onClick={() => set((n || 0) + 1)}>+</button>
  </div>;
}

