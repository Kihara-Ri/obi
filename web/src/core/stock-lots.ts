// 仅合并用户显式确认的同款批次；补照片、备注、未知侧标补全不拆分实物组。
// 发行资料、位置、价格或已知侧标冲突，以及交易、预订、选择，仍逐张显示。
import type {AlbumRecord} from '../types';
export function stockLots(records: AlbumRecord[], selecting: boolean, reserved:(id:string)=>boolean) {
  const counts=new Map<string,number>(), buckets=new Map<string,AlbumRecord[]>();
  const hidden=new Set<string>(), replacements=new Map<string,AlbumRecord>();
  for(const r of records){
    if(selecting || !r.stockLot || !['domestic','overseas'].includes(r.status) ||
       r.listed || r.shipmentId || r.label || reserved(r.id)) continue;
    const key=JSON.stringify([r.stockLot,r.status,r.title,r.artist,r.price,r.currency,r.location,r.date,
      r.storage,r.version,r.pressing,r.releaseInfo,r.vinyl,r.askPrice]);
    const bucket=buckets.get(key)??[];bucket.push(r);buckets.set(key,bucket);
  }
  for(const bucket of buckets.values()){
    const known=new Set(bucket.map(r=>r.obi).filter(Boolean));
    // 未知不是另一种侧标。若有两种已确认状态，未知记录不能替任何一组背书。
    const groups=new Map<string,AlbumRecord[]>();
    for(const r of bucket){
      const k=known.size<=1?'':r.obi||'';
      const group=groups.get(k)??[];group.push(r);groups.set(k,group);
    }
    for(const group of groups.values()){
      if(group.length<2)continue;
      const lead=group.reduce((a,b)=>(b.photoCount??0)>(a.photoCount??0)?b:a);
      counts.set(lead.id,group.length);
      replacements.set(group[0].id,lead);
      for(const r of group.slice(1))hidden.add(r.id);
    }
  }
  return {visible:records.filter(r=>!hidden.has(r.id)).map(r=>replacements.get(r.id)??r),counts};
}
