// 查询页的文字搜索（2026-12-08 用户：查询做成和找专辑里的一样）：与找专辑同一套——同时查专辑（/api/catalog/search）
// 和艺人（/api/catalog/artists）。名字正好是某位艺人（忽略大小写与开头 The）就直接进他的作品，按专辑 / EP / 单曲 / 现场 /
// 精选分类（ReserveArtistWorks）；「其他结果」回到候选艺人和专辑。只是查询页里每张作品仍是点开看版本、「以此入库」（AlbumResults）。
// 专辑搜索一时繁忙（资料库限流）时不整页报错：艺人那边能出结果就照常显示，提示旁边有「重试」。两种视图之间走 TabPanel 的方向滑入。
import {useState} from 'react';
import {api} from '../core/api';
import {openArtistFirst} from '../core/reservations';
import {artistsApi, type ArtistWork, type CatalogCategory} from '../core/artists';
import type {LookupMedium} from '../core/medium';
import type {AlbumRecord, ReleaseCandidate, ReleaseInfo} from '../types';
import {failedSources} from '../forms/record/pickRelease';
import {ReserveArtistWorks, artistLine, type FoundArtist} from '../forms/ReserveArtistWorks';
import {TabPanel} from '../components/ui/TabPanel/TabPanel';
import {Chevron} from '../components/ui/Chevron';
import {PersonIco} from '../components/icons';
import {AlbumResults, type AlbumHit} from './AlbumResults';
import '../pages/ReservationsPage.css';

export interface TextFound {albums: AlbumHit[]; artists: FoundArtist[]; exact: FoundArtist | null; note: string; retry: boolean; albumsDown: boolean}
const VIEWS = ['results', 'artist'];
const KIND: Partial<Record<CatalogCategory, string>> = {album: 'album', ep: 'ep', single: 'single'};

/** 专辑与艺人一起查；两边都失败才算失败，一边失败写进 note 并可重试 */
export async function searchText(query: string, signal: AbortSignal): Promise<TextFound> {
  const [albums, people] = await Promise.allSettled([
    api<{albums: AlbumHit[]; sources?: Record<string, string>}>('catalog/search', {text: query}, {signal}),
    api<{artists: FoundArtist[]; exact: string | null}>('catalog/artists', {text: query}, {signal})]);
  if (albums.status === 'rejected' && people.status === 'rejected') throw albums.reason;
  const found = people.status === 'fulfilled' ? people.value : {artists: [], exact: null};
  const hits = albums.status === 'fulfilled' ? albums.value.albums : [];
  const notes = [albums.status === 'fulfilled' ? failedSources(albums.value.sources) : '专辑搜索暂时不可用',
    people.status === 'rejected' ? '艺人搜索暂时不可用' : ''];
  return {albums: hits, artists: found.artists, note: notes.filter(Boolean).join('；'),
    exact: !openArtistFirst(query, hits) ? null : found.artists.find(a => a.mbid === found.exact) ?? null,
    albumsDown: albums.status === 'rejected', retry: albums.status === 'rejected' || people.status === 'rejected' || !!notes[0]};
}

/** 艺人作品 → 查询页的专辑行（封面走艺人目录同一个作品封面接口） */
const toHit = (artist: FoundArtist, category: CatalogCategory) => (w: ArtistWork): AlbumHit => ({id: w.mbid, title: w.title,
  artist: artist.name, year: w.firstReleaseDate?.slice(0, 4) ?? '', kind: KIND[category] ?? 'other', source: 'musicbrainz',
  cover: artistsApi.artworkUrl(w.mbid), coverSource: 'caa'});

export function LookupText({found, medium, records, confirming, busy, onAdd, onRetry}: {
  found: TextFound; medium: LookupMedium; records: AlbumRecord[]; confirming: boolean; busy: boolean;
  onAdd: (c: ReleaseCandidate, info: ReleaseInfo) => void; onRetry: () => void;
}) {
  const [artist, setArtist] = useState<FoundArtist | null>(found.exact);
  const results = {medium, records, confirming, onAdd};
  return <TabPanel plain value={artist ? 'artist' : 'results'} order={VIEWS}>
    {artist ? <ReserveArtistWorks key={artist.mbid} artist={artist}
      onBack={found.albums.length || found.artists.length > 1 ? () => setArtist(null) : undefined}
      list={(works, category) => <AlbumResults albums={works.map(toHit(artist, category))} {...results}/>}/> : <>
      {found.note ? <p className="lookup-msg reserve-retry"><span>{found.note}，结果可能不全</span>
        {found.retry ? <button type="button" className="reserve-text-button" disabled={busy} aria-busy={busy} onClick={onRetry}>
          {busy ? '正在重试…' : '重试'}</button> : null}</p> : null}
      {found.artists.length ? <>
        <h2 className="lookup-subhead">{PersonIco}艺人</h2>
        <ul className="reserve-hits">{found.artists.slice(0, 5).map(a => <li key={a.mbid}>
          <button type="button" className="reserve-hit" onClick={() => setArtist(a)}>
            <span className="reserve-cover reserve-artist-mark" aria-hidden="true"><i>{a.name.slice(0, 1)}</i></span>
            <span className="reserve-item-text"><strong>{a.name}</strong><small>{artistLine(a) || '艺人'}</small></span>
            <Chevron dir="right"/>
          </button>
        </li>)}</ul>
      </> : null}
      {found.albumsDown ? null : <h2 className="lookup-subhead">{found.albums.length ? `找到 ${found.albums.length} 张专辑，点开看版本`
        : found.artists.length ? '没有名字相近的专辑，可以从艺人进去找' : '没有找到相近的专辑'}</h2>}
      <AlbumResults albums={found.albums} {...results}/>
    </>}
  </TabPanel>;
}
