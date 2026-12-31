// 封面状态与「换一张封面」：封面随确认的发行版自动匹配（pickRelease → releaseCover），
// 这里只管状态（status / busy / hasCover）和用户主动换封面时的候选点选；不再在标题 / 艺人失焦时自动搜。
import {useEffect, useRef, useState} from 'react';
import {api} from '../../core/api';
import {compressPhoto} from '../../core/photos';
import type {FormCtx} from './context';
import {stashCovers} from './releaseCover';

export interface CoverCandidate {
  token: string; title: string; artist: string; year?: string;
  thumbnail: string; exact: boolean; provider?: string;
}
export const dropCandidate = (list: CoverCandidate[], token: string) => list.filter(c => c.token !== token);

export function useCoverSearch(ctx: FormCtx, hadCover: boolean) {
  const {v, base, dirty, formRef} = ctx;
  const [coverStatus, setCoverStatus] = useState(hadCover ? '使用现有封面' : '还没有封面');
  const [candidates, setCandidates] = useState<CoverCandidate[]>([]);
  const [hasCover, setHasCover] = useState(hadCover);
  const [busy, setBusy] = useState(false);
  const [searching, setSearching] = useState(false); // 只是列候选，不改表单，所以不挡保存
  const auto = useRef(false);                       // 当前封面是程序配的（改选版本时跟着换）；用户点选 / 上传的不动
  const [wanted, setWanted] = useState(false);      // 版本自带的图都没拿到：等表单写入后自动查找

  const coverKey = () => `${v.title.trim()}\n${v.artist.trim()}`;
  const stillCurrent = (key: string) => formRef.current?.isConnected && coverKey() === key;

  async function chooseCover(token: string, key: string) {
    setCoverStatus('下载中…');
    try {
      const result = await api<{cover: string; coverSource: {title: string; artist: string}}>(
        'covers/download', {token, ...(stashCovers() ? {stash: true} : {})});
      if (!stillCurrent(key)) return;
      base.current = {...base.current, cover: result.cover, coverSource: result.coverSource};
      auto.current = false;
      setHasCover(true);
      setCoverStatus('已换成所选封面');
      setCandidates([]);
      dirty();
    } catch (err) {
      if (stillCurrent(key)) setCoverStatus(err instanceof Error ? err.message : String(err));
    }
  }

  /** 直接给图片地址（Bandcamp 专辑页右键封面「复制图片地址」）：服务端只接受受支持主机，仍走落盘与备份。 */
  async function coverFromUrl(raw: string) {
    const value = raw.trim();
    if (!/^https:\/\/(?:[\w-]+\.)*(?:bcbits\.com|dzcdn\.net|mzstatic\.com|coverartarchive\.org|archive\.org)\//i.test(value)) {
      setCoverStatus('封面地址不受支持：请粘贴 Bandcamp / Deezer / iTunes 的图片地址');
      return;
    }
    await chooseCover(value, coverKey());
  }

  /** 自己准备的封面：从相册 / 文件选图，压缩成 JPEG 后直接作为封面（保存时服务端落盘），来源只记「上传」。 */
  async function uploadCover(file: File) {    setBusy(true);
    setCoverStatus('处理图片中…');
    try {
      const data = await compressPhoto(file);
      if (data.length > 2_900_000) throw new Error('图片太大，请换一张较小的');
      // 来源只记「自己上传」，供封面角标显示；不带第三方来源
      base.current = {...base.current, cover: data, coverSource: {title: '', artist: '', provider: 'upload'}};
      auto.current = false;
      setHasCover(true);
      setCandidates([]);
      setCoverStatus('已用你上传的封面');
      dirty();
    } catch (err) {
      setCoverStatus(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  }

  /** 换一张封面：按当前标题 / 艺人（已确认发行版则连同其规范名）列出候选（iTunes + MusicBrainz / CAA），由用户点选，不自动采用。 */
  async function findCover() {
    const key = coverKey();
    const title = v.title.trim(), artist = v.artist.trim();
    if (!title || !artist) {setCoverStatus('先填专辑名和艺人'); return;}
    setSearching(true);
    setCoverStatus('查找中…');
    // 已确认发行版：它自己的正面图不用等搜索，浏览器直取缩略图，先摆出来供点选（没有图时缩略图加载失败会自动撤下）
    const rid = v.releaseInfo.musicBrainzReleaseId;
    const own: CoverCandidate[] = rid && /^[0-9a-f-]{36}$/.test(rid) ? [{
      token: 'CAAR-' + rid, title: '此版本的封面', artist: '', exact: true, provider: 'Cover Art Archive',
      thumbnail: `https://coverartarchive.org/release/${rid}/front-250`}] : [];
    setCandidates(own);
    if (own.length) setCoverStatus('此版本的封面已列出，继续查找更多…');
    try {
      const result = await api<{candidates: CoverCandidate[]; warnings?: string[]}>(
        'covers/search', {title, artist, country: 'AUTO', releaseId: v.releaseInfo.musicBrainzReleaseId || undefined});
      if (!stillCurrent(key)) return;
      const total = result.candidates.length + own.length;
      let status = total ? `找到 ${total} 张，点一张使用` : '没找到封面，可以上传或贴网址';
      if (result.warnings?.length) status += ' · 部分来源不可用';
      setCoverStatus(status);
      // 搜索结果里同一张图不重复；本版封面仍排最前
      setCandidates(prev => [...prev.filter(c => c.token.startsWith('CAAR-')), ...result.candidates.filter(c => c.thumbnail !== own[0]?.thumbnail)]);
    } catch (err) {
      if (stillCurrent(key)) setCoverStatus(own.length ? '此版本的封面已列出；其他来源暂时查不到' : err instanceof Error ? err.message : String(err));
    } finally {
      setSearching(false);
    }
  }

  useEffect(() => { if (wanted) { setWanted(false); void findCover(); } }, [wanted]);   // eslint-disable-line react-hooks/exhaustive-deps
  const requestFind = () => setWanted(true);
  const dismiss = () => { setCandidates([]); setCoverStatus(hasCover ? '使用现有封面' : '先不要封面'); };

  return {auto, requestFind, dismiss, coverStatus, setCoverStatus, candidates, setCandidates, hasCover, setHasCover,
    busy, setBusy, searching, coverKey, chooseCover, coverFromUrl, findCover, uploadCover};
}
export type CoverSearch = ReturnType<typeof useCoverSearch>;
