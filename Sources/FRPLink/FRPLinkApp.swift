import SwiftUI

@main
struct FRPLinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var controller = Controller()

    var body: some Scene {
        Window("FRP Link", id: "main") {
            Dashboard()
                .environmentObject(controller)
                .onAppear {
                    delegate.onExit = controller.shutdown
                    controller.launch()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1000, height: 665)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("添加服务器…") { controller.editor = .server(Server()) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!controller.editable)
                Button("添加隧道…") { controller.editor = .tunnel(Tunnel()) }
                    .keyboardShortcut("n")
                    .disabled(!controller.editable || controller.selected == nil)
            }
        }

        MenuBarExtra {
            TrayMenu().environmentObject(controller)
        } label: {
            Label("FRP Link · \(controller.session.phase.title)", systemImage: controller.session.phase == .online ? "link.circle.fill" : "link.circle")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onExit: (() -> Void)?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { onExit?() }
}

struct TrayMenu: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var app: Controller

    var body: some View {
        Text("\(app.selected?.name ?? "FRP Link") · \(app.session.phase.title)")
        if app.session.phase.active {
            Button("断开连接") { app.disconnect() }.disabled(app.session.phase == .stopping)
        } else {
            Button("连接服务器") { app.connect() }.disabled(!app.canConnect)
        }
        Divider()
        Button("打开 FRP Link") {
            openWindow(id: "main")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        Button("退出 FRP Link") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }
}
