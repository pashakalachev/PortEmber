import Foundation

enum ThermalTests {
    static func run() {
        var model=Server(pid:123,birth:20,owner:501,name:"llama-server",executable:"llama-server",directory:"/tmp",source:"",dev:true,endpoints:[],bytes:28_000_000_000,seconds:0,cpu:0.2)
        model.engine=LocalEngine(title:"Test 27B",file:"test.gguf",runtime:"llama.cpp",mapped:true,autoSleep:true)
        var sleeping=model
        sleeping.engine=LocalEngine(title:"Sleeping",file:"test.gguf",runtime:"llama.cpp",mapped:false,autoSleep:true)
        sleeping=Server(pid:124,birth:21,owner:501,name:"llama-server",executable:"llama-server",directory:"/tmp",source:"",dev:true,endpoints:[],bytes:12_000_000,seconds:0,cpu:0.1,engine:sleeping.engine)
        precondition(model.engineState=="Loaded" && sleeping.engineState=="Standby")
        var worker=Server(pid:125,birth:30,owner:501,name:"COLMAP",executable:"colmap",directory:"/tmp",source:"Claude",dev:false,endpoints:[],bytes:1_000_000_000,seconds:0,cpu:1380)
        var t=Timeline()
        let base=Date()
        func sample(_ second:Double,_ speed:Int?,_ gpu:Double?,_ items:[Server],_ total:Double=12)->ActivitySample {
            let now=base.addingTimeInterval(second)
            let fans=speed.map{[Fan(rpm:$0,floor:2300,limit:7800)]} ?? []
            return ActivitySample(items:items,total:total,thermal:"Normal",power:1,time:now,partial:false,heat:HeatSample(fans:fans,gpu:gpu,items:items,at:now,cores:18))
        }
        t.record(sample(0,2300,12,[model,sleeping]))
        precondition(t.fanReport.lead==nil && !t.fanReport.raised)
        t.record(sample(5,2450,13,[worker,model,sleeping],89))
        t.record(sample(10,3200,17,[model,sleeping]))
        precondition(t.fanReport.lead?.name=="COLMAP" && t.fanReport.rising && t.ramps.count==1)
        t.record(sample(14,3600,93,[model,sleeping]))
        precondition(t.ramps.count==1 && t.ramps.first?.rpm==3600)
        t.record(sample(100,3500,95,[model,sleeping]))
        precondition(t.fanReport.lead==nil && t.fanReport.raised)
        model.gpuWork=0.82
        precondition(model.engineState=="GPU active")
        t.record(sample(110,4110,92,[model,sleeping]))
        precondition(t.fanReport.lead?.name=="Test 27B" && t.ramps.count==2)
        var mixed=Timeline()
        worker.cpu=25
        worker.gpuWork=0.22
        for i in 0..<30 { mixed.record(sample(Double(i),2300,32,[worker])) }
        mixed.record(sample(30,3100,32,[worker]))
        precondition(mixed.fanReport.lead==nil)
        mixed.record(sample(32,3500,97,[worker,model]))
        precondition(mixed.fanReport.lead?.name=="Test 27B")
        precondition(mixed.ramps.first?.explanation.contains("Test 27B")==true)
        worker.gpuWork=nil
        model.gpuWork=0
        model.cpu=75
        precondition(model.engineState=="CPU active")
        worker.cpu=0.1
        t.record(sample(800,nil,nil,[worker]))
        precondition(t.ramps.isEmpty && !t.fanReport.raised && t.fanReport.lead==nil)
        print("PASS: model states, CPU vs GPU, lag, burst deduplication, idle exclusion, stale and missing sensors")
    }
}
