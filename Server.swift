import Foundation
import Darwin

func string<T>(_ bytes: T) -> String {
    withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}
struct Endpoint: Hashable {
    let host: String
    let port: Int
    var local: Bool { host == "::1" || host.hasPrefix("127.") || host.hasPrefix("::ffff:127.") }
    var address: String { (host.contains(":") ? "[\(host)]" : host) + ":\(port)" }
    var browser: URL? {
        let h = host == "0.0.0.0" ? "127.0.0.1" : host == "::" ? "[::1]" : host.contains(":") ? "[\(host)]" : host
        return URL(string: "\(port == 443 ? "https" : "http")://\(h):\(port)")
    }
}
struct Server: Identifiable {
    let pid: Int32
    let birth: UInt64
    let owner: UInt32
    let name, executable, directory, source: String
    let dev: Bool
    let endpoints: [Endpoint]
    let bytes: UInt64
    let seconds: Double
    var cpu: Double? = nil
    var parentName = ""
    var taskLabel = ""
    var system = false
    var engine:LocalEngine?
    var gpuWork:Double?
    var id: String { system ? "system-\(pid)-\(name)" : "\(pid)-\(birth)" }
    var ports: [Int] { Array(Set(endpoints.map(\.port))).sorted() }
    var canStop: Bool { !system && owner == getuid() && pid > 1 && birth > 0 && pid != getpid() && !executable.hasPrefix("/System/") && !executable.hasPrefix("/usr/libexec/") && !executable.isEmpty }
    var folder: String { (directory as NSString).abbreviatingWithTildeInPath }
    var project: String {
        if let r=directory.range(of: "/.codex/worktrees/") {
            return directory[r.upperBound...].split(separator:"/").first.map(String.init) ?? ""
        }
        if directory == "/" || directory == NSHomeDirectory() { return "" }
        return (directory as NSString).lastPathComponent
    }
    var title: String {
        if let engine { return engine.title }
        if ["PostgreSQL","Redis","MySQL","mongod"].contains(name) { return name }
        return dev && !project.isEmpty ? project : name
    }
    var subtitle: String {
        if let engine { return engine.runtime+"  ·  PID "+String(pid) }
        if name=="PostgreSQL" && project.hasPrefix("postgresql@") { return "v"+project.dropFirst(11)+"  ·  PID "+String(pid) }
        if name=="Claude" && !project.isEmpty { return project }
        let origin = source == name ? "" : source
        let detail = dev && title != name ? name : "PID \(pid)"
        return [detail,origin].filter { !$0.isEmpty }.joined(separator:"  ·  ")
    }
    var elapsed: String {
        let s = max(0,Int(Date().timeIntervalSince1970) - Int(birth/1000000))
        if s >= 86400 { return "\(s/86400)d \(s/3600%24)h" }
        if s >= 3600 { return "\(s/3600)h \(s/60%60)m" }
        return s >= 60 ? "\(s/60)m" : "\(s)s"
    }
}
enum Probe {
    static func endpoints(_ pid: Int32) -> [Endpoint] {
        var raw: UnsafeMutablePointer<PSEndpoint>?
        let n = ps_endpoints(pid,&raw)
        defer { free(raw) }
        guard n>0 else { return [] }
        return Set(UnsafeBufferPointer(start:raw,count:Int(n)).map {
            Endpoint(host:string($0.host),port:Int($0.port))
        }).sorted { ($0.port,$0.host) < ($1.port,$1.host) }
    }
    static func origin(_ pid: Int32, _ folder: String) -> String {
        var p=pid
        for _ in 0..<30 where p>1 {
            var buf=[CChar](repeating:0,count:64)
            p=ps_parent(p,&buf,64)
            let name=String(cString:buf).lowercased()
            for tool in ["Codex","Claude","Antigravity","Cursor","Windsurf","Terminal","iTerm2","Docker","Xcode"] {
                if name == tool.lowercased() || name.hasPrefix(tool.lowercased()+" ") || name.hasPrefix(tool.lowercased()+"-") { return tool }
            }
            if name == "code" || name.hasPrefix("code helper") { return "VS Code" }
        }
        return folder.contains("/.codex/worktrees/") ? "Codex tree" : ""
    }
    static func server(_ pid: Int32, includeWorker:Bool=false) -> Server? {
        let sockets=endpoints(pid)
        guard includeWorker || !sockets.isEmpty else { return nil }
        var raw=PSInfo()
        guard ps_info(pid,&raw) != 0 else { return nil }
        let path=string(raw.executable), dir=string(raw.directory)
        let runtime=string(raw.runtime)
        let command=path.isEmpty ? string(raw.name) : (path as NSString).lastPathComponent
        let lower=command.lowercased()
        let engine:LocalEngine? = (lower.hasPrefix("llama-") || lower=="ollama" || lower.hasPrefix("mlx") || lower.hasPrefix("vllm") || lower.hasPrefix("python")) ? LocalEngine.detect(pid) : nil
        let dev = engine != nil || (!runtime.isEmpty && lower != "colmap") || ["node","bun","deno","ruby","php","java","go","dotnet","uvicorn","vite","flask","gunicorn","cargo","nginx","httpd","caddy","redis-server","postgres","mysqld","mongod","ollama","next-server"].contains(lower) || lower.hasPrefix("python") || dir.contains("/.codex/worktrees/") || path.contains("/target/debug/") || path.contains("/go-build")
        let pretty = ["colmap":"COLMAP","node":"Node.js","claude":"Claude","postgres":"PostgreSQL","rapportd":"Rapport","controlcenter":"Control Center","logioptionsplus_agent":"Logi Options+","redis-server":"Redis","mysqld":"MySQL","httpd":"Apache","python":"Python","language_server_macos_arm":"Language Server","language_server":"Language Server"]
        let label = runtime.isEmpty || lower=="colmap" ? (pretty[lower] ?? command) : runtime
        var result=Server(pid:pid,birth:raw.birth,owner:raw.owner,name:label,executable:path,directory:dir,source:origin(pid,dir),dev:dev,endpoints:sockets,bytes:raw.memory,seconds:raw.cpuTime)
        result.engine=engine
        if lower=="colmap" { result.taskLabel=runtime }
        if raw.parent>1 {
            var parent=[CChar](repeating:0,count:64)
            _=ps_parent(raw.parent,&parent,64)
            result.parentName=String(cString:parent)
        }
        return result
    }
    static func scan() -> [Server]? {
        var ids: UnsafeMutablePointer<pid_t>?
        let n=ps_processes(&ids)
        defer { free(ids) }
        guard n>0 else { return nil }
        return UnsafeBufferPointer(start:ids,count:Int(n)).compactMap { $0 > 1 ? server($0) : nil }
    }
    static func terminate(_ selected: Server) -> String? {
        guard selected.canStop, let actual=server(selected.pid,includeWorker:true), actual.canStop,
              selected.id==actual.id, selected.executable==actual.executable,
              selected.endpoints==actual.endpoints, selected.directory==actual.directory else {
            return "Process changed or exited. Nothing was stopped."
        }
        if Darwin.kill(selected.pid,SIGTERM) != 0 { return String(cString:strerror(errno)) }
        return nil
    }
}
