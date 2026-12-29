import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';
import {compiledSources} from './helpers/compiled-sources.mjs';

const {output, require} = compiledSources();
const {indistinctGroup, commonDate, mergeGroup, groupPressing, undeterminedRegion} = require(join(output, 'core/release-group.js'));

const cand = (id, country, releaseDate, extra = {}) => ({id, title: 'Modern Vampires of the City', artist: 'Vampire Weekend',
  identifierMatch: true, url: '', releaseInfo: {barcode: '634904055622', catalogNumber: 'XLCD 556', label: 'XL Recordings',
    format: 'CD', country, releaseDate, ...extra}});

test('同码同编号同厂牌、只差地区日期的候选归为一组', () => {
  const list = [cand('a', 'AU', '2013-05-10'), cand('b', 'GB', '2013-05-06'), cand('c', 'US', '2013-05-14')];
  assert.deepEqual(indistinctGroup(list).map(c => c.id), ['a', 'b', 'c']);
  // 厂牌或介质不同的是可分辨的版本，不进组
  const mixed = [...list.slice(0, 2), cand('d', 'JP', '2013-05-08', {label: 'Hostess'}), cand('e', 'DE', '2013', {format: '12" Vinyl'})];
  assert.deepEqual(indistinctGroup(mixed).map(c => c.id), ['a', 'b']);
  // 资料完全一样（看不出差在哪）、只有一个、或没有条码编号：不提供
  assert.deepEqual(indistinctGroup([cand('a', 'GB', '2013'), cand('b', 'GB', '2013')]), []);
  assert.deepEqual(indistinctGroup(list.slice(0, 1)), []);
  assert.deepEqual(indistinctGroup([cand('a', 'AU', '', {barcode: '', catalogNumber: ''}), cand('b', 'GB', '', {barcode: '', catalogNumber: ''})]), []);
});

test('日期只留共有部分', () => {
  assert.equal(commonDate(['2013-05-10', '2013-05-06', '2013-05-14']), '2013-05');
  assert.equal(commonDate(['2013-05-10', '2013-06-01']), '2013');
  assert.equal(commonDate(['2014-01-01', '2013-12-30']), '');
  assert.equal(commonDate(['2013-05-10', '']), '');
  assert.equal(commonDate(['2013-05-10', '2013-05-10']), '2013-05-10');
  assert.equal(commonDate(['', '']), '');
});

test('按同一版保存：清空国家，记下候选地区与其余条目', () => {
  const list = [cand('a', 'AU', '2013-05-10'), cand('b', 'GB', '2013-05-06'), cand('c', 'US', '2013-05-14')];
  const info = mergeGroup({...list[0].releaseInfo, tracklist: ['Obvious Bicycle']}, list[0], list);
  assert.equal(info.country, '');
  assert.equal(info.releaseDate, '2013-05');
  assert.equal(info.regionCandidates, 'AU / GB / US');
  assert.equal(info.alternateReleaseIds, 'b / c');
  assert.deepEqual(info.tracklist, ['Obvious Bicycle']);
  assert.equal(undeterminedRegion(info), '未细分（澳大利亚 / 英国 / 美国）');
  assert.equal(undeterminedRegion({country: 'GB'}), '');
});

test('日版 / 外版只在整组一致时归类', () => {
  assert.equal(groupPressing([cand('a', 'AU', ''), cand('b', 'GB', '')]), '外版');
  assert.equal(groupPressing([cand('a', 'JP', '1'), cand('b', 'JP', '2')]), '日版');
  assert.equal(groupPressing([cand('a', 'JP', ''), cand('b', 'GB', '')]), '');
  assert.equal(groupPressing([cand('a', '', ''), cand('b', 'GB', '')]), '');
});

test('列表地区：同版多地区写完整地区名称，超过三个写「多地区」', () => {
  const {displayRegion} = require(join(output, 'core/release-metadata.js'));
  assert.equal(displayRegion('', '外版', 'AU / GB / US'), '澳大利亚 / 英国 / 美国');
  assert.equal(displayRegion('', '', 'SE / JP'), '瑞典 / 日本');
  assert.equal(displayRegion('', '', 'AU / GB / US / DE'), '多地区');
  assert.equal(displayRegion('GB', '', 'AU / GB'), '英国');
  assert.equal(displayRegion('', '外版', ''), '地区待核对');
  assert.equal(displayRegion('', '', 'UK / GB / US / US'), '英国 / 美国');
});
