// 预定选专辑：按专辑名 / 艺人搜。同时查专辑（查询页的文字搜索 /api/catalog/search，MusicBrainz 优先、Discogs 兜底）
// 和艺人（/api/catalog/artists）。名字与某位艺人完全一致（忽略大小写与开头 The）时直接进入他的作品（ReserveArtistWorks），
// 「其他结果」回到候选艺人与专辑结果；否则先列艺人（点进去看作品）、再列专辑。两种视图之间走 TabPanel 的方向滑入。
// 还没搜时显示「艺人 › 专辑 › 到手扫码」图标引导（SearchGuide，有结果后 Collapse 收起），不写长说明。
// 每张结果是 ReserveHit：点封面放大、点文字看详情、点右侧圆钮选中 / 取消。只确认是哪张专辑，不选版本；版本等买到实物后扫条码定。ReserveCover 也给预定卡片的条目用。
import {useRef, useState} from 'react';
import {TabPanel} from '../components/ui/TabPanel/TabPanel';
import {api} from '../core/api';
import {isPlainEnter} from '../core/ime';
import {openArtistFirst, type PickedAlbum, type ReserveItem} from '../core/reservations';
import {failedSources} from '../core/release-flow';
import {ReserveArtistWorks, artistLine, type FoundArtist} from './ReserveArtistWorks';
import {ReserveHit} from './ReserveHit';
import {Chevron} from '../components/ui/Chevron';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {BarcodeIco, DiscIco, PersonIco, SearchIco, SpinIco} from '../components/icons';

interface Hit {id: string; title: string; artist: string; year: string; kind: string; source: string; cover: string}
const KIND: Record<string, string> = {ep: 'EP', single: '单曲'};
const TIMEOUT = 20000;
const VIEWS = ['results', 'artist'];
interface Result {text: string; hits: Hit[]; note: string; artists: FoundArtist[]; retry: boolean}

export const pickKey = (a: Pick<PickedAlbum, 'source' | 'albumId'>) => `${a.source}:${a.albumId}`;

/** 已读到的封面：留住一个 Image 引用，浏览器内存缓存就保留着解码好的图；同一地址再出现时（卡片 → 条目表单、
 *  搜索结果 → 已选）不走懒加载、不再等 CAA 的跳转，直接显示。失败地址短暂跳过，重新打开或恢复联网时可再试。 */
const loaded = new Map<string, HTMLImageElement>();
const failed = new Map<string, number>();
const available = (url: string) => (failed.get(url) ?? 0) <= Date.now();
const LOADED_MAX = 400;
function remember(src: string) {
  failed.delete(src);
  if (loaded.has(src)) return;
  const img = new Image(); img.src = src;
  loaded.set(src, img);
  if (loaded.size > LOADED_MAX) loaded.delete(loaded.keys().next().value!);
}

/** 条目封面：存下的地址失败时，MusicBrainz 的退回 CAA 专辑封面，再不行显示占位。
 *  给了 full（含空串）就可点开灯箱（.cover-zoom）：大图用 full，退回 CAA 时用 CAA 的 500 图 */
export function ReserveCover({item, className = 'reserve-cover', full, fly}: {item: Pick<ReserveItem, 'cover' | 'albumId' | 'source' | 'title'>; className?: string; full?: string;
  /** 点开条目表单时封面从这里飞进去（core/cover-fly 的 key） */ fly?: string}) {
  const caa = item.source === 'musicbrainz' && item.albumId ? `https://coverartarchive.org/release-group/${item.albumId}/front-250` : '';
  const [failedSrc, setFailedSrc] = useState('');
  const src = [item.cover, caa].find(u => u && u !== failedSrc && available(u)) ?? '';
  const zoom = full !== undefined && !!src;
  return <span className={`${className}${zoom ? ' cover-zoom' : ''}`} aria-hidden={zoom ? undefined : true} data-fly={fly}>
    {src ? <img key={src} src={src} alt={zoom ? `《${item.title}》封面，点开放大` : ''} loading={loaded.has(src) ? 'eager' : 'lazy'}
                data-full={zoom ? (src === caa ? caa.replace('front-250', 'front-500') : full || src) : undefined}
                onLoad={() => remember(src)}
                onError={() => {
                  failed.set(src, Date.now() + 60000);
                  if (failed.size > LOADED_MAX) failed.delete(failed.keys().next().value!);
                  setFailedSrc(src);
                }}/>
      : <i>{(item.title || '♪').slice(0, 1)}</i>}
  </span>;
}


export function ReserveAlbumSearch({picked, onToggle}: {picked: PickedAlbum[]; onToggle: (a: PickedAlbum) => void}) {
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [result, setResult] = useState<Result | null>(null);
  const [artist, setArtist] = useState<FoundArtist | null>(null);
  const abort = useRef<AbortController | null>(null);
  const chosen = new Set(picked.map(pickKey));
  const lastNote = useRef<Result | null>(null);   // 重试成功后提示收起时仍显示原来的字，高度平滑收到 0
  if (result?.note) lastNote.current = result;
  const note = lastNote.current;
  const search = async (again?: string) => {
    const query = (again ?? text).trim();
    if (!query || busy) return;
    abort.current?.abort();
    const controller = abort.current = new AbortController();
    const timer = window.setTimeout(() => controller.abort(), TIMEOUT);
    setBusy(true); setError('');
    try {
      const opts = {signal: controller.signal};
      const [albums, people] = await Promise.allSettled([
        api<{albums: Hit[]; sources?: Record<string, string>}>('catalog/search', {text: query}, opts),
        api<{artists: FoundArtist[]; exact: string | null}>('catalog/artists', {text: query}, opts)]);
      if (abort.current !== controller) return;
      if (albums.status === 'rejected' && people.status === 'rejected') throw albums.reason;
      const found = people.status === 'fulfilled' ? people.value : {artists: [], exact: null};
      const notes = [albums.status === 'fulfilled' ? failedSources(albums.value.sources) : '专辑搜索暂时不可用',
        people.status === 'rejected' ? '艺人搜索暂时不可用' : ''];
      const hits = albums.status === 'fulfilled' ? albums.value.albums : [];
      setResult({text: query, hits, note: notes.filter(Boolean).join('；'), artists: found.artists,
        retry: albums.status === 'rejected' || people.status === 'rejected'});
      setArtist(openArtistFirst(query, hits) ? found.artists.find(a => a.mbid === found.exact) ?? null : null);
    } catch (err) {
      if (abort.current === controller) setError(controller.signal.aborted ? '搜索超时，请稍后重试' : err instanceof Error ? err.message : String(err));
    } finally {
      window.clearTimeout(timer);
      if (abort.current === controller) setBusy(false);
    }
  };
  const toPick = (h: Hit): PickedAlbum => ({title: h.title, artist: h.artist, albumId: h.id,
    source: h.source === 'discogs' ? 'discogs' : 'musicbrainz', year: h.year, cover: h.cover});
  return <div className="reserve-search">
    <div className="reserve-search-bar">
      <span className="reserve-search-ico">{SearchIco}</span>
      <input type="search" name="reserve-search" enterKeyHint="search" placeholder="专辑名或艺人" aria-label="搜索专辑"
             value={text} onChange={e => setText(e.target.value)}
             onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); void search(); } }}/>
      <button type="button" className="reserve-search-go" onClick={() => void search()} disabled={busy || !text.trim()} aria-busy={busy}
              aria-label={busy ? '搜索中' : '搜索'}>{busy ? SpinIco : <Chevron dir="right"/>}</button>
    </div>
    {error ? <p className="reserve-hint is-error reserve-retry" role="alert"><span>{error}</span>
      <Retry busy={busy} onClick={() => void search()}/></p> : null}
    {result ? <TabPanel plain value={artist ? 'artist' : 'results'} order={VIEWS}>
      {artist ? <ReserveArtistWorks key={artist.mbid} artist={artist} chosen={chosen} onToggle={onToggle}
        onBack={result.hits.length || result.artists.length > 1 ? () => setArtist(null) : undefined}/> : <>
        <Collapse open={!!result.note}>{note ? <p className="reserve-hint reserve-retry"><span>{note.note}</span>
          {note.retry ? <Retry busy={busy} onClick={() => void search(note.text)}/> : null}</p> : null}</Collapse>
        {result.artists.length ? <>
          <h4 className="reserve-hits-title">{PersonIco}艺人</h4>
          <ul className="reserve-hits">{result.artists.slice(0, 5).map(a => <li key={a.mbid}>
            <button type="button" className="reserve-hit" onClick={() => setArtist(a)}>
              <span className="reserve-cover reserve-artist-mark" aria-hidden="true"><i>{a.name.slice(0, 1)}</i></span>
              <span className="reserve-item-text"><strong>{a.name}</strong><small>{artistLine(a) || '艺人'}</small></span>
              <Chevron dir="right"/>
            </button>
          </li>)}</ul>
        </> : null}
        {result.artists.length && result.hits.length ? <h4 className="reserve-hits-title">{DiscIco}专辑</h4> : null}
        {!result.hits.length && !result.artists.length ? <p className="reserve-empty">{SearchIco}没有「{result.text}」</p>
          : <ul className="reserve-hits cover-zoom-group">{result.hits.map(h => {
            const pick = toPick(h);
            return <ReserveHit key={pickKey(pick)} pick={pick} on={chosen.has(pickKey(pick))} onToggle={onToggle}
              meta={[h.artist, h.year, KIND[h.kind]].filter(Boolean).join(' · ')}/>;
          })}</ul>}
      </>}
    </TabPanel> : null}
    <Collapse open={!result}><SearchGuide/></Collapse>
  </div>;
}

/** 资料库一时繁忙（艺人或专辑搜索没回来）时就地再搜一次；搜索中禁用 */
function Retry({busy, onClick}: {busy: boolean; onClick: () => void}) {
  return <button type="button" className="reserve-text-button" disabled={busy} aria-busy={busy} onClick={onClick}>
    {busy ? '正在重试…' : '重试'}</button>;
}

/** 还没搜时的引导：艺人 › 专辑 › 到手扫码。读屏读整句 */
function SearchGuide() {
  return <div className="reserve-guide" role="img" aria-label="输入艺人名可按专辑、EP、单曲挑；只确认是哪张专辑，版本买到后扫条码确定">
    <span>{PersonIco}艺人</span><Chevron dir="right"/><span>{DiscIco}专辑</span><Chevron dir="right"/><span>{BarcodeIco}到手扫码</span>
  </div>;
}
