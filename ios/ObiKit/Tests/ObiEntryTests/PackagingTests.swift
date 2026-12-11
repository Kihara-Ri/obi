// 覆盖 web/tests/album-packaging 与 vinyl 中属于录入的包装、选项和贴图案例。
import ObiCore
@testable import ObiEntry
import Testing

@Test func knownPackagingAndPlaceholderCases() throws {
    let unknown = textFields(["structure": "unknown"])
    #expect(confirmedPackagingName("", nil, catalog: "") == "")
    #expect(confirmedPackagingName("", nil, catalog: " [unknown] ") == "")
    #expect(confirmedPackagingName("待核对", unknown) == "")
    #expect(confirmedPackagingName("Jewel Case", unknown, catalog: "Jewel Case") == "")
    #expect(confirmedPackagingName("Jewel Case", nil) == "Jewel Case")
    #expect(confirmedPackagingName("", nil, catalog: "Cardboard/Paper Sleeve") == "Cardboard/Paper Sleeve")
    #expect(confirmedPackagingName("", textFields(["structure": "digibook"])) == "Digibook")
    #expect(confirmedPackagingName("Keep Case", nil) == "Keep Case")
    #expect(confirmedPackagingName("", nil, catalog: "None") == "None")
    #expect(confirmedPackagingName("Other", .emptyObject) == "Other")
    for (text, kind) in [("Jewel Case", "jewel"), ("Cardboard/Paper Sleeve", "card-sleeve"),
                         ("Slim Jewel Case", "slimline"), ("Gatefold Sleeve", "gatefold"),
                         ("Digipak", "digipak"), ("Digisleeve", "digisleeve"), ("Digibook", "digibook"),
                         ("Rigid Box", "rigid-box"), ("", "")] {
        #expect(packagingKind(text) == kind)
    }
    let displays = [
        ("Jewel Case", "jewel", "标准塑料盒", "Jewel Case"), ("Keep Case", "other", "DVD 式塑料盒", "Keep Case"),
        ("奇怪包装", "other", "奇怪包装", ""), ("Other", "other", "其他包装", "Other"),
    ]
    for (raw, kind, name, term) in displays {
        let display = packagingDisplay(raw)
        #expect(display.kind == kind && display.name == name && display.term == term)
    }
    #expect(PACKAGING_PRESETS.count == 10)
    for preset in PACKAGING_PRESETS {
        #expect(packagingKind(preset.label) == preset.value)
        #expect(PACKAGING_ZH[preset.value] != nil)
    }
    #expect(PACKAGING_PRESETS.first?.spec["thickness"] == .string("standard"))
}

@Test func legacyLabelsAndExplicitPackagingNames() throws {
    let gatefold = try rawJSON(#"{"structure":"gatefold","miniLP":true,"slipcase":true}"#)
    #expect(formatPackagingName("紙ジャケット", gatefold) == "Gatefold Sleeve · Mini LP + Slipcase")
    #expect(formatPackagingName("Mini LP Sleeve", nil) == "Mini LP Sleeve")
    for name in ["紙ジャケット", "紙ジャケ", "纸盒", "纸质", "Mini LP", "初回限定", "2CD", ""] {
        #expect(resolvedPackaging(name, nil).text("structure").isEmpty)
    }
    #expect(packagingKind("シングル紙ジャケット") == "card-sleeve")
    #expect(packagingKind("見開き紙ジャケット") == "gatefold")
    for name in ["2CD Jewel Case", "双碟 Jewel Case", "Double Disc Jewel Case"] {
        #expect(formatPackagingName(name, nil) == "Jewel Case")
    }
    for name in ["Fat Box Jewel Case", "厚塑料盒", "Multi-CD Jewel Case"] {
        #expect(formatPackagingName(name, nil) == "Multi-CD Jewel Case")
    }
    let explicit = try rawJSON(#"{"structure":"gatefold","panels":3,"finish":"gloss"}"#)
    #expect(formatPackagingName("纸盒", explicit) == "6-panel Digisleeve")
    #expect(formatPackagingName("纸盒", nil) == "纸盒")
    #expect(formatPackagingName("Jewel Case", textFields(["structure":"unknown"])) == "待核对")
    #expect(formatPackagingName("Digipak", .object([JSONMember("panels", .number("4"))])) == "8-panel Digipak")
}

@Test func remappingKeepsCoverRegionsAndOnlySurvivingBindings() throws {
    let spec = try rawJSON(#"{"structure":"gatefold","photos":{"front":0,"insideLeft":1,"insideRight":2},"photoRegions":{"front":[0,0,0.45,0,0.45,1,0,1],"insideLeft":[0,0,0.45,0,0.45,1,0,1],"insideRight":[0.55,0,1,0,1,1,0.55,1]},"extension":{"preserve":true}}"#)
    let reordered = remapPackagingPhotos(spec, entries: [2, -1, 0])
    #expect(reordered?["photos"]?["front"]?.intValue == 2)
    #expect(reordered?["photos"]?["insideRight"]?.intValue == 0)
    #expect(reordered?["photos"]?["insideLeft"] == nil)
    #expect(reordered?["photoRegions"]?["front"] == spec["photoRegions"]?["front"])
    #expect(reordered?["photoRegions"]?["insideRight"] == spec["photoRegions"]?["insideRight"])
    #expect(reordered?["photoRegions"]?["insideLeft"] == nil)
    #expect(reordered?["extension"] == spec["extension"])
    #expect(remapPackagingPhotos(spec, entries: [])?["photos"] == .emptyObject)
    #expect(remapPackagingPhotos(spec, entries: [])?["photoRegions"] == .emptyObject)
    #expect(remapPackagingPhotos(nil, entries: []) == nil)
    let implicit = try rawJSON(#"{"photoRegions":{"front":[0,1],"insideLeft":[1,0]}}"#)
    #expect(remapPackagingPhotos(implicit, entries: [])?["photoRegions"] == (try rawJSON(#"{"front":[0,1]}"#)))
}

@Test func vinylPackagingAndSpecs() throws {
    for preset in VINYL_PACKAGING {
        #expect(packagingKind(preset.label) == preset.value)
        #expect(packagingDisplay(preset.label).name == preset.zh)
        #expect(resolvedPackaging(preset.label, nil).text("structure").isEmpty)
        #expect(formatPackagingName(preset.label, nil) == preset.label)
    }
    #expect(packagingKind("Gatefold Sleeve") == "gatefold")
    for (name, expected) in [("Gatefold Cover", "Gatefold Jacket"), ("Cardboard/Paper Sleeve", "Single Jacket"),
                             ("Box", "Box Set"), ("Single Jacket", "Single Jacket"), ("Jewel Case", ""), ("", "")] {
        #expect(vinylPackagingFromCatalog(name) == expected)
        #expect(initialPackaging(textFields(["format": "Vinyl", "packaging": name])) == expected)
    }
    #expect(initialPackaging(textFields(["format": "CD", "packaging": "Jewel Case"])) == "Jewel Case")
    let info = textFields(["format": "2×12\" Vinyl"])
    #expect(vinylSize(nil, info) == "12")
    #expect(vinylSize(textFields(["size": "10"]), info) == "10")
    #expect(vinylSize(nil, try rawJSON(#"{"media":[{"position":1,"format":"7\"","title":""}]}"#)) == "7")
    #expect(vinylSpecText(textFields(["speed": "33", "color": "红"]), info) == "12″ · 33⅓ 转 · 彩胶（红）")
    #expect(gradeText(textFields(["mediaGrade": "NM", "sleeveGrade": "VG+"])) == "唱片 NM / 封套 VG+")
    #expect(gradeText(.emptyObject).isEmpty)
    #expect(vinylTag(nil, textFields(["format": "Vinyl"])) == "黑胶")
    #expect(cleanVinyl(textFields(["color": " ", "size": " 12 "])) == textFields(["size": "12"]))
    #expect(cleanVinyl(textFields(["color": ""])) == nil)
    let future = try rawJSON(#"{"future":{"precision":0.123456789012345678901},"size":"12"}"#)
    #expect(cleanVinyl(future)?["future"] == future["future"])
    #expect(VINYL_SIZES == ["7", "10", "12"])
    #expect(VINYL_SPEEDS.map(\.label) == ["33⅓", "45", "78"])
}
