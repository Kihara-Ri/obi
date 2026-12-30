// 库存结果随排序使用时间线、艺人分组或顺序列表，卡片复用同一渲染入口。
import type {ReactNode} from 'react';
import type {AlbumRecord, SortMode} from '../types';
import {fmtMonth, sum, yuan} from '../core/format';
import {CardGrid} from '../components/Cards';
import {useApp} from '../state/AppContext';
import {openRecordForm} from '../forms/RecordForm';
import {stockLots} from '../core/stock-lots';
import {openArtistDrawer} from '../forms/ArtistDrawer';

export function ShelfResults({records: rs, sort, renderCard, medium, clearMedium}: {
  records: AlbumRecord[]; sort: SortMode; renderCard: (record: AlbumRecord, quantity?:number, members?:string[]) => ReactNode;
  /** 介质筛选生效时的名称（CD / 黑胶）；空结果按筛选说明，而不是说库存是空的 */
  medium?: string; clearMedium?: () => void;
}) {
  const app = useApp();
  const {page, query, modules} = app;
  const isTrash = page === 'trash';
  const searching = query.trim() !== '';
  const displayGrid=(records:AlbumRecord[],groupCopies?:boolean|'adjacent')=>{
    const {visible,counts,members}=stockLots(records,app.mobileSelecting||app.selected.size>0,id=>!!app.holder(id));
    return <CardGrid records={visible} renderCard={r=>renderCard(r,counts.get(r.id),members.get(r.id))} groupCopies={groupCopies}/>;
  };
  const timeline = !searching && sort === 'new' && modules.acquisition;
  if (!rs.length && medium && !query) {
    return <div className="empty">
      <div className="empty-symbol">◫</div>
      <h3>这里没有{medium}</h3>
      <p>换到另一边库存，或看全部介质。</p>
      <button onClick={clearMedium}>看全部介质</button>
    </div>;
  }
  if (!rs.length) {
    return (
      <div className="empty">
        <div className="empty-symbol">{isTrash ? '◎' : '◫'}</div>
        <h3>{query ? '没有找到匹配的专辑' : !modules.circulation && !isTrash ? '从第一张专辑开始' : page === 'overseas' ? '海外库存是空的' : isTrash ? '回收站是空的' : '库存是空的'}</h3>
        <p>{query ? '试试其他关键词。'
          : !modules.circulation && !isTrash ? '只需填写专辑名和艺人，其他资料可以慢慢补。'
            : page === 'overseas' ? '录入在海外买入的专辑，或把国内库存调回海外。'
            : isTrash ? '移除的专辑会出现在这里。'
              : '记录一次买入，封面会自动从公开音乐资料库抓取。'}</p>
        {query
          ? <button onClick={() => app.setQuery('')}>清除搜索</button>
          : !isTrash ? <button className="primary" onClick={() => openRecordForm(app)}>＋ 添加专辑</button> : null}
      </div>
    );
  }
  if (timeline) {
    // 按月分组保留已经排好的买入日期与同日录入顺序。
    const groups = new Map<string, AlbumRecord[]>();
    for (const r of rs) {
      const k = r.date ? r.date.slice(0, 7) : '';
      if (!groups.has(k)) groups.set(k, []);
      groups.get(k)!.push(r);
    }
    return [...groups.entries()].map(([m, list]) => (
      <section className="tl-group" key={m}>
        <div className="tl-label" data-shelf-heading data-id={`month:${m}`}><b>{fmtMonth(m)}</b><span>{list.length} 张</span></div>
        <div className="tl-rail" data-shelf-heading data-id={`rail:${m}`}/>
        <div className="tl-cards">{displayGrid(list,"adjacent")}</div>
      </section>
    ));
  }
  if (!searching && sort === 'artist') {
    // 按艺人分组
    const map = new Map<string, AlbumRecord[]>();
    for (const r of [...rs].sort((a, b) => (b.date || '').localeCompare(a.date || ''))) {
      const a = r.artist || '未知艺人';
      if (!map.has(a)) map.set(a, []);
      map.get(a)!.push(r);
    }
    return [...map.keys()].sort((a, b) => a.localeCompare(b)).map(a => {
      const list = map.get(a)!;
      const knownList = list.filter(r => r.cost !== null);
      const total = knownList.length ? yuan(sum(knownList, 'cost')) : null;
      return (
        <section className="artist-group" key={a}>
          <header className="artist-head" data-shelf-heading data-id={`artist:${a}`}>
            {a === '未知艺人'
              ? <span className="artist-name">{a}</span>
              : <button type="button" className="artist-name"
                        aria-haspopup="dialog"
                        title={`查看 ${a} 的资料与作品`}
                        onClick={() => openArtistDrawer(app, a)}><span>{a}</span></button>}
            <span className="artist-meta">
              {list.length} 张{modules.acquisition && total ? ` · 总成本 ${total}` : ''}
              {modules.acquisition && knownList.length < list.length ? ` · ${list.length - knownList.length} 张成本待补` : ''}
            </span>
          </header>
          {displayGrid(list)}
        </section>
      );
    });
  }
  return displayGrid(rs,sort !== 'listed' && sort !== 'added');
}
