import AppKit
import CodexKickoffKit
import SwiftUI
import Network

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
    private var observers: [NSObjectProtocol] = []
    private let networkMonitor = NWPathMonitor()
    private var wasOnline: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.controller.recover(reason: "wake") }
        })
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.controller.systemWillSleep() }
        })
        // Ignore the initial report; reconnect only after connectivity was lost.
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let recovered = self.wasOnline == false && online
                self.wasOnline = online
                if recovered { await self.controller.recover(reason: "network restored") }
            }
        }
        networkMonitor.start(queue: DispatchQueue(label: "CodexKickoff.network"))
        Task { await controller.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        networkMonitor.cancel()
        Task { await controller.stop() }
    }
}
