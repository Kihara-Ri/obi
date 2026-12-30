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
    #expect(StockLots.group([a,b],selecting:true,reserved:{_ in false}).visible.count==1)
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

@Test func sameLotShipmentLabelsDoNotSplitAndPhotosFollowAcrossShipments() throws {
    func copy(_ id:String, _ status:String, _ label:String, _ photos:Int, _ catalog:String="SAMPLE", _ obi:String="无侧标", _ lot:String="lot") throws -> Record {
        Record(try JSONValue(data: Data("""
        {"id":"\(id)","stockLot":"\(lot)","status":"\(status)","label":"\(label)","shipmentId":"\(label)","title":"A","artist":"B","price":"100","currency":"JPY","obi":"\(obi)","photoCount":\(photos),"photoRevision":2,"releaseInfo":{"catalogNumber":"\(catalog)"}}
        """.utf8)))
    }
    let a=try copy("a","transit","1",2), b=try copy("b","transit","2",0), c=try copy("c","overseas","3",0)
    let own=try copy("d","sold","4",1), other=try copy("e","transit","5",0,"OTHER")
    let group=StockLots.groups([a,b],scope:.shipment)
    #expect(group.count==1)
    #expect(group.first?.ids==["a","b"])
    let all=[a,b,c,own,other]
    #expect(StockLots.photoSource(for:b,among:all).id=="a")
    #expect(StockLots.photoSource(for:c,among:all).id=="a")
    #expect(StockLots.photoSource(for:own,among:all).id=="d")
    #expect(StockLots.photoSource(for:other,among:all).id=="e")
    let conflict=try copy("f","sold","6",3,"SAMPLE","带侧标")
    let unknown=try copy("g","overseas","7",0,"SAMPLE","")
    #expect(StockLots.photoSource(for:unknown,among:all+[conflict,unknown]).id=="g")
}
