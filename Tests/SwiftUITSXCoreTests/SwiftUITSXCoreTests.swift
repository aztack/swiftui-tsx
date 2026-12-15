import Foundation
import SwiftUITSXCore
import Testing

@Suite("SwiftUITSXCore Tests")
struct SwiftUITSXCoreTests {
    @Test("JSONValue Codable & Any bridge roundtrip")
    func jsonValueRoundtrip() throws {
        let original: JSONValue = .object([
            "null": .null,
            "flag": .bool(true),
            "count": .int(42),
            "ratio": .double(3.5),
            "name": .string("SwiftUITSX"),
            "items": .array([.int(1), .string("two"), .bool(false)])
        ])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        #expect(decoded == original)
        #expect(decoded.objectValue?["count"]?.intValue == 42)
        #expect(decoded.objectValue?["ratio"]?.doubleValue == 3.5)
        #expect(decoded.objectValue?["items"]?.arrayValue?.count == 3)

        let bridged = JSONValue.fromAny(original.toAny())
        #expect(bridged == original)
    }

    @Test("UIIconDescriptor and UIAccessory decoding")
    func iconAndAccessoryDecoding() {
        #expect(UIIconDescriptor.decode(from: .string("sparkles")) == .sfSymbol(name: "sparkles", tintHex: nil))
        #expect(UIIconDescriptor.decode(from: .string("#FF3B30")) == .colorSwatch(hex: "#FF3B30"))
        #expect(UIIconDescriptor.decode(from: .string("/tmp/demo.png")) == .imagePath(path: "/tmp/demo.png"))
        #expect(UIIconDescriptor.decode(from: .string("/tmp/readme.txt")) == .fileIcon(path: "/tmp/readme.txt"))
        #expect(UIIconDescriptor.decode(from: .object(["sfSymbol": .string("bolt"), "tint": .string("#007AFF")])) == .sfSymbol(name: "bolt", tintHex: "#007AFF"))
        #expect(UIIconDescriptor.decode(from: .object(["appIcon": .string("com.apple.Safari")])) == .appIcon(bundleId: "com.apple.Safari"))

        let accessories = UIAccessory.decodeList(from: .array([
            .string("plain"),
            .object([
                "tag": .object(["value": .string("Beta"), "color": .string("#34C759")]),
                "icon": .string("star.fill"),
                "tooltip": .string("Featured")
            ])
        ]))
        #expect(accessories.count == 2)
        #expect(accessories[0].text == "plain")
        #expect(accessories[1].tag == "Beta")
        #expect(accessories[1].tagColor == "#34C759")
        #expect(accessories[1].icon == .sfSymbol(name: "star.fill", tintHex: nil))
    }

    @Test("ReactiveUISessionStore applies delta ops, named slots, resolvedText, and navigation stack")
    func sessionStoreDeltaOps() {
        let store = ReactiveUISessionStore()
        let rawOps: JSONValue = .array([
            .object(["op": .string("create"), "id": .int(1), "type": .string("Text"), "props": .object(["value": .string("Hello ")]), "slots": .object([:]), "children": .array([])]),
            .object(["op": .string("create"), "id": .int(2), "type": .string("Text"), "props": .object(["value": .string("World")]), "slots": .object([:]), "children": .array([])]),
            .object(["op": .string("create"), "id": .int(3), "type": .string("Text"), "props": .object(["font": .string("title")]), "slots": .object([:]), "children": .array([.int(1), .int(2)])]),
            .object(["op": .string("create"), "id": .int(4), "type": .string("Card"), "props": .object(["title": .string("Summary")]), "slots": .object(["header": .int(3)]), "children": .array([])]),
            .object(["op": .string("pushRoot"), "rootId": .int(4)])
        ])
        let ops = UIOp.decodeList(from: rawOps)
        #expect(ops.count == 5)
        store.apply(ops: ops)

        #expect(store.activeRootId == 4)
        #expect(store.canPop == false)
        #expect(store.slotNode("header", of: 4)?.id == 3)
        #expect(store.resolvedText(for: 3) == "Hello World")

        store.apply(ops: [
            .updateProps(id: 4, props: ["title": .string("Updated"), "extra": .string("temp")]),
            .updateProps(id: 4, props: ["extra": .null]),
            .setSlot(id: 4, slot: "header", targetId: nil),
            .create(UINode(id: 5, type: "Detail", props: ["markdown": .string("# Second")])),
            .pushRoot(rootId: 5)
        ])
        #expect(store.node(4)?.stringProp("title") == "Updated")
        #expect(store.node(4)?.props["extra"] == nil)
        #expect(store.slotNode("header", of: 4) == nil)
        #expect(store.canPop == true)
        #expect(store.activeRootId == 5)

        store.apply(ops: [.popRoot])
        #expect(store.activeRootId == 4)
        #expect(store.canPop == false)

        store.apply(ops: [.pushRoot(rootId: 5), .popToRoot, .remove(id: 5)])
        #expect(store.activeRootId == 4)
        #expect(store.node(5) == nil)
    }

    @Test("PinyinConverter and TextSearchMatcher match Chinese Pinyin and compute highlight ranges")
    func pinyinSearchAndHighlights() {
        #expect(TextSearchMatcher.matches(query: "jtb", in: "剪贴板历史"))
        #expect(TextSearchMatcher.matches(query: "jiantieban", in: "剪贴板历史"))
        #expect(TextSearchMatcher.matches(query: "lv", in: "绿色主题"))
        let ranges = TextSearchMatcher.matchRanges(query: "jtb", in: "我的剪贴板工具")
        #expect(!ranges.isEmpty)
        let highlighted = ranges.map { String("我的剪贴板工具"[$0]) }.joined()
        #expect(highlighted == "剪贴板")
    }
}
