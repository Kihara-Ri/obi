// 同款批次按发行版本合组；每张仍保留自己的 ID，照片仅共享展示。
import type {AlbumRecord} from '../types';
export type LotScope='inventory'|'shipment'|'photos';
export interface LotGroup {records:AlbumRecord[]; representative:AlbumRecord; id:string}
export function lotGroups(records:AlbumRecord[],scope:LotScope,reserved:(id:string)=>boolean=()=>false):LotGroup[] {
  const buckets=new Map<string,AlbumRecord[]>();
  const hidden=new Set<string>(), groups=new Map<string,LotGroup>();
  for(const r of records){
    if(!r.stockLot) continue;
    if(scope==='inventory' && (!['domestic','overseas'].includes(r.status)||r.listed||r.shipmentId||r.label||reserved(r.id))) continue;
    const identity=[r.stockLot,r.title,r.artist,r.version,r.pressing,r.releaseInfo,r.vinyl,r.packaging];
    const key=JSON.stringify(scope==='photos'?identity:[...identity,r.status,r.price,r.currency,r.location,r.date,r.storage,r.askPrice]);
    const b=buckets.get(key)??[];b.push(r);buckets.set(key,b);
  }
  for(const bucket of buckets.values()){
    const known=new Set(bucket.map(r=>r.obi).filter(Boolean));
    const split=new Map<string,AlbumRecord[]>();
    for(const r of bucket){
      const k=known.size<=1?'':r.obi||'';
      const group=split.get(k)??[];group.push(r);split.set(k,group);
    }
    for(const group of split.values()){
      groups.set(group[0].id,{records:group,representative:group.reduce((a,b)=>(b.photoCount??0)>(a.photoCount??0)?b:a),id:group[0].id});
      for(const r of group.slice(1))hidden.add(r.id);
    }
  }
  return records.filter(r=>!hidden.has(r.id)).map(r=>groups.get(r.id)??{records:[r],representative:r,id:r.id});
}
export function stockLots(records:AlbumRecord[],_selecting:boolean,reserved:(id:string)=>boolean){
  const groups=lotGroups(records,'inventory',reserved), counts=new Map<string,number>(),members=new Map<string,string[]>();
  for(const g of groups)if(g.records.length>1){counts.set(g.representative.id,g.records.length);members.set(g.representative.id,g.records.map(r=>r.id));}
  return {visible:groups.map(g=>g.representative),counts,members};
}
export function stockLotPhotoSource(record:AlbumRecord,records:AlbumRecord[]):AlbumRecord {
  if(record.photoCount||!record.stockLot)return record;
  return lotGroups(records.filter(r=>r.stockLot===record.stockLot),'photos').find(g=>g.records.some(r=>r.id===record.id))?.representative??record;
}
export function selectLotQuantity(selected:ReadonlySet<string>,ids:string[],quantity:number):Set<string>{
  const group=new Set(ids), n=Math.max(0,Math.min(quantity,group.size));
  const keep=[...selected].filter(id=>group.has(id)).slice(0,n);
  const retain=new Set(keep), next=new Set([...selected].filter(id=>!group.has(id)||retain.has(id)));
  for(const id of ids)if(retain.size<n&&!retain.has(id)){retain.add(id);next.add(id);}
  return next;
}
