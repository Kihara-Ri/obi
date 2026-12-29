import Foundation
import ObiCore
import ObiShelf
import Testing
@Test func confirmedLotsFoldOnlyFreeOriginalCopies() throws {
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
