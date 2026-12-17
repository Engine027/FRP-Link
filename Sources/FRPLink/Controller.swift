import SwiftUI
import ServiceManagement

enum AppInfo {
    static let engineVersion = "0.72.1"
    static let repositoryURL = URL(string: "https://github.com/Engine027/FRP-Link")!
}

enum Page: String {
    case tunnels = "隧道管理", logs = "运行日志", settings = "设置"
    var symbol: String {
        switch self {
        case .tunnels: return "arrow.left.arrow.right"
        case .logs: return "terminal"
        case .settings: return "gearshape"
        }
    }
}

enum Editor: Identifiable {
    case server(Server), tunnel(Tunnel)
    var id: UUID {
        switch self {
        case .server(let server): return server.id
        case .tunnel(let tunnel): return tunnel.id
        }
    }
}

@MainActor
final class Controller: ObservableObject {
    @Published private(set) var library = Library()
    @Published private(set) var session = Session()
    @Published private(set) var loadError: String?
    @Published var page: Page = .tunnels
    @Published var editor: Editor?
    @Published var removal: Editor?
    @Published var notice: String?
    @Published var loginStatus = SMAppService.mainApp.status
    private let client: ClientProcess
    private let file: LibraryFile

    init(file: LibraryFile = .standard, executable: URL? = nil) {
        self.file = file
        client = executable.map(ClientProcess.init(executable:)) ?? ClientProcess()
        client.onOutput = { [weak self] batch in
            guard let self else { return }
            var updated = self.session
            for item in batch { updated.receive(item) }
            self.session = updated
        }
        client.onExit = { [weak self] status in self?.session.finish(status: status) }
        load()
    }

    var selected: Server? { library.selected }
    var editable: Bool { !session.phase.active && loadError == nil }
    var canConnect: Bool {
        editable && editor == nil && removal == nil && selected?.enabled.isEmpty == false
    }

    func load() {
        do {
            library = try file.load()
            loadError = nil
        } catch { loadError = "读取服务器配置失败，原文件已保留。\n\(error.localizedDescription)" }
    }

    private var didLaunch = false
    func launch() {
        guard !didLaunch else { return }
        didLaunch = true
        if selected?.connectOnLaunch == true && canConnect { connect() }
    }

    func shutdown() { client.shutdown() }

    func connect() {
        guard canConnect, let selected else { return }
        session.begin(selected)
        do {
            let token = try selected.activeCredentialID.map(TokenStore.read)
            try client.start(server: selected, token: token)
        } catch {
            session.lastError = error.localizedDescription
            session.finish(status: -1)
        }
    }

    func disconnect() {
        guard session.phase.active && session.phase != .stopping else { return }
        session.phase = .stopping
        client.stop()
    }

    func clearLogs() { session.logs = [] }

    func handle(_ operation: () throws -> Void) {
        do { try operation() } catch { notice = error.localizedDescription }
    }

    func select(_ server: Server) {
        if selected?.id != server.id {
            guard editable else { return }
            var copy = library
            copy.selectedID = server.id
            handle { try store(copy) }
        }
        page = .tunnels
    }

    private func store(_ changed: Library) throws {
        guard editable else { throw ClientError("请先断开连接再修改配置。") }
        var changed = changed
        try changed.normalize()
        try file.save(changed)
        if library.selectedID != changed.selectedID || session.phase == .failed {
            session.phase = .offline
            session.lastError = nil
        }
        library = changed
    }

    private func forget(_ id: UUID) {
        do { try TokenStore.remove(id) }
        catch { notice = "配置已保存，旧 Token 未能从钥匙串删除。\n\(error.localizedDescription)" }
    }

    func saveServer(_ draft: Server, newToken: String = "", clearToken: Bool = false) throws {
        guard editable else { throw ClientError("当前无法修改服务器。") }
        var server = draft
        var changed = library
        let index = changed.servers.firstIndex { $0.id == server.id }
        let old = index.map { changed.servers[$0] }
        let newID = newToken.isEmpty ? nil : UUID()
        server.credentialID = newID ?? (clearToken ? nil : old?.credentialID)
        if clearToken && newID == nil { server.tokenEnabled = false }
        try server.normalize()
        if let old, old.address != server.address {
            server.connectOnLaunch = false
            if old.credentialID != nil && newToken.isEmpty && !clearToken {
                throw ClientError("服务器地址或端口已变更，请重新输入 Token 或选择移除。")
            }
        }
        if let index { changed.servers[index] = server }
        else { changed.servers.append(server) }
        changed.selectedID = server.id
        // Commit a new key first. Never leave a saved profile pointing at a missing value on a failed write.
        if let newID { try TokenStore.add(newToken, id: newID) }
        do { try store(changed) }
        catch {
            if let newID { forget(newID) }
            throw error
        }
        if let previous = old?.credentialID, previous != server.credentialID { forget(previous) }
    }

    func saveTunnel(_ tunnel: Tunnel) throws {
        guard var server = selected else { throw ClientError("请先添加服务器。") }
        if let index = server.tunnels.firstIndex(where: { $0.id == tunnel.id }) { server.tunnels[index] = tunnel }
        else { server.tunnels.append(tunnel) }
        if server.enabled.isEmpty { server.connectOnLaunch = false }
        try saveServer(server)
    }

    func remove(_ item: Editor) throws {
        switch item {
        case .server(let server):
            var copy = library
            copy.servers.removeAll { $0.id == server.id }
            if copy.selectedID == server.id { copy.selectedID = copy.servers.first?.id }
            try store(copy)
            if let key = server.credentialID { forget(key) }
        case .tunnel(let tunnel):
            guard var server = selected else { return }
            server.tunnels.removeAll { $0.id == tunnel.id }
            try saveServer(server)
        }
    }

    func setAutoConnect(_ enabled: Bool) {
        guard var server = selected else { return }
        server.connectOnLaunch = enabled
        handle { try saveServer(server) }
    }

    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }

    func setLogin(_ enabled: Bool) {
        handle {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        }
        loginStatus = SMAppService.mainApp.status
    }
}
