// 预定选专辑：按专辑名 / 艺人搜。同时查专辑（查询页的文字搜索 /api/catalog/search，MusicBrainz 优先、Discogs 兜底）
// 和艺人（/api/catalog/artists）。名字与某位艺人完全一致（忽略大小写与开头 The）时直接进入他的作品（ReserveArtistWorks），
// 「‹ 其他结果」回到候选艺人与专辑结果；否则先列艺人（点进去看作品）、再列专辑。两种视图之间走 TabPanel 的方向滑入。
// 点一下选中 / 取消。只确认是哪张专辑，不选版本；版本等买到实物后扫条码定。ReserveCover 也给预定卡片的条目用。
import {useRef, useState} from 'react';
import {TabPanel} from '../components/ui/TabPanel/TabPanel';
import {api} from '../core/api';
import {isPlainEnter} from '../core/ime';
import type {PickedAlbum, ReserveItem} from '../core/reservations';
import {failedSources} from './record/pickRelease';
import {ReserveArtistWorks, artistLine, type FoundArtist} from './ReserveArtistWorks';

interface Hit {id: string; title: string; artist: string; year: string; kind: string; source: string; cover: string}
const KIND: Record<string, string> = {ep: 'EP', single: '单曲'};
const TIMEOUT = 20000;
const VIEWS = ['results', 'artist'];
interface Result {text: string; hits: Hit[]; note: string; artists: FoundArtist[]}

export const pickKey = (a: Pick<PickedAlbum, 'source' | 'albumId'>) => `${a.source}:${a.albumId}`;

/** 条目封面：存下的地址失败时，MusicBrainz 的退回 CAA 专辑封面，再不行显示占位 */
export function ReserveCover({item, className = 'reserve-cover'}: {item: Pick<ReserveItem, 'cover' | 'albumId' | 'source' | 'title'>; className?: string}) {
  const caa = item.source === 'musicbrainz' && item.albumId ? `https://coverartarchive.org/release-group/${item.albumId}/front-250` : '';
  const [src, setSrc] = useState(item.cover || caa);
  return <span className={className} aria-hidden="true">
    {src ? <img src={src} alt="" loading="lazy" onError={() => setSrc(s => s !== caa && caa ? caa : '')}/>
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
  const search = async () => {
    const query = text.trim();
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
      setResult({text: query, hits: albums.status === 'fulfilled' ? albums.value.albums : [],
        note: notes.filter(Boolean).join('；'), artists: found.artists});
      setArtist(found.artists.find(a => a.mbid === found.exact) ?? null);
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
      <input type="search" name="reserve-search" enterKeyHint="search" placeholder="专辑名或艺人" aria-label="搜索专辑"
             value={text} onChange={e => setText(e.target.value)}
             onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); void search(); } }}/>
      <button type="button" onClick={() => void search()} disabled={busy || !text.trim()} aria-busy={busy}>{busy ? '搜索中' : '搜索'}</button>
    </div>
    {error ? <p className="reserve-hint is-error" role="alert">{error}</p> : null}
    {result ? <TabPanel plain value={artist ? 'artist' : 'results'} order={VIEWS}>
      {artist ? <ReserveArtistWorks key={artist.mbid} artist={artist} chosen={chosen} onToggle={onToggle}
        onBack={result.hits.length || result.artists.length > 1 ? () => setArtist(null) : undefined}/> : <>
        {result.note ? <p className="reserve-hint">{result.note}</p> : null}
        {result.artists.length ? <>
          <h4 className="reserve-hits-title">艺人</h4>
          <ul className="reserve-hits">{result.artists.slice(0, 5).map(a => <li key={a.mbid}>
            <button type="button" className="reserve-hit" onClick={() => setArtist(a)}>
              <span className="reserve-cover reserve-artist-mark" aria-hidden="true"><i>{a.name.slice(0, 1)}</i></span>
              <span className="reserve-item-text"><strong>{a.name}</strong><small>{artistLine(a) || '艺人'}</small></span>
              <i className="reserve-go" aria-hidden="true">›</i>
            </button>
          </li>)}</ul>
        </> : null}
        {result.artists.length && result.hits.length ? <h4 className="reserve-hits-title">专辑</h4> : null}
        {!result.hits.length && !result.artists.length ? <p className="reserve-hint">没有搜到「{result.text}」，换个写法，或在下面手动填写。</p>
          : <ul className="reserve-hits">{result.hits.map(h => {
            const pick = toPick(h), on = chosen.has(pickKey(pick));
            return <li key={pickKey(pick)}>
              <button type="button" className={`reserve-hit${on ? ' is-picked' : ''}`} aria-pressed={on} onClick={() => onToggle(pick)}>
                <ReserveCover item={pick}/>
                <span className="reserve-item-text"><strong>{h.title}</strong>
                  <small>{[h.artist, h.year, KIND[h.kind]].filter(Boolean).join(' · ')}</small></span>
                <i className="reserve-check" aria-hidden="true">{on ? '✓' : '＋'}</i>
              </button>
            </li>;
          })}</ul>}
      </>}
    </TabPanel> : <p className="reserve-hint">输入艺人名可直接按专辑、EP、单曲挑；只要确认是哪张专辑，版本等买到后扫条码确定。</p>}
  </div>;
}
