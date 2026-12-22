// Exercise the actual MCP resource in a phone-sized frame, with a local JSON-RPC host.
import {chromium} from 'playwright';
import {execFileSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {mkdir} from 'node:fs/promises';
import {join} from 'node:path';

const html = execFileSync('python3', ['-c', 'from server.mcp_apps import card_html;print(card_html())'], {encoding:'utf8'});
const browser = await chromium.launch();
try {
  const page = await browser.newPage({viewport:{width:390,height:844}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.setContent('<iframe style="border:none;width:390px;height:844px"></iframe>');
  await page.evaluate(html => {
    const frame = document.querySelector('iframe');
    window.messages = [];
    window.post = payload => frame.contentWindow.postMessage({jsonrpc:'2.0', ...payload}, '*');
    window.addEventListener('message', e => {
      const {method,id,params} = e.data;
      if (id === undefined) return;
      window.messages.push({method,params});
      const result = method === 'tools/call'
        ? params.arguments.plan === 'expired' ? {isError:true, structuredContent:{message:'预览已过期'}}
        : {structuredContent:{committed:true},_meta:{'obi/receipt':{line:'✓ Obi MCP · 保存文案 · 已提交'}}} : {};
      window.post({id,result});
    });
    frame.srcdoc = html;
  },html);
  await page.waitForFunction(() => window.messages.some(m => m.method === 'ui/initialize'));
  const f = page.frames()[1];
  const send = structuredContent => page.evaluate(structuredContent => window.post({
    method:'ui/notifications/tool-result', params:{structuredContent}}),structuredContent);
  const msgs = method => page.evaluate(method => window.messages.filter(m => m.method === method),method);
  const sample = async expand => {
    await f.waitForFunction(() => document.querySelector('#root').getAnimations().length > 0);
    const h = await f.evaluate(() => {
      const root = document.querySelector('#root');
      const animation = root.getAnimations()[0];
      animation.pause();
      const heights = [0,.5,.999].map(t => {
        animation.currentTime = t * animation.effect.getTiming().duration;
        return root.getBoundingClientRect().height;
      });
      animation.finish();
      return heights;
    });
    assert.ok(expand ? h[0]<h[1] && h[1]<h[2] : h[0]>h[1] && h[1]>h[2], h.join(' '));
    console.log('card heights', h);
  };
  const line = '✓ Obi MCP · 读取库存 · 成功 · 共 32 项 · 18 ms';
  const receipt = () => page.evaluate(line => window.post({method:'ui/notifications/tool-result',
    params:{structuredContent:{total:32},_meta:{'obi/receipt':{line,id:'0123456789abcdef01234567'}}}}),line);
  await receipt();
  await sample(false);
  assert.equal(await f.locator('.receipt').innerText(),line);
  assert.equal(await f.evaluate(() => document.documentElement.scrollWidth),390);
  const q = {choiceId:'abc',view:'choices',question:'你找的是哪张专辑？', options:[
    {label:'海边的夏天',detail:'样本乐团 · 1998'}, {label:'海边的冬天',detail:'样本乐团 · 2001'},
    {label:'都不是，继续找',action:'keep_searching'}]};
  await send(q);
  await sample(true);
  await receipt();
  await sample(false);
  await send(q);
  await sample(true);
  assert.equal(await f.evaluate(() => document.documentElement.scrollWidth),390);
  if (process.env.OBI_PREVIEW_SCREENSHOTS) {
    await mkdir(process.env.OBI_PREVIEW_SCREENSHOTS,{recursive:true});
    await f.locator('#root').screenshot({path:join(process.env.OBI_PREVIEW_SCREENSHOTS,'mcp-options.png')});
  }
  await f.getByText('海边的冬天').click();
  await sample(false);
  assert.match((await msgs('ui/message'))[0].params.content[0].text,/abc.*第 2 项/);
  await send(q);
  await f.getByText('都不是，继续找').click();
  await f.locator('.done').waitFor();
  assert.match((await msgs('ui/message')).at(-1).params.content[0].text,/继续查找作品，不写入/);
  await send({...q,multiple:true,question:'哪些加入清单？',options:[...q.options.slice(0,2),{label:'春天'}]});
  await f.locator('[data-ok]').waitFor();
  assert.ok(await f.locator('[data-ok]').isDisabled());
  for (const i of [1,0,1,2]) await f.locator('[data-pick]').nth(i).click();
  await f.locator('[data-ok]').click();
  await f.locator('.done').waitFor();
  assert.match((await msgs('ui/message')).at(-1).params.content[0].text,/第 1、3 项/);
  const review = {view:'review',operation:'save_listing_copy',plan:'bound',preview:{},input:{title:'<img onerror=alert(1)>',body:'样本'}};
  await send(review);
  await f.getByText('取消',{exact:true}).click();
  await f.getByText('已取消，未提交').waitFor();
  assert.equal((await msgs('tools/call')).length,0);
  await page.emulateMedia({reducedMotion:'reduce'});
  await page.evaluate(line => window.post({method:'ui/notifications/tool-result', params:{
    content:[{}, {text:JSON.stringify({receipt:{line,id:'0123456789abcdef01234567'}})}]}}),line);
  await f.locator('.receipt').waitFor();
  assert.equal(await f.locator('.receipt').innerText(),line);
  assert.equal(await f.evaluate(() => document.getAnimations().length),0);
  await send(review);
  await f.locator('[data-ok]').waitFor();
  assert.equal(await f.locator('img').count(),0);
  assert.equal(await f.evaluate(() => document.getAnimations().length),0);
  await f.locator('[data-ok]').evaluate(b => { b.click(); b.click(); });
  await f.locator('.done').waitFor();
  assert.equal((await f.locator('#root').innerText()).match(/✓/g)?.length,1);
  await send({committed:true,verified:false});
  await f.getByText('核验异常，请回读核对').waitFor();
  assert.equal(await f.locator('.tick').innerText(),'⚠︎');
  assert.deepEqual((await msgs('tools/call')).map(m => m.params),[{name:'save_listing_copy',arguments:{plan:'bound'}}]);
  await send({...review,preview:{targets:[{artist:'甲'},{artist:'乙'}]},
    input:{items:[{title:'标题一',body:'正文一'},{title:'标题二',body:'正文二'}]}});
  await f.getByText('正文二').waitFor();
  assert.deepEqual(await f.locator('dd').allInnerTexts(),['甲','标题一','正文一','乙','标题二','正文二']);
  const shown = {_meta:{'obi/receipt':{icon:'✓',status:'success',action:'取上架资料',outcome:'成功',line},
    'obi/summary':{subject:'《<b>海边》 样本乐团',fields:[{label:'版本',value:'日版黑胶'},{label:'照片',value:'4 张'},{label:'文案',value:'已写好'},{label:'上架',value:'未上架'}],note:''}},structuredContent:{id:'a'.repeat(32)}};
  await page.evaluate(params => window.post({method:'ui/notifications/tool-result',params}),shown);
  await f.locator('.summary').waitFor();
  assert.equal(await f.locator('.summary .album').innerText(),'《<b>海边》 样本乐团');
  assert.equal(await f.locator('.state').innerText(),'✓ 取上架资料');
  assert.deepEqual(await f.locator('.fields dd').allInnerTexts(),['日版黑胶','4 张','已写好','未上架']);
  assert.equal(await f.evaluate(() => document.documentElement.scrollWidth),390);
  assert.equal(await f.locator('.receipt').count(),0);
  assert.ok((await msgs('ui/initialize'))[0].params.appInfo.name);
  if (process.env.OBI_PREVIEW_SCREENSHOTS) await f.locator('#root').screenshot({path:join(process.env.OBI_PREVIEW_SCREENSHOTS,'mcp-summary.png')});
  await send({...review,plan:'expired'});
  await f.locator('[data-ok]').click();
  await f.getByText('预览已过期').waitFor();
  assert.deepEqual(errors,[]);
} finally {
  await browser.close();
}
