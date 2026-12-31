// 各资料库这次查得怎样：有库没连上时逐个列出，失败的可以单独重试。
import {SOURCE_NAME} from '../../core/release-flow';

export const sourceFailed = (state: string) => state !== 'found' && state !== 'none';

export function SourceRows({sources, retrying, onRetry}: {
  sources: Record<string, string>; retrying: string; onRetry: (source: string) => void;
}) {
  return <ul className="lookup-sources" aria-label="各资料库结果">
    {Object.entries(sources).map(([key, state]) => {
      const failed = sourceFailed(state), name = SOURCE_NAME[key] ?? key;
      return <li key={key} className={failed ? 'is-failed' : ''}>
        <b aria-hidden="true">{failed ? '!' : '✓'}</b>
        <span>{name}　{failed ? state.replace(name, '').trim() : state === 'found' ? '有结果' : '没有'}</span>
        {failed ? <button type="button" className="quiet" disabled={!!retrying} onClick={() => onRetry(key)}>
          {retrying === key ? '重试中…' : '只重试这个'}</button> : null}
      </li>;
    })}
  </ul>;
}
