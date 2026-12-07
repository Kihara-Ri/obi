// 购买渠道字段（2026-12-02 重做）：两层横滑，每层排成上下两排一起滑（ShopLines）。上层是品牌（按购买次数），连锁品牌点开后在下面出现分店面板，
// 被点开的品牌标签向下延伸、和面板连成文件夹标签，表示分店从属于它；单店品牌直接选中。
// 当前值即使不在历史里（刚加的新分店）也归进所属品牌；「＋ 新店铺」输入时模糊匹配已有店铺。
// 店铺数据与同店不同写法归并见 core/shop-groups，品牌图标见 shopIcons.ts，分店面板见 ShopBranchPanel。
import {focusInPlace} from './ui/KeyboardFocus/useInPlaceFields';
import {useEffect, useLayoutEffect, useMemo, useRef, useState} from 'react';
import {flushSync} from 'react-dom';
import type {AlbumRecord} from '../types';
import {SHOP_ICONS} from './shopIcons';
import {branchName, brandsFromKeys, chipWidth, groupShops, leadFirst, matchShops, mergeShops, normShop} from '../core/shop-groups';
import type {Group} from '../core/shop-groups';
import {captureRects, playFlip} from '../core/flip';
import type {Rects} from '../core/flip';
import {Collapse} from './ui/Collapse';
import {ShopBranchPanel} from './ShopBranchPanel';
import {ShopNameInput} from './ShopNameInput';
import {ShopLines} from './ShopLines';
import {useShopBrands} from './useShopBrands';
import {PersonIco} from './icons';
import {isPrivateChannel} from '../core/channels';
import type {ShopBrand} from './useShopBrands';
import './ShopField.css';

const BRANDS = brandsFromKeys(SHOP_ICONS.map(([keys]) => keys));

export function ShopMark({name, brands}: {name: string; brands?: Record<string, ShopBrand>}) {
  const s = (name || '').toLowerCase();
  for (const [keys, src] of SHOP_ICONS) {
    if (keys.split('|').some(k => s.includes(k))) return <img data-no-reveal src={src} alt=""/>;
  }
  const icon = brands?.[normShop(name)]?.icon;
  if (icon && icon.startsWith('/api/shop-brand-icon/')) return <img data-no-reveal src={icon} alt=""/>;
  if (isPrivateChannel(name)) return <span className="shop-letter shop-person">{PersonIco}</span>;
  const ch = [...(name || '').trim()][0];
  return ch ? <span className="shop-letter">{ch.toUpperCase()}</span> : null;
}

export function ShopField({value, records, defaultShop, onChange}: {
  value: string;
  records: AlbumRecord[];
  defaultShop: string;
  onChange: (v: string) => void;
}) {
  // shop：新店铺；branch：在打开的品牌下新增分店。输入期间不把半截店名并进分组，提交后才归位
  const [typing, setTyping] = useState<null | 'shop' | 'branch'>(null);
  const [draft, setDraft] = useState('');
  const before = useRef('');
  const groups = useMemo(() => groupShops(mergeShops(records.map(r => r.location || ''),
    [defaultShop, typing ? '' : value]), BRANDS), [records, defaultShop, value, typing]);
  const current = normShop(value);
  const groupOf = (name: string) => groups.find(g => g.shops.some(s => normShop(s.name) === normShop(name)));
  const [open, setOpen] = useState<string | null>(() => {
    const g = groupShops(mergeShops(records.map(r => r.location || ''), [defaultShop, value]), BRANDS)
      .find(x => x.shops.length > 1 && x.shops.some(s => normShop(s.name) === current));
    return g ? g.key : null;
  });
  const [lead, setLead] = useState(value); // 分店面板置首的店：打开时的当前值或刚加的新分店，点选分店不重排
  const openGroup = groups.find(g => g.key === open && g.shops.length > 1) ?? null;
  const shown = useRef<Group | null>(null); // 收起动画期间继续显示刚才的分店
  if (openGroup) shown.current = openGroup;
  const root = useRef<HTMLDivElement>(null);
  const flip = useRef<Rects | null>(null);
  const chips = () => root.current ? captureRects(root.current.querySelectorAll('.shop-brand-row .chip, .shop-branch-row .chip')) : new Map();
  useLayoutEffect(() => { if (flip.current) { playFlip(flip.current); flip.current = null; } });

  const brands = useShopBrands();
  const status = brands.map[current]?.status;

  // 打开的品牌（或当前所选品牌）滚进可见范围
  useEffect(() => {
    const row = root.current?.querySelector<HTMLElement>('.shop-brand-row');
    const key = open ?? groupOf(value)?.key;
    const chip = key ? row?.querySelector<HTMLElement>(`[data-key="${CSS.escape(key)}"]`) : null;
    if (!row || !chip) return;
    const left = chip.getBoundingClientRect().left - row.getBoundingClientRect().left + row.scrollLeft;
    if (left < row.scrollLeft || left + chip.offsetWidth > row.scrollLeft + row.clientWidth) {
      row.scrollTo({left: Math.max(0, left - 16), behavior: 'smooth'});
    }
  }, [open]);

  const branchInput = useRef<HTMLInputElement>(null);
  const shopInput = useRef<HTMLInputElement>(null);
  const pick = (name: string) => { onChange(name); setTyping(null); setDraft(''); };
  // 输入到一半去点别的品牌：放弃输入，回到输入前的店
  const abandon = () => { if (typing) { onChange(before.current); setTyping(null); setDraft(''); } };
  const tapBrand = (g: Group) => {
    abandon();
    if (g.shops.length > 1) {
      if (open !== g.key) setLead(value);
      setOpen(open === g.key ? null : g.key);
    } else { pick(g.shops[0].name); setOpen(null); }
  };
  const startTyping = (kind: 'shop' | 'branch') => {
    if (typing === kind) return;
    before.current = typing ? before.current : value;
    flip.current = chips(); // 输入期间当前值暂不入组，其余标签顺势挪位
    // 在点按手势内同步展开并聚焦，iOS 才会弹出键盘；手机抽屉里走就地输入的平滑对齐
    flushSync(() => {
      setDraft('');
      setTyping(kind);
      if (kind === 'shop') setOpen(null);
    });
    focusInPlace((kind === 'shop' ? shopInput : branchInput).current);
  };
  const editDraft = (v: string) => {
    setDraft(v);
    const name = typing === 'branch' && shown.current ? branchName(shown.current.label, v, shown.current.aliases) : v.trim();
    onChange(name || before.current);
  };
  const commit = () => {
    if (!typing) return;
    const name = draft.trim() ? value : '';
    if (typing === 'shop' && name) {
      // 和已有店铺同名（忽略空白 / 大小写）就用已有写法；只是部分匹配则留在输入状态，让人从候选里点或确认新店
      const same = groups.flatMap(g => g.shops.map(s => ({g, s}))).find(x => normShop(x.s.name) === normShop(name));
      if (same) { takeMatch(same.g, same.s.name); return; }
      if (matchShops(groups, draft).length) return;
    }
    flip.current = chips();
    setTyping(null);
    setDraft('');
    if (!name) { onChange(before.current); return; }
    setLead(name);
    if (typing === 'shop') {
      const g = groupShops(mergeShops(records.map(r => r.location || ''), [defaultShop, name]), BRANDS)
        .find(x => x.shops.length > 1 && x.shops.some(s => normShop(s.name) === normShop(name)));
      setOpen(g ? g.key : null);
    }
  };
  const matches = typing === 'shop' ? matchShops(groups, draft) : [];
  const takeMatch = (g: Group, name: string) => {
    flip.current = chips();
    pick(name);
    setLead(name);
    setOpen(g.shops.length > 1 ? g.key : null);
  };
  const panel = shown.current;

  return (
    <div className="row stack shop-field" ref={root}>
      <label id="shop-label">购买渠道</label>
      <ShopLines className="shop-brand-row" labelledBy="shop-label" items={[...groups, null]}
        width={g => g ? chipWidth(g.label, g.shops.length > 1 ? 43 : 22) : chipWidth('＋ 新店铺')}
        bottom={g => !!g && g.shops.length > 1} render={g => {
          if (!g) return <button type="button" key="+" className={`chip quiet${typing === 'shop' ? ' on' : ''}`} aria-expanded={typing === 'shop'}
            onMouseDown={e => e.preventDefault()} onClick={() => startTyping('shop')}>＋ 新店铺</button>;
          const multi = g.shops.length > 1;
          const holds = g.shops.some(s => normShop(s.name) === current);
          const tab = multi && open === g.key;
          const cls = tab ? ' is-tab' : multi ? (holds ? ' holds' : '') : (holds ? ' on' : '');
          return <button type="button" key={g.key} data-key={g.key} className={`chip${cls}`}
            aria-pressed={multi ? undefined : holds} aria-expanded={multi ? tab : undefined}
            aria-controls={multi ? 'shop-panel' : undefined} onClick={() => tapBrand(g)}>
            <ShopMark name={g.label} brands={brands.map}/>{g.label}
            {multi ? <span className="chip-count" aria-hidden="true">{g.shops.length}</span> : null}
          </button>;
        }}/>
      <Collapse open={!!openGroup} id="shop-panel">
        {panel ? <ShopBranchPanel group={panel} shops={leadFirst(panel.shops, lead)} current={current}
          typing={typing === 'branch'} draft={typing === 'branch' ? draft : ''} inputRef={branchInput} onPick={pick}
          onStartTyping={() => startTyping('branch')} onDraft={editDraft} onCommit={commit}/> : null}
      </Collapse>
      <Collapse open={typing === 'shop'}>
        <ShopNameInput inputRef={shopInput} className="shop-input" value={typing === 'shop' ? draft : ''} label="新店铺名称"
          placeholder="店铺名称，可搜已有店铺" onDraft={editDraft} onCommit={commit}/>
        <Collapse open={matches.length > 0}><div className="shop-scroll shop-match-row" aria-label="已有店铺">
          {matches.map(({group, shop}) => <button type="button" key={shop.name} className="chip"
            onMouseDown={e => e.preventDefault()} onClick={() => takeMatch(group, shop.name)}>
            <ShopMark name={shop.name} brands={brands.map}/>{shop.name}</button>)}
        </div></Collapse>
      </Collapse>
      {status === 'pending' ? <small className="shop-discovery-hint">识别图标中…</small> : null}
      {status === 'unavailable' ? <button type="button" className="shop-discovery-retry quiet" onClick={() => void brands.retry(value)}>重试识别图标</button> : null}
    </div>
  );
}
