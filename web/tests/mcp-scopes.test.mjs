import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {ago, remaining, connections, grantSource, accessLabel, levelGap, grouped} =
  require(join(output, 'components/McpSettings/scopes.js'));

test('ago and remaining read like the settings page', () => {
  const now = 1_800_000_000;
  assert.equal(ago(now - 10, now), '刚刚');
  assert.equal(ago(now - 300, now), '5 分钟前');
  assert.equal(ago(now - 7200, now), '2 小时前');
  assert.equal(ago(null, now), '');
  assert.equal(remaining(now + 61, now), '还剩 2 分钟');
});

test('connections merge web grants and manual tokens, most recently active first', () => {
  const list = connections(
    [{id: 'g', clientId: 'c', name: null, redirectUri: 'x', scopes: ['mcp:connect', 'inventory:read'], createdAt: 100, expiresAt: null, lastUsed: 500}],
    [{name: '采购', scopes: ['insight:read'], createdAt: '2026-01-01T00:00:00Z', lastUsed: null}]);
  assert.deepEqual(list.map(c => [c.kind, c.name]), [['token', '采购'], ['oauth', '未署名的客户端']]);
  assert.deepEqual(list[1].scopes, ['inventory:read']);
});

test('app grants show their full write permission in the connection list', () => {
  const scope = 'app:ledger';
  assert.equal(accessLabel([scope], []), '完整使用账本');
  const levels = [{label: '仅查看', scopes: ['a','b']}];
  assert.equal(accessLabel(['b','a'], levels), '仅查看');
  assert.equal(accessLabel(['a','b','c'], levels), '自定义权限');
  assert.equal(accessLabel(['a'], levels), '自定义权限');
  assert.equal(grantSource({resource: 'https://example.test/api'}), 'iOS 应用');
  assert.equal(grantSource({resource: 'https://example.test/mcp'}), '网页授权');
  assert.equal(grantSource({}), '网页授权');
});

test('sync and accounting grants never share a label just because they overlap', () => {
  const levels = [{label: '协助管理', scopes: ['listing:read','listing:sync']}];
  assert.equal(accessLabel(['listing:read','trading:write'], levels), '自定义权限');
  assert.equal(accessLabel(['listing:read','listing:sync'], levels), '协助管理');
  assert.equal(accessLabel([], levels), '仅连接');
});

test('a grant missing a few newer permissions keeps its level name, never understating access', () => {
  const levels = [{label: '仅查看', scopes: ['a', 'b']}, {label: '完整管理', scopes: ['a', 'b', 'c', 'd', 'e']}];
  assert.equal(accessLabel(['a', 'b', 'c', 'd'], levels), '完整管理 · 少 1 项');
  assert.deepEqual(levelGap(['a', 'b', 'c', 'd'], levels).missing, ['e']);
  assert.equal(accessLabel(['a', 'b', 'c', 'x'], levels), '自定义权限');   // 多出一项就不套等级名
  assert.equal(levelGap(['a', 'b'], levels), null);
  assert.equal(levelGap([], levels), null);
});

test('grants of one client share a group and manual tokens stay on their own', () => {
  const grant = (id, lastUsed, group) => ({id, clientId: id, name: 'A', redirectUri: 'x', scopes: [], createdAt: 1, expiresAt: null, lastUsed, group, mark: 'GPT'});
  const list = connections([grant('1', 9, 'g'), grant('2', 7, 'h'), grant('3', 5, 'g')], [{name: 'a', scopes: [], lastUsed: 8}]);
  assert.deepEqual(grouped(list).map(g => g.conns.map(c => c.key)), [['grant:1', 'grant:3'], ['client:a'], ['grant:2']]);
  assert.deepEqual(list.map(c => c.mark), ['GPT', 'A', 'GPT', 'GPT']);
});
