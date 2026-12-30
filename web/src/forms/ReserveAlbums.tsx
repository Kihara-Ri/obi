// 委托里「要找的专辑」：已选列表 + 专辑搜索 + 「搜不到？手动填写」。新委托和给委托添加专辑共用。
// 已选行用 Grow，手动行在同一次点击中展开并聚焦，移除时先收起再卸载（Collapse 的高度过渡）。
// 已选的按艺人自动整理（ArtistGroups）。给客户的委托（withDeposit）每张带一个「定金」输入，留空 = 还没定；自己想要的没有定金。
import {flushSync} from 'react-dom';
import {revealInput} from './revealInput';
import {useEffect, useRef, useState, type ReactNode} from 'react';
import type {PickedAlbum} from '../core/reservations';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {Field} from './fields';
import {ReserveArtRow} from './ReserveArtRow';
import {ReserveAlbumSearch, pickKey} from './ReserveAlbumSearch';
import {DepositBadges, DepositInput} from './ReserveDeposit';
import {CloseIco, PenIco} from '../components/icons';
import {ArtistGroups} from './ReserveGroups';

export interface ManualRow {key: number; title: string; artist: string; requirement: string; deposit: string}
export interface AlbumsDraft {picked: PickedAlbum[]; manual: ManualRow[]}
export const emptyDraft = (): AlbumsDraft => ({picked: [], manual: []});
const OUT_MS = 280;   // 与 --dur-slow 一致：收起后再卸载

/** 提交用：选中的专辑在前，手动行去掉空行 */
export const draftItems = (d: AlbumsDraft) => [...d.picked,
  ...d.manual.filter(r => r.title.trim() || r.artist.trim()).map(({title, artist, requirement, deposit}) => ({title, artist, requirement, deposit}))];

export function AlbumsField({value, onChange, withDeposit = false}: {value: AlbumsDraft; onChange: (d: AlbumsDraft) => void; withDeposit?: boolean}) {
  const latest = useRef(value); latest.current = value;
  const [opening, setOpening] = useState<number>();
  const nextKey = useRef(1);
  const [leaving, setLeaving] = useState<Set<string>>(new Set());
  const update = (patch: Partial<AlbumsDraft>) => onChange({...latest.current, ...patch});
  // 移除：先标记收起，动画结束后从草稿里删掉
  const drop = (id: string, apply: () => void) => {
    setLeaving(s => new Set(s).add(id));
    setTimeout(() => { apply(); setLeaving(s => { const n = new Set(s); n.delete(id); return n; }); }, OUT_MS);
  };
  const toggle = (a: PickedAlbum) => {
    const k = pickKey(a);
    if (value.picked.some(p => pickKey(p) === k)) drop(k, () => update({picked: latest.current.picked.filter(p => pickKey(p) !== k)}));
    else update({picked: [...value.picked, a]});
  };
  const setRow = (key: number, patch: Partial<ManualRow>) => update({manual: latest.current.manual.map(r => r.key === key ? {...r, ...patch} : r)});
  const setDeposit = (k: string, deposit: string) => update({picked: latest.current.picked.map(p => pickKey(p) === k ? {...p, deposit} : p)});
  const count = value.picked.length + value.manual.length;
  const deposits = withDeposit ? [...value.picked.map(p => p.deposit ?? ''), ...value.manual.map(r => r.deposit)] : [];
  return <div className="reserve-albums">
    <h3 className="section-title form-group-title">要找的专辑{count ? <DepositBadges values={deposits} count={count}/> : null}</h3>
    {value.picked.length ? <ul className="reserve-picked"><ArtistGroups items={value.picked} row={(a, grouped) => <Grow key={pickKey(a)} leaving={leaving.has(pickKey(a))} as="li">
      <ReserveArtRow kind="picked" item={a}>
        <span className="reserve-item-text"><strong>{a.title}</strong><small>{[grouped ? '' : a.artist, a.year].filter(Boolean).join(' · ')}</small></span>
        {withDeposit ? <DepositInput value={a.deposit ?? ''} onValue={v => setDeposit(pickKey(a), v)} label={`《${a.title}》`}/> : null}
        <button type="button" className="reserve-remove" aria-label={`移除《${a.title}》`} onClick={() => toggle(a)}>{CloseIco}</button>
      </ReserveArtRow>
    </Grow>}/></ul> : null}
    <ReserveAlbumSearch picked={value.picked} onToggle={toggle}/>
    {value.manual.map((r, i) => <Collapse key={r.key} open={opening !== r.key && !leaving.has(`m${r.key}`)}>
      <div className="reserve-row-head"><span>{PenIco}手动填写 {value.manual.length > 1 ? i + 1 : ''}</span>
        <button type="button" className="reserve-remove" aria-label="移除这条手动填写" onClick={() => drop(`m${r.key}`,
          () => update({manual: latest.current.manual.filter(m => m.key !== r.key)}))}>{CloseIco}</button></div>
      <div className="form-grid">
        <Field label="专辑名" name={`reserve-m${r.key}-title`} maxLength={200} value={r.title} onChange={e => setRow(r.key, {title: e.target.value})}/>
        <Field label="艺人" name={`reserve-m${r.key}-artist`} maxLength={200} value={r.artist} onChange={e => setRow(r.key, {artist: e.target.value})}/>
        <Field label="版本要求（选填）" name={`reserve-m${r.key}-req`} maxLength={200} placeholder="例如：初回限定、带侧标"
               value={r.requirement} onChange={e => setRow(r.key, {requirement: e.target.value})}/>
        {withDeposit ? <Field exchange={deposit => setRow(r.key, {deposit})} label="定金（选填）" name={`reserve-m${r.key}-deposit`} inputMode="decimal" placeholder="未定"
               value={r.deposit} onChange={e => setRow(r.key, {deposit: e.target.value})}/> : null}
      </div>
    </Collapse>)}
    <button type="button" className="reserve-manual" aria-label="搜不到？手动填写"
      onClick={e => {
        const key = nextKey.current++;
        flushSync(() => {
          setOpening(key);
          update({manual: [...value.manual, {key, title: '', artist: '', requirement: '', deposit: ''}]});
        });
        void e.currentTarget.offsetHeight; // 先建立折叠起点，再展开
        revealInput(e.currentTarget.form!, `#f-reserve-m${key}-title`, () => setOpening(undefined));
      }}>
      {PenIco}手动填写</button>
  </div>;
}

/** 挂载后下一帧展开、leaving 时收起：增删都走 Collapse 的高度过渡 */
function Grow({leaving, children, as}: {leaving: boolean; children: ReactNode; as?: 'li'}) {
  const [shown, setShown] = useState(false);
  useEffect(() => { const id = requestAnimationFrame(() => setShown(true)); return () => cancelAnimationFrame(id); }, []);
  const body = <Collapse open={shown && !leaving}>{children}</Collapse>;
  return as === 'li' ? <li>{body}</li> : body;
}
