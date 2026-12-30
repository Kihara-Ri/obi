// 首页模块、演示月份和底栏图标。封面来自像素墙，金额为演示数据。
export const modules = [
  { key: 'base', name: '整理收藏', base: true, tags: ['扫码核版', '实物照片', '黑胶品相'],
    icon: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="2.5"/>' },
  { key: 'showcase', name: '收藏展示', tags: ['九种布局', '自动巡游', '自选分组'],
    icon: '<rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/>' },
  { key: 'acq', name: '购入记录', tags: ['原币金额', '当日汇率', '缺失待补'],
    icon: '<path d="M6 3h12v18l-3-2-3 2-3-2-3 2z"/><path d="M9 8h6M9 12h6M9 16h3"/>' },
  { key: 'trade', name: '二手交易', tags: ['委托定金', '合并发货', '利润'],
    icon: '<path d="M3 12V4h8l10 10-8 8z"/><circle cx="7.5" cy="7.5" r="1.3"/>' },
  { key: 'circ', name: '海外周转', off: true, needs: '含购入', tags: ['打包', '运费均摊', '在途'],
    icon: '<path d="M17.8 19.2 16 11l3.5-3.5C21 6 21.5 4 21 3c-1-.5-3 0-4.5 1.5L13 8 4.8 6.2c-.5-.1-.9.1-1.1.5l-.3.5c-.2.5-.1 1 .3 1.3L9 12l-2 3H4l-1 1 3 2 2 3 1-1v-3l3-2 3.5 5.3c.3.4.8.5 1.3.3l.5-.2c.4-.3.6-.7.5-1.2z"/>' },
];
// 演示列表：封面墙里的真实专辑，价格为演示
export const months = [
  { m: '11月', n: 2, rows: [
    { cover: 'natsukusa.png', title: '夏草が邪魔をする', artist: 'ヨルシカ', ed: '日本 · 标准塑料盒', price: '2,750', unit: '円', cny: '≈ ¥130.5', listed: true },
    { cover: 'one-last-kiss.png', title: 'One Last Kiss', artist: '宇多田ヒカル', ed: '日本 · 纸套', price: '1,320', unit: '円', cny: '≈ ¥62.6' },
  ] },
  { m: '10月', n: 2, rows: [
    { cover: 'court.png', title: 'In the Court of the Crimson King', artist: 'King Crimson', ed: '日本 · 迷你 LP 纸套', price: '待补' },
    { cover: 'life-continues.png', title: 'Life Continues', artist: '陳奕迅', ed: '中国香港 · 标准塑料盒', price: '138.00', unit: '元' },
  ] },
];
export const navIco = {
  shelf: '<path d="M4 17.5h16"/><path d="M5.5 13h13"/><rect x="3.5" y="5" width="17" height="14.5" rx="2.4"/><path d="M8 9h8"/>',
  transit: '<path d="M21 3.5 10.2 14"/><path d="M21 3.5 14.5 20.5l-4.3-6.5L3.5 9.8z"/>',
  shipping: '<path d="M20.5 8.2v8.3a2 2 0 0 1-1 1.7l-6.5 3.7a2 2 0 0 1-2 0L4.5 18.2a2 2 0 0 1-1-1.7V8.2"/><path d="M3.7 7.4 12 12l8.3-4.6M12 12v9.4"/>',
  more: '<circle cx="5.5" cy="12" r="1.3"/><circle cx="12" cy="12" r="1.3"/><circle cx="18.5" cy="12" r="1.3"/>',
};
