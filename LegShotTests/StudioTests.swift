import UIKit
import XCTest
@testable import LegShot

final class StudioTests: XCTestCase {
    func testCompleteLibraryAndOfflineCode() throws {
        XCTAssertEqual(Look.all.count,120)
        XCTAssertEqual(Set(Look.all.map(\.source)).count,120)
        XCTAssertEqual(Look.all.filter { $0.tags.contains("美食") }.count,20)
        XCTAssertGreaterThanOrEqual(Look.all.filter { $0.tags.contains("海边") }.count,28)
        for look in Look.all { autoreleasepool { XCTAssertNotNil(look.card.image,"look_\(look.id)") } }
        let book = try Look.example()
        XCTAssertEqual(book.items.map(\.ref), [309,316,312,303,331])
        let word = try book.portableCode()
        XCTAssertEqual(try PosePack.portable(word),book)
        XCTAssertThrowsError(try PosePack.portable("POSE1-%%%"))
        XCTAssertThrowsError(try PosePack(name:"too many",items:Array(repeating:book.items[0],count:25)).bytes())
        XCTAssertNil(PoseCard.web("file:///private/path"))
        XCTAssertEqual(PoseCard.sharedText("看看 https://example.org/sample 这张")?.link,"https://example.org/sample")
        XCTAssertFalse(PoseCloud.enabled)
    }

    @MainActor func testArchiveRoundtripAndProtection() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let shelf = PoseShelf(folder:folder)
        let sample = try Look.example()
        try shelf.stage(sample)
        XCTAssertTrue(shelf.custom.isEmpty)
        try shelf.resolve(XCTUnwrap(shelf.previews.first),accept:false)
        XCTAssertTrue(shelf.custom.isEmpty)
        try shelf.stage(sample)
        try shelf.resolve(XCTUnwrap(shelf.previews.first),accept:true)
        XCTAssertEqual(shelf.custom.count,1)
        XCTAssertEqual(try shelf.save(sample),shelf.incoming)
        let image = try XCTUnwrap(Look.get(37)?.card.image?.jpegData(compressionQuality:0.84))
        let own = PoseCard(title:"自带图",jpeg:try PoseCard.cleanImage(image))
        let link = try XCTUnwrap(PoseCard.sharedText("https://example.org/demo"))
        try shelf.addLoose([own,link]); try shelf.addLoose([own])
        XCTAssertEqual(shelf.tiles(ShelfIndex.inbox).count,2)
        let album = try shelf.create("探店",under:nil)
        let close = try shelf.create("特写",under:album)
        try shelf.move(shelf.tiles(ShelfIndex.inbox),to:close)
        let pack = try XCTUnwrap(shelf.get(close)?.book)
        XCTAssertThrowsError(try pack.portableCode())
        XCTAssertEqual(try PosePack.decode(pack.bytes()).items.count,2)
        let reloaded = PoseShelf(folder:folder)
        XCTAssertEqual(reloaded.get(close)?.book,pack)
        try reloaded.move([reloaded.tiles(close)[1]],to:close,before:0)
        XCTAssertEqual(reloaded.tiles(close).first?.card,link)
        try reloaded.move([reloaded.tiles(close)[1]],to:ShelfIndex.bin)
        try reloaded.restore(XCTUnwrap(reloaded.tiles(ShelfIndex.bin).first))
        XCTAssertEqual(reloaded.tiles(close).last?.card,own)
        try reloaded.remove(album)
        XCTAssertNil(reloaded.get(close)?.parent)
        try reloaded.remove(close)
        XCTAssertEqual(reloaded.tiles(ShelfIndex.inbox).count,2)
    }

    @MainActor func testMixedLabelsPersistWithoutCopyingCatalog() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let shelf = PoseShelf(folder:folder)
        let look = try XCTUnwrap(Look.get(503))
        let original = shelf.index.tile(for:look)
        try shelf.addLoose([XCTUnwrap(PoseCard.sharedText("https://example.org/one"))])
        let local = try XCTUnwrap(shelf.tiles(ShelfIndex.inbox).first)
        try shelf.applyLabel("远足",to:[local,original],create:true)
        XCTAssertEqual(shelf.tiles(ShelfIndex.inbox).count,1)
        XCTAssertFalse(look.tags.contains("远足"))
        XCTAssertThrowsError(try shelf.applyLabel("未分类",to:[],create:true))
        XCTAssertThrowsError(try shelf.applyLabel("重复写入",to:[local],create:true))
        XCTAssertThrowsError(try shelf.renameLabel("海边",to:nil))
        try shelf.renameLabel("远足",to:"周末游")
        let again = PoseShelf(folder:folder)
        XCTAssertEqual(again.index.tile(for:look).card.tags?.first,"周末游")
        XCTAssertEqual(again.tiles(ShelfIndex.inbox).first?.card.tags,["周末游"])
        try again.renameLabel("周末游",to:nil)
        XCTAssertEqual(again.index.tile(for:look).card,original.card)
        XCTAssertEqual(again.tiles(ShelfIndex.inbox).first?.card.tags,[])
        let old = try JSONDecoder().decode(ShelfIndex.self,from:Data("{\"books\":[]}".utf8))
        XCTAssertTrue(old.userTags.isEmpty)
    }

    func testFocusAndSceneSurviveEditingAndPortableCode() throws {
        XCTAssertNil(FramingPoint.read("构图点：左起 101%，上起 5%"))
        XCTAssertNil(FramingPoint.read("构图点：左起 001%，上起 5%"))
        let point = FramingPoint(x:0.23,y:0.7)
        XCTAssertEqual(point.location(in:CGSize(width:200,height:100)),CGPoint(x:46,y:70))
        let card = try XCTUnwrap(Look.get(125)?.card)
        let lesson = PhotoLesson(size:CGSize(width:400,height:600),subject:Demo.ready.subject,tags:["坐姿","半身"])
        XCTAssertEqual(lesson.scene,.seated);XCTAssertNil(lesson.below)
        XCTAssertEqual(LessonScene.suggest(tags:["双人"],subject:Demo.ready.subject),.group)
        let next = try XCTUnwrap(lesson.draft(card,scene:.seated,focus:point))
        let revised = try XCTUnwrap(lesson.draft(next,scene:.seated,focus:lesson.point))
        XCTAssertEqual(FramingPoint.removing(from:next.shot),FramingPoint.removing(from:revised.shot))
        XCTAssertTrue(revised.shot.contains(card.shot));XCTAssertTrue(revised.note.contains(card.note))
        let code = try PosePack(name:"试拍",items:[next]).portableCode()
        let decoded = try PosePack.portable(code)
        XCTAssertEqual(FramingPoint.read(decoded.items[0].shot),point)
        var long = next; long.shot = String(repeating:"长",count:800)
        XCTAssertNil(lesson.draft(long,scene:.full,focus:point))
    }

    @MainActor func testStudioDoesNotCaptureAndNeverReusesPreview() {
        let model = ShotModel(demo:.ready)
        let before = model.subject
        model.browsing = true; model.autoShutter = true
        model.update(nil); model.shoot(casual:false)
        XCTAssertEqual(model.subject,before); XCTAssertNil(model.capture); XCTAssertNil(model.guided)
        model.browsing = false; model.rearm(); model.update(nil)
        XCTAssertNil(model.subject)
    }
}
