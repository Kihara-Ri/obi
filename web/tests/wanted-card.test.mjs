// Execute the shipped card with a synthetic host. No browser or personal data required.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {runInNewContext} from 'node:vm';

const script = ['choices.js', 'card.js'].map(file =>
  readFileSync(new URL(`../../server/mcp_ui/${file}`, import.meta.url), 'utf8')).join('\n');

function host(stale) {
  const calls = [], buttons = new Map();
  const opt = {dataset: {person: '0', order: '1'}};
  const button = key => {
    if (!buttons.has(key)) buttons.set(key, {querySelector: button});
    return buttons.get(key);
  };
  const root = {
    getAnimations: () => [], getBoundingClientRect: () => ({height: 100}),
    querySelectorAll: key => key === '[data-person]' ? [opt] : [],
    querySelector: key => key === '.busy' ? root.firstElementChild : ['.error', '.receipt'].includes(key) ? null : button(key),
    firstElementChild: {classList: {add() {}, remove() {}, contains: () => false}, insertAdjacentHTML() {}},
  };
  let receive;
  const parent = {postMessage(message) {
    if (message.method !== 'tools/call') return;
    const {name, arguments: args} = message.params;
    calls.push([name, JSON.parse(JSON.stringify(args))]);
    const result = stale ? {isError: true, structuredContent: {code: 'stale_revision', current: {revision: 9}}}
      : {structuredContent: name === 'prepare_wanted' ? {plan: 'server-plan'}
        : {revision: 6, added: [{id: 'sample', title: '作品'}], existing: []}};
    receive({source: parent, data: {jsonrpc: '2.0', id: message.id, result}});
  }};
  runInNewContext(script, {
    window: {parent, addEventListener: (_, fn) => { receive = fn; }},
    document: {getElementById: () => root}, ResizeObserver: class {observe() {}},
  });
  const structuredContent = {view: 'target', album: {artist: '艺人', title: '作品', note: '不应发送'},
    revision: 5, candidate: 'chosen', matches: [], people: [{name: '样本', personId: 'pid',
      orders: ['first', 'second'].map(orderId => ({orderId, createdAt: '2026-01-01', wanted: 0}))}]};
  receive({source: parent, data: {jsonrpc: '2.0', method: 'ui/notifications/tool-result', params: {structuredContent}}});
  return {calls, opt};
}

test('card binds the chosen order, submits only the plan and stops on conflicts', async () => {
  for (const stale of [true, false]) {
    const {calls, opt} = host(stale);
    await opt.onclick();
    assert.deepEqual(calls[0], ['prepare_wanted', {target: {kind: 'order', personId: 'pid', orderId: 'second'},
      candidates: ['chosen'], revision: 5}]);
    assert.deepEqual(calls.slice(1), stale ? [] : [['add_wanted', {plan: 'server-plan'}]]);
  }
});
