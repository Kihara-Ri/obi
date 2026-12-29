import Foundation
import ObiCore
import ObiShelf
import Testing
@Test func confirmedLotsFoldOnlyFreeEquivalentCopies() throws {
    func r(_ id:String,listed:Bool=false) throws->Record {
        Record(try JSONValue(data:Data("""
        {"id":"\(id)","stockLot":"lot","revision":1,"status":"overseas","title":"A","artist":"B","price":"100","currency":"JPY","listed":\(listed)}
        """.utf8)))
    }
    let a=try r("a"),b=try r("b"),listed=try r("c",listed:true)
    let folded=StockLots.group([a,b,listed],selecting:false,reserved:{_ in false})
    #expect(folded.visible.count==2)
    #expect(folded.counts["a"]==2)
    #expect(StockLots.group([a,b],selecting:true,reserved:{_ in false}).visible.count==2)
    #expect(StockLots.group([a,b],selecting:false,reserved:{$0=="b"}).visible.count==2)
}

@Test func photoUploadAndUnknownObiDoNotSplitConfirmedLot() throws {
    func r(_ id:String, obi:String, revision:Int, photos:Int, catalog:String="SAMPLE") throws->Record {
        Record(try JSONValue(data:Data("""
        {"id":"\(id)","stockLot":"lot","revision":\(revision),"status":"overseas","title":"A","artist":"B","price":"100","currency":"JPY","obi":"\(obi)","photoCount":\(photos),"releaseInfo":{"catalogNumber":"\(catalog)"}}
        """.utf8)))
    }
    let a=try r("a",obi:"",revision:1,photos:0)
    let b=try r("b",obi:"无侧标",revision:2,photos:2)
    let c=try r("c",obi:"带侧标",revision:1,photos:0)
    let different=try r("d",obi:"无侧标",revision:2,photos:0,catalog:"OTHER")
    let folded=StockLots.group([a,b],selecting:false,reserved:{_ in false})
    #expect(folded.visible.compactMap(\.id)==["b"])
    #expect(folded.counts["b"]==2)
    #expect(StockLots.group([b,c],selecting:false,reserved:{_ in false}).visible.count==2)
    #expect(StockLots.group([a,b,c],selecting:false,reserved:{_ in false}).visible.count==3)
    #expect(StockLots.group([a,different],selecting:false,reserved:{_ in false}).visible.count==2)
}
