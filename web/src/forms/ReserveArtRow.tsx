// 库存详情与委托共用原地开合。文字、定金和行尾按钮随封面移动，各自保留原来的点击操作。
import type {ReactNode, RefObject} from 'react';
import type {AlbumRecord} from '../types';
import type {PickedAlbum, ReserveItem} from '../core/reservations';
import {useArtExpand} from '../components/ReleaseCandidateCard/useArtExpand';
import {ReserveCover} from './ReserveAlbumSearch';

type Props = {children: ReactNode; rec?: AlbumRecord} & (
  | {kind: 'list' | 'deposit'; item: ReserveItem}
  | {kind: 'editor'; item: ReserveItem; coverRef: RefObject<HTMLSpanElement | null>}
  | {kind: 'picked'; item: PickedAlbum}
);

export function ReserveArtRow(props: Props) {
  const {kind, item, rec, children} = props;
  const expand = useArtExpand<HTMLElement, HTMLSpanElement>(':scope > .reserve-art-info > *', true);
  const Tag = kind === 'list' || kind === 'deposit' ? 'li' : 'div';
  const id = kind === 'list' ? props.item.id : undefined;
  const row = kind === 'list' || kind === 'editor'
    ? `${kind === 'list' ? 'reserve-item' : 'reserve-item-head'} is-${props.item.status}` : 'reserve-picked-row';
  return <Tag ref={(el: HTMLElement | null) => { expand.head.current = el; }} data-id={id}
    className={`${row} reserve-art-row${expand.big ? ' is-big' : ''}`}>
    <span className={kind === 'editor' ? 'reserve-head-cover' : 'reserve-cover'} data-fly={id ? `item:${id}` : undefined}
      ref={el => {
        expand.art.current = el;
        if (props.kind === 'editor') props.coverRef.current = el;
      }}>
      <ReserveCover item={item} rec={rec} inline={expand}/>
    </span>
    <div className="reserve-art-info">{children}</div>
  </Tag>;
}
