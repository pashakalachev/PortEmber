import Foundation
import Darwin
@main struct ScannerTest {
    static func runChild() {
        let fd=socket(AF_INET,SOCK_STREAM,0)
        var addr=sockaddr_in()
        addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family=sa_family_t(AF_INET)
        addr.sin_addr.s_addr=inet_addr("127.0.0.1")
        let rc=withUnsafeMutablePointer(to:&addr) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
                bind(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc==0,listen(fd,1)==0 else { perror("bind/listen"); exit(1) }
        print("ready"); fflush(stdout)
        sleep(12)
        close(fd)
    }
    static func main() throws {
        if CommandLine.arguments.contains("--worker") {
            let end=Date().addingTimeInterval(8)
            print("ready"); fflush(stdout)
            while Date()<end { _=getpid() }
            return
        }
        if CommandLine.arguments.contains("--child") { runChild(); return }
        ThermalTests.run()
        let child=Process(), pipe=Pipe()
        child.executableURL=URL(fileURLWithPath:CommandLine.arguments[0])
        child.arguments=["--child"]
        child.standardOutput=pipe
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        guard !pipe.fileHandleForReading.availableData.isEmpty else { exit(1) }
        let pid=child.processIdentifier
        guard let r=Probe.scan()?.first(where:{$0.pid==pid}) else { fatalError("Temporary server not found") }
        precondition(r.endpoints.count==1 && r.endpoints[0].host=="127.0.0.1" && r.canStop)
        let stale=Server(pid:pid,birth:r.birth+1,owner:r.owner,name:r.name,executable:r.executable,directory:r.directory,source:"",dev:false,endpoints:r.endpoints,bytes:r.bytes,seconds:r.seconds)
        precondition(Probe.terminate(stale) != nil && child.isRunning)
        print("PASS: found test server at",r.endpoints[0].address,"and rejected a stale selection")
        precondition(Probe.terminate(r)==nil)
        child.waitUntilExit()
        precondition(child.terminationStatus==SIGTERM && Probe.server(pid)==nil)
        print("PASS: stopped only the test process and verified it exited")
        let worker=Process(), ready=Pipe()
        worker.executableURL=child.executableURL
        worker.arguments=["--worker"]
        worker.standardOutput=ready
        try worker.run()
        defer { if worker.isRunning { worker.terminate() } }
        guard !ready.fileHandleForReading.availableData.isEmpty else { exit(1) }
        let probe=ActivitySampler()
        var history=Timeline()
        let first=probe.read(servers:Probe.scan() ?? [])!
        history.record(first)
        usleep(850000)
        let sample=probe.read(servers:Probe.scan() ?? [])!
        history.record(sample)
        let job=sample.items.first(where:{$0.pid==worker.processIdentifier})!
        print("Worker CPU",job.cpu ?? -1,"system",sample.total ?? -1,"account count",sample.items.count)
        precondition(job.endpoints.isEmpty && Probe.server(job.pid)==nil && job.canStop)
        precondition(!sample.partial && sample.items.contains(where:{$0.system && !$0.canStop}))
        precondition((sample.total ?? -1)>=0 && sample.total!<=100)
        precondition(Probe.terminate(job)==nil)
        worker.waitUntilExit()
        usleep(450000)
        let final=probe.read(servers:Probe.scan() ?? [])!
        history.record(final)
        precondition(!final.items.contains(where:{$0.id==job.id}))
        precondition(history.top.contains(where:{$0.id==job.id}))
        history.log("Displays woke","sun.max")
        history.record(ActivitySample(items:[],total:10,thermal:final.thermal,power:final.power,time:Date().addingTimeInterval(605),partial:false))
        precondition(history.top.isEmpty && history.events.isEmpty)
        print("PASS: worker without ports, system process protection, peak retention, ten-minute expiry")
    }
}
