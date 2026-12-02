// PWA 与触屏防线的机检：每一条都对应一次真机上出过的问题（docs/PWA与触屏规范.md 逐条写了现象与原因）。
// 只查「防线还在」，不查手感；手感与系统手势只有真机能证明。
import assert from 'node:assert/strict';
import {readdirSync, readFileSync, statSync} from 'node:fs';
import {join, relative} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';

const web = fileURLToPath(new URL('../', import.meta.url));
const src = join(web, 'src');
const read = path => readFileSync(join(web, path), 'utf8');
// 去掉注释再查：注释里会写「不用 light-dark()」这类反例
const code = text => text.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');

function* files(dir, pattern) {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) { if (name !== 'vendor') yield* files(path, pattern); }
    else if (pattern.test(name)) yield path;
  }
}
const cssFiles = [...files(src, /\.css$/)];

test('viewport：铺满刘海区、禁止系统缩放；theme-color 按深浅各给一份', () => {
  const html = read('index.html');
  const viewport = /<meta name="viewport" content="([^"]+)"/.exec(html)?.[1] || '';
  for (const part of ['width=device-width', 'initial-scale=1', 'maximum-scale=1', 'user-scalable=no', 'viewport-fit=cover'])
    assert.ok(viewport.includes(part), `viewport 缺 ${part}`);
  assert.match(html, /<meta name="theme-color" media="\(prefers-color-scheme: light\)"/);
  assert.match(html, /<meta name="theme-color" media="\(prefers-color-scheme: dark\)"/);
});

test('双指缩放：iOS 忽略 user-scalable=no，靠 touch-action 与 gesturestart 兜住', () => {
  const base = code(read('src/styles/base.css'));
  assert.match(base, /html\{touch-action:pan-x pan-y;overscroll-behavior:none\}/, 'html 需 touch-action:pan-x pan-y 且禁橡皮筋');
  assert.match(base, /body\{overscroll-behavior:none\}/);
  assert.match(code(read('src/main.tsx')), /addEventListener\('gesturestart', e => e\.preventDefault\(\)\)/);
});

test('输入框在手机上不小于 16px（否则 iOS 聚焦时自动放大页面）', () => {
  const base = code(read('src/styles/base.css'));
  assert.match(base, /@media \(max-width:840px\),\(max-height:500px\) and \(pointer:coarse\)\{\s*input,select,textarea\{font-size:16px\}/);
  const small = [];
  for (const file of cssFiles) {
    for (const [, sel, body] of code(readFileSync(file, 'utf8')).matchAll(/([^{}]*(?:^|[\s>+~,(])(?:input|textarea|select)(?![\w-])[^{}]*)\{([^{}]*)\}/g)) {
      const size = /font-size:\s*([\d.]+)px/.exec(body)?.[1];
      if (size && Number(size) < 16 && !/checkbox|radio|range|:not\(/.test(sel)) small.push(`${relative(src, file)}: ${sel.trim()} → ${size}px`);
    }
  }
  // 抽屉里的文字框在手机上由 useFloatingFields 接管（点按弹出 FocusInput，原框不聚焦），字号可以小于 16px
  const IN_DRAWER = /#panel|\.rmf-grid|\.cover-url/;
  assert.deepEqual(small.filter(line => !IN_DRAWER.test(line)), []);
});

test('长按：应用内 # 链接不弹 iOS 链接预览（预览里的「打开」会新开页面）', () => {
  assert.match(code(read('src/styles/base.css')), /a\[href\^="#"\]\{-webkit-touch-callout:none\}/);
});

test('主题：不用 light-dark()（旧 WebView 整条声明作废，永远深色）', () => {
  const hits = cssFiles.filter(file => /light-dark\(/.test(code(readFileSync(file, 'utf8')))).map(file => relative(src, file));
  assert.deepEqual(hits, []);
});

test('视口高度：手机上可见的 100vh 后面必须跟 svh / dvh（iOS 的 100vh 比可见区高）', () => {
  const DESKTOP_ONLY = new Set(['.sidebar']);   // 手机断点内 display:none
  const bad = [];
  for (const file of cssFiles) {
    for (const [, sel, body] of code(readFileSync(file, 'utf8')).matchAll(/([^{}]+)\{([^{}]*100vh[^{}]*)\}/g)) {
      if (DESKTOP_ONLY.has(sel.trim())) continue;
      if (!/\d+[sd]vh/.test(body)) bad.push(`${relative(src, file)}: ${sel.trim()}`);
    }
  }
  assert.deepEqual(bad, []);
});

test('左缘返回：起手即拦系统手势（touchstart / touchmove 非 passive）', () => {
  const edge = code(read('src/core/edge-swipe.ts'));
  assert.match(edge, /addEventListener\('touchstart', onStart, \{passive: false/);
  assert.match(edge, /addEventListener\('touchmove', onMove, \{passive: false/);
  assert.match(edge, /addEventListener\('touchcancel'/, '系统抢走手势时要能回弹');
  // 转屏后整屏点不动（2026-11-21）：转屏收掉手势并暂停接管，坐标对不上按到的元素时不拦
  assert.match(edge, /addEventListener\('orientationchange', onResize\)/);
  assert.match(edge, /elementFromPoint\(t\.clientX, t\.clientY\)/);
});

test('切页历史：只有 core/nav.ts 能改 location.hash（手机切页用 replace，免得右划退回上一页）', () => {
  const bad = [];
  for (const file of files(src, /\.tsx?$/)) {
    if (file.endsWith(join('core', 'nav.ts'))) continue;
    if (/location\.hash\s*=[^=]/.test(code(readFileSync(file, 'utf8')))) bad.push(relative(src, file));
  }
  assert.deepEqual(bad, []);
});

test('悬停效果只给鼠标：触屏点完 :hover 会粘住，抬起 / 位移类悬停须放进 (hover:hover)', () => {
  const bad = [];
  for (const file of cssFiles) {
    const text = code(readFileSync(file, 'utf8'));
    // 去掉 (hover:hover) 媒体块后，剩下的 :hover 规则不许带 transform / translate
    // 在 (hover:none) 里被复位的选择器不算
    const reset = new Set([...text.matchAll(/@media[^{]*\(hover:\s*none\)[^{]*\{((?:[^{}]*\{[^{}]*\})*)[^{}]*\}/g)]
      .flatMap(([, inner]) => [...inner.matchAll(/([^{}]+)\{/g)].flatMap(([, sel]) => sel.split(',').map(x => x.trim()))));
    const outside = text.replace(/@media[^{]*\(hover:\s*hover\)[^{]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}/g, '');
    for (const [, sel, body] of outside.matchAll(/([^{}]*:hover[^{}]*)\{([^{}]*)\}/g))
      if (/(?:^|;)\s*(?:transform|translate)\s*:/.test(body) && !/:active/.test(sel) && !sel.split(',').every(x => reset.has(x.trim()))) bad.push(`${relative(src, file)}: ${sel.trim()}`);
  }
  assert.deepEqual(bad, []);
});

test('手机布局只有一份判定：横屏手机（宽可达 932px）也走手机布局，转屏不切到桌面侧栏', () => {
  const MOBILE = '(max-width:840px),(max-height:500px) and (pointer:coarse)';
  assert.ok(read('src/core/media.ts').includes(`'${MOBILE}'`), 'core/media.ts 的 MOBILE_QUERY 变了，CSS 与本测试要一起改');
  const bad = [];
  for (const file of cssFiles) {
    for (const [, query] of code(readFileSync(file, 'utf8')).matchAll(/@media\s*([^{]*)\{/g)) {
      const q = query.trim();
      if (/\(max-width:\s*840px\)/.test(q) && !q.includes(MOBILE)) bad.push(`${relative(src, file)}: ${q}`);
      if (/\(min-width:\s*841px\)/.test(q) && !q.includes('(min-height:501px)')) bad.push(`${relative(src, file)}: ${q}`);
    }
  }
  for (const file of files(src, /\.tsx?$/)) {
    if (/matchMedia\(\s*['"`]\((?:max-width:\s*840|min-width:\s*841)px\)/.test(code(readFileSync(file, 'utf8')))) bad.push(`${relative(src, file)}: 直接写断点，改用 core/media.ts`);
  }
  assert.deepEqual(bad, []);
  assert.match(code(read('src/styles/base.css')), /html\{-webkit-text-size-adjust:100%;text-size-adjust:100%\}/, '横屏时 iOS 会放大正文字号');
});

test('副本摘要：手机布局的紧凑排列与「行宽 ≤740px」那份逐字相同（横屏行宽超过 740px 也不退回四栏）', () => {
  const css = read('src/styles/album-summary.css');
  const narrow = /@container album-row \(max-width:740px\)\{\n([\s\S]*?)\n\}\n/.exec(css)?.[1];
  const mobile = /@media \(max-width:840px\),\(max-height:500px\) and \(pointer:coarse\)\{\n([\s\S]*?)\n\}\n/.exec(css)?.[1];
  assert.ok(narrow && mobile, '找不到两份紧凑排列');
  assert.equal(mobile, narrow);
});

test('转屏过渡：压暗的内容区（base.css）与脚本淡入的内容区（useRotationSettle）是同一组元素', () => {
  const hook = read('src/hooks/useRotationSettle.ts');
  const js = /const CONTENT = '([^']+)'/.exec(hook)?.[1];
  assert.ok(js, 'useRotationSettle.ts 缺 CONTENT');
  const css = js.replace(/\s*>\s*/g, '>');
  assert.ok(code(read('src/styles/base.css')).includes(`.rotate-dim ${css}{opacity:.5}`), 'base.css 的 .rotate-dim 压暗选择器与 CONTENT 不一致');
  assert.match(code(read('src/styles/base.css')), /\.safe-probe\{[^}]*env\(safe-area-inset-top\)/);
  assert.match(hook, /if \(!IOS\) root\.classList\.add\('rotate-dim'\)/, 'iOS 不得压暗：会和系统转屏动画叠成两段');
  assert.match(code(read('src/styles/base.css')), /\.is-rotating \*,\.is-rotating \*::before,\.is-rotating \*::after\{transition:none!important\}/);
  assert.match(code(read('src/App.tsx')), /useRotationSettle\(\)/);
  // 主屏幕应用顶栏随顶部安全区移动：锚点必须按顶栏下沿量，按屏幕顶量会在横屏带出内容、回竖屏时整页跳一下
  assert.match(hook, /getBoundingClientRect\(\)\.top - headBottom\(\) - anchor\.top/, '转屏锚点须按顶栏下沿量（headBottom）');
});
