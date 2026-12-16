import AppKit
import Testing
@testable import tinywhisper

@MainActor @Test func preparePreservesMultipleClipboardFormats() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let item = NSPasteboardItem()
    let data = Data(repeating: 42, count: 4 * 1024 * 1024)
    let type = NSPasteboard.PasteboardType("test.tinywhisper.binary")
    item.setString("original", forType: .string)
    item.setData(data, forType: type)
    let second = NSPasteboardItem()
    second.setString("second", forType: .string)
    #expect(board.writeObjects([item, second]))
    let task = try #require(Paster.prepare(board))
    let snapshot = try #require(await task.value)
    #expect(snapshot.changeCount == board.changeCount)
    board.clearContents()
    #expect(snapshot.changeCount != board.changeCount)
    #expect(board.writeObjects(snapshot.restoredItems()))
    let items = try #require(board.pasteboardItems)
    #expect(items.count == 2)
    #expect(items.first?.string(forType: .string) == "original")
    #expect(items.first?.data(forType: type) == data)
    #expect(items.last?.string(forType: .string) == "second")
}

@Test func pasteLastShortcutIsOptionalAndIndependent() throws {
    var config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
    #expect(config.pasteLast == nil)
    config.toggle = .optionSpace
    config.pasteLast = Shortcut(keyCode: 9, modifiers: 0x1800)
    let restored = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
    #expect(restored.pasteLast == config.pasteLast)
    #expect(restored.toggle == .optionSpace)
}

@Test func customEditorsRemainPasteTargets() {
    #expect(Paster.nonTextRole(kAXButtonRole))
    #expect(!Paster.nonTextRole(kAXTextFieldRole))
    #expect(!Paster.nonTextRole(kAXTextAreaRole))
    #expect(!Paster.nonTextRole("AXWebArea"))
    #expect(!Paster.nonTextRole("AXUnknown"))
}

@Test func emailFormattingIsOptInPerMode() throws {
    let old = try JSONDecoder().decode(Mode.self, from: Data("{}".utf8))
    #expect(old.cleanupControl == "[Styling: semi-formal] [Structure: prose] [Context: general]")
    var mail = old
    mail.email = true
    mail.lists = true
    mail.style = .casual
    let restored = try JSONDecoder().decode(Mode.self, from: JSONEncoder().encode(mail))
    #expect(restored.cleanupControl == "[Styling: casual] [Structure: lists] [Context: email]")
    #expect(!old.email)
}
