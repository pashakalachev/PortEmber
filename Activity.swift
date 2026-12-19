import Foundation
import Darwin

enum Page: String, CaseIterable { case activity="Activity", servers="Servers", recent="Recent" }

extension Server {
    var context: String {
        var pieces=[String]()
        if !source.isEmpty && source.lowercased() != name.lowercased() { pieces.append(source) }
        if !parentName.isEmpty && !["zsh","sh","bash","launchd",name,source].contains(parentName) &&
            !pieces.contains(where: { $0.caseInsensitiveCompare(parentName) == .orderedSame }) { pieces.append(parentName) }
        if !project.isEmpty && !["Contents","MacOS","Resources"].contains(project) {
            if directory.contains("/Application Support/") {
                let parts=directory.components(separatedBy:"/Application Support/").last?.split(separator:"/") ?? []
                if let base=parts.first, String(base) != project && String(base) != name { pieces.append(String(base)) }
            }
            if project != name { pieces.append(project) }
        }
        if pieces.isEmpty { return system ? "System process" : "PID \(pid)" }
        return pieces.joined(separator:"  ·  ")
    }
    var cores:String {
        guard let cpu=cpu else { return "—" }
        if cpu<1 { return "<0.01" }
        return String(format:cpu>=100 ? "%.1f" : "%.2f",cpu/100)
    }
}

struct ActivitySample {
    let items:[Server]
    let total:Double?
    let thermal:String
    let power:Int32
    let time:Date
    let partial:Bool
    var heat=HeatSample()
}

struct Peak:Identifiable {
    let item:Server
    let time:Date
    var id:String { item.id }
}

struct Event:Identifiable {
    let id=UUID()
    let time:Date
    let label:String
    let icon:String
}

struct Timeline {
    var samples:[ActivitySample]=[]
    var peaks:[Peak]=[]
    var events:[Event]=[]
    var ramps:[Ramp]=[]
    var cpuSeries:[Double] { samples.compactMap(\.total) }
    var current:ActivitySample? { samples.last }
    var leader:Server? { current?.items.first }
    var top:[Peak] {
        var seen=Set<String>()
        return peaks.sorted { ($0.item.cpu ?? 0) > ($1.item.cpu ?? 0) }.filter { seen.insert($0.id).inserted }
    }
    mutating func log(_ label:String,_ icon:String,at time:Date=Date()) {
        if let last=events.first,last.label==label,time.timeIntervalSince(last.time)<1 { return }
        events.insert(Event(time:time,label:label,icon:icon),at:0)
        events=Array(events.prefix(40))
    }
    mutating func record(_ sample:ActivitySample) {
        let now=sample.time
        if let previous=current {
            if previous.power != sample.power && sample.power != 0 {
                log(sample.power==1 ? "Switched to AC power" : "Switched to battery","bolt.fill",at:now)
            }
            if previous.thermal != sample.thermal { log("Thermal state · "+sample.thermal,"thermometer.medium",at:now) }
        }
        peaks.removeAll { now.timeIntervalSince($0.time)>600 }
        events.removeAll { now.timeIntervalSince($0.time)>600 }
        for item in sample.items.prefix(20) where (item.cpu ?? 0)>=50 {
            peaks.append(Peak(item:item,time:now))
        }
        // Retain only small trend samples, not hundreds of full system process lists.
        if let last=current {
            samples[samples.count-1]=ActivitySample(items:[],total:last.total,thermal:last.thermal,power:last.power,time:last.time,partial:last.partial,heat:last.heat)
        }
        samples.append(sample)
        if samples.count>62 { samples.removeFirst() }
        trackHeat(sample)
    }
}

// The native process API reports only the signed-in user's processes.
// Supplement these with read-only macOS ps metrics for other accounts.
final class ActivitySampler {
    private var previous=[Int32:(birth:UInt64,seconds:Double)]()
    private var ticks:PSTicks?
    private let graphics=GraphicsProbe()
    private var time:Double?
    private func systemRows() -> [Server]? {
        let proc=Process(), pipe=Pipe()
        proc.executableURL=URL(fileURLWithPath:"/bin/ps")
        proc.arguments=["-axww","-o","uid=,pid=,ppid=,%cpu=,rss=,etime=,comm="]
        proc.environment=["LC_ALL":"C","PATH":"/bin:/usr/bin"]
        proc.standardOutput=pipe; proc.standardError=FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus==0 else { return nil }
        let uid=getuid(), epoch=Int(Date().timeIntervalSince1970)
        var items=[Server]()
        for line in String(decoding:data,as:UTF8.self).split(separator:"\n") {
            let fields=line.split(maxSplits:6,whereSeparator:{$0==" " || $0=="\t"})
            guard fields.count==7,let user=UInt32(fields[0]),user != uid,
                  let pid=Int32(fields[1]), let cpu=Double(fields[3]),let ram=UInt64(fields[4]) else { continue }
            let parts=fields[5].split(whereSeparator:{$0==":" || $0=="-"}).reversed().compactMap{Int($0)}
            let elapsed=zip(parts,[1,60,3600,86400]).reduce(0) { $0+$1.0*$1.1 }
            let command=String(fields[6]).trimmingCharacters(in:.whitespaces)
            var item=Server(pid:pid,birth:UInt64(max(0,epoch-elapsed))*1000000,owner:user,name:(command as NSString).lastPathComponent,executable:command,directory:"",source:"",dev:false,endpoints:[],bytes:ram*1024,seconds:0,cpu:cpu)
            item.system=true
            items.append(item)
        }
        return items
    }
    func read(servers:[Server],now:Double=ProcessInfo.processInfo.systemUptime) -> ActivitySample? {
        var raw:UnsafeMutablePointer<PSUsage>?, current=PSTicks()
        let n=ps_activity(&raw,&current)
        defer { free(raw) }
        guard n>0 else { return nil }
        let delta=now-(time ?? now)
        if let time=time,now-time<0.35 { return nil }
        var total:Double?
        if let prev=ticks {
            let idle=Double(current.idle &- prev.idle)
            let used=Double(current.user &- prev.user)+Double(current.system &- prev.system)+Double(current.nice &- prev.nice)
            if idle+used>0 { total=100*used/(used+idle) }
        }
        ticks=current; time=now
        var next=[Int32:(birth:UInt64,seconds:Double)]()
        var items=[Server]()
        var known=[Int32:Server]()
        for r in servers { known[r.pid]=r }
        let epoch=Date().timeIntervalSince1970
        for info in UnsafeBufferPointer(start:raw,count:Int(n)) {
            let pid=info.pid
            guard next[pid]==nil else { continue }
            next[pid]=(info.birth,info.seconds)
            var cpu:Double?
            if let old=previous[pid],info.birth==old.birth,delta>0 {
                cpu=max(0,(info.seconds-old.seconds)/delta*100)
            } else if delta>0 && epoch-Double(info.birth)/1e6<=delta+0.1 {
                cpu=max(0,info.seconds/delta*100)
            }
            var item=Server(pid:pid,birth:info.birth,owner:info.owner,name:string(info.name),executable:"",directory:"",source:"",dev:false,endpoints:[],bytes:info.memory,seconds:info.seconds,cpu:cpu)
            if var r=known[pid],r.birth==info.birth { r.cpu=cpu; item=r }
            items.append(item)
        }
        previous=next
        let others=systemRows()
        for item in others ?? [] where next[item.pid]==nil { items.append(item) }
        items.sort { ($0.cpu ?? -1) == ($1.cpu ?? -1) ? $0.pid<$1.pid : ($0.cpu ?? -1)>($1.cpu ?? -1) }
        let g=graphics.read(now)
        let fans=Fan.read()
        let largest=Set(items.sorted { $0.bytes>$1.bytes }.prefix(20).map(\.pid))
        for i in items.indices where !items[i].system && (i<32 || largest.contains(items[i].pid) || (items[i].cpu ?? 0)>=30 || (g.byPID[items[i].pid] ?? 0)>=0.04 || ["llama-cli","llama-server","llama-completion","ollama","vllm"].contains(items[i].name)) && items[i].executable.isEmpty {
            if var item=Probe.server(items[i].pid,includeWorker:true), item.birth==items[i].birth {
                item.cpu=items[i].cpu
                items[i]=item
            }
        }
        for i in items.indices { items[i].gpuWork=g.byPID[items[i].pid] }
        let thermal:String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal="Normal"
        case .fair: thermal="Fair"
        case .serious: thermal="Serious"
        case .critical: thermal="Critical"
        @unknown default: thermal="Unknown"
        }
        let timestamp=Date()
        let heat=HeatSample(fans:fans,gpu:g.busy,items:items,at:timestamp)
        return ActivitySample(items:items,total:total,thermal:thermal,power:ps_power(),time:timestamp,partial:others==nil,heat:heat)
    }
}
