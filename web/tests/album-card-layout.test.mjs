// 展示灯箱封底（AlbumBackCover）与侧标（AlbumObi）：只印已核对的事实，侧标只给明确带侧标的副本。
import assert from 'node:assert/strict';
import {join} from 'node:path';
import {test} from 'node:test';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {compiledSources} from './helpers/compiled-sources.mjs';

const {output, require} = compiledSources();
const {albumBackFacts, albumCatalog, albumYear, hasObi, drawObi} = require(join(output, 'core/album-back.js'));
const {AlbumBackCover} = require(join(output, 'components/AlbumBackCover.js'));
const {AlbumObi} = require(join(output, 'components/AlbumObi.js'));
const {GalleryFocusCaption} = require(join(output, 'components/GalleryFocusCaption.js'));

const base = {id: 'r1', title: 'Meddle', artist: 'Pink Floyd', status: 'domestic', version: 'Jewel Case', obi: '', releaseYear: '1971'};
const verified = {...base, releaseInfo: {musicBrainzReleaseId: 'mb-1', catalogNumber: 'TOCP-0000', label: 'Label', barcode: '4988006000000',
  media: [{position: 1, format: 'CD', title: '', tracks: [
    {position: 1, title: 'One of These Days', lengthMs: 357000}, {position: 2, title: 'A Pillow of Winds', lengthMs: 310000}]}]}};

test('unverified copies print only physical facts and a pending note', () => {
  const facts = albumBackFacts(base);
  assert.equal(facts.pending, true);
  assert.deepEqual(facts.tracks, []);
  assert.equal(facts.barcode, '');
  assert.equal(facts.imprint, '');
  assert.match(facts.physical, /^CD/);
  const html = renderToStaticMarkup(createElement(AlbumBackCover, {record: base, liked: false}));
  assert.match(html, /曲目待核对/);
  assert.match(html, /未记日期/);
  assert.doesNotMatch(html, /album-back-track"/);
});

test('verified copies print tracks, barcode, imprint and total', () => {
  const facts = albumBackFacts(verified);
  assert.equal(facts.pending, false);
  assert.deepEqual(facts.tracks.map(t => [t.no, t.duration]), [['01', '5:57'], ['02', '5:10']]);
  assert.equal(facts.imprint, 'TOCP-0000 · Label');
  assert.equal(facts.summary, '℗ 1971 · 2 首 · 11:07');
  const html = renderToStaticMarkup(createElement(AlbumBackCover, {record: verified, liked: true, collectedAt: '2026-11-03'}));
  assert.match(html, /One of These Days/);
  assert.match(html, /4988006000000/);
  assert.match(html, /珍藏/);
  assert.match(html, /2026\.11\.03/);
  assert.doesNotMatch(html, /曲目待核对/);
});

test('missing durations drop the total instead of guessing', () => {
  const r = {...verified, releaseInfo: {...verified.releaseInfo, media: [], tracklist: ['First', 'Second']}};
  assert.equal(albumBackFacts(r).summary, '℗ 1971 · 2 首');
});

test('obi only for copies explicitly marked 带侧标', () => {
  assert.equal(hasObi({obi: '带侧标'}), true);
  assert.equal(hasObi({obi: '无侧标'}), false);
  assert.equal(hasObi({obi: ''}), false);
  assert.equal(hasObi({}), false);
  // 自己上传的实拍封面里通常已有真侧标，不再叠画
  assert.equal(drawObi({obi: '带侧标', coverSource: {title: '', artist: '', provider: 'upload'}}), false);
  assert.equal(drawObi({obi: '带侧标', coverSource: {title: '', artist: '', provider: 'iTunes'}}), true);
});

test('year falls back to release date and rejects junk', () => {
  assert.equal(albumYear({releaseInfo: {releaseDate: '1998-04-01'}}), '1998');
  assert.equal(albumYear({releaseYear: '未知'}), '');
});

test('catalog number only from a verified release, first of repeated values', () => {
  assert.equal(albumCatalog(base), '');
  assert.equal(albumCatalog({...base, releaseInfo: {catalogNumber: 'TOCP-1'}}), '', 'unbound release stays pending');
  assert.equal(albumCatalog({...verified, releaseInfo: {...verified.releaseInfo, catalogNumber: 'TOCP-0002 / TOCP-0002'}}), 'TOCP-0002');
});

test('obi prints the verified catalog number, otherwise the year', () => {
  const obi = {...verified, obi: '带侧标'};
  assert.match(renderToStaticMarkup(createElement(AlbumObi, {record: obi})), /album-obi-code is-code">TOCP-0000</);
  const pending = renderToStaticMarkup(createElement(AlbumObi, {record: {...base, obi: '带侧标'}}));
  assert.match(pending, /album-obi-code">1971</);
  assert.doesNotMatch(pending, /TOCP/);
});

test('caption spec label keeps four cells and only pending copies get a button', () => {
  const pending = renderToStaticMarkup(createElement(GalleryFocusCaption, {record: {...base, obi: '无侧标'}, flipped: false, onVerify() {}}));
  assert.equal((pending.match(/<dt>/g) || []).length, 4);
  assert.match(pending, /<dt>侧标<\/dt><dd>无<\/dd>/);
  assert.match(pending, /<button[^>]*gallery-focus-verify[^>]*>未核对 ›<\/button>/);
  const done = renderToStaticMarkup(createElement(GalleryFocusCaption, {record: {...verified, obi: '带侧标'}, flipped: true, onVerify() {}}));
  assert.equal((done.match(/<dt>/g) || []).length, 4);
  assert.match(done, /gallery-focus-swatch/);
  assert.match(done, /TOCP-0000/);
  assert.doesNotMatch(done, /<button/);
});
