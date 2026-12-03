// 使用真实登录页，替换验证响应与软键盘上方的可视高度。
import assert from 'node:assert/strict';
import {mkdir, mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {chromium, devices, webkit} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base, /^http:\/\/127\.0\.0\.1:\d+$/);
const engine = process.env.OBI_LOGIN_BROWSER === 'webkit' ? webkit : chromium;
const out = process.env.OBI_PREVIEW_SCREENSHOTS || await mkdtemp(join(tmpdir(), 'obi-login-shots.'));
await mkdir(out, {recursive: true});

const card = '.login-card';
const field = '.login-code-field';
const setVisualHeight = (page, height) => page.evaluate(height => window.setLoginVisualHeight(height), height);

async function movement(page, height, movesUp) {
  const sampled = page.waitForFunction(card => {
    const panel = document.querySelector(card);
    const transitions = panel.parentElement.getAnimations({subtree: true})
      .filter(item => item.transitionProperty && item.playState === 'running');
    if (!transitions.some(item => item.transitionProperty === 'height')) return false;
    const times = transitions.map(item => item.currentTime);
    transitions.forEach(item => item.pause());
    const frames = [0, .5, .999].map(progress => {
      transitions.forEach(item => { item.currentTime = item.effect.getTiming().duration * progress; });
      const {y, height} = panel.getBoundingClientRect();
      return [y, height];
    });
    transitions.forEach((item, index) => {
      item.currentTime = times[index];
      item.play();
    });
    return frames;
  }, card);
  const [frames] = await Promise.all([sampled, setVisualHeight(page, height)]);
  const values = await frames.jsonValue();
  for (const index of [0, 1]) {
    const [first, middle, last] = values.map(frame => frame[index]);
    assert.ok(movesUp ? first > last && first >= middle && middle >= last
      : first < last && first <= middle && middle <= last, JSON.stringify(values));
  }
  await settle(page, [card, field]);
}

async function assertNoScroll(page) {
  const scroll = await page.evaluate(async () => {
    window.scrollTo(0, 100);
    await new Promise(resolve => requestAnimationFrame(resolve));
    const root = document.scrollingElement;
    return [window.scrollY, document.body.scrollTop, root.scrollHeight - root.clientHeight];
  });
  assert.deepEqual(scroll, [0, 0, 0]);
}

async function paste(input, text) {
  await input.evaluate((el, value) => {
    const clipboard = new DataTransfer();
    clipboard.setData('text/plain', value);
    el.dispatchEvent(new ClipboardEvent('paste', {clipboardData: clipboard, bubbles: true, cancelable: true}));
  }, text);
}

const browser = await engine.launch();
try {
  const context = fastFail(await browser.newContext({...devices['iPhone 13'], deviceScaleFactor: 1}));
  await context.addInitScript(() => {
    const viewport = window.visualViewport;
    const originalHeight = Object.getOwnPropertyDescriptor(VisualViewport.prototype, 'height').get;
    let visibleHeight;
    Object.defineProperty(viewport, 'height', {get: () => visibleHeight ?? originalHeight.call(viewport)});
    window.setLoginVisualHeight = height => {
      visibleHeight = height;
      viewport.dispatchEvent(new Event('resize'));
    };
  });
  const page = await context.newPage();
  const exceptions = [];
  page.on('pageerror', error => exceptions.push(error.message));
  const input = page.getByRole('textbox', {name: /6 位动态码/});
  const retry = page.getByRole('button', {name: '重试'});
  const rejected = '动态码不正确、已过期或已使用';
  const throttled = '尝试次数过多，请 15 分钟后再试';
  const requests = [];
  const firstResponse = Promise.withResolvers();
  await page.route(base + '/api/login', async route => {
    requests.push(route.request().postDataJSON().code);
    switch (requests.length) {
      case 1:
        await firstResponse.promise;
        return route.fulfill({status: 400, json: {error: rejected}});
      case 2:
        return route.fulfill({status: 429, json: {error: throttled}});
      case 3:
        return route.abort('internetdisconnected');
      default:
        return route.fulfill({json: {ok: true}});
    }
  });
  await page.route(base + '/', route => route.fulfill({body: '隔离验收首页'}));
  await page.goto(base + '/login#settings');
  assert.equal(await input.getAttribute('autocomplete'), 'one-time-code');
  assert.equal(await input.evaluate(el => document.activeElement === el), false);
  assert.ok(await page.getByRole('button', {name: '登录', exact: true}).isVisible());

  await settle(page, [card, field]);
  const resting = await page.locator(card).boundingBox();
  assert.equal((await page.locator('.vinyl').boundingBox()).width, 104);
  assert.ok(Math.abs(resting.y + resting.height / 2 - await page.evaluate(() => innerHeight / 2)) < 1);
  await assertNoScroll(page);
  const drag = element => element.dispatchEvent(new Event('touchmove', {bubbles: true, cancelable: true}));
  assert.equal(await page.locator('.login-page--code').evaluate(drag), false);
  assert.equal(await input.evaluate(drag), true);
  await input.tap();
  assert.equal(await page.locator('.login-page--code').getAttribute('data-keyboard'), 'opening');
  await setVisualHeight(page, 340);
  await settle(page, [card, field]);
  const regular = await page.locator(card).boundingBox();
  assert.ok(regular.y + regular.height < 340);

  await movement(page, 210, true);
  const fitted = await page.locator(card).boundingBox();
  assert.ok(fitted.y > 0 && fitted.y + fitted.height < 210, JSON.stringify(fitted));
  await assertNoScroll(page);
  await movement(page, undefined, false);
  assert.deepEqual(await page.locator(card).boundingBox(), resting);
  assert.ok(await input.evaluate(el => document.activeElement === el));
  await assertNoScroll(page);
  await page.emulateMedia({reducedMotion: 'reduce'});
  await setVisualHeight(page, 210);
  assert.deepEqual(await page.locator(card).boundingBox(), fitted);
  assert.equal(await page.locator(card).evaluate(el => el.getAnimations({subtree: true}).length), 0);
  // 软件键盘收回时，失焦可能先于可视高度恢复。
  await input.blur();
  assert.deepEqual(await page.locator(card).boundingBox(), resting);
  await assertNoScroll(page);
  await setVisualHeight(page, undefined);
  await page.emulateMedia({reducedMotion: 'no-preference'});
  await input.tap();
  await setVisualHeight(page, 340);

  const short = await context.newPage();
  await short.setViewportSize({width: 320, height: 210});
  await short.goto(base + '/login');
  await assertNoScroll(short);
  const compact = await short.locator(card).boundingBox();
  assert.ok(compact.y + compact.height < 210, JSON.stringify(compact));
  await short.close();

  await input.pressSequentially('01234');
  assert.deepEqual(await page.locator('.code-slots > span').allTextContents(), ['0', '1', '2', '3', '4', '']);
  assert.deepEqual(requests, []);
  await paste(input, '0123456');
  await paste(input, '动态码 012345');
  assert.equal(await input.inputValue(), '01234');
  await input.press('5');
  assert.ok(await page.getByRole('button', {name: '验证中…'}).isDisabled());
  await input.dispatchEvent('change');
  await input.press('Enter');
  firstResponse.resolve();
  await page.getByRole('alert').getByText(rejected).waitFor();
  assert.deepEqual(requests, ['012345']);
  assert.equal(await input.getAttribute('aria-invalid'), 'true');
  assert.deepEqual(await input.evaluate(el => [el.selectionStart, el.selectionEnd]), [0, 6]);
  await settle(page, [card, field]);
  assert.deepEqual(await page.locator(card).boundingBox(), regular);

  // 整段选择时可直接重输或粘贴替换，限流提示沿用状态区。
  await input.press('9');
  assert.equal(await input.inputValue(), '9');
  assert.equal(await input.getAttribute('aria-invalid'), null);
  await paste(input, '０１２ ５６７');
  await page.getByRole('alert').getByText(throttled).waitFor();
  assert.equal(await retry.count(), 0);

  // 自动填充可能只派发 change。
  await input.evaluate(el => {
    el.value = '654321';
    el.dispatchEvent(new Event('change', {bubbles: true}));
  });
  await page.getByRole('alert').getByText('暂时无法连接').waitFor();
  await retry.waitFor();
  assert.equal(await input.inputValue(), '654321');
  await input.dispatchEvent('change');
  await retry.click();
  await page.waitForURL(base + '/#settings');
  assert.deepEqual(requests, ['012345', '012567', '654321', '654321']);
  assert.deepEqual(exceptions, []);
  console.log('原登入卡片、键盘避让、收起后无滚动、动态码自动提交与重试通过');
} catch (error) {
  await reportFailure(browser, out, 'login');
  throw error;
} finally {
  await browser.close();
}
