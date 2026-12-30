// The SwiftUI geometry layer stays native. Flag changes to its upstream contract.
import {readFileSync,readdirSync} from 'node:fs'
const read=name=>readFileSync(new URL(name,import.meta.url),'utf8')
const flip=read('../../web/src/pages/useShelfFlip.ts')
const swift=read('../Obi/Shelf/ShelfFlip.swift')
const view=read('../Obi/Browsing/InventoryView.swift')
function constant(name){
  const number=Number(flip.match(new RegExp('const '+name+' = (\\d+);'))?.[1])
  if(!Number.isInteger(number)||number<=0)throw Error('Missing shelf animation '+name)
  return number
}
const move=constant('MOVE_MS')
const curve=flip.match(/const EASE = 'cubic-bezier\(([^)]+)\)'/)?.[1].split(',').map(Number)
if(!curve||curve.length!==4||!curve.every(Number.isFinite))throw Error('Unmapped shelf easing')
for(const term of ['sources.count < '+constant('MAX'),'.milliseconds('+move+')',
  '.timingCurve('+curve.join(', ')+', duration: '+move/1000+')']){
  if(!swift.includes(term))throw Error('Review ShelfFlip.swift: '+term)
}
if(!view.includes('duration: '+constant('FADE_MS')/1000+'), value: display')){
  throw Error('Review shelf fade duration in InventoryView.swift')
}
// UIColor 的动态闭包跟着系统每项属性重算。抽屉收起时玻璃层级一变，背后整屏文字都要重排，松手会停住。
const sources=new URL('../Obi/',import.meta.url)
for(const file of readdirSync(sources,{recursive:true})){
  if(file.endsWith('.swift')&&/UIColor\s*(\{|\(dynamicProvider)/.test(readFileSync(new URL(file,sources),'utf8'))){
    throw Error('Use an asset color from generate.mjs instead of a UIColor closure: '+file)
  }
}
// 买入日期浮层由系统负责双向过渡，日期文字与胶囊宽度跟随共享动效。
const purchaseDay=read('../Obi/Entry/PurchaseDayPicker.swift')
for(const term of ['.popover(isPresented:', '.presentationCompactAdaptation(.popover)', '.ledgerAnimation(value: day)']){
  if(!purchaseDay.includes(term))throw Error('Review purchase calendar transitions: '+term)
}
