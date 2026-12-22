import Foundation
import Testing
@testable import WidewallCore

private let json = try! Data(contentsOf: Bundle.module.url(forResource: "Fixtures/spreadpaper_presets", withExtension: "json")!)
private let canvas = CanvasLayout(screens: [uw, k4]).size
private let sizes: [String: CGSize] = [
    "porsche-911-turbo-s-3840x1080-26576.jpg": .init(width: 3840, height: 1080),
    "abstract-waves-3840x1080-26731.jpg": .init(width: 3840, height: 1080),
    "brown-abstract-3840x1080-26733.jpg": .init(width: 3840, height: 1080),
]

@Test func cleanNames() {
    #expect(SpreadPaperImport.cleanFilename("F48148A6-CF45-4E12-892A-1269030C1665_abstract-waves-3840x1080-26731.jpg") == "abstract-waves-3840x1080-26731.jpg")
    #expect(SpreadPaperImport.displayName("abstract-waves-3840x1080-26731.jpg") == "abstract waves")
    #expect(SpreadPaperImport.displayName("hf_20260918_203244_3d3d9070-5423-4541-909d-8f835247b123.png") == "Higgsfield 18-09 20:32")
}

@Test func porscheIsTopAligned() throws {
    let ws = try SpreadPaperImport.convert(presetsJSON: json, sourceDir: URL(fileURLWithPath: "/S"), imageSizes: sizes, canvasMM: canvas)
    let p = try #require(ws.first { $0.name == "porsche 911 turbo s" })
    #expect(p.mode == .spread && p.spread.zoom == 1 && p.source == .spreads)
    #expect(p.files["*"] == "/S/porsche-911-turbo-s-3840x1080-26576.jpg")
    // SpreadPaper moved it down the full 90 pt (= all the way); in mm the slack here is 13.85.
    #expect(abs(p.spread.offset.height - 13.85) < 0.05)
    #expect(p.spread.offset.width == 0)
}

@Test func timeVariantsBecomeLightAndDark() throws {
    let ws = try SpreadPaperImport.convert(presetsJSON: json, sourceDir: URL(fileURLWithPath: "/S"), imageSizes: sizes, canvasMM: canvas)
    let d = try #require(ws.first { $0.name == "abstract waves" })
    #expect(d.files["*"] == "/S/abstract-waves-3840x1080-26731.jpg")
    #expect(d.darkFiles?["*"] == "/S/brown-abstract-3840x1080-26733.jpg")
}

@Test func copySourcesWithCleanNames() throws {
    let from = tempDir(), to = tempDir()
    try Data([1]).write(to: from.appendingPathComponent("F48148A6-CF45-4E12-892A-1269030C1665_abstract-waves-3840x1080-26731.jpg"))
    try Data([1]).write(to: from.appendingPathComponent("spreadpaper_presets.json"))
    try SpreadPaperImport.copySources(from: from, to: to)
    try SpreadPaperImport.copySources(from: from, to: to)   // tweede keer: niets dubbel
    #expect(try FileManager.default.contentsOfDirectory(atPath: to.path) == ["abstract-waves-3840x1080-26731.jpg"])
    #expect(FileManager.default.fileExists(atPath: from.appendingPathComponent("F48148A6-CF45-4E12-892A-1269030C1665_abstract-waves-3840x1080-26731.jpg").path))
}

// MARK: - First start

private func fakeContainer() throws -> URL {
    let c = tempDir()
    try json.write(to: c.appendingPathComponent("spreadpaper_presets.json"))
    for f in ["F48148A6-CF45-4E12-892A-1269030C1665_abstract-waves-3840x1080-26731.jpg",
              "EC04D64F-6BF3-45CB-A6B4-F753C91FE4E2_brown-abstract-3840x1080-26733.jpg",
              "10CDCFC3-C3E7-42F5-A038-79A22205C70A_porsche-911-turbo-s-3840x1080-26576.jpg"] {
        makePNG(c.appendingPathComponent(f), 3840, 1080)
    }
    return c
}

@Test func migrateCopiesThenImportsFromSpreads() throws {
    let spreads = tempDir().appendingPathComponent("Spreads")
    let ws = try SpreadPaperImport.migrate(container: fakeContainer(), to: spreads, canvasMM: canvas)
    #expect(ws.count == 2)
    #expect(ws.allSatisfy { $0.primaryFile?.hasPrefix(spreads.path + "/") == true })
    #expect(ws.allSatisfy { $0.key.size > 0 })
    let waves = try #require(ws.first { $0.name == "abstract waves" })
    #expect(waves.darkFiles?["*"] == spreads.appendingPathComponent("brown-abstract-3840x1080-26733.jpg").path)
    #expect(FileManager.default.fileExists(atPath: spreads.appendingPathComponent("porsche-911-turbo-s-3840x1080-26576.jpg").path))
}

@Test func migrateWithoutSpreadPaperGivesNothing() throws {
    let ws = try SpreadPaperImport.migrate(container: tempDir().appendingPathComponent("weg"), to: tempDir(), canvasMM: canvas)
    #expect(ws.isEmpty)
}

@Test func importedPresetsSurviveTheScan() throws {
    let root = tempDir(), spreads = root.appendingPathComponent("Spreads")
    let imported = try SpreadPaperImport.migrate(container: fakeContainer(), to: spreads, canvasMM: canvas)
    let scanned = Scanner.scan(roots: [root], screens: [uw, k4], existing: imported)
    let porsche = try #require(scanned.first { $0.primaryFile?.hasSuffix("porsche-911-turbo-s-3840x1080-26576.jpg") == true })
    #expect(porsche.name == "porsche 911 turbo s" && porsche.mode == .spread && porsche.source == .spreads)
    #expect(abs(porsche.spread.offset.height) > 0)
}

@Test func unreadablePresetsThrowInsteadOfEmpty() throws {
    let c = try fakeContainer()
    let presets = c.appendingPathComponent("spreadpaper_presets.json")
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: presets.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: presets.path) }
    #expect(throws: (any Error).self) { try SpreadPaperImport.migrate(container: c, to: tempDir(), canvasMM: canvas) }
}
