// 实物照片入口：缩略图排成一行横向滑动，「添加」方块固定在右侧；拖入或多选添加，
// 缩略图可移除（同步重映射包装图所用的照片序号）。新加的照片滚到可见处。
import {useEffect, useRef} from 'react';
import {CamIco} from '../../components/icons';
import {Collapse} from '../../components/ui/Collapse';
import {remapPackagingPhotos} from '../../core/album-packaging';
import {MAX_PHOTOS} from '../../core/photos';
import {useLatched} from '../../hooks/useLatched';
import {PhotoThumbs, type usePhotoSlots} from '../PhotoSlots';
import type {FormCtx} from './context';

export function PhotoEntry({ctx, photos, recordId}: {
  ctx: FormCtx; photos: ReturnType<typeof usePhotoSlots>; recordId: string | null;
}) {
  const {v, set, dirty} = ctx;
  const fileInput = useRef<HTMLInputElement>(null);
  const strip = useRef<HTMLDivElement>(null);
  const count = photos.slots.length;
  const before = useRef(count);
  const full = count >= MAX_PHOTOS;
  const failed = useLatched(photos.failed, photos.failed > 0);
  const add = (files: File[]) => {if (files.length) {photos.addFiles(files); dirty();}};
  // 只在张数增加时滚到末尾，移除时不动
  useEffect(() => {
    const el = strip.current;
    if (el && count > before.current) {
      const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
      el.scrollTo({left: el.scrollWidth, behavior: reduce ? 'auto' : 'smooth'});
    }
    before.current = count;
  }, [count]);
  return (
    <section className="record-photo-entry" onDragOver={e => e.preventDefault()}
      onDrop={e => {e.preventDefault(); add([...e.dataTransfer.files]);}}>
      <div className="record-photo-head"><strong>实物照片</strong><small role="status">
        {photos.hasPending ? '处理照片中' : photos.uploading ? `上传 ${photos.uploaded}/${photos.newCount}`
          : photos.failed ? `${photos.failed} 张未上传` : `${count} / ${MAX_PHOTOS}`}</small></div>
      <div className="record-photo-row">
        <div className="record-photo-strip" ref={strip}>
          <PhotoThumbs slots={photos.slots} recordId={recordId} onRemove={i => {
            set({packaging: remapPackagingPhotos(v.packaging, photos.slots.map((_, k) => k).filter(k => k !== i))});
            photos.remove(i); dirty();
          }}/>
        </div>
        <button type="button" className="photo-add-tile" aria-label="添加照片" disabled={full}
          title={full ? `最多 ${MAX_PHOTOS} 张` : undefined} onClick={() => fileInput.current?.click()}>
          {CamIco}<span>{count ? '添加' : '添加照片'}</span></button>
      </div>
      <Collapse open={photos.failed > 0}><div className="photo-actions">
        <button type="button" onClick={photos.retry}>重试上传 {failed} 张</button></div></Collapse>
      <input ref={fileInput} type="file" accept="image/*,.heic,.heif" multiple hidden
        onChange={e => {const files = [...(e.target.files ?? [])]; e.target.value = ''; add(files);}}/>
    </section>
  );
}
