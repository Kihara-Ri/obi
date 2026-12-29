// 与 web/src/core/stock-lots.ts 同口径：补照片或未知侧标补全不影响已确认的同款库存。
import Foundation
import ObiCore

public enum StockLots {
    public static func group(_ records:[Record], selecting:Bool, reserved:(String)->Bool) -> (visible:[Record], counts:[String:Int]) {
        var buckets:[Data:[Record]]=[:]
        for r in records {
            guard !selecting, let id=r.id, r.json["stockLot"]?.stringValue != nil,
                  r.status == .domestic || r.status == .overseas,
                  r.listed != true, r.shipmentId == nil, r.label == nil, !reserved(id) else {continue}
            let keys=["stockLot","status","title","artist","price","currency","location","date","storage","version",
                      "pressing","releaseInfo","vinyl","askPrice"]
            guard let key=try? JSONValue.array(keys.map{r.json[$0] ?? .null}).encoded() else {continue}
            buckets[key,default:[]].append(r)
        }
        var counts:[String:Int]=[:], hidden=Set<String>(), replacements:[String:Record]=[:]
        for bucket in buckets.values {
            let known=Set(bucket.compactMap(\.obi).filter{ !$0.isEmpty })
            let groups=Dictionary(grouping:bucket){ known.count<=1 ? "" : $0.obi ?? "" }
            for group in groups.values where group.count>1 {
                guard let first=group.first?.id, let lead=group.reduce(group[0],{ ($1.photoCount ?? 0)>($0.photoCount ?? 0) ? $1 : $0 }).id,
                      let representative=group.first(where:{$0.id==lead}) else {continue}
                counts[lead]=group.count
                replacements[first]=representative
                hidden.formUnion(group.dropFirst().compactMap(\.id))
            }
        }
        return (records.filter{ $0.id.map{ !hidden.contains($0) } ?? true }.map{ r in
            r.id.flatMap{ replacements[$0] } ?? r
        },counts)
    }
}
