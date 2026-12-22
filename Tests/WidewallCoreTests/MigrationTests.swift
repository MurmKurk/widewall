import Foundation
import Testing
@testable import WidewallCore

private func write(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

@Test func supportFolderIsCopiedFromBackdropAndTheOldOneStays() throws {
    let base = tempDir()
    try write("lib", base.appendingPathComponent("Backdrop/library.json"))
    try write("t", base.appendingPathComponent("Backdrop/thumbs/a/b.png"))
    try write("r", base.appendingPathComponent("Backdrop/renders/x.png"))

    let source = migrateSupportFolder(in: base)

    #expect(source?.lastPathComponent == "Backdrop")
    #expect(FileManager.default.fileExists(atPath: base.appendingPathComponent("Widewall/library.json").path))
    #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("Widewall/thumbs").path))
    #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("Widewall/renders").path))
    #expect(FileManager.default.fileExists(atPath: base.appendingPathComponent("Backdrop/library.json").path))
}

@Test func backdropWinsOverBehang() throws {
    let base = tempDir()
    try write("old", base.appendingPathComponent("Behang/library.json"))
    try write("new", base.appendingPathComponent("Backdrop/library.json"))

    migrateSupportFolder(in: base)

    #expect(try String(contentsOf: base.appendingPathComponent("Widewall/library.json"), encoding: .utf8) == "new")
}

@Test func behangIsUsedWhenItIsTheOnlyOne() throws {
    let base = tempDir()
    try write("old", base.appendingPathComponent("Behang/settings.json"))

    #expect(migrateSupportFolder(in: base)?.lastPathComponent == "Behang")
    #expect(FileManager.default.fileExists(atPath: base.appendingPathComponent("Widewall/settings.json").path))
}

@Test func existingWidewallFolderIsNeverTouched() throws {
    let base = tempDir()
    try write("mine", base.appendingPathComponent("Widewall/library.json"))
    try write("old", base.appendingPathComponent("Backdrop/library.json"))

    #expect(migrateSupportFolder(in: base) == nil)
    #expect(try String(contentsOf: base.appendingPathComponent("Widewall/library.json"), encoding: .utf8) == "mine")
}

@Test func nothingToMigrateOnAFreshMac() {
    let base = tempDir()
    #expect(migrateSupportFolder(in: base) == nil)
    #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("Widewall").path))
}
