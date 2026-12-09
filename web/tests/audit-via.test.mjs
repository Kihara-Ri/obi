import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {auditVia} = require(join(output, 'core/audit-via.js'));

test('auditVia reads the caller recorded by MCP writes', () => {
  assert.equal(auditVia(JSON.stringify({id: 'a', via: 'MCP · 上架Agent'})), 'MCP · 上架Agent');
});

test('auditVia ignores web actions and malformed data', () => {
  assert.equal(auditVia(JSON.stringify({id: 'a'})), null);
  assert.equal(auditVia(undefined), null);
  assert.equal(auditVia('{"via": oops'), null);
  assert.equal(auditVia(JSON.stringify(['via'])), null);
});
