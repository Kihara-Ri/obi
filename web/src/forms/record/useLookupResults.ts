// 查询结果的去留：各资料库这次查得怎样（单库重试用），以及选定版本前的那批结果（选错时原样回去，不用重查）。
import {useRef, useState, type Dispatch, type MutableRefObject, type SetStateAction} from 'react';
import type {FlowEvent, LookupState, Outcome, QueryKind} from '../../core/release-flow';
import type {ReleaseCandidate} from '../../types';

interface Previous {list: ReleaseCandidate[]; outcome: Outcome; chosen: string}
interface Deps {
  sequence: MutableRefObject<number>; mode: QueryKind;
  request: (kind: QueryKind, value: string, seq: number, source?: string) => Promise<{outcome: Outcome; candidates: ReleaseCandidate[]} | null>;
  setCandidates: Dispatch<SetStateAction<ReleaseCandidate[]>>; dispatch: Dispatch<FlowEvent>;
}

export function useLookupResults() {
  const [sources, setSources] = useState<Record<string, string>>({});
  const [retrying, setRetrying] = useState('');
  const [previous, setPrevious] = useState<Previous | null>(null);
  const queried = useRef<{kind: QueryKind; value: string} | null>(null);

  const clear = () => { setSources({}); setRetrying(''); setPrevious(null); queried.current = null; };
  const settle = () => setRetrying('');
  const record = (kind: QueryKind, value: string, next: Record<string, string>) => { queried.current = {kind, value}; setSources(next); };
  const hold = (state: LookupState, list: ReleaseCandidate[], chosen: string) => {
    if (state.phase === 'choosing') setPrevious({list, chosen, outcome: {kind: 'found', count: state.count, note: state.note, lead: state.lead}});
  };

  const actions = ({sequence, mode, request, setCandidates, dispatch}: Deps) => ({
    /** 只重试没连上的那个资料库；已经拿到的结果保留。 */
    retrySource: async (source: string) => {
      const last = queried.current;
      if (!last || retrying) return;
      const seq = sequence.current;
      setRetrying(source);
      const got = await request(last.kind, last.value, seq, source);
      if (seq !== sequence.current) return;
      setRetrying('');
      if (!got || got.outcome.kind === 'invalid' || got.outcome.kind === 'unavailable' && !got.candidates.length) return;
      setCandidates(got.candidates);
      dispatch({type: 'result', kind: last.kind, outcome: got.outcome});
    },
    /** 回到选定前的那批结果（不联网）。 */
    back: () => {
      if (!previous) return;
      setCandidates(previous.list);
      dispatch({type: 'result', kind: mode, outcome: previous.outcome});
    },
    /** 收起列表、保留当前版本。 */
    keepPicked: () => { dispatch({type: 'reset'}); setCandidates([]); },
  });

  return {sources, retrying, previous, clear, settle, record, hold, actions};
}
