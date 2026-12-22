import Foundation
import XCTest
@testable import Luma

final class SystemVPNStartTests: XCTestCase {
    func testAppStartRequiresAValidGrpcPort() {
        XCTAssertEqual(SystemVPNStart.appPort(in: ["GrpcServiceModePort": NSNumber(value: 17079)]), 17079)
        XCTAssertNil(SystemVPNStart.appPort(in: nil))
        XCTAssertNil(SystemVPNStart.appPort(in: [:]))
        XCTAssertNil(SystemVPNStart.appPort(in: ["other": NSNumber(value: 17079)]))
        XCTAssertNil(SystemVPNStart.appPort(in: ["GrpcServiceModePort": "17079" as NSString]))
        for invalidPort in [NSNumber(value: true), NSNumber(value: 17079.5), NSNumber(value: 0), NSNumber(value: 65536)] {
            XCTAssertNil(SystemVPNStart.appPort(in: ["GrpcServiceModePort": invalidPort]))
        }
    }

    func testReadsSelectedProfileFromWorkingDirectory() throws {
        try withWorkingDirectory { working in
            let selected = try writeConfig("chosen", in: working)
            _ = try writeConfig("previous", in: working)
            try writeSelection(#"{"profileId":"chosen"}"#, in: working)

            XCTAssertEqual(try SystemVPNStart.selectedConfig(in: working), selected)
        }
    }

    func testInvalidSelectionNeverResolvesPreviousProfile() throws {
        try withWorkingDirectory { working in
            _ = try writeConfig("previous", in: working)
            XCTAssertThrowsError(try SystemVPNStart.selectedConfig(in: working)) { error in
                XCTAssertEqual(error as? SystemVPNStart.Failure, .selectionUnavailable)
            }

            for selection in [
                #"{"profileId":null}"#, "broken", "{}", #"{"profileId":7}"#,
                #"{"profileId":""}"#, #"{"profileId":"../previous"}"#, #"{"profileId":"chosen\n"}"#,
            ] {
                try writeSelection(selection, in: working)
                XCTAssertThrowsError(try SystemVPNStart.selectedConfig(in: working)) { error in
                    XCTAssertEqual(error as? SystemVPNStart.Failure, .selectionUnavailable)
                }
            }

            let record = working.appendingPathComponent("system_vpn_selection.json")
            let otherRecord = working.appendingPathComponent("other.json")
            try FileManager.default.moveItem(at: record, to: otherRecord)
            try Data(#"{"profileId":"previous"}"#.utf8).write(to: otherRecord)
            try FileManager.default.createSymbolicLink(at: record, withDestinationURL: otherRecord)
            XCTAssertThrowsError(try SystemVPNStart.selectedConfig(in: working)) { error in
                XCTAssertEqual(error as? SystemVPNStart.Failure, .selectionUnavailable)
            }
        }
    }

    func testDeletedOrLinkedProfileNeverResolvesPreviousProfile() throws {
        try withWorkingDirectory { working in
            let previous = try writeConfig("previous", in: working)
            let selected = try writeConfig("chosen", in: working)
            try writeSelection(#"{"profileId":"chosen"}"#, in: working)
            try FileManager.default.removeItem(at: selected)

            XCTAssertThrowsError(try SystemVPNStart.selectedConfig(in: working)) { error in
                XCTAssertEqual(error as? SystemVPNStart.Failure, .configUnavailable)
            }

            try FileManager.default.createSymbolicLink(at: selected, withDestinationURL: previous)
            XCTAssertThrowsError(try SystemVPNStart.selectedConfig(in: working)) { error in
                XCTAssertEqual(error as? SystemVPNStart.Failure, .configUnavailable)
                XCTAssertFalse(error.localizedDescription.contains(working.path))
            }
        }
    }

    func testReadLockCreatesAndKeepsTheSharedLockFile() throws {
        try withWorkingDirectory { working in
            let url = working.appendingPathComponent("system_vpn_selection.lock")
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            let lock = try SystemVPNStart.acquireReadLock(in: working)
            let before = try FileManager.default.attributesOfItem(atPath: url.path)
            try lock.close()
            let after = try FileManager.default.attributesOfItem(atPath: url.path)
            XCTAssertEqual(before[.systemFileNumber] as? NSNumber, after[.systemFileNumber] as? NSNumber)
            XCTAssertEqual(after[.size] as? NSNumber, 0)
        }
    }

    func testReadLockRejectsASymbolicLink() throws {
        try withWorkingDirectory { working in
            let url = working.appendingPathComponent("system_vpn_selection.lock")
            let target = try writeConfig("other", in: working)
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
            XCTAssertThrowsError(try SystemVPNStart.acquireReadLock(in: working)) { error in
                XCTAssertEqual(error as? SystemVPNStart.Failure, .lockUnavailable)
            }
        }
    }

    func testReadLockRejectsADirectory() throws {
        try withWorkingDirectory { working in
            let url = working.appendingPathComponent("system_vpn_selection.lock", isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            XCTAssertThrowsError(try SystemVPNStart.acquireReadLock(in: working)) { error in
                XCTAssertEqual(error as? SystemVPNStart.Failure, .lockUnavailable)
            }
        }
    }

    private func withWorkingDirectory(_ check: (URL) throws -> Void) throws {
        let working = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let configs = working.appendingPathComponent("configs", isDirectory: true)
        try FileManager.default.createDirectory(at: configs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: working) }
        try check(working)
    }

    private func writeConfig(_ id: String, in working: URL) throws -> URL {
        let url = working.appendingPathComponent("configs", isDirectory: true).appendingPathComponent("\(id).json")
        try Data("{}".utf8).write(to: url)
        return url
    }

    private func writeSelection(_ selection: String, in working: URL) throws {
        let url = working.appendingPathComponent("system_vpn_selection.json")
        try Data(selection.utf8).write(to: url, options: .atomic)
    }
}
