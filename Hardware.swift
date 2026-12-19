import Foundation
import IOKit

struct Fan:Equatable {
    let rpm:Int
    let floor:Int
    let limit:Int
    var aboveIdle:Int { max(0,rpm-floor) }
    var fraction:Double { Double(rpm)/Double(max(rpm,limit,1)) }
    static func read() -> [Fan] {
        var raw=readFans()
        let speed=withUnsafeBytes(of:&raw.speed){Array($0.bindMemory(to:Double.self))}
        let low=withUnsafeBytes(of:&raw.min){Array($0.bindMemory(to:Double.self))}
        let high=withUnsafeBytes(of:&raw.max){Array($0.bindMemory(to:Double.self))}
        return (0..<Int(raw.count)).map { i in
            Fan(rpm:Int(speed[i].rounded()),floor:low[i]>0 ? Int(low[i]) : 0,limit:high[i]>0 ? Int(high[i]) : 0)
        }
    }
}
struct GPUReading {
    var busy:Double?
    var byPID=[Int32:Double]()
}
struct GPUCounter {
    var pid:Int32
    var ns:UInt64
}
final class GraphicsProbe {
    private var past=[UInt64:GPUCounter]()
    private var last:Double?
    private func property(_ id:io_registry_entry_t,_ key:String) -> AnyObject? {
        IORegistryEntryCreateCFProperty(id,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
    }
    func read(_ now:Double) -> GPUReading {
        var result=GPUReading()
        let gpu=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AGXAccelerator"))
        guard gpu != 0 else { past=[:];last=nil;return result }
        defer { IOObjectRelease(gpu) }
        do {
            if let stats=property(gpu,"PerformanceStatistics") as? NSDictionary,
               let value=stats["Device Utilization %"] as? NSNumber,(0...100).contains(value.doubleValue) { result.busy=value.doubleValue }
        }
        var iter:io_iterator_t=0
        guard IORegistryEntryGetChildIterator(gpu,kIOServicePlane,&iter)==KERN_SUCCESS else { past=[:];last=nil;return result }
        defer { IOObjectRelease(iter) }
        var fresh=[UInt64:GPUCounter]()
        let dt=now-(last ?? now)
        while true {
            let c=IOIteratorNext(iter)
            if c==0 { break }
            defer { IOObjectRelease(c) }
            guard IOObjectConformsTo(c,"AGXDeviceUserClient") != 0 else {continue}
            var id:UInt64=0
            guard IORegistryEntryGetRegistryEntryID(c,&id)==KERN_SUCCESS,
                  let usage=property(c,"AppUsage") as? [NSDictionary],
                  let owner=property(c,"IOUserClientCreator") as? String,owner.hasPrefix("pid "),
                  let pid=Int32(owner.dropFirst(4).prefix(while:{$0.isNumber})) else { continue }
            var ns:UInt64=0
            for entry in usage {
                if let t=entry["accumulatedGPUTime"] as? NSNumber { ns &+= t.uint64Value }
            }
            fresh[id]=GPUCounter(pid:pid,ns:ns)
            // Overlapping Metal queues can double-count. Use this only to rank work.
            if let old=past[id], old.pid==pid, ns>=old.ns, dt>0.25 && dt<20 {
                result.byPID[pid,default:0]+=Double(ns-old.ns)/1e9/dt
            }
        }
        past=fresh;last=now
        return result
    }
}
struct LocalEngine {
    var title:String
    var file:String
    var runtime:String
    var mapped:Bool
    var autoSleep:Bool
    static func detect(_ pid:Int32)->LocalEngine? {
        var m=ModelInfo()
        guard ps_model(pid,&m) != 0 else { return nil }
        func clean(_ s:String)->String {
            String(s.unicodeScalars.filter{ !CharacterSet.controlCharacters.contains($0) }).trimmingCharacters(in:.whitespacesAndNewlines)
        }
        let file=clean(string(m.file)), label=clean(string(m.label)), runtime=string(m.runtime)
        let name=label.isEmpty ? (file.lowercased().hasSuffix(".gguf") ? String(file.dropLast(5)) : file) : label
        let title=name.isEmpty ? runtime+" runner" : name
        return LocalEngine(title:title,file:file,runtime:runtime,mapped:m.mapped==1,autoSleep:m.sleep==1)
    }
}

extension Server {
    var displayName:String { engine?.title ?? name }
    var engineState:String {
        guard let engine else { return "" }
        if (gpuWork ?? 0)>=0.04 { return "GPU active" }
        if (cpu ?? 0)>=25 { return "CPU active" }
        if engine.mapped { return "Loaded" }
        if engine.autoSleep && bytes<96*1024*1024 { return "Standby" }
        if cpu==nil && gpuWork==nil { return "Sampling" }
        return "Idle"
    }
    var engineNote:String {
        switch engineState {
        case "GPU active": return "This process submitted GPU work during the last sample."
        case "CPU active": return "This process is using CPU time. It may be loading weights or running inference."
        case "Standby": return "Likely asleep. The server is listening with little resident memory and no detected weight mapping."
        case "Loaded": return "Model weights are mapped. No substantial CPU or GPU work in the last sample."
        case "Idle": return "The process is present with little measured activity. Weight residency is unknown."
        default: return "Waiting for a second sample."
        }
    }
}

struct Contributor {
    let id:String
    let name:String
    let source:String
    let signal:String
    let load:Double
    let time:Date
    var summary:String { name+" · "+signal }
}
struct HeatSample {
    var fans:[Fan]=[]
    var gpu:Double?
    var cpuLead:Contributor?
    var gpuLead:Contributor?
    var maxRPM:Int? { fans.map(\.rpm).max() }
    var elevated:Bool { fans.contains { $0.floor>0 && $0.aboveIdle>=450 } }

    init(fans:[Fan]=[],gpu:Double?=nil,items:[Server]=[],at time:Date=Date(),cores:Int=ProcessInfo.processInfo.activeProcessorCount) {
        self.fans=fans;self.gpu=gpu
        if let item=items.max(by:{($0.cpu ?? 0)<($1.cpu ?? 0)}),let cpu=item.cpu,cpu>=100 {
            cpuLead=Contributor(id:item.id,name:item.displayName,source:item.context,signal:item.cores+" CPU cores",load:cpu/(100*Double(max(cores,1))),time:time)
        }
        if let item=items.max(by:{($0.gpuWork ?? 0)<($1.gpuWork ?? 0)}),let work=item.gpuWork, work>=0.10 {
            let observed=items.reduce(0.0) { $0+max(0,$1.gpuWork ?? 0) }
            let share=work/max(0.001,observed)
            let activity=min(work,(gpu ?? 100)/100,share)
            if activity>=0.10 {
                gpuLead=Contributor(id:item.id,name:item.displayName,source:item.context,signal:"GPU work",load:activity,time:time)
            }
        }
    }
}
struct FanReport {
    var label:String
    var explanation:String
    var lead:Contributor?
    var raised:Bool=false
    var rising:Bool=false
    var delta:Int=0
    var recent:Bool=false
}
struct Ramp:Identifiable {
    let id=UUID()
    var time:Date
    var rpm:Int
    var delta:Int
    var explanation:String
    var source:String
    var gpu:Double?
    var cpu:Double?
}
extension Timeline {
    var fanReport:FanReport {
        guard let sample=current else {return FanReport(label:"Sampling",explanation:"Reading the fans and workload…")}
        let latest=sample.heat
        let window=samples.filter { sample.time.timeIntervalSince($0.time)<=60 && sample.time.timeIntervalSince($0.time)>=0 }
        let base=window.filter { sample.time.timeIntervalSince($0.time)<=30 }.compactMap{$0.heat.maxRPM}.min()
        let delta=max(0,(latest.maxRPM ?? 0)-(base ?? 0))
        let rising=delta>=350
        let high=latest.elevated || rising
        let status=latest.fans.isEmpty ? "Fan speed unavailable" : rising ? "Fans speeding up" : latest.elevated ? "Fans elevated" : latest.maxRPM==0 ? "Fans stopped" : "Fans steady"
        // Favor sustained work and allow time for the fans to respond after a burst.
        var strengths=[String:Double](),best=[String:Contributor](),hits=[String:Int]()
        var peaks=[String:Double]()
        var previous=window.first?.time ?? sample.time
        for row in window {
            let age=sample.time.timeIntervalSince(row.time)
            let duration=min(5,max(0,row.time.timeIntervalSince(previous)))
            previous=row.time
            for candidate in [row.heat.cpuLead,row.heat.gpuLead].compactMap({$0}) {
                let graphics=candidate.signal=="GPU work"
                guard candidate.load >= (graphics ? 0.20 : 0.16) else { continue }
                if graphics && (row.heat.gpu ?? 100)<45 && candidate.load<0.40 { continue }
                let key=candidate.id+(graphics ? "-gpu" : "-cpu")
                // Keep brief bursts visible even when the open panel samples more frequently.
                let weight=pow(min(1,candidate.load),2)*(1-age/86)
                strengths[key,default:0]+=weight*duration/20
                hits[key,default:0]+=1
                if weight>peaks[key,default:0] { peaks[key]=weight;best[key]=candidate }
            }
        }
        let winner=peaks.keys.filter { hits[$0,default:0]>=2 || (best[$0]?.load ?? 0)>=0.48 }
            .max { peaks[$0,default:0]+strengths[$0,default:0] < peaks[$1,default:0]+strengths[$1,default:0] }
        let thermalHot=["Serious","Critical"].contains(sample.thermal)
        if high || thermalHot {
            if let winner,let cause=best[winner] {
                let earlier=sample.time.timeIntervalSince(cause.time)>10
                let signal=cause.signal=="GPU work" ? "GPU activity" : cause.signal
                let evidence=cause.name+" · "+signal+(earlier ? " recently" : "")
                return FanReport(label:status,explanation:"Likely contributor · "+evidence,lead:cause,raised:high,rising:rising,delta:delta,recent:earlier)
            }
            let clue=(sample.total ?? 0)>=60 ? "CPU load is spread across processes." : (latest.gpu ?? 0)>=65 ? "GPU load is high. No clear process stands out." : "No clear CPU or GPU cause in the last minute."
            return FanReport(label:status,explanation:clue,raised:high,rising:rising,delta:delta)
        }
        let strongest=[latest.cpuLead,latest.gpuLead].compactMap{$0}.max(by:{$0.load<$1.load})
        if let c=strongest,c.load>=0.16 {
            return FanReport(label:status,explanation:"Current load · "+c.summary,lead:c)
        }
        let note=latest.fans.isEmpty ? "CPU and GPU readings only." : "No significant fan increase detected."
        return FanReport(label:status,explanation:note)
    }
    mutating func trackHeat(_ sample:ActivitySample) {
        let report=fanReport
        ramps.removeAll { sample.time.timeIntervalSince($0.time)>600 }
        if report.rising, let rpm=sample.heat.maxRPM {
            if let last=ramps.first,sample.time.timeIntervalSince(last.time)<45 {
                if rpm>last.rpm {
                    ramps[0].rpm=rpm
                    ramps[0].delta=max(last.delta,report.delta)
                    if last.source.isEmpty, sample.time.timeIntervalSince(last.time)<=10, let c=report.lead {
                        ramps[0].source=c.source
                        ramps[0].explanation=report.explanation
                    }
                }
            } else {
                ramps.insert(Ramp(time:sample.time,rpm:rpm,delta:report.delta,explanation:report.explanation,source:report.lead?.source ?? "",gpu:sample.heat.gpu,cpu:sample.total),at:0)
            }
        }
    }
}
