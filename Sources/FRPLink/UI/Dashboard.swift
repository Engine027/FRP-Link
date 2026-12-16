import SwiftUI

struct Dashboard: View {
    @EnvironmentObject private var app: Controller
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 208)
            Color.rule.frame(width: 1)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text(app.page.rawValue).font(.system(size: 23, weight: .bold))
                    Spacer()
                    if app.page == .tunnels && app.selected != nil && app.loadError == nil {
                        Button { app.editor = .tunnel(Tunnel()) } label: { Label("添加隧道", systemImage: "plus") }
                            .buttonStyle(ActionStyle()).disabled(!app.editable)
                            .help(app.editable ? "添加隧道" : "请先断开连接再修改隧道")
                    } else { StatusBadge(phase: app.session.phase) }
                }
                .frame(height: 40).padding(.top, 32).padding(.bottom, 20)
                if let error = app.loadError {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                    Text(error).multilineTextAlignment(.center).padding()
                    HStack {
                        Button("查看配置文件") { NSWorkspace.shared.activateFileViewerSelecting([LibraryFile.standard.url]) }
                        Button("重新读取") { app.load() }
                    }
                    Spacer()
                } else {
                    switch app.page {
                    case .tunnels: TunnelsPage()
                    case .logs: LogPage()
                    case .settings: SettingsPage()
                    }
                }
            }
            .padding(.horizontal, 30).padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.workspace)
        }
        .ignoresSafeArea(.container, edges: .top)
        .foregroundStyle(Color.ink).tint(Color.link)
        .frame(minWidth: 896, minHeight: 576)
        .onChange(of: scenePhase) { phase in
            if phase == .active { app.refreshLoginStatus() }
        }
        .sheet(item: $app.editor) { editor in
            switch editor {
            case .server(let item): ServerEditor(server: item)
            case .tunnel(let item): TunnelEditor(tunnel: item)
            }
        }
        .alert("确认删除？", isPresented: Binding(get: { app.removal != nil }, set: { if !$0 { app.removal = nil } }), presenting: app.removal) { item in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { app.handle { try app.remove(item) } }
        } message: { item in
            switch item {
            case .server(let server): Text("将删除服务器“\(server.name)”及其 \(server.tunnels.count) 条隧道和已保存的 Token。")
            case .tunnel(let tunnel): Text("将从当前服务器删除“\(tunnel.name)”隧道。")
            }
        }
        .alert("FRP Link", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("好", role: .cancel) { }
        } message: { Text(app.notice ?? "") }
    }
}

struct Sidebar: View {
    @EnvironmentObject private var app: Controller

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                LinkMark().frame(width: 32, height: 32)
                Text("FRP Link").font(.system(size: 19, weight: .bold, design: .rounded))
            }
            .padding(.leading, 10).padding(.bottom, 23)
            pageButton(.tunnels)
            pageButton(.logs)
            Rectangle().fill(Color.rule).frame(height: 1).padding(.horizontal, 9).padding(.vertical, 13)
            HStack {
                Text("服务器").foregroundStyle(Color.subtle).font(.system(size: 12, weight: .medium))
                Spacer()
                IconButton(icon: "plus", hint: "添加服务器") { app.editor = .server(Server()) }.disabled(!app.editable)
            }.padding(.leading, 12).padding(.trailing, 5)
            if app.library.servers.isEmpty {
                Text("暂无服务器").font(.system(size: 12)).foregroundStyle(Color.subtle).padding(.leading, 12).padding(.top, 6)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(app.library.servers) { server in
                            let current = app.selected?.id == server.id
                            Button { app.select(server) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "server.rack").foregroundStyle(current ? Color.link : .subtle)
                                    Text(server.name).font(.system(size: 13, weight: current ? .semibold : .regular)).lineLimit(1)
                                    Spacer(minLength: 2)
                                    if current { Circle().fill(app.session.phase.tint).frame(width: 7, height: 7) }
                                }
                                .padding(.horizontal, 12).frame(height: 37)
                                .background(current ? Color.panel : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(!app.editable && !current)
                            .help(app.editable || current ? server.address : "请先断开连接再切换服务器")
                        }
                    }
                }
            }
            pageButton(.settings)
            HStack(spacing: 7) {
                Image(systemName: "cpu").font(.system(size: 12))
                Text("frpc  \(AppInfo.engineVersion)").font(.system(size: 11, design: .monospaced))
            }.foregroundStyle(Color.subtle).padding(.top, 10).padding(.leading, 14)
        }
        .padding(.horizontal, 14).padding(.top, 45).padding(.bottom, 21)
        .frame(maxHeight: .infinity, alignment: .topLeading).background(Color.rail)
    }

    private func pageButton(_ page: Page) -> some View {
        let active = app.page == page
        return Button { app.page = page } label: {
            HStack(spacing: 11) {
                Image(systemName: page.symbol).font(.system(size: 14, weight: .medium)).frame(width: 18)
                Text(page.rawValue).font(.system(size: 14, weight: active ? .semibold : .regular))
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 39)
            .foregroundStyle(active ? Color.link : Color.ink)
            .background(active ? Color.link.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
