import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';
const {output, require} = compiledSources();
const {allocateBatch, batchBody} = require(join(output, 'core/batch-purchases.js'));
test('equal allocation preserves indivisible yen and cents, including zero', () => {
  assert.deepEqual(allocateBatch('1001', 3, 'JPY'), ['334','334','333']);
  assert.deepEqual(allocateBatch('0.02', 3, 'CNY'), ['0.01','0.01','0.00']);
  assert.throws(() => allocateBatch('1.5', 2, 'JPY'));
  assert.throws(() => allocateBatch('-1', 2, 'JPY'));
});
const common = {date:'2026-01-01', location:'Example', currency:'JPY', status:'overseas', order:'EXAMPLE', postage:'101', coupon:'1000', fees:'0.03'};
test('five copies including duplicates, cent-exact totals, append order reference and preserve metadata', () => {
  const rows = [1300,2000,1800,2800,2800].map((price,i) => ({title:'T', price:String(price), currency:'JPY', buyPostage:'0', coupon:'0', fees:'0', releaseInfo:{format:'CD'}, purchaseDraft:'d'+i}));
  const out = batchBody(rows, common);
  assert.equal(out.items.length, 5);
  assert.deepEqual(out.items.map(r=>r.coupon), Array(5).fill('200'));
  assert.deepEqual(out.items.map(r=>r.buyPostage), ['21','20','20','20','20']);
  assert.deepEqual(out.items.map(r=>r.fees), ['0.01','0.01','0.01','0.00','0.00']);
  assert.equal(out.items.reduce((s,r)=>s+Number(r.price)+Number(r.buyPostage)-Number(r.coupon),0),9801);
  assert.equal(out.items[4].purchaseDraft,'d4');
  assert.throws(()=>batchBody([{...rows[0],price:'0'},...rows.slice(1)],common));
  assert.throws(()=>batchBody([rows[0],rows[0]],common));
});
test('identical quantity expands into distinct draft ids with one explicit stock lot and exact per-copy allocation', () => {
  const lot='00000000-0000-4000-8000-000000000001';
  const row={title:'T',price:'800',currency:'JPY',purchaseDraft:'one',_quantity:2,_lot:lot,
    _siblings:[{id:'two',note:'copy two'}], photos:['photo1'],packaging:null};
  const result=batchBody([row],{...common,coupon:'101'});
  assert.equal(result.items.length,2);
  assert.equal(result.items[0].stockLot,lot);
  assert.equal(result.items[1].stockLot,lot);
  assert.deepEqual(result.items.map(r=>r.purchaseDraft),['one','two']);
  assert.deepEqual(result.items.map(r=>r.coupon),['51','50']);
  assert.deepEqual(result.items[1].photos,[]);
  assert.ok(!('_quantity' in result.items[0]));
  assert.throws(()=>batchBody([{...row,_quantity:3}],common));
});
test('only explicitly grouped, equivalent and free copies collapse; quantity drops on sale and selection shows all', () => {
 const {stockLots}=require(join(output,'core/stock-lots.js'));
 const a={id:'a',stockLot:'lot',revision:1,status:'overseas',title:'a',artist:'b',price:'100',currency:'JPY'};
 const b={...a,id:'b'}, c={...a,id:'c',price:'200'};
 assert.deepEqual(stockLots([a,b,c],false,()=>false).visible.map(r=>r.id),['a','c']);
 assert.equal(stockLots([a,b,c],false,()=>false).counts.get('a'),2);
 assert.equal(stockLots([a,b,c],true,()=>false).visible.length,2);
 assert.equal(stockLots([a,b,c],false,id=>id==='b').visible.length,3);
 assert.equal(stockLots([a,{...b,listed:true}],false,()=>false).visible.length,2);
});

test('adding photos, increasing revision and filling an unknown obi keeps a single stock row', () => {
 const {stockLots}=require(join(output,'core/stock-lots.js'));
 const a={id:'a',stockLot:'lot',revision:1,status:'overseas',title:'a',artist:'b',price:'100',currency:'JPY',obi:''};
 const b={...a,id:'b',revision:2,photoCount:2,obi:'无侧标'};
 const grouped=stockLots([a,b],false,()=>false);
 assert.deepEqual(grouped.visible.map(r=>r.id),['b']);
 assert.equal(grouped.counts.get('b'),2);
 assert.equal(stockLots([a,{...b,releaseInfo:{catalogNumber:'OTHER'}}],false,()=>false).visible.length,2);
 assert.equal(stockLots([{...a,obi:'带侧标'},b],false,()=>false).visible.length,2);
 assert.equal(stockLots([a,b,{...a,id:'c',obi:'带侧标'}],false,()=>false).visible.length,3);
 assert.equal(stockLots([a,{...b,status:'domestic'}],false,()=>false).visible.length,2);
 assert.equal(stockLots([a,{...b,stockLot:undefined}],false,()=>false).visible.length,2);
});

test('same lot groups transport labels and shares only missing photos across statuses',()=>{
 const {lotGroups,stockLotPhotoSource,selectLotQuantity}=require(join(output,'core/stock-lots.js'));
 const a={id:'a',stockLot:'lot',status:'transit',label:'001',shipmentId:'sh1',title:'A',artist:'B',price:'100',currency:'JPY',photoCount:2,photoRevision:2,obi:'无侧标',releaseInfo:{catalogNumber:'A'}};
 const b={...a,id:'b',label:'002',photoCount:0,shipmentId:'sh2'}, c={...b,id:'c',status:'overseas'}, d={...b,id:'d',photoCount:1};
 assert.deepEqual(lotGroups([a,b],'shipment').map(g=>g.records.map(r=>r.id)),[['a','b']]);
 assert.equal(stockLotPhotoSource(b,[a,b,c,d]).id,'a');
 assert.equal(stockLotPhotoSource(c,[a,b,c,d]).id,'a');
 assert.equal(stockLotPhotoSource(d,[a,b,c,d]).id,'d');
 const different={...b,id:'e',releaseInfo:{catalogNumber:'OTHER'}};
 assert.equal(stockLotPhotoSource(different,[a,different]).id,'e');
 assert.deepEqual([...selectLotQuantity(new Set(['outside','b']),['a','b','c'],2)],['outside','b','a']);
 assert.deepEqual([...selectLotQuantity(new Set(['outside','b','a']),['a','b','c'],1)],['outside','b']);
});
