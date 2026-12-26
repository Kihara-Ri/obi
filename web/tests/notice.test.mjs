// 顶部通知的拆分（灵动岛左翼放动作、下行放对象）与导出面板的算价示例；iOS 的 NoticeText / PriceExample 用同一组例子（ios/ObiTests/IslandNoticeTests.swift）。
import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {splitNotice, noticeWidth} = require(join(output, 'core/notice.js'));
const {priceExample} = require(join(output, 'core/price-list.js'));

test('「动作 · 对象」拆两段；没有分隔时短的当动作、长的当正文', () => {
  assert.deepEqual(splitNotice('新增 · Atom Heart Mother'), {lead: '新增', detail: 'Atom Heart Mother'});
  assert.deepEqual(splitNotice('已调回海外'), {lead: '已调回海外', detail: ''});
  assert.deepEqual(splitNotice('副本资料已变化，请重新打开清单核对。'), {lead: '', detail: '副本资料已变化，请重新打开清单核对。'});
  assert.deepEqual(splitNotice('Upload complete'), {lead: '', detail: 'Upload complete'});
  // 动作本身太长就不拆，整句放下行
  assert.deepEqual(splitNotice('这是一个很长很长的动作 · X'), {lead: '', detail: '这是一个很长很长的动作 · X'});
  assert.equal(noticeWidth('ab新'), 2.1);
});

test('算价示例取成本居中的一张，缺成本的不算；三个数与 pricing 一致', () => {
  const opt = {profit: 50, laborRate: 15, laborFee: 10};
  const rows = [{title: 'B', cost: '183.2'}, {title: 'A', cost: '100'}, {title: 'C', cost: null}];
  assert.deepEqual(priceExample(rows, opt), {title: 'A', own: 100, labor: 25, shown: 125, profit: 50, price: 175});
  assert.deepEqual(priceExample([...rows, {title: 'D', cost: '300'}], opt),
    {title: 'B', own: 183.2, labor: 37.8, shown: 221, profit: 50, price: 271});
  assert.equal(priceExample([{title: 'C', cost: ''}], opt), null);
});
