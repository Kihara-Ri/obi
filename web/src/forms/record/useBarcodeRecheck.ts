// Typing a barcode can try the old binding first. Only the current edit may start a fallback lookup.
import {useEffect, type MutableRefObject, type RefObject} from 'react';
import {api} from '../../core/api';
import {gs1Valid} from '../../core/lookup';

const VALID_BARCODE = /^(?:\d{8}|\d{12,14})$/;
export function barcodeError(value: string, incomplete = '条码需 8、12、13 或 14 位数字'): string {
  if (!VALID_BARCODE.test(value)) return incomplete;
  return gs1Valid(value) ? '' : '条码校验位不对，请核对是否输错了一位';
}

interface Recheck {
  barcode: string; pending: boolean; verified: MutableRefObject<string>;
  sequence: MutableRefObject<number>; abort: MutableRefObject<AbortController | null>;
  formRef: RefObject<HTMLFormElement | null>;
  isSearching: () => boolean; setBusy: (value: boolean) => void;
  onVerified: (barcode: string, id: string, barcodeConfirmedByUser?: string) => void;
  onInvalid: (text: string) => void; search: (barcode: string) => void;
}

export function useBarcodeRecheck({barcode, pending, verified, sequence, abort, formRef, ...d}: Recheck) {
  useEffect(() => {
    if (!pending) return;
    const scheduled = sequence.current;
    const timer = window.setTimeout(async () => {
      if (sequence.current !== scheduled || d.isSearching()) return;
      const error = !barcode ? '条码已清空，可改用编号确认版本' : barcodeError(barcode, '请输入完整条码（8、12、13 或 14 位）');
      if (error) { d.onInvalid(error); return; }
      const releaseId = verified.current;
      if (releaseId) {
        const seq = ++sequence.current;
        const controller = abort.current = new AbortController();
        const current = () => sequence.current === seq && !!formRef.current?.isConnected;
        d.setBusy(true);
        try {
          const check = await api<{barcodeConfirmedByUser?: string}>('catalog/barcode/verify', {barcode, releaseId}, {signal: controller.signal});
          if (current()) d.onVerified(barcode, releaseId, check.barcodeConfirmedByUser);
          return;
        } catch {
          if (!current()) return;
        }
      }
      d.search(barcode);
    }, 550);
    return () => window.clearTimeout(timer);
  }, [barcode, pending]);
}
