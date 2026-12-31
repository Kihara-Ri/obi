// 新建、编辑和不同业务入口共用同一套币种选择，防止弹窗或独立选项回流。
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const source = file => readFileSync(new URL(file, import.meta.url), 'utf8');

test('网页共用金额行及 Seg 分段，换币不新开对话框', () => {
  for (const file of ['SaleCostsForm', 'SaleForm', 'shipShared', 'record/MoneySection', 'ConfirmForm', 'ReserveProfitRows']) {
    const code = source('../src/forms/' + file + '.tsx');
    assert.match(code, /<MoneyRow\b/u, file);
    assert.doesNotMatch(code, /className="seg-cur"|<dialog\b/u, file);
  }
  assert.match(source('../src/forms/fields.tsx'), /<CurrencySeg\b/u);
  const exchange = source('../src/forms/ExchangeInput.tsx');
  assert.match(exchange, /<Seg className="seg-cur"/u);
  assert.doesNotMatch(exchange, /showModal|<dialog\b|createPortal/u);
});

test('iOS 金额行复用同一组件', () => {
  for (const file of ['Entry/EntryAmountRow', 'Trade/TradeFields', 'Flow/ShipmentFields', 'Reserve/ReserveInputRow',
    'Shelf/StockExportOptions', 'Shelf/CustomerList']) {
    assert.match(source('../../ios/Obi/' + file + '.swift'), /ExchangeAmount\(/u, file);
  }
  const shared = source('../../ios/Obi/Trade/ExchangeButton.swift');
  assert.match(shared, /CurrencySeg\(title:/u);
  assert.doesNotMatch(shared, /\.sheet\(/u);
});
