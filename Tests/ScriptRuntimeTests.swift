import Foundation
import XCTest
@testable import ScriptableXCore

final class ScriptRuntimeTests: XCTestCase {
    private func makeSettings(timeLimit: Double = 10) -> AppSettings {
        var settings = AppSettings()
        settings.scriptTimeLimit = timeLimit
        settings.widgetTimeLimit = timeLimit
        return settings
    }

    private func run(
        _ source: String,
        mode: RuntimeMode = .widget,
        timeLimit: Double = 10,
        arguments: ScriptArguments = .empty,
        name: String = "Runtime Test"
    ) async -> (RunResult, TestSupport.LogBox) {
        let environment = RuntimeEnvironment(
            script: TestSupport.script(name: name),
            mode: mode,
            settings: makeSettings(timeLimit: timeLimit),
            arguments: arguments
        )
        environment.userSource = source
        let logs = TestSupport.LogBox()
        environment.onLog = { level, message in
            logs.append(level, message)
        }
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<RunResult, Never>) in
            let runtime = ScriptRuntime(environment: environment) { result in
                continuation.resume(returning: result)
            }
            runtime.start()
        }
        return (result, logs)
    }

    func testConsoleLogIsForwarded() async {
        let (result, logs) = await run("console.log('hello', 42, { a: 1 });")
        XCTAssertEqual(result.outcome, .success)
        XCTAssertNil(result.error)
        XCTAssertEqual(logs.messages, ["hello 42 {\"a\":1}"])
    }

    func testLogLevelsAreForwarded() async {
        let (result, logs) = await run("""
        console.info('info');
        console.warn('warn');
        console.error('error');
        console.system('system');
        """)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.entries.map { $0.0 }, [.info, .warning, .error, .system])
    }

    func testAsyncAwaitCompletes() async {
        let (result, logs) = await run("""
        const value = await Promise.resolve(21 * 2);
        console.log('value', value);
        """)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["value 42"])
    }

    func testThrownErrorIsReported() async {
        let (result, _) = await run("""
        console.log('before');
        throw new Error('boom');
        """)
        XCTAssertEqual(result.outcome, .failure)
        XCTAssertEqual(result.error?.name, "Error")
        XCTAssertEqual(result.error?.message, "boom")
        XCTAssertFalse(result.error?.stack?.isEmpty ?? true)
    }

    func testSyntaxErrorIsReported() async {
        let (result, _) = await run("const = ;")
        XCTAssertEqual(result.outcome, .failure)
        XCTAssertNotNil(result.error)
        XCTAssertFalse(result.error?.message.isEmpty ?? true)
    }

    func testWidgetSpecIsBuiltFromPreludeClasses() async throws {
        let (result, _) = await run("""
        const widget = new ListWidget();
        widget.backgroundColor = new Color('#171A21');
        const title = widget.addText('Hello Widget');
        title.textColor = new Color('#FFFFFF');
        title.font = Font.boldSystemFont(18);
        widget.addSpacer();
        widget.refreshAfterDate = new Date(Date.now() + 3600000);
        Script.setWidget(widget);
        """)
        XCTAssertEqual(result.outcome, .success)
        let spec = try XCTUnwrap(result.widgetSpec)
        XCTAssertEqual(spec.scriptName, "Runtime Test")
        let root = try XCTUnwrap(spec.root)
        XCTAssertEqual(root.kind, .list)
        XCTAssertEqual(root.backgroundColor, "#171a21")
        let children = try XCTUnwrap(root.children)
        XCTAssertEqual(children.first?.kind, .text)
        XCTAssertEqual(children.first?.text, "Hello Widget")
        XCTAssertEqual(children.first?.color, "#ffffff")
        XCTAssertNotNil(spec.refreshAfter)
    }

    func testWidgetStackLayoutAndPadding() async throws {
        let (result, _) = await run("""
        const widget = new ListWidget();
        widget.setPadding(12, 14, 12, 14);
        widget.spacing = 6;
        const row = widget.addStack();
        row.layoutHorizontally();
        row.spacing = 4;
        row.addText('A');
        row.addText('B');
        Script.setWidget(widget);
        """)
        XCTAssertEqual(result.outcome, .success)
        let root = try XCTUnwrap(result.widgetSpec?.root)
        XCTAssertEqual(root.padding?.top, 12)
        XCTAssertEqual(root.padding?.leading, 14)
        XCTAssertEqual(root.spacing, 6)
        let row = try XCTUnwrap(root.children?.first)
        XCTAssertEqual(row.kind, .stack)
        XCTAssertEqual(row.layout, "horizontal")
        XCTAssertEqual(row.children?.count, 2)
    }

    func testPreludeExposesExpectedAPI() async {
        let (result, logs) = await run("""
        const api = {
          ListWidget,
          WidgetStack,
          WidgetText,
          WidgetImage,
          WidgetSpacer,
          WidgetDate,
          Request,
          FileManager,
          Pasteboard,
          Keychain,
          Device,
          Notification,
          Location,
          Calendar,
          Reminders,
          Photos,
          Widget,
          config,
          btoa,
          atob,
          setWidget: Script.setWidget,
        };
        const missing = Object.keys(api).filter(function (key) {
          const kind = typeof api[key];
          return kind !== 'function' && kind !== 'object';
        });
        console.log(missing.join(','));
        """)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages.first, "")
    }

    func testWidgetReloadAPI() async {
        let (result, logs) = await run("""
        console.log(typeof Widget.reloadAllTimelines);
        console.log(typeof Widget.reloadTimelines);
        Widget.reloadAllTimelines();
        Widget.reloadTimelines('ScriptableXWidget');
        Widget.reloadTimelines();
        console.log('ok');
        """, mode: .app)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["function", "function", "ok"])
    }

    func testWidgetReloadIsIgnoredInsideWidgetRuntime() async {
        let (result, logs) = await run("""
        Widget.reloadAllTimelines();
        console.log('ok');
        """, mode: .widget)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["ok"])
    }

    func testConfigReportsRuntimeMode() async {
        let (appResult, appLogs) = await run("""
        console.log(config.runsInApp, config.runsInWidget, config.runsInPreview);
        """, mode: .app)
        XCTAssertEqual(appResult.outcome, .success)
        XCTAssertEqual(appLogs.messages, ["true false false"])

        let (widgetResult, widgetLogs) = await run("""
        console.log(config.runsInWidget, config.runsInApp, config.runsInPreview);
        """, mode: .widget)
        XCTAssertEqual(widgetResult.outcome, .success)
        XCTAssertEqual(widgetLogs.messages, ["true false false"])

        let (previewResult, previewLogs) = await run("""
        console.log(config.runsInPreview, config.runsInWidget, config.runsInApp);
        """, mode: .preview)
        XCTAssertEqual(previewResult.outcome, .success)
        XCTAssertEqual(previewLogs.messages, ["true false false"])
    }

    func testWidgetReloadIsIgnoredInsidePreviewRuntime() async {
        let (result, logs) = await run("""
        Widget.reloadAllTimelines();
        console.log('ok');
        """, mode: .preview)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["ok"])
    }

    func testWidgetTimelineIsSerializedInDateOrder() async throws {
        let (result, _) = await run("""
        const root = new ListWidget();
        root.addText("now");
        const later = new ListWidget();
        later.addText("later");
        root.timeline = [
          { date: new Date(Date.now() + 120000), widget: later },
          { date: new Date(Date.now() + 60000), widget: later },
          { date: null, widget: later },
          { date: new Date(Date.now() + 180000) }
        ];
        Script.setWidget(root);
        """)
        XCTAssertEqual(result.outcome, .success)
        let spec = try XCTUnwrap(result.widgetSpec)
        let timeline = try XCTUnwrap(spec.timeline)
        XCTAssertEqual(timeline.count, 2)
        XCTAssertLessThan(timeline[0].date, timeline[1].date)
        XCTAssertEqual(timeline[0].root.children?.first?.text, "later")
    }

    func testFileManagerMatchesScriptableStorageAPI() async {
        let (result, logs) = await run("""
        const fm = FileManager.iCloud();
        console.log(fm === FileManager);
        console.log(FileManager.local() === FileManager);
        console.log(fm.joinPath(fm.documentsDirectory(), 'lessons.json'));
        console.log(FileManager.isFileDownloaded('__sx_missing__.json'));
        console.log(FileManager.isFileStoredIniCloud('__sx_missing__.json'));
        """)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(
            logs.messages,
            ["true", "true", "lessons.json", "false", "false"]
        )
    }

    func testBase64HelpersRoundTrip() async {
        let (result, logs) = await run("""
        const encoded = btoa('Scriptable X');
        console.log(encoded);
        console.log(atob(encoded));
        """)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["U2NyaXB0YWJsZSBY", "Scriptable X"])
    }

    func testScriptArgumentsReachJavaScript() async {
        let arguments = ScriptArguments(
            queryParameters: ["name": "Hello World", "count": "2"],
            text: "From a shortcut",
            shortcutName: "Test Shortcut"
        )
        let (result, logs) = await run(
            "console.log(args.text, '|', args.queryParameters.name, '|', args.shortcutName);",
            arguments: arguments
        )
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["From a shortcut | Hello World | Test Shortcut"])
    }

    func testDeviceBridgeWorksInWidgetMode() async {
        let (result, logs) = await run("""
        const name = Device.name();
        console.log(typeof name, name.length > 0);
        """)
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["string true"])
    }

    func testPendingPromiseTimesOut() async {
        let (result, _) = await run(
            "await new Promise(function () {});",
            timeLimit: 0.5
        )
        XCTAssertEqual(result.outcome, .timedOut)
        XCTAssertEqual(result.error?.name, "TimeoutError")
    }

    func testCancellationStopsTheRun() async {
        var settings = AppSettings()
        settings.widgetTimeLimit = 10
        let environment = RuntimeEnvironment(
            script: TestSupport.script(name: "Cancelled"),
            mode: .widget,
            settings: settings
        )
        environment.userSource = "await new Promise(function () {});"

        let runtimeBox = RuntimeBox()
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<RunResult, Never>) in
            let runtime = ScriptRuntime(environment: environment) { result in
                continuation.resume(returning: result)
            }
            runtimeBox.runtime = runtime
            runtime.start()
        }
        XCTAssertEqual(result.outcome, .stopped)
    }

    func testScriptNameIsAvailable() async {
        let (result, logs) = await run(
            "console.log(Script.name(), Script.scriptName);",
            name: "Named Script"
        )
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(logs.messages, ["Named Script Named Script"])
    }
}

/// Holds the runtime so the test can cancel it from the main queue while the
/// JavaScript promise is pending.
private final class RuntimeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: ScriptRuntime?

    var runtime: ScriptRuntime? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
            if newValue != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.runtime?.cancel()
                }
            }
        }
    }
}
