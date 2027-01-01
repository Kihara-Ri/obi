// 从样本副本进入流转记录。比较实际绘制的线长，并验证撤销记录不影响比例尺。
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium} from 'playwright';
import {fastFail, collapseFrames, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const out = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp';
const [sample] = JSON.parse(readFileSync(new URL('../../../contracts/copy-history.json', import.meta.url)));
const browser = await chromium.launch();
try {
  for (const width of [390, 320]) {
    const context = fastFail(await browser.newContext({viewport: {width, height: 844}, isMobile: true,
      colorScheme: width === 390 ? 'light' : 'dark', reducedMotion: width === 390 ? 'no-preference' : 'reduce'}));
    const page = await context.newPage();
    await page.clock.install({time: new Date(2026, 11, 5, 23, 59, 0)});
    const title = 'Lift Your Skinny Fists Like Antennas to Heaven';
    await page.route(/\/api\/state(\?|$)/u, async route => {
      const response = await route.fetch(), state = await response.json();
      const record = state.records?.find(r => r.title === title && r.status === 'overseas');
      if (record) {
        record.date = '2026-11-19';
        record.moves = [{kind:'domestic', at:'2026-11-21', undone:true}];
        const batch = structuredClone(sample.shipments[0]), sale = structuredClone(sample.sales[0]);
        batch.items.at(-1).recordId = sale.items[0].recordId = record.id;
        sale.date = '2026-12-02';
        sale.shippedDate = '';
        state.shipments.push(batch);
        record.listed = false;
        record.status = 'shipping';
        state.sales = [sale];
      }
      await route.fulfill({response, json: state});
    });
    await page.goto(base + '/#shipping');
    await page.locator('.album-summary .album-cover-button').first().click();
    await page.getByRole('button', {name: /^流转记录/}).click();
    await page.locator('.history-undone').waitFor();
    const check = async () => {
      await settle(page, ['.history-group']);
      assert.equal(await page.locator('.history-total b').innerText(), '买入到售出');
      assert.equal(await page.locator('.history-total strong').innerText(), '13 天');
      const bars = page.locator('.history-interval');
      const colors = await bars.first().evaluate(el => {
        const theme = getComputedStyle(el);
        const rgb = name => {
          const hex = theme.getPropertyValue(name).trim().slice(1);
          return 'rgb(' + hex.match(/../g).map(pair => parseInt(pair, 16)).join(', ') + ')';
        };
        return {actual: [getComputedStyle(el.querySelector('svg')).fill, theme.color],
          expected: [rgb('--accent-deep'), rgb('--accent-text')]};
      });
      assert.deepEqual(colors.actual, colors.expected);
      assert.deepEqual(await bars.allTextContents(), ['到国内后 1 天', '路上 11 天', '买入后 1 天']);
      assert.deepEqual(await bars.locator('svg').evaluateAll(els => els.map(el => el.getBoundingClientRect().height)), [10,110,10]);
      assert.ok(await page.locator('.history-group').evaluateAll(els => els.every(el => el.scrollWidth <= el.clientWidth)));
    };
    await check();
    const waiting = page.locator('.history-step.is-next .history-date');
    assert.equal(await waiting.innerText(), '已等 3 天');
    const dash = page.locator('.history-wait svg');
    const height = () => dash.evaluate(el => el.getBoundingClientRect().height);
    assert.equal(await height(), 30);
    assert.equal(await dash.locator('line').getAttribute('stroke-dasharray'), '5 3');
    await page.clock.fastForward(65000);
    await page.getByText('已等 4 天', {exact: true}).waitFor();
    await check();
    assert.equal(await height(), 40);
    // 模拟从后台返回，检查重新读取日期时虚线和下面的节点一起伸缩。
    for (const date of [5, 6]) {
      await page.clock.setSystemTime(new Date(2026, 11, date, 12));
      const frames = await dash.evaluate(async el => {
        window.dispatchEvent(new Event('pageshow'));
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        const motion = el.getAnimations().find(a => a.transitionProperty === 'height');
        if (!motion) return [];
        motion.pause();
        const result = [0, .5, .9999].map(f => {
          motion.currentTime = motion.effect.getTiming().duration * f;
          return [el.getBoundingClientRect().height,
            el.closest('li').nextElementSibling.getBoundingClientRect().y];
        });
        motion.play();
        return result;
      });
      if (width === 390) {
        console.log('waiting', frames);
        const [a,b,c] = date === 5 ? frames.reverse() : frames;
        for (const i of [0,1]) assert.ok(a[i] < b[i] && b[i] < c[i]);
      }
      await check();
      assert.equal(await height(), date === 5 ? 30 : 40);
    }
    await page.screenshot({path: out + '/history-interval-' + width + '.png'});
    for (const opening of [true, false]) {
      const toggle = () => page.locator('.history-undone').click();
      if (width === 390) {
        const frames = await collapseFrames(page, '.history-group .collapse', toggle);
        console.log('history', frames);
        const [a,b,c] = opening ? frames : frames.reverse();
        assert.ok(a < b && b < c);
      } else await toggle();
      await check();
    }
    await page.getByRole('button', {name: '返回专辑详情'}).click();
    await page.getByRole('button', {name: /^流转记录/}).waitFor();
    const stock = await context.newPage();
    await stock.clock.install({time: new Date(2026, 11, 5, 23, 59, 0)});
    await stock.route(/\/api\/state(\?|$)/u, async route => {
      const response = await route.fetch(), state = await response.json();
      const record = state.records?.find(r => r.title === title && r.status === 'overseas');
      if (record) record.date = '2026-11-19';
      await route.fulfill({response, json: state});
    });
    await stock.goto(base + '/#overseas');
    await stock.getByRole('button', {name: title, exact: true}).click();
    await stock.getByRole('button', {name: /^流转记录/}).click();
    await stock.getByText('已持有', {exact: true}).waitFor();
    assert.equal(await stock.locator('.history-total strong').innerText(), '16 天');
    await stock.clock.fastForward(65000);
    await stock.getByText('17 天', {exact: true}).waitFor();
    await settle(stock, ['.history-total']);
    await stock.screenshot({path: out + '/history-stock-' + width + '.png'});
    await context.close();
  }
} catch (e) {
  await reportFailure(browser, out, 'history-interval');
  throw e;
} finally { await browser.close(); }
