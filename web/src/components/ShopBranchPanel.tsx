// 购买渠道的分店面板：连锁品牌被选开时出现在品牌行下面，和品牌标签连成「文件夹标签」。
// 分店排成上下两排一起横向滑动（ShopLines，当前选中置首），末尾「＋ 新分店」展开输入框，输入框前固定品牌名，存成「品牌 + 空格 + 分店」。
// 换品牌时分店行按品牌 key 重新挂载并淡入；面板本身的展开 / 收起由外层 Collapse 负责。
import {useEffect, useRef} from 'react';
import type {Ref} from 'react';
import type {Group, Shop} from '../core/shop-groups';
import {branchLabel, chipWidth, normShop} from '../core/shop-groups';
import {Collapse} from './ui/Collapse';
import {ShopNameInput} from './ShopNameInput';
import {ShopLines} from './ShopLines';

export function ShopBranchPanel({group, shops, current, typing, draft, inputRef, onPick, onStartTyping, onDraft, onCommit}: {
  group: Group;
  inputRef: Ref<HTMLInputElement>;
  shops: Shop[];
  current: string;
  typing: boolean;
  draft: string;
  onPick: (name: string) => void;
  onStartTyping: () => void;
  onDraft: (v: string) => void;
  onCommit: () => void;
}) {
  const row = useRef<HTMLDivElement>(null);
  // 换品牌或新增分店后回到最左：当前选中的分店排在第一个
  useEffect(() => { row.current?.scrollTo({left: 0}); }, [group.key, shops[0]?.name]);
  return (
    <div className="shop-panel">
      <ShopLines className="shop-branch-row" key={group.key} ref={row} label={`${group.label} 分店`} items={[...shops, null]}
        width={s => chipWidth(s ? branchLabel(s.name, group.aliases) : '＋ 新分店')} render={s => {
          if (!s) return <button type="button" key="+" className={`chip quiet${typing ? ' on' : ''}`} aria-expanded={typing}
            onMouseDown={e => e.preventDefault()} onClick={onStartTyping}>＋ 新分店</button>;
          const on = normShop(s.name) === current;
          return <button type="button" key={normShop(s.name)} data-shop={normShop(s.name)} className={`chip${on ? ' on' : ''}`}
            aria-pressed={on} onClick={() => onPick(s.name)}>{branchLabel(s.name, group.aliases)}</button>;
        }}/>
      <Collapse open={typing}>
        <label className="shop-new-branch">
          <span className="shop-new-prefix">{group.label}</span>
          <ShopNameInput inputRef={inputRef} value={draft} label={`${group.label} 新分店名称`} placeholder="分店名，如 吉祥寺店"
            onDraft={onDraft} onCommit={onCommit}/>
        </label>
      </Collapse>
    </div>
  );
}
