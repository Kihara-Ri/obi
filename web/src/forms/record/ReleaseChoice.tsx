// A catalog-only NDL edition can keep a physical barcode after an explicit choice.
import {classify} from '../../core/lookup';
import {identityFromCandidate, sourceOf} from '../../core/release-source';
import type {ReleaseCandidate} from '../../types';
import type {ReleaseLookup} from './useReleaseLookup';

export function ReleaseChoice({candidate, lookup}: {candidate: ReleaseCandidate; lookup: ReleaseLookup}) {
  const parsed = classify(lookup.barcode);
  const barcode = lookup.mode === 'catalog' && sourceOf(candidate) === 'ndl' && !candidate.releaseInfo.barcode
    && parsed.ok && parsed.kind === 'barcode' ? parsed.value : '';
  if (!barcode) return <button type="button" className="primary rcc-add" disabled={lookup.busy}
    onClick={() => void lookup.chooseRelease(candidate)}>{identityFromCandidate(candidate).catalogKind === 'digital' ? '使用作品资料' : '选用此版本'}</button>;
  return <div className="record-release-actions">
    <button type="button" className="primary rcc-add" disabled={lookup.busy}
      onClick={() => void lookup.chooseRelease(candidate, undefined, barcode)}>确认条码 {barcode} 并选用</button>
    <button type="button" className="quiet rcc-add" disabled={lookup.busy}
      onClick={() => void lookup.chooseRelease(candidate)}>只选版本</button>
  </div>;
}
