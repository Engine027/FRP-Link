import Foundation

@main
struct CoreChecks {
    static func main() {
        do {
            try testConfiguration()
            try testValidation()
            testConnectionEvents()
            try testLibraryFile()
            print("PASS configuration generation and secret isolation")
            print("PASS host, port, domain, and tunnel conflict validation")
            print("PASS FRP login, proxy, reconnect, and token-redaction events")
            print("PASS atomic server-library persistence and round-trip")
        } catch {
            fputs("FAIL \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func testConfiguration() throws {
        let tokenMarker = UUID()
        let disabled = Tunnel(name: "停用", localPort: "1234", remote: "6200", enabled: false)
        let tcp = Tunnel(name: "测试-tcp", localPort: "8080", remote: "6200")
        let web = Tunnel(name: "web", kind: .http, localPort: "80", remote: "demo.test")
        var server = Server(name: "开发服务器", host: "2001:db8::1", port: "7000", credentialID: tokenMarker,
                            tunnels: [tcp, web, disabled])
        try server.normalize()
        let caURL = FileManager.default.temporaryDirectory.appendingPathComponent("FRPLink-test-ca-\(UUID()).pem")
        try Data("test CA fixture".utf8).write(to: caURL)
        defer { try? FileManager.default.removeItem(at: caURL) }
        server.trustedCAPath = caURL.path
        let data = try server.frpcConfiguration()
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        try expect(json["serverAddr"] as? String == "2001:db8::1", "IPv6 host should remain bare in frpc JSON")
        try expect(json["serverPort"] as? Int == 7000, "server port should serialize as an integer")
        try expect(json["loginFailExit"] as? Bool == true, "first-login failure should stop")
        let transport = json["transport"] as! [String: Any]
        let tls = transport["tls"] as! [String: Any]
        try expect(tls["enable"] as? Bool == true && tls["useSystemCa"] as? Bool == true, "TLS encryption and system CA verification should be enabled")
        try expect(tls["trustedCaFile"] as? String == caURL.path, "optional custom CA should be trusted alongside system roots")
        let auth = json["auth"] as! [String: Any]
        try expect(((auth["tokenSource"] as! [String: Any])["file"] as! [String: Any])["path"] as? String == "/dev/stdin",
                   "the config should point to the frpc stdin token source")
        let proxies = json["proxies"] as! [[String: Any]]
        try expect(proxies.count == 2, "disabled tunnels must not start")
        try expect(proxies[0]["remotePort"] as? Int == 6200, "remote port should be an integer")
        try expect(proxies[1]["customDomains"] as? [String] == ["demo.test"], "HTTP proxy should use a custom domain")
        try expect(web.publicAddress(on: server.host) == "http://demo.test", "HTTP copy address should include its scheme")
        var secure = Tunnel(name: "secure", kind: .https, localPort: "443", remote: "demo.test")
        try secure.normalize()
        try expect(secure.publicAddress(on: server.host) == "https://demo.test", "HTTPS copy address should include its scheme")
        let text = String(decoding: data, as: UTF8.self)
        try expect(!text.contains(tokenMarker.uuidString), "config generation must not embed the keychain identifier or token")
        try expect(!text.contains("/Users/"), "config should not include a user-specific file path")
        server.trustedCAPath = "/path/that/does/not/exist/frp-link-test-ca.pem"
        try expectThrows("a deleted custom CA certificate") { _ = try server.frpcConfiguration() }

        var noAuth = Server(name: "No auth", host: "localhost", port: "7000",
                            tunnels: [Tunnel(name: "tcp", localPort: "22", remote: "6022")])
        try noAuth.normalize()
        let noAuthJSON = try JSONSerialization.jsonObject(with: noAuth.frpcConfiguration()) as! [String: Any]
        let noAuthValues = noAuthJSON["auth"] as! [String: Any]
        try expect(noAuthValues["tokenSource"] == nil, "no stored token should not read stdin")
    }

    static func testValidation() throws {
        var input = Tunnel(name: "bad port", localPort: "65536", remote: "7000")
        try expectThrows("out-of-range local port") { try input.normalize() }
        input.localPort = "80"
        input.remote = "tcp://demo.test:8080"
        input.kind = .http
        try expectThrows("protocol, path, and port in an HTTP host") { try input.normalize() }
        input.kind = .tcp; input.remote = "0"
        try expectThrows("port zero") { try input.normalize() }

        var duplicate = Server(name: "Duplicate", host: "127.0.0.1", port: "7000", tunnels: [
            Tunnel(name: "one", localPort: "80", remote: "6100"),
            Tunnel(name: "two", kind: .tcp, localPort: "53", remote: "6100")
        ])
        try expectThrows("same protocol and remote port") { try duplicate.normalize() }
        duplicate.tunnels[1].remote = "6101"
        duplicate.tunnels[1].name = "one"
        try expectThrows("duplicate tunnel name") { try duplicate.normalize() }

        var endpoints = Server(name: "IPv6", host: "2001:db8::1", port: "7000", tunnels: [
            Tunnel(name: "ipv6", localHost: "2001:db8::2", localPort: "8080", remote: "6200")
        ])
        try endpoints.normalize()
        try expect(endpoints.address == "[2001:db8::1]:7000", "IPv6 server display should be bracketed")
        try expect(endpoints.tunnels[0].localAddress == "[2001:db8::2]:8080", "IPv6 local display should be bracketed")
    }

    static func testConnectionEvents() {
        let secret = UUID().uuidString
        let path = "/tmp/FRPLink-2A/frpc.json"
        var session = Session()
        session.phase = .starting
        let login = ClientMessage("2026-12-16 [I] [client/service.go:389] [runid] login to server success, get run id \(secret)", token: secret, configPath: path)
        session.receive(login)
        precondition(session.phase == .online, "successful login should update connection status")
        precondition(login.entry.text.contains("••••") && !login.entry.text.contains(secret), "runtime log must redact token")
        precondition(!login.entry.text.contains(path), "runtime log must redact temporary configuration path")
        let caPath = "/Users/example/private/server-ca.pem"
        let tlsError = ClientMessage("[E] [client/service.go:380] [runid] connect to server error: x509: certificate signed by unknown authority at \(caPath)", token: secret, configPath: path, privatePaths: [caPath])
        precondition(tlsError.entry.text.contains("[CA 证书路径]") && !tlsError.entry.text.contains(caPath), "runtime log must redact selected local CA path")
        session.receive(tlsError)
        precondition(session.lastError?.contains("证书验证失败") == true, "TLS verification errors should provide a actionable hint")

        session.receive(ClientMessage("2026-12-16 [I] [client/control.go:174] [runid] [web] start proxy success", token: secret, configPath: path))
        session.receive(ClientMessage("2026-12-16 [W] [client/control.go:172] [runid] [busy] start error: port already used", token: secret, configPath: path))
        precondition(session.routes["web"] == .ready && session.routes["busy"] == .failed, "proxy status should distinguish successful and failed routes")
        precondition(session.logs.contains(where: { $0.text.contains("port already used") && $0.level == .warning }), "proxy conflict should be visible in logs")
        session.receive(ClientMessage("2026-12-16 [I] [client/service.go:369] [runid] try to connect to server...", token: secret, configPath: path))
        precondition(session.phase == .reconnecting && session.routes.isEmpty, "a restored connection should not reuse stale route statuses")
        session.receive(ClientMessage("2026-12-16 [I] [client/service.go:389] [runid] login to server success, get run id [runid]", token: secret, configPath: path))
        precondition(session.phase == .online && session.connectedAt != nil && session.routes.isEmpty, "a new login should start a fresh route-status snapshot")
        session.phase = .stopping
        session.finish(status: 0)
        precondition(session.phase == .offline && session.lastError == nil, "a requested stop should end offline")
    }

    static func testLibraryFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("FRPLink-core-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = LibraryFile(url: directory.appendingPathComponent("servers.json"))
        var library = Library(servers: [Server(name: "测试", host: "127.0.0.1", port: "7000",
                                               tunnels: [Tunnel(name: "tcp", localPort: "22", remote: "6022")])])
        library.selectedID = library.servers[0].id
        try library.normalize()
        try file.save(library)
        let restored = try file.load()
        try expect(restored == library, "save and load should preserve the selected profile and tunnel identifiers")
        try expect(String(decoding: try Data(contentsOf: file.url), as: UTF8.self).contains("selectedID"), "saved data should be readable JSON")
    }

    static func expect(_ condition: Bool, _ description: String) throws {
        if !condition { throw ClientError("检查失败：\(description)") }
    }

    static func expectThrows(_ description: String, _ operation: () throws -> Void) throws {
        do { try operation() } catch { return }
        throw ClientError("缺少预期的输入校验：\(description)")
    }
}
