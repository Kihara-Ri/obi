// Geometry and painting share the same cover scale, so the finder corresponds to the video.
import type {Detected} from '../../core/barcode-detector';
import {gs1Valid} from '../../core/lookup';

function cover(sourceWidth: number, sourceHeight: number, targetWidth: number, targetHeight: number) {
  const scale = Math.max(targetWidth / sourceWidth, targetHeight / sourceHeight);
  const width = sourceWidth * scale, height = sourceHeight * scale;
  return {scale, width, height, x: (targetWidth - width) / 2, y: (targetHeight - height) / 2};
}

type Rect = Pick<DOMRect, 'x' | 'y' | 'width' | 'height'>;

export function frameBarcodes(detected: Detected[], vw: number, vh: number, preview: Rect, frame: Rect): string[] {
  if (!vw || !vh || !preview.width || !preview.height) return [];
  const fit = cover(vw, vh, preview.width, preview.height);
  const hits = new Map<string, string>();
  for (const {rawValue, boundingBox: box} of detected) {
    if (!box || !/^(?:\d{8}|\d{12,14})$/u.test(rawValue) || !gs1Valid(rawValue)) continue;
    const x = preview.x + fit.x + (box.x + box.width / 2) * fit.scale;
    const y = preview.y + fit.y + (box.y + box.height / 2) * fit.scale;
    const key = rawValue.padStart(14, '0');
    if (x >= frame.x && x <= frame.x + frame.width && y >= frame.y && y <= frame.y + frame.height && !hits.has(key)) {
      hits.set(key, rawValue);
    }
  }
  return [...hits.values()];
}

export function drawFrames(video: HTMLVideoElement, canvas: HTMLCanvasElement | null): () => void {
  const ctx = canvas?.getContext('2d', {alpha: false});
  if (!canvas || !ctx) return () => {};
  let stopped = false;
  const loop = () => {
    if (stopped) return;
    const {videoWidth, videoHeight} = video;
    if (videoWidth && videoHeight) {
      const ratio = Math.min(window.devicePixelRatio || 1, 2);
      const width = Math.round(canvas.clientWidth * ratio), height = Math.round(canvas.clientHeight * ratio);
      if (canvas.width !== width || canvas.height !== height) { canvas.width = width; canvas.height = height; }
      const fit = cover(videoWidth, videoHeight, width, height);
      ctx.drawImage(video, fit.x, fit.y, fit.width, fit.height);
    }
    if (video.requestVideoFrameCallback) video.requestVideoFrameCallback(loop); else requestAnimationFrame(loop);
  };
  loop();
  return () => { stopped = true; };
}
