import AppKit
import CodexKickoffKit
import SwiftUI

@main
struct CodexKickoffApp: App {
    @NSApplicationDelegateAdaptor(CodexKickoffAppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            CodexKickoffPanel(
                model: delegate.model,
                onCheck: { Task { await delegate.controller.refresh(reason: "manual") } },
                onSendHello: { Task { await delegate.controller.sendHelloManually() } },
                onQuit: { NSApplication.shared.terminate(nil) }
            )
        } label: {
            MenuBarMeterLabel(windows: delegate.model.quotaWindows)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class CodexKickoffAppDelegate: NSObject, NSApplicationDelegate {
    let model = CodexKickoffModel.loading()
    lazy var controller = CodexKickoffController(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await controller.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task { await controller.stop() }
    }
}
