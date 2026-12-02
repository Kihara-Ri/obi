// 灯箱翻面后的「封底」：CD 盒背面那张内页纸。两侧书脊 + 艺人 / 专辑名 + 曲目 + 条码区 + 入藏印章。
// 已核对发行版才印曲目、条码、编号；未核对只印实物能确定的信息和「曲目待核对」（入口在灯箱标题下方）。
// 都在 <button> 里，所以只用 span。样式见同目录 AlbumBackCover.css。
import type {AlbumRecord} from '../types';
import {albumBackFacts} from '../core/album-back';
import './AlbumBackCover.css';

export function AlbumBackCover({record, liked, collectedAt}: {
  record: AlbumRecord; liked: boolean; collectedAt?: string;
}) {
  const facts = albumBackFacts(record);
  const spine = [record.artist, record.title].filter(Boolean).join(' · ');
  const date = collectedAt ? collectedAt.replace(/-/g, '.') : '';
  const many = facts.tracks.length > 12;
  return <span className={'album-back' + (facts.pending ? ' is-pending' : '')}>
    <span className="album-back-spine is-left"><span>{spine}</span></span>
    <span className="album-back-body">
      <span className="album-back-artist">{record.artist}</span>
      <span className="album-back-title">{record.title}</span>
      {facts.tracks.length
        ? <span className={'album-back-tracks' + (many ? ' is-many' : '')}>
            {facts.tracks.map(t => <span className="album-back-track" key={t.no}>
              <span className="album-back-no">{t.no}</span>
              <span className="album-back-name">{t.title}</span>
              <span className="album-back-time">{t.duration}</span>
            </span>)}
          </span>
        : <span className="album-back-blank">
            {facts.pending ? <span className="album-back-pending">曲目待核对</span> : null}
          </span>}
      <span className="album-back-foot">
        {facts.barcode ? <span className="album-back-code" aria-label={'条码 ' + facts.barcode}>
          <span className="album-back-bars" aria-hidden="true"/>
          <span className="album-back-digits">{facts.barcode}</span>
        </span> : null}
        <span className="album-back-credits">
          {facts.pending
            ? <><span>{facts.physical}</span>{facts.year ? <span>{facts.year}</span> : null}</>
            : <>{facts.imprint ? <span>{facts.imprint}</span> : null}
                <span>{facts.summary || facts.physical}</span></>}
        </span>
      </span>
    </span>
    <span className="album-back-spine is-right"><span>{spine}</span></span>
    <span className={'album-back-stamp' + (date ? '' : ' is-undated')} title={date ? '入藏日期' : '入藏日期未记录'}>
      <span className="album-back-stamp-word">{liked ? '珍藏' : '入藏'}</span>
      <span className="album-back-stamp-date">{date || '未记日期'}</span>
    </span>
  </span>;
}
