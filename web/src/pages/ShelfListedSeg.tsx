// 库存页上架筛选：「全部｜已上架 N｜未上架 N」。「全部」不带数字（与国内 / 海外标签的张数重复）；
// 计数与下方列表同口径（当前地区 + 介质 + 搜索词），
// 点进哪一段列表就正好是那么多张；张数为 0 的段变灰不可点（正选着时除外，与艺人作品目录一致）。
// 数字变化时以 key 重挂，短淡入（ShelfListedSeg.css），不瞬间跳变。
import {Seg} from '../components/ui/Seg';
import {searchScore} from '../core/search';
import type {AlbumRecord} from '../types';
import './ShelfListedSeg.css';

const FILTERS = [
  {value: 'all', label: '全部'},
  {value: 'listed', label: '已上架'},
  {value: 'unlisted', label: '未上架'},
] as const;

export function ShelfListedSeg({records, query, value, onValue}: {
  records: AlbumRecord[]; query: string; value: string; onValue(v: string): void;
}) {
  const q = query.trim().toLocaleLowerCase();
  const hits = q ? records.filter(r => searchScore(r, q) > 0) : records;
  const listed = hits.filter(r => r.listed).length;
  const counts: Record<string, number> = {listed, unlisted: hits.length - listed};
  const options = FILTERS.map(f => ({
    value: f.value,
    label: f.value === 'all' ? f.label : <>{f.label}<b key={counts[f.value]} className="seg-count">{counts[f.value]}</b></>,
    ariaLabel: f.value === 'all' ? undefined : `${f.label} ${counts[f.value]} 张`,
    disabled: f.value !== 'all' && !counts[f.value] && value !== f.value,
  }));
  return <Seg className="filter-seg" persistKey="shelf-listed" ariaLabel="上架筛选" options={options} value={value} onValue={onValue}/>;
}
