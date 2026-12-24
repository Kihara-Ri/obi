import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {yuan, fmtJPY} = require(join(output, 'core/format.js'));
const {statusName} = require(join(output, 'core/modules.js'));
const {statuses, money} = JSON.parse(readFileSync(new URL('../../contracts/ledger.json', import.meta.url), 'utf8'));

test('三端共享的副本状态与金额样例', () => {
  for (const [status, label] of Object.entries(statuses)) {
    assert.equal(statusName(status, {circulation: true}), label);
  }
  for (const {wire, CNY, JPY} of money) {
    assert.equal(yuan(wire), CNY);
    assert.equal(fmtJPY(wire), JPY);
  }
});
