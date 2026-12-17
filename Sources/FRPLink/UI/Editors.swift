import SwiftUI
import UniformTypeIdentifiers

private struct EditorFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let hint: String
    let save: () throws -> Void
    @ViewBuilder let content: Content
    @ViewState private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.system(size: 20, weight: .semibold))
                Text(hint).font(.system(size: 13)).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
            }
            content
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 10) {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(ActionStyle(primary: false)).keyboardShortcut(.cancelAction)
                Button("保存") {
                    do { try save(); dismiss() } catch { errorText = error.localizedDescription }
                }.buttonStyle(ActionStyle()).keyboardShortcut(.defaultAction)
            }
        }.frame(width: 436).padding(26).foregroundStyle(Color.ink).tint(Color.link)
            .background(Color.workspace).controlSize(.large)
    }
}

private struct Field<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.system(size: 13, weight: .medium))
            content.textFieldStyle(.roundedBorder).accessibilityLabel(label)
        }
    }
}

struct ServerEditor: View {
    @EnvironmentObject private var app: Controller
    @ViewState var server: Server
    @ViewState private var token = ""
    @ViewState private var clearToken = false
    private var hasKey: Bool { server.credentialID != nil }
    private var tokenEnabled: Bool { server.tokenEnabled ?? hasKey }
    private var editing: Bool { app.library.servers.contains { $0.id == server.id } }

    private func chooseCA() {
        let panel = NSOpenPanel()
        panel.title = "选择可信的服务端 CA 证书"
        panel.prompt = "选择证书"
        panel.allowedContentTypes = [.data]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = server.trustedCAPath.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
        if panel.runModal() == .OK, let url = panel.url { server.trustedCAPath = url.path }
    }

    var body: some View {
        EditorFrame(title: editing ? "编辑服务器" : "添加服务器", hint: "使用 frps 的连接地址和服务端口。保存后不会立即连接。", save: {
            try app.saveServer(server, newToken: tokenEnabled && !clearToken ? token : "", clearToken: tokenEnabled && clearToken)
            app.page = .tunnels
        }) {
            Field(label: "服务器名称") { TextField("可选，默认使用服务器地址", text: $server.name) }
            HStack(alignment: .top, spacing: 14) {
                Field(label: "服务器地址") { TextField("IP 或域名", text: $server.host) }
                Field(label: "服务端口") { TextField("7000", text: $server.port) }.frame(width: 110)
            }
            VStack(alignment: .leading, spacing: 9) {
                Toggle("验证服务端证书（可选）", isOn: Binding(
                    get: { server.verifiesServerCertificate },
                    set: { server.allowUnverifiedTLS = !$0 }
                )).controlSize(.regular)
                if !server.verifiesServerCertificate {
                    Label("TLS 传输已加密；未验证证书，无法确认服务器身份。", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if server.verifiesServerCertificate {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("服务端 CA 证书（可选）").font(.system(size: 13, weight: .medium))
                        HStack(spacing: 8) {
                            Text(server.trustedCAPath ?? "默认信任 macOS 系统证书")
                                .font(.system(size: 12, design: .monospaced)).foregroundStyle(server.trustedCAPath == nil ? Color.subtle : Color.ink)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("选择…", action: chooseCA).buttonStyle(ActionStyle(primary: false))
                            if server.trustedCAPath != nil {
                                IconButton(icon: "xmark", hint: "移除自定义 CA") { server.trustedCAPath = nil }
                            }
                        }.padding(.leading, 10).frame(height: 36).background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.rule, lineWidth: 1))
                        Text("使用 macOS 系统信任的 CA 验证证书。使用私有 CA 时选择 PEM CA 文件，服务端证书 SAN 须包含连接使用的 IP 或域名。")
                            .font(.system(size: 12)).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Toggle("使用 Token", isOn: Binding(
                    get: { tokenEnabled },
                    set: { server.tokenEnabled = $0; clearToken = false }
                )).controlSize(.regular)
                if tokenEnabled {
                    Field(label: "认证 Token") {
                        SecureField(hasKey ? "已保存在钥匙串，留空保持不变" : "与服务端设置保持一致", text: $token)
                            .disabled(clearToken)
                    }
                    if hasKey {
                        Toggle("移除已保存的 Token", isOn: $clearToken).controlSize(.regular)
                    }
                    Label(hasKey ? "更换地址或端口时须重新填写或移除 Token。" : "Token 只存入当前 Mac 的钥匙串。", systemImage: "lock.shield")
                        .font(.system(size: 12)).foregroundStyle(Color.subtle)
                } else {
                    Text("服务端未设置 Token 时关闭，连接不会读取钥匙串。")
                        .font(.system(size: 12)).foregroundStyle(Color.subtle)
                }
            }
        }
    }
}

struct TunnelEditor: View {
    @EnvironmentObject private var app: Controller
    @ViewState var tunnel: Tunnel
    private var editing: Bool { app.selected?.tunnels.contains { $0.id == tunnel.id } == true }
    private var kind: Binding<ProxyType> {
        Binding(get: { tunnel.kind }, set: { next in
            if next.needsDomain != tunnel.kind.needsDomain { tunnel.remote = "" }
            tunnel.kind = next
        })
    }

    private var hint: String {
        switch tunnel.kind {
        case .http: return "域名需指向服务器。frps 需配置 vhostHTTPPort；非默认访问端口请在访问时补上端口号。"
        case .https: return "域名需指向服务器。frps 需配置 vhostHTTPSPort；非默认访问端口请在访问时补上端口号。本地服务负责 HTTPS 证书。"
        case .tcp, .udp: return "远程端口需在 frps 允许范围内。连接前请确认本地服务可以对外开放。"
        }
    }

    var body: some View {
        EditorFrame(title: editing ? "编辑隧道" : "添加隧道", hint: "服务器 · \(app.selected?.address ?? "")", save: {
            try app.saveTunnel(tunnel)
            app.page = .tunnels
        }) {
            Field(label: "隧道名称") { TextField("例如 本地网站", text: $tunnel.name) }
            Field(label: "协议") {
                Picker("协议", selection: kind) {
                    ForEach(ProxyType.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).controlSize(.regular)
            }
            HStack(alignment: .top, spacing: 14) {
                Field(label: "本地地址") { TextField("127.0.0.1", text: $tunnel.localHost) }
                Field(label: "本地端口") { TextField("8080", text: $tunnel.localPort) }.frame(width: 110)
            }
            VStack(alignment: .leading, spacing: 8) {
                Field(label: tunnel.kind.needsDomain ? "自定义域名" : "远程端口") {
                    TextField(tunnel.kind.needsDomain ? "app.example.com" : "例如 6000", text: $tunnel.remote)
                }
                Text(hint).font(.system(size: 12)).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("连接时启用此隧道", isOn: $tunnel.enabled).controlSize(.regular)
        }
    }
}
