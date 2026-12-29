// 仅合并用户显式确认的同款批次；交易、预订、单独编辑后的实物独立显示。
import type {AlbumRecord} from '../types';
export function stockLots(records: AlbumRecord[], selecting: boolean, reserved:(id:string)=>boolean) {
  const counts=new Map<string,number>(), first=new Map<string,string>();
  const visible=records.filter(r=>{
    if(selecting || !r.stockLot || r.revision!==1 || !['domestic','overseas'].includes(r.status) ||
       r.listed || r.shipmentId || r.label || reserved(r.id)) return true;
    const key=JSON.stringify([r.stockLot,r.status,r.title,r.artist,r.price,r.currency,r.location,r.date,r.storage,r.version,r.obi,r.releaseInfo]);
    const prior=first.get(key);
    if(prior){counts.set(prior,(counts.get(prior)??1)+1);return false;}
    first.set(key,r.id);return true;
  });
  return {visible,counts};
}
