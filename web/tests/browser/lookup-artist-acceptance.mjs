// 查询页的文字搜索（2026-12-08 用户：查询做成和找专辑里的一样）：手机视口下搜艺人名，直接进这位艺人的作品，
// 按分类切换，作品点开看版本；专辑搜索繁忙（503）时不整页报错，「其他结果」里有提示和「重试」，重试后专辑也出来。
// 资料库接口全部在测试里拦截（不连外网）。
import assert from 'node:assert/strict';
import {mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {chromium, devices} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
mkdirSync(output, {recursive: true});

const KATE = {mbid: 'a1', name: 'Kate Bush', type: 'Person', area: 'United Kingdom', disambiguation: null};
const work = (mbid, title, category, primaryType) => ({mbid, title, firstReleaseDate: '1985-09-16', primaryType, secondaryTypes: [],
  category, artistMbids: ['a1'], sourceUrl: ''});

const browser = await chromium.launch();
try {
  const page = await fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width: 390, height: 844}})).newPage();
  const errors = [], versions = [];
  page.on('pageerror', error => errors.push(error.message));
  let albumsBusy = true;
  await page.route(/\/api\/catalog\/search/u, route => albumsBusy
    ? route.fulfill({status: 503, json: {error: '发行资料库（MusicBrainz）正忙'}})
    : route.fulfill({json: {albums: [{id: 'rg9', title: 'Kate Bush Live', artist: 'Someone', year: '1990', kind: 'album', source: 'musicbrainz', cover: ''}]}}));
  await page.route(/\/api\/catalog\/artists/u, route => route.fulfill({json: {exact: 'a1',
    artists: [KATE, {mbid: 'a2', name: 'Kate Bush Tribute', type: 'Group', area: null, disambiguation: null}]}}));
  await page.route(/\/api\/catalog\/artist-works/u, route => route.fulfill({json: {total: 3, nextOffset: null, works: [
    work('w1', 'Hounds of Love', 'album', 'Album'), work('w2', 'The Kick Inside', 'album', 'Album'),
    work('w3', 'Running Up That Hill', 'single', 'Single')]}}));
  await page.route(/\/api\/catalog\/versions/u, route => {   // 第 1 次是专辑简介读曲目用的；版本列表第一次（第 2 次）繁忙，重试才读到
    versions.push(route.request().postDataJSON());
    return versions.length === 2 ? route.fulfill({status: 503, json: {error: '发行资料库（MusicBrainz）正忙'}}) : route.fulfill({json: {candidates: []}});
  });
  await page.route(/\/api\/catalog\/about/u, route => route.fulfill({json: {genres: ['art pop'], rating: {value: 4.2, votes: 15},
    intro: {text: 'A 1985 single by Kate Bush.', lang: 'en', url: 'https://en.wikipedia.org/wiki/Running_Up_That_Hill'}}}));
  // 作品封面：只有 w1 有图（艺人头像用它），其余 404
  const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64');
  await page.route(/\/api\/artists\/artwork\//u, route => /\/w1$/u.test(route.request().url())
    ? route.fulfill({contentType: 'image/png', body: PNG}) : route.fulfill({status: 404, body: ''}));

  await page.goto(base + '/#lookup');
  await settle(page, ['.lookup-form']);
  await page.getByRole('textbox', {name: '条码、唱片编号或专辑名'}).fill('kate bush');
  await page.getByRole('button', {name: '查询', exact: true}).tap();
  // 名字正好是艺人：直接进作品，按分类切换
  const results = page.getByRole('region', {name: '专辑搜索结果'});
  await results.locator('.reserve-artist-head', {hasText: 'Kate Bush'}).waitFor();
  assert.equal(await page.getByRole('alert').count(), 0, '专辑搜索繁忙不应整页报错');
  await results.getByText('Hounds of Love').waitFor();
  // 艺人头像：专辑封面拼成，读不到的剔除——这里只有一张读得到，就用这一张
  await results.locator('.reserve-artist-avatar img.is-loaded').waitFor();
  assert.equal(await results.locator('.reserve-artist-avatar img').count(), 1, '头像只剩读得到的那张封面');
  await results.getByRole('tab', {name: /单曲/u}).tap();
  await results.getByText('Running Up That Hill').waitFor();
  await settle(page, ['.reserve-artist']);
  await page.screenshot({path: join(output, 'lookup-artist.png')});
  // 作品点开先是专辑简介（评分、风格、维基简介），再点「看版本、以此入库」按作品的 MusicBrainz 编号查版本；繁忙时可以就地重试
  await results.locator('.ah-main', {hasText: 'Running Up That Hill'}).tap();
  await results.getByText('A 1985 single by Kate Bush.').waitFor();
  assert.match(await results.locator('.reserve-rating').innerText(), /4\.2/u);
  assert.equal(versions.length, 1, '没点「看版本」之前只有专辑简介读一次');
  await settle(page, ['.reserve-detail']);
  await page.screenshot({path: join(output, 'lookup-album-about.png')});
  await results.getByRole('button', {name: '看版本、以此入库'}).tap();
  await results.locator('.ah-retry').waitFor();
  await results.locator('.ah-retry').getByRole('button', {name: '重试'}).tap();
  await results.getByText('没有找到匹配的版本').waitFor();
  // 再点一下收起：详情走 Collapse 带内容收起（仍挂载、inert），不是直接消失
  const card = results.locator('.album-hit', {hasText: 'Running Up That Hill'});
  assert.equal(await card.locator('> .collapse.is-open').count(), 1);
  await card.locator('.ah-main').tap();
  await card.locator('> .collapse:not(.is-open)').waitFor();
  assert.equal(await card.locator('> .collapse[inert] .reserve-detail').count(), 1, '收起后详情保持挂载，Collapse 带内容收起');
  assert.deepEqual([versions.length, versions[2].id, versions[2].artist], [3, 'w3', 'Kate Bush']);
  // 其他结果：候选艺人 + 专辑繁忙的提示与重试
  await results.getByRole('button', {name: '其他结果'}).tap();
  await results.getByText('Kate Bush Tribute').waitFor();
  await settle(page, ['.lookup-results']);
  assert.match(await results.locator('.reserve-retry').innerText(), /专辑搜索暂时不可用/u);
  assert.equal(await results.getByText(/没有.*专辑/u).count(), 0, '专辑搜索失败时不应说没有专辑');
  await page.screenshot({path: join(output, 'lookup-artist-busy.png')});
  albumsBusy = false;
  await results.getByRole('button', {name: '重试'}).tap();
  await page.getByRole('region', {name: '专辑搜索结果'}).locator('.reserve-artist-head').waitFor();
  await page.getByRole('region', {name: '专辑搜索结果'}).getByRole('button', {name: '其他结果'}).tap();
  await page.getByRole('region', {name: '专辑搜索结果'}).getByText('找到 1 张专辑，点开看版本').waitFor();
  assert.equal(await page.locator('.reserve-retry').count(), 0, '重试成功后提示应消失');
  assert.deepEqual(errors, []);
  console.log(`查询页按艺人进作品、分类、看版本、繁忙重试通过，截图在 ${output}`);
} catch (error) {
  await reportFailure(browser, output, 'lookup-artist');
  throw error;
} finally {
  await browser.close();
}
