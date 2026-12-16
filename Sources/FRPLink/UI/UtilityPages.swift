import SwiftUI
import ServiceManagement

struct LogPage: View {
    @EnvironmentObject private var app: Controller
    @ViewState private var onlyProblems = false
    @ViewState private var follow = true

    var body: some View {
        let lines = app.session.logs.filter { !onlyProblems || $0.level != .normal }
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                Toggle("仅警告和错误", isOn: $onlyProblems)
                Toggle("自动滚动", isOn: $follow)
                Spacer()
                Button("清空日志") { app.clearLogs() }.buttonStyle(.link).disabled(app.session.logs.isEmpty)
            }.font(.system(size: 13))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 11) {
                        ForEach(lines) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(entry.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
                                    .foregroundStyle(Color.subtle)
                                Text(entry.level.rawValue).foregroundStyle(entry.level == .normal ? Color.link : entry.level == .warning ? .orange : .red)
                                Text(entry.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }.id(entry.id)
                        }
                    }.font(.system(size: 12, design: .monospaced)).padding(18)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if lines.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "terminal").font(.system(size: 26))
                            Text(onlyProblems ? "暂无警告或错误" : "连接服务器后，运行日志会显示在这里。")
                        }.foregroundStyle(Color.subtle)
                    }
                }
                .onAppear { if follow, let id = lines.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
                .onChange(of: lines.last?.id) { id in if follow, let id { proxy.scrollTo(id, anchor: .bottom) } }
                .onChange(of: follow) { value in if value, let id = lines.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }.card()
            Text("仅在内存中保留本次运行的最近 300 条日志，退出应用后清空。")
                .font(.system(size: 12)).foregroundStyle(Color.subtle).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SettingsPage: View {
    @EnvironmentObject private var app: Controller
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("启动与连接").font(.system(size: 15, weight: .semibold))
                VStack(alignment: .leading, spacing: 16) {
                    row("登录 Mac 时启动", "由 macOS 管理，关闭窗口后可从菜单栏重新打开。") {
                        Toggle("登录 Mac 时启动", isOn: Binding(get: { app.loginStatus == .enabled || app.loginStatus == .requiresApproval }, set: app.setLogin))
                    }
                    if app.loginStatus == .requiresApproval {
                        Button("前往系统设置允许登录项") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(.link)
                    }
                    Divider()
                    row("启动时自动连接", autoConnectHint) {
                        Toggle("启动时自动连接", isOn: Binding(get: { app.selected?.connectOnLaunch == true }, set: app.setAutoConnect))
                            .disabled(!app.editable || app.selected?.enabled.isEmpty != false)
                    }
                    Divider()
                    row("断线重连", "登录成功后网络中断时，frpc 会自动尝试恢复连接。首次登录失败会停止。") {
                        Text("已开启").foregroundStyle(Color.mintInk)
                    }
                }.padding(20).card()
                Text("关于").font(.system(size: 15, weight: .semibold)).padding(.top, 10)
                HStack(spacing: 14) {
                    LinkMark().frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FRP Link  \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").font(.headline)
                        Text("Apple Silicon   ·   frpc \(AppInfo.engineVersion)").foregroundStyle(Color.subtle).font(.system(size: 12))
                    }
                    Spacer()
                    Link("GitHub 项目主页", destination: AppInfo.repositoryURL)
                        .buttonStyle(.link)
                    Button("开源许可") {
                        if let url = Bundle.main.url(forResource: "frp-LICENSE", withExtension: "txt") { NSWorkspace.shared.open(url) }
                    }.buttonStyle(.link)
                }.padding(20).card()
            }.padding(1)
        }
    }

    private var autoConnectHint: String {
        guard let server = app.selected, !server.enabled.isEmpty else { return "请先选择服务器并启用至少一条隧道。" }
        return app.editable ? "仅当启动时选中“\(server.name)”才会连接并启用其隧道。" : "断开连接后可以修改当前服务器的启动选项。"
    }

    private func row<Content: View>(_ title: String, _ hint: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(hint).font(.system(size: 12)).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            content().toggleStyle(.switch).labelsHidden().fixedSize()
        }
    }
}
