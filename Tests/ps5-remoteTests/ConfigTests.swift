import XCTest
@testable import ps5_remote

// Exercises loadBindings only: YAML parsing and validation, no HID, AppKit or permissions.
final class ConfigTests: XCTestCase {
    private var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ps5-remote-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    /// Writes `yaml` to a throwaway file and loads it, so a failure names the fixture, not a path.
    private func load(_ yaml: String, file: StaticString = #filePath, line: UInt = #line) throws -> Bindings {
        let url = tmpDir.appendingPathComponent("bindings.yaml")
        try yaml.write(to: url, atomically: true, encoding: .utf8)
        return try loadBindings(path: url.path)
    }

    /// Asserts loadBindings rejects `yaml` with an error whose description contains `containing`.
    private func assertRejects(_ yaml: String, _ containing: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        do {
            _ = try load(yaml, file: file, line: line)
            XCTFail("expected a ConfigError containing '\(containing)', but the config loaded", file: file, line: line)
        } catch let error as ConfigError {
            XCTAssertTrue(error.description.contains(containing),
                          "expected '\(containing)' in '\(error.description)'", file: file, line: line)
        } catch {
            XCTFail("expected a ConfigError, got \(error)", file: file, line: line)
        }
    }

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // ConfigTests.swift
            .deletingLastPathComponent()   // ps5-remoteTests
            .deletingLastPathComponent()   // Tests
    }

    // MARK: - the checked-in config

    func testCheckedInBindingsLoad() throws {
        let bindings = try loadBindings(path: repoRoot.appendingPathComponent("bindings.yaml").path)
        XCTAssertEqual(Set(bindings.layers.keys), ["default", "mouse"])

        let defaultLayer = try XCTUnwrap(bindings.layers["default"])
        XCTAssertNil(defaultLayer.hold, "the default layer must not have a hold button")
        XCTAssertEqual(defaultLayer.leftStick, .directions)
        XCTAssertEqual(defaultLayer.rightStick, .directions)

        let mouse = try XCTUnwrap(bindings.layers["mouse"])
        XCTAssertEqual(mouse.hold, .r2)
        XCTAssertEqual(mouse.leftStick, .mouse)
        XCTAssertEqual(mouse.rightStick, .scroll)
    }

    func testCheckedInRuleListsKeepOrderAndExpandAppGroups() throws {
        let bindings = try loadBindings(path: repoRoot.appendingPathComponent("bindings.yaml").path)
        let rules = try XCTUnwrap(bindings.layers["default"]?.rules[.button(.square)])
        XCTAssertEqual(rules.count, 4)
        // Rule order decides which one matches first, so it must survive parsing.
        XCTAssertEqual(rules[0].apps, ["lightroom"])
        XCTAssertEqual(rules[3].apps, ["firefox", "chrome", "safari"], "app: browser should expand to the group")
        // key: taps once, so it has no release action; hold: presses down and releases up.
        XCTAssertNil(rules[0].release, "key: rules have no release action")
        XCTAssertNotNil(rules[3].release, "hold: rules release the key on button up")
    }

    func testCheckedInPushToTalkRuleHasPressAndRelease() throws {
        let bindings = try loadBindings(path: repoRoot.appendingPathComponent("bindings.yaml").path)
        let rules = try XCTUnwrap(bindings.layers["default"]?.rules[.button(.l2)])
        let rule = try XCTUnwrap(rules.first)
        XCTAssertNotNil(rule.release, "l2 toggles dictation on press and again on release")
        XCTAssertTrue(rule.description.contains("release:"), "got '\(rule.description)'")
    }

    // MARK: - accepted shapes

    func testAppGroupAndBareAppNames() throws {
        let bindings = try load("""
        apps:
          browser: [firefox, chrome]
        layers:
          default:
            bindings:
              square:
                - { app: browser, key: x }
                - { app: ghostty, key: y }
                - { key: z }
        """)
        let rules = try XCTUnwrap(bindings.layers["default"]?.rules[.button(.square)])
        XCTAssertEqual(rules.count, 3)
        XCTAssertEqual(rules[0].apps, ["firefox", "chrome"])
        XCTAssertEqual(rules[1].apps, ["ghostty"], "an unknown app name passes through as itself")
        XCTAssertNil(rules[2].apps, "a rule without app: matches any app")
    }

    func testStickModesAndDefaults() throws {
        let bindings = try load("""
        layers:
          default:
            bindings:
              cross: { key: return }
          scroll:
            hold: l1
            left_stick: scroll
            right_stick: mouse
        """)
        XCTAssertEqual(bindings.layers["default"]?.leftStick, .directions, "unset defaults to directions")
        XCTAssertEqual(bindings.layers["scroll"]?.leftStick, .scroll)
        XCTAssertEqual(bindings.layers["scroll"]?.rightStick, .mouse)
    }

    // MARK: - rejection cases

    func testMissingDefaultLayer() {
        assertRejects("""
        layers:
          mouse:
            hold: r2
        """, "layers.default: missing")
    }

    func testDefaultLayerCannotHaveHold() {
        assertRejects("""
        layers:
          default:
            hold: r2
        """, "layers.default: cannot have hold:")
    }

    func testNonDefaultLayerMustHaveHold() {
        assertRejects("""
        layers:
          default:
            bindings:
              cross: { key: return }
          mouse:
            left_stick: mouse
        """, "layers.mouse: missing hold:")
    }

    func testDuplicatedHoldButton() {
        assertRejects("""
        layers:
          default:
            bindings:
              cross: { key: return }
          mouse:
            hold: r2
          scroll:
            hold: r2
        """, "hold button is already used by layer")
    }

    func testHoldButtonCannotBeBound() {
        assertRejects("""
        layers:
          default:
            bindings:
              r2: { key: return }
          mouse:
            hold: r2
        """, "is the hold button for layer 'mouse'")
    }

    func testUnknownLayerSetting() {
        assertRejects("""
        layers:
          default:
            stick: mouse
        """, "layers.default.stick: unknown layer setting")
    }

    func testUnknownInputName() {
        assertRejects("""
        layers:
          default:
            bindings:
              turbo: { key: return }
        """, "layers.default.bindings.turbo: unknown input")
    }

    func testUnknownStickMode() {
        assertRejects("""
        layers:
          default:
            left_stick: turbo
        """, "layers.default.left_stick: must be directions, mouse, or scroll")
    }

    func testViaOnlyWithKeyAndApplescript() {
        assertRejects("""
        layers:
          default:
            bindings:
              square: { click: left, via: applescript }
        """, "via: only 'applescript' is supported, and only with key:")

        assertRejects("""
        layers:
          default:
            bindings:
              square: { key: x, via: osascript }
        """, "via: only 'applescript' is supported, and only with key:")
    }

    func testReleaseCannotCombineWithHold() {
        assertRejects("""
        layers:
          default:
            bindings:
              square: { hold: cmd+d, release: { key: x } }
        """, "release: cannot be combined with hold/click_hold")
    }

    func testUnknownKeyAndModifier() {
        assertRejects("""
        layers:
          default:
            bindings:
              square: { key: nope }
        """, "unknown key in 'nope'")

        assertRejects("""
        layers:
          default:
            bindings:
              square: { key: hyper+a }
        """, "unknown modifier 'hyper'")
    }

    func testUnknownBuiltin() {
        assertRejects("""
        layers:
          default:
            bindings:
              square: { builtin: launch_rocket }
        """, "unknown builtin 'launch_rocket'")
    }

    func testTopLevelMustBeAMapping() {
        assertRejects("- one\n- two\n", "top level must be a mapping")
    }

    func testMissingFileIsAConfigError() {
        let missing = tmpDir.appendingPathComponent("does-not-exist.yaml").path
        XCTAssertThrowsError(try loadBindings(path: missing)) { error in
            XCTAssertTrue(error is ConfigError, "got \(type(of: error))")
        }
    }
}
