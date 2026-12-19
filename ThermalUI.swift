import SwiftUI

private let warm=Color(red:1,green:0.72,blue:0.36)
private let sky=Color(red:0.43,green:0.79,blue:1)

struct CoolingCard:View {
    @ObservedObject var model:Model
    @State private var details=false
    var body:some View {
        let history=model.timeline
        let current=history.current
        let fans=current?.heat.fans ?? []
        let report=history.fanReport
        let fanScale=Double(fans.map { max($0.limit,$0.rpm) }.max() ?? 1)
        let speed=LoadLevel(fans.max(by:{$0.rpm<$1.rpm}).flatMap { $0.limit>0 ? $0.fraction : nil })
        let tint=speed.fraction.map { $0>=LoadLevel.highStart ? speed.tint : report.raised ? warm : speed.tint } ?? (report.raised ? warm : soft)
        let lead=report.lead
        VStack(spacing:4) {
            HStack(spacing:5) {
                Meter(label:"MAC CPU",value:percent(current?.total).replacingOccurrences(of:"%",with:""),unit:"%",samples:history.cpuSeries,scale:100)
                Meter(label:"GPU",value:percent(current?.heat.gpu).replacingOccurrences(of:"%",with:""),unit:"%",samples:history.samples.compactMap{$0.heat.gpu},scale:100)
            }
            Button { details.toggle() } label:{
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:7) {
                        Image(systemName:"fan.fill").foregroundStyle(tint)
                        Text(report.label.uppercased()).font(mono(12,.bold)).foregroundStyle(tint)
                        if let fan=fans.max(by:{$0.rpm<$1.rpm}),fan.limit>0 {
                            GeometryReader { proxy in
                                let count=max(1,Int(proxy.size.width/5))
                                HStack(spacing:1) {
                                    ForEach(0..<count,id:\.self) { i in
                                        Rectangle().fill(Double(i)/Double(count)<fan.fraction ? speed.tint : line)
                                    }
                                }
                            }.frame(height:9)
                        } else {Spacer(minLength:0)}
                        if !fans.isEmpty {
                            Text(fans.map{String($0.rpm)}.joined(separator:" / ")+" RPM").font(mono(12,.bold))
                                .foregroundStyle(speed.fraction == nil ? readout : speed.tint).fixedSize()
                        }
                        Image(systemName:details ? "chevron.up" : "chevron.down").font(.system(size:10,weight:.bold)).foregroundStyle(gold)
                    }
                    Text(report.explanation).font(.system(size:12,weight:.medium)).foregroundStyle(readout)
                        .lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }.padding(10).well().contentShape(Rectangle())
            }.buttonStyle(.plain).help("Show fan history and how the estimate works")
            if details {
                VStack(alignment:.leading,spacing:7) {
                    if !fans.isEmpty {
                        HStack {
                            Text("Fastest fan").fontWeight(.medium)
                            Trend(values:history.samples.compactMap{$0.heat.maxRPM.map(Double.init)},scale:fanScale).frame(height:24).padding(.horizontal,6)
                            Text("+\(String(report.delta)) RPM · 30s").monospacedDigit()
                        }
                    }
                    if let lead {
                        Text(lead.source).lineLimit(2).foregroundStyle(Color.white)
                    }
                    Text("PortEmber compares recent fan speed with the last minute of CPU and GPU work. Cooling can lag behind a job. A likely contributor is an estimate.").fixedSize(horizontal:false,vertical:true)
                }.font(mono(11.5)).foregroundStyle(soft).padding(9).well()
            }
        }
    }
}
struct ModelStrip:View {
    @ObservedObject var model:Model
    @State private var showAll=false
    var body:some View {
        let models=model.localModels
        if !models.isEmpty {
            VStack(spacing:0) {
                HStack(spacing:7) {
                    Rails()
                    Lettering(title:"Local models")
                    Text(String(models.count)).font(mono(11,.bold)).foregroundStyle(gold)
                    Rails()
                    if models.count>2 {
                        Button { showAll.toggle() } label:{
                            Text(showAll ? "LESS" : "ALL").font(mono(10,.bold)).frame(width:42,height:20)
                        }.buttonStyle(KeyStyle())
                    }
                }.padding(.horizontal,9).frame(height:26).panel()
                VStack(spacing:1) {
                    ForEach(models.prefix(showAll ? models.count : 2)) { item in
                        EngineRow(model:model,item:item)
                    }
                }.padding(4).well()
            }.padding(.top,5)
        }
    }
}
private struct EngineRow:View {
    @ObservedObject var model:Model
    let item:Server
    @State private var hover=false
    var body:some View {
        let state=item.engineState
        let color=state.contains("active") ? lavender : state=="Standby" ? soft : sky
        let selected=model.expanded==item.id
        Button {
            model.activityQuery=""
            model.expanded=selected ? nil : item.id
        } label:{
            HStack(spacing:8) {
                Image(systemName:state.contains("active") ? "play.fill" : state=="Standby" ? "pause.fill" : "square.fill")
                    .font(.system(size:12,weight:.heavy)).foregroundStyle(color).frame(width:19,height:23)
                VStack(alignment:.leading,spacing:2) {
                    Text(item.displayName).font(processFont).foregroundStyle(item.processTint).lineLimit(1).truncationMode(.middle)
                    Text([item.engine?.runtime ?? "",item.ports.first.map{"Port "+String($0)} ?? "",mem(item.bytes)].filter{!$0.isEmpty}.joined(separator:"  ·  "))
                        .font(contextFont).foregroundStyle(soft).lineLimit(1)
                }
                Spacer(minLength:1)
                Text(state.uppercased()).font(mono(10.5,.bold)).foregroundStyle(color).fixedSize()
                    .padding(.horizontal,6).frame(height:20).background(color.opacity(0.09),in:RoundedRectangle(cornerRadius:4))
                Image(systemName:selected ? "chevron.down" : "chevron.right").foregroundStyle(muted).font(.system(size:10,weight:.bold))
            }.padding(.horizontal,8).frame(height:44).background(hover || selected ? selection : surface).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover=$0}.help(item.engineNote)
    }
}

struct FanHistory:View {
    let ramps:[Ramp]
    let clock:DateFormatter
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            Plate(title:"Fan increases")
            Text("LAST 10 MINUTES").font(mono(10,.bold)).foregroundStyle(soft)
            if ramps.isEmpty {
                Text("No increase of 350 RPM within 30 seconds recorded.").font(.system(size:12)).foregroundStyle(soft).fixedSize(horizontal:false,vertical:true)
            }
            ForEach(ramps) { ramp in
                VStack(alignment:.leading,spacing:5) {
                    HStack {
                        Text(clock.string(from:ramp.time)).foregroundStyle(soft)
                        Spacer()
                        Text("+\(String(ramp.delta)) RPM").foregroundStyle(warm)
                        Text("·  Peak \(String(ramp.rpm)) RPM")
                    }.font(mono(12,.bold))
                    Text(ramp.explanation).font(processFont).foregroundStyle(readout).fixedSize(horizontal:false,vertical:true)
                    if !ramp.source.isEmpty { Text(ramp.source).foregroundStyle(soft).font(.system(size:11)).lineLimit(2) }
                    HStack(spacing:6) {
                        Text("At onset  ·  CPU")
                        Text(percent(ramp.cpu)).foregroundStyle(LoadLevel.percent(ramp.cpu).tint)
                        Text("·  GPU")
                        Text(percent(ramp.gpu)).foregroundStyle(LoadLevel.percent(ramp.gpu).tint)
                    }.font(mono(11)).foregroundStyle(soft)
                }.padding(10).background(Color(rgb:0x121528)).border(line)
            }
        }.padding(.bottom,3)
    }
}
