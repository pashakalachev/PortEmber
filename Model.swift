import AppKit
import Combine
import ServiceManagement

enum Group: String, CaseIterable { case all="All", dev="Dev", apps="Apps" }
enum Order: String, CaseIterable { case server="Server", port="Port", cpu="CPU", memory="RAM" }
struct Sample {
    let time: Double
    let servers: [Server]
    func values(_ group: Group) -> [Server] {
        servers.filter { group == .all || $0.dev == (group == .dev) }
    }
}
final class Model: ObservableObject {
    @Published var timeline=Timeline()
    @Published var page=Page(rawValue:UserDefaults.standard.string(forKey:"page") ?? "") ?? .activity {
        didSet { UserDefaults.standard.set(page.rawValue,forKey:"page"); expanded=nil; query="" }
    }
    @Published var byMemory=false
    @Published var activityQuery=""
    let capacity=ProcessInfo.processInfo.activeProcessorCount
    let sampler=ActivitySampler()
    func log(_ label:String,_ icon:String) { timeline.log(label,icon) }
    var localModels:[Server] {
        (timeline.current?.items ?? []).filter{$0.engine != nil}.sorted{
            let a=($0.gpuWork ?? 0)>=0.04 || ($0.cpu ?? 0)>=25
            let b=($1.gpuWork ?? 0)>=0.04 || ($1.cpu ?? 0)>=25
            if a != b {return a}
            if ($0.bytes>100_000_000) != ($1.bytes>100_000_000) {return $0.bytes>$1.bytes}
            return $0.displayName<$1.displayName
        }
    }
    var activityRows:[Server] {
        let items=timeline.current?.items ?? []
        let filtered=activityQuery.isEmpty ? items : items.filter {
            [$0.name,$0.displayName,$0.directory,$0.source,$0.parentName,$0.taskLabel,String($0.pid)].joined(separator:" ").localizedCaseInsensitiveContains(activityQuery)
        }
        let ordered=byMemory ? filtered.sorted { $0.bytes > $1.bytes } : filtered
        var shown=Array(ordered.prefix(activityQuery.isEmpty ? 30 : 60))
        if let id=expanded,let i=ordered.firstIndex(where:{$0.id==id}) {
            shown.removeAll(where:{$0.id==id})
            shown.insert(ordered[i],at:0)
        }
        return shown
    }
    @Published var history: [Sample] = []
    @Published var group = Group(rawValue:UserDefaults.standard.string(forKey:"group") ?? "") ?? .all {
        didSet { UserDefaults.standard.set(group.rawValue,forKey:"group"); expanded=nil }
    }
    @Published var sort = Order(rawValue:UserDefaults.standard.string(forKey:"order") ?? "") ?? .server
    @Published var descending = UserDefaults.standard.bool(forKey:"descending")
    @Published var query = ""
    @Published var expanded: String?
    @Published var settings=false
    @Published var pending: Server?
    @Published var stopping=Set<String>()
    @Published var notice=""
    @Published var failed=false
    @Published var login=SMAppService.mainApp.status
    @Published var interval=UserDefaults.standard.integer(forKey:"refresh") == 0 ? 3 : UserDefaults.standard.integer(forKey:"refresh") {
        didSet { UserDefaults.standard.set(interval,forKey:"refresh"); schedule() }
    }
    @Published var showCount=UserDefaults.standard.object(forKey:"showCount") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showCount,forKey:"showCount"); onUpdate?() }
    }
    var resize: ((CGFloat) -> Void)?
    var onUpdate: (() -> Void)?
    private var busy=false
    private var timer: Timer?
    private var noticeID=UUID()
    @Published var visible=false { didSet { schedule(); if visible { login=SMAppService.mainApp.status; refresh() } } }
    var all: [Server] { history.last?.servers ?? [] }
    var selected: [Server] { history.last?.values(group) ?? [] }
    var matches: [Server] {
        let s=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return selected.filter { item in
            s.isEmpty || ([item.name,item.displayName,item.source,item.directory,String(item.pid)] + item.endpoints.map(\.address)).joined(separator:" ").localizedCaseInsensitiveContains(s)
        }.sorted { a,b in
            let (x,y)=descending ? (b,a) : (a,b)
            switch sort {
            case .server:
                if a.dev != b.dev { return a.dev }
                let cmp=x.title.localizedStandardCompare(y.title)
                if cmp != .orderedSame { return cmp == .orderedAscending }
            case .port: if x.ports.first != y.ports.first { return x.ports.first! < y.ports.first! }
            case .cpu: if x.cpu != y.cpu { return (x.cpu ?? -1) < (y.cpu ?? -1) }
            case .memory: if x.bytes != y.bytes { return x.bytes<y.bytes }
            }
            return x.pid<y.pid
        }
    }
    func order(_ o: Order) {
        descending = o == sort ? !descending : (o == .cpu || o == .memory)
        sort=o
        UserDefaults.standard.set(o.rawValue,forKey:"order")
        UserDefaults.standard.set(descending,forKey:"descending")
    }
    func schedule() {
        timer?.invalidate()
        let step = visible ? Double(interval) : 5
        let t=Timer(timeInterval:step,repeats:true) { [weak self] _ in self?.refresh() }
        t.tolerance=step*0.12
        RunLoop.main.add(t,forMode:.common)
        timer=t
    }
    func refresh() {
        guard !busy else { return }
        busy=true
        DispatchQueue.global(qos:.utility).async {
            let result=Probe.scan()
            let now=ProcessInfo.processInfo.systemUptime
            let activity=self.sampler.read(servers:result ?? [],now:now)
            DispatchQueue.main.async {
                if let activity=activity { self.timeline.record(activity) }
                self.busy=false
                self.accept(result,now)
            }
        }
    }
    func accept(_ result: [Server]?, _ now: Double) {
        guard var rows=result else { failed=true; return }
        failed=false
        if let prior=history.last {
            let delta=now-prior.time
            let map=Dictionary(uniqueKeysWithValues:prior.servers.map { ($0.id,$0) })
            for i in rows.indices {
                if let old=map[rows[i].id] {
                    rows[i].cpu = delta>0.15 ? max(0,(rows[i].seconds-old.seconds)/delta*100) : old.cpu
                }
            }
        }
        history=Array(history.suffix(44))+[Sample(time:now,servers:rows)]
        if let id=expanded {
            let available = page == .servers ? rows : (timeline.current?.items ?? [])
            if !available.contains(where:{$0.id==id}) { expanded=nil }
        }
        onUpdate?()
    }
    func notify(_ message:String, for seconds: Double=4) {
        let id=UUID()
        noticeID=id; notice=message
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds) {
            if self.noticeID==id { self.notice="" }
        }
    }
    func stop(_ server:Server) {
        pending=nil
        guard stopping.insert(server.id).inserted else { return }
        DispatchQueue.global(qos:.userInitiated).async {
            let error=Probe.terminate(server)
            DispatchQueue.main.async {
                if let error=error { self.stopping.remove(server.id); self.notify(error); self.refresh(); return }
                self.notify("Stop requested for PID \(server.pid)")
                self.refresh()
                self.checkStop(server,attempt:0)
            }
        }
    }
    private func checkStop(_ server:Server,attempt:Int) {
        DispatchQueue.main.asyncAfter(deadline:.now()+1) {
            var raw=PSInfo()
            if ps_info(server.pid,&raw)==0 || raw.birth != server.birth {
                self.stopping.remove(server.id); self.notify("Stopped \(server.name) · PID \(server.pid)"); self.refresh()
            } else if attempt<6 { self.checkStop(server,attempt:attempt+1) }
            else { self.stopping.remove(server.id); self.notify("PID \(server.pid) is still running after the stop request.",for:7); self.refresh() }
        }
    }
    func copy(_ text:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
        notify("Copied to clipboard",for:1.8)
    }
    func setLogin(_ value:Bool) {
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { notify("Login setting failed. Check Login Items in System Settings.",for:8) }
        login=SMAppService.mainApp.status
    }
}

func mem(_ bytes:UInt64) -> String {
    let value=Double(bytes)/1e6
    if value>=1000 { return String(format:"%.2f GB",value/1000) }
    return String(format:"%.0f MB",value)
}
func percent(_ value:Double?) -> String {
    guard let v=value else { return "—" }
    return String(format:v>=100 ? "%.0f%%" : "%.1f%%",v)
}
