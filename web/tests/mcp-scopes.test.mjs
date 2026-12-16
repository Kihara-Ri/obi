import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {ago, remaining, connections, grantSource, scopeLabel, scopeShort, SCOPE_ORDER, WRITE_SCOPES} =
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
  assert.equal(scopeLabel(scope), '完整使用账本');
  assert.equal(scopeShort(scope), '完整使用账本');
  assert.equal(WRITE_SCOPES.has(scope), true);
  assert.equal(SCOPE_ORDER.includes(scope), false);
  assert.equal(grantSource({resource: 'https://example.test/api'}), 'iOS 应用');
  assert.equal(grantSource({resource: 'https://example.test/mcp'}), '网页授权');
  assert.equal(grantSource({}), '网页授权');
});

test('copy and ledger permissions stay distinct from existing grants', () => {
  const keys = ['edition:write', 'copy:write', 'ledger:read', 'purchase:write', 'shipment:write', 'sale:write', 'customer:write'];
  assert.deepEqual(SCOPE_ORDER.slice(-7), keys);
  for (const key of keys) {
    assert.notEqual(scopeLabel(key), key);
    assert.equal(WRITE_SCOPES.has(key), key !== 'ledger:read');
  }
});
