// 展示灯箱封底（AlbumBackCover）与卡片下方规格签：只印已核对的事实；黑胶封底分面、规格签多一格「规格」。
import assert from 'node:assert/strict';
import {join} from 'node:path';
import {test} from 'node:test';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {compiledSources} from './helpers/compiled-sources.mjs';

const {output, require} = compiledSources();
const {albumBackFacts, albumCatalog, albumYear, trackSides} = require(join(output, 'core/album-back.js'));
const {AlbumBackCover} = require(join(output, 'components/AlbumBackCover.js'));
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

test('year falls back to release date and rejects junk', () => {
  assert.equal(albumYear({releaseInfo: {releaseDate: '1998-04-01'}}), '1998');
  assert.equal(albumYear({releaseYear: '未知'}), '');
});

test('catalog number only from a verified release, first of repeated values', () => {
  assert.equal(albumCatalog(base), '');
  assert.equal(albumCatalog({...base, releaseInfo: {catalogNumber: 'TOCP-1'}}), '', 'unbound release stays pending');
  assert.equal(albumCatalog({...verified, releaseInfo: {...verified.releaseInfo, catalogNumber: 'TOCP-0002 / TOCP-0002'}}), 'TOCP-0002');
});

const vinyl = {...verified, version: 'Gatefold', vinyl: {size: '12', speed: '33'}, releaseInfo: {...verified.releaseInfo,
  media: [{position: 1, format: '12" Vinyl', title: '', tracks: [
    {number: 'A1', position: 1, title: 'One of These Days', lengthMs: 357000}, {number: 'A2', position: 2, title: 'A Pillow of Winds', lengthMs: 310000},
    {number: 'B1', position: 3, title: 'Echoes', lengthMs: 1411000}]}]}};

test('vinyl backs split tracks by side, CD backs keep spines', () => {
  assert.deepEqual(trackSides([{no: 'A1'}, {no: 'A2'}, {no: 'B1'}]).map(s => [s.side, s.tracks.length]), [['A', 2], ['B', 1]]);
  assert.deepEqual(trackSides([{no: '1-A1'}, {no: '2-C1'}]).map(s => s.tracks[0].no), ['A1', 'C1']);
  assert.equal(trackSides([{no: '01'}, {no: '02'}]), null);
  assert.equal(trackSides([{no: 'A1'}, {no: 'A2'}]), null, 'one side alone is just a list');
  const html = renderToStaticMarkup(createElement(AlbumBackCover, {record: vinyl, liked: false}));
  assert.match(html, /album-back is-vinyl/);
  assert.match(html, /SIDE A.*SIDE B/);
  assert.doesNotMatch(html, /album-back-spine/);
  assert.match(renderToStaticMarkup(createElement(AlbumBackCover, {record: verified, liked: false})), /album-back-spine is-left/);
});

test('caption: CD has three cells, vinyl adds a 规格 cell, no 侧标; only pending copies get a button', () => {
  const pending = renderToStaticMarkup(createElement(GalleryFocusCaption, {record: {...base, obi: '带侧标'}, flipped: false, onVerify() {}}));
  assert.deepEqual([...pending.matchAll(/<dt>(.*?)<\/dt>/g)].map(m => m[1]), ['地区', '包装', '编号']);
  assert.doesNotMatch(pending, /侧标/);
  assert.match(pending, /<button[^>]*gallery-focus-verify[^>]*>未核对 ›<\/button>/);
  const done = renderToStaticMarkup(createElement(GalleryFocusCaption, {record: verified, flipped: true, onVerify() {}}));
  assert.match(done, /TOCP-0000/);
  assert.doesNotMatch(done, /<button/);
  const lp = renderToStaticMarkup(createElement(GalleryFocusCaption, {record: vinyl, flipped: false, onVerify() {}}));
  assert.deepEqual([...lp.matchAll(/<dt>(.*?)<\/dt>/g)].map(m => m[1]), ['地区', '规格', '包装', '编号']);
  assert.match(lp, /<dt>规格<\/dt><dd>12″ · 33⅓<\/dd>/);
});
