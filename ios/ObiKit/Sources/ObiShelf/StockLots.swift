// 与 web/src/core/stock-lots.ts 同口径：仅折叠用户确认且未单独处理的同款库存。
import Foundation
import ObiCore

public enum StockLots {
    public static func group(_ records:[Record], selecting:Bool, reserved:(String)->Bool) -> (visible:[Record], counts:[String:Int]) {
        var visible:[Record]=[], counts:[String:Int]=[:], first:[Data:String]=[:]
        for r in records {
            guard !selecting, let id=r.id, r.json["stockLot"]?.stringValue != nil, r.revision == 1,
                  r.status == .domestic || r.status == .overseas,
                  r.listed != true, r.shipmentId == nil, r.label == nil, !reserved(id) else {visible.append(r);continue}
            let keys=["stockLot","status","title","artist","price","currency","location","date","storage","version","obi","releaseInfo"]
            guard let key=try? JSONValue.array(keys.map{r.json[$0] ?? .null}).encoded() else {visible.append(r);continue}
            if let lead=first[key] {counts[lead,default:1]+=1}
            else {first[key]=id;visible.append(r)}
        }
        return (visible,counts)
    }
}
