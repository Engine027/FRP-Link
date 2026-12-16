import SwiftUI

struct TunnelsPage: View {
    @EnvironmentObject private var app: Controller
    @ViewState private var query = ""

    var body: some View {
        if let server = app.selected {
            VStack(alignment: .leading, spacing: 16) {
                ServerSummary(server: server)
                if app.session.phase == .failed || app.session.routes.values.contains(.failed) {
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.circle.fill")
                        Text(app.session.lastError ?? "部分隧道未启动，请检查远程端口或域名。")
                            .lineLimit(2).truncationMode(.tail)
                        Spacer()
                        Button("查看日志") { app.page = .logs }.buttonStyle(.link)
                    }.foregroundStyle(Color.red).font(.system(size: 12))
                }
                HStack(spacing: 8) {
                    Text("隧道列表").font(.system(size: 16, weight: .semibold))
                    Text("\(server.tunnels.count)").foregroundStyle(Color.subtle).font(.system(size: 13, design: .rounded))
                    Spacer()
                    if !server.tunnels.isEmpty {
                        HStack(spacing: 7) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Color.subtle)
                            TextField("搜索名称或地址", text: $query).textFieldStyle(.plain).font(.system(size: 12))
                            if !query.isEmpty { IconButton(icon: "xmark.circle.fill", hint: "清空搜索") { query = "" } }
                        }
                        .padding(.horizontal, 9).frame(width: 192, height: 30).card(8)
                    }
                }
                .frame(height: 32).padding(.top, 5)
                if server.tunnels.isEmpty {
                    VStack(spacing: 15) {
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 24, weight: .medium))
                            .foregroundStyle(Color.link).frame(width: 56, height: 56)
                            .background(Color.link.opacity(0.09), in: Circle())
                        Text("添加第一条隧道").font(.system(size: 17, weight: .semibold))
                        Text("选择协议，填写本地服务地址和远程端口或域名。")
                            .font(.system(size: 13)).foregroundStyle(Color.subtle)
                        Button { app.editor = .tunnel(Tunnel()) } label: { Label("添加隧道", systemImage: "plus") }
                            .buttonStyle(ActionStyle(primary: false)).padding(.top, 2)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).card()
                } else {
                    let matches = server.tunnels.filter { t in
                        query.trimmed.isEmpty || [t.name, t.kind.title, t.localAddress, t.publicAddress(on: server.host)]
                            .contains { $0.localizedCaseInsensitiveContains(query.trimmed) }
                    }
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Text("隧道 / 协议").frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
                            Text("本地服务 → 远程入口").frame(minWidth: 176, maxWidth: .infinity, alignment: .leading)
                            Text("状态").frame(width: 74, alignment: .leading)
                            Text("启用").frame(width: 40)
                            Text("操作").frame(width: 53)
                        }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.subtle)
                            .padding(.horizontal, 18).frame(height: 39)
                        Color.rule.frame(height: 1)
                        if matches.isEmpty {
                            Text("没有匹配的隧道").foregroundStyle(Color.subtle).frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(matches) { t in
                                        TunnelRow(tunnel: t, host: server.host)
                                        if t.id != matches.last?.id { Color.rule.frame(height: 1).padding(.horizontal, 18) }
                                    }
                                }
                            }
                        }
                    }.card()
                    Text(app.session.phase.active ? "修改配置前请先断开连接。关闭窗口后，隧道会在菜单栏继续运行。" : "连接服务器时，将启动所有已启用的隧道。")
                        .font(.system(size: 12)).foregroundStyle(Color.subtle)
                }
            }.onChange(of: server.id) { _ in query = "" }
        } else {
            Welcome()
        }
    }
}

private struct Welcome: View {
    @EnvironmentObject private var app: Controller
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            LinkArtwork().padding(.bottom, 13)
            Text("连接你的第一台服务器").font(.system(size: 24, weight: .semibold))
            Text("添加运行 frps 的服务器，再为本地服务创建隧道。")
                .font(.system(size: 14)).foregroundStyle(Color.subtle).padding(.top, 11)
            Button { app.editor = .server(Server()) } label: { Label("添加服务器", systemImage: "plus") }
                .buttonStyle(ActionStyle(large: true)).padding(.top, 25)
            Spacer(minLength: 10)
            HStack(spacing: 6) {
                Image(systemName: "lock.shield")
                Text("Token 保存在本机钥匙串，连接默认使用 TLS。")
            }.font(.system(size: 12)).foregroundStyle(Color.subtle).padding(.bottom, 18)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).card(18)
    }
}

private struct ServerSummary: View {
    @EnvironmentObject private var app: Controller
    let server: Server
    var body: some View {
        let phase = app.session.phase
        VStack(spacing: 14) {
            HStack(spacing: 13) {
                Image(systemName: "server.rack").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.link)
                    .frame(width: 44,height: 44).background(Color.link.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(server.name).font(.system(size: 17, weight: .semibold)).lineLimit(1).help(server.name)
                        StatusBadge(phase: phase).fixedSize()
                    }
                    Text(server.address).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.subtle)
                        .lineLimit(1).textSelection(.enabled).help(server.address)
                }
                Spacer(minLength: 0)
                Menu {
                    Button("编辑服务器…") { app.editor = .server(server) }
                    Button("删除服务器…", role: .destructive) { app.removal = .server(server) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 30,height: 30).contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(!app.editable).help("服务器选项")
                if phase.active {
                    Button { app.disconnect() } label: {
                        Label(phase == .starting ? "取消连接" : "断开连接", systemImage: "power")
                    }.buttonStyle(ActionStyle(primary: false)).disabled(phase == .stopping)
                } else {
                    Button { app.connect() } label: { Label("连接服务器", systemImage: "power") }
                        .buttonStyle(ActionStyle()).disabled(!app.canConnect)
                        .help(server.enabled.isEmpty ? "请先添加并启用隧道" : "连接并启动已启用的隧道")
                }
            }
            Color.rule.frame(height: 1)
            HStack(spacing: 19) {
                Label("TLS 加密", systemImage: "lock.shield")
                Label(server.credentialID == nil ? "未设置 Token" : "Token 认证", systemImage: "key")
                Spacer(minLength: 2)
                if let start = app.session.connectedAt {
                    Text(start, style: .timer).monospacedDigit().fixedSize()
                }
                Text(phase.active ? "已启动 \(app.session.routes.values.filter { $0 == .ready }.count) / \(server.enabled.count)" : "已启用 \(server.enabled.count) / \(server.tunnels.count)")
            }.font(.system(size: 12)).foregroundStyle(Color.subtle)
        }.padding(20).card()
    }
}

private struct TunnelRow: View {
    @EnvironmentObject private var app: Controller
    let tunnel: Tunnel
    let host: String
    @ViewState private var copied = false

    private var status: (String, Color) {
        if !tunnel.enabled { return ("已停用", .subtle) }
        let phase = app.session.phase
        guard phase == .online else { return (phase.active ? phase.title : "未启动", phase.tint) }
        switch app.session.routes[tunnel.name] {
        case .ready: return ("运行中", .mintInk)
        case .failed: return ("启动失败", .red)
        case nil: return ("启动中", .orange)
        }
    }

    var body: some View {
        let address = tunnel.publicAddress(on: host)
        let color: Color = tunnel.kind.needsDomain ? .mintInk : .link
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(tunnel.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).help(tunnel.name)
                Text(tunnel.kind.title).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(color)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
            }.frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(tunnel.localAddress).foregroundStyle(Color.subtle).lineLimit(1).help(tunnel.localAddress)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(address, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    HStack(spacing: 5) {
                        Text(address).lineLimit(1).truncationMode(.middle)
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10))
                    }.foregroundStyle(copied ? Color.mintInk : .link)
                }.buttonStyle(.plain).help("复制 \(address)")
            }.font(.system(size: 12, design: .monospaced)).frame(minWidth: 176, maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Circle().fill(status.1).frame(width: 6, height: 6)
                Text(status.0).font(.system(size: 12)).foregroundStyle(status.1)
            }.frame(width: 74, alignment: .leading)
            Toggle("启用 \(tunnel.name)", isOn: Binding(get: { tunnel.enabled }, set: { value in
                var changed = tunnel
                changed.enabled = value
                app.handle { try app.saveTunnel(changed) }
            })).toggleStyle(.switch).controlSize(.small).labelsHidden().frame(width: 40).disabled(!app.editable)
            HStack(spacing: 1) {
                IconButton(icon: "pencil", hint: "编辑隧道") { app.editor = .tunnel(tunnel) }
                IconButton(icon: "trash", hint: "删除隧道") { app.removal = .tunnel(tunnel) }
            }.frame(width: 53).disabled(!app.editable)
        }.padding(.horizontal, 18).frame(height: 70)
    }
}
