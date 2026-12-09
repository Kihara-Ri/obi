// 设置页列表的线性图标（同一套笔画，颜色随 currentColor，尺寸由 .sg-icon 定）。
import type {ReactElement} from 'react';

const ico = (d: ReactElement) => <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8"
  strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">{d}</svg>;

export const SI = {
  vinyl: ico(<><circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1"/></>),
  disc: ico(<><circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="2.5"/><path d="M12 3a9 9 0 0 1 9 9"/></>),
  note: ico(<><path d="M9 18V5l11-2v13"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/></>),
  library: ico(<><path d="M3 21h18M5 21V10M9 21V10M15 21V10M19 21V10M2 10l10-6 10 6z"/></>),
  cube: ico(<><path d="M3 7.5 12 3l9 4.5v9L12 21l-9-4.5z"/><path d="M3 7.5 12 12l9-4.5M12 12v9"/></>),
  plug: ico(<><path d="M9 7V3M15 7V3M7 7h10v4a5 5 0 0 1-10 0zM12 16v5"/></>),
  tag: ico(<><path d="M4 12V4h8l8 8-8 8z"/><circle cx="8" cy="8" r="1.2"/></>),
  rate: ico(<><path d="M7 4l5 7 5-7M12 11v9M8 13h8M8 16.5h8"/></>),
  bubble: ico(<><path d="M4 5h16v11H9l-5 4z"/></>),
  list: ico(<><path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1"/><circle cx="4.5" cy="12" r="1"/><circle cx="4.5" cy="18" r="1"/></>),
  table: ico(<><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 10h18M9 10v10"/></>),
  receipt: ico(<><path d="M6 3h12v18l-3-2-3 2-3-2-3 2z"/><path d="M9 8h6M9 12h6"/></>),
  trash: ico(<><path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14"/></>),
  history: ico(<><path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5M12 7v5l3 3"/></>),
  restore: ico(<><path d="M12 3v12M7.5 10.5 12 15l4.5-4.5M5 20h14"/></>),
  shield: ico(<><path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/></>),
  exit: ico(<><path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10"/></>),
  phone: ico(<><rect x="7" y="2.5" width="10" height="19" rx="2.5"/><path d="M11 18.5h2"/></>),
  update: ico(<><path d="M20 12a8 8 0 1 1-2.3-5.7L20 8.5"/><path d="M20 4v4.5h-4.5"/></>),
  box: ico(<><rect x="3" y="7" width="18" height="13" rx="2"/><path d="M3 11h18M8 3h8l2 4H6z"/></>),
};
