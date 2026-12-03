// Automatic photo lookup may propose a result after the user takes over the field.
import {useEffect, useRef, useState} from 'react';
import {barcodeFromPhotos} from '../../core/photo-barcode';

export interface PhotoLookupSource {key: string; src: string}

export function usePhotoLookup(sources: PhotoLookupSource[], empty: boolean, apply: (code: string) => void) {
  const [hit, setHit] = useState<{code: string; suggested: boolean} | null>(null);
  const [reading, setReading] = useState(false);
  const seen = useRef(new Set<string>());
  const edit = useRef(0);
  const mounted = useRef(false);
  const latest = useRef({empty, apply, sources});
  latest.current = {empty, apply, sources};
  const sourceKeys = sources.map(s => s.key).join(',');

  useEffect(() => { mounted.current = true; return () => { mounted.current = false; }; }, []);
  useEffect(() => {
    if (!empty || reading) return;
    const photos = sources.filter(photo => !seen.current.has(photo.key));
    if (!photos.length) return;
    photos.forEach(photo => seen.current.add(photo.key));
    const before = edit.current;
    setReading(true);
    void barcodeFromPhotos(photos.map(photo => photo.src)).then(code => {
      if (!mounted.current) return;
      setReading(false);
      const live = latest.current;
      if (!code || photos.some(photo => !live.sources.some(s => s.key === photo.key))) return;
      const suggested = !live.empty || edit.current !== before;
      if (!suggested) live.apply(code);
      setHit({code, suggested});
    });
  }, [sourceKeys, empty, reading]);
  return {
    hit,
    edited: () => { edit.current += 1; },
    accept: () => {
      if (!hit?.suggested) return;
      latest.current.apply(hit.code);
      setHit(null);
    },
  };
}
