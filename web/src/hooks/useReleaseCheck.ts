// 艺人页打开后，按副本的发行版 ID（没有则条码）分批向服务端核对所属作品（每批约 10 张，来源节流）。
// 核对结果在服务端缓存，下次打开零等待。来源繁忙（MusicBrainz 常见 503）时自动等待重试，
// 连续失败 4 次停下并标 failed，界面给「重试」；核对不完的副本按专辑名留在「待确认」。
import {useCallback, useEffect, useRef, useState} from 'react';
import {artistsApi, isAbort} from '../core/artists';
import type {ReleaseCheckResponse, ReleaseCheckStatus} from '../core/artists';

const RETRY_WAIT_MS = [6000, 15000, 30000];

const idle: ReleaseCheckStatus = {left: null, retrying: false, failed: false};

function wait(ms: number, signal: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    const t = setTimeout(resolve, ms);
    signal.addEventListener('abort', () => { clearTimeout(t); reject(new DOMException('aborted', 'AbortError')); }, {once: true});
  });
}

export function useReleaseCheck(artist: string, onResult: (res: ReleaseCheckResponse) => void) {
  const [status, setStatus] = useState<ReleaseCheckStatus>(idle);
  const running = useRef(false);
  const lastLeft = useRef(0);
  const ctl = useRef<AbortController | null>(null);
  const latest = useRef(onResult);
  latest.current = onResult;
  useEffect(() => () => ctl.current?.abort(), []);

  const run = useCallback(async (pending: number) => {
    if (!pending || running.current) return;
    running.current = true;
    ctl.current = new AbortController();
    const signal = ctl.current.signal;
    let left = pending;
    let failures = 0;
    setStatus({left, retrying: false, failed: false});
    try {
      while (left > 0) {
        let res: ReleaseCheckResponse | null = null;
        try {
          res = await artistsApi.releaseCheck(artist, signal);
          latest.current(res);
        } catch (err) {
          if (isAbort(err)) throw err;
        }
        if (res && !res.error && res.pendingReleaseChecks < left) {
          failures = 0;
          left = res.pendingReleaseChecks;
          setStatus({left: left || null, retrying: false, failed: false});
          continue;
        }
        if (res && !res.error) break;  // 没有进展也没有错误：不再空转
        if (res) left = res.pendingReleaseChecks;
        if (failures >= RETRY_WAIT_MS.length) {
          lastLeft.current = left;
          setStatus({left, retrying: false, failed: true});
          return;
        }
        setStatus({left, retrying: true, failed: false});
        await wait(RETRY_WAIT_MS[failures++], signal);
      }
      setStatus(idle);
    } catch (err) {
      if (!isAbort(err)) setStatus(idle);
    } finally {
      running.current = false;
    }
  }, [artist]);

  const retry = useCallback(() => { void run(lastLeft.current); }, [run]);
  return {status, run, retry};
}
