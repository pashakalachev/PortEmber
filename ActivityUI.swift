import SwiftUI

struct NavigationStrip:View {
    @ObservedObject var model:Model
    var body:some View {
        HStack(spacing:2) {
            ForEach(Page.allCases,id:\.self) { page in
                let on=page==model.page
                Button { model.page=page } label:{
                    HStack(spacing:7) {
                        Image(systemName:page == .activity ? "waveform" : page == .recent ? "clock.arrow.circlepath" : "server.rack")
                            .font(.system(size:12,weight:.bold))
                        Text(page.rawValue.uppercased()).tracking(0.6)
                        if page == .servers { Text(String(model.all.count)) }
                    }.font(mono(12,.bold)).frame(maxWidth:.infinity).frame(height:29)
                        .contentShape(Rectangle())
                }.buttonStyle(KeyStyle(selected:on)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(2).well()
    }
}

struct ActivityView:View {
    @ObservedObject var model:Model
    @State private var searching=false
    @FocusState private var focus:Bool
    var body:some View {
        let rows=model.activityRows
        VStack(spacing:0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing:0) {
                        Color.clear.frame(height:1).id("start")
                        CoolingCard(model:model)
                        ModelStrip(model:model)
                        Color.clear.frame(height:1).id("top")
                        processHeader(rows.count)
                        VStack(spacing:0) {
                            ForEach(Array(rows.enumerated()),id:\.element.id) { i,item in
                                WorkRow(model:model,item:item,index:i+1)
                                Rectangle().fill(line).frame(height:0.5)
                            }
                            if rows.isEmpty {
                                Text(model.timeline.current==nil ? "Sampling…" : "No matching processes").foregroundStyle(soft).padding(.top,18)
                            }
                        }.padding(4).well()
                    }
                }
                .onChange(of:model.expanded) { _,value in
                    if value != nil { proxy.scrollTo("top",anchor:.top) }
                }
                .onChange(of:model.activityQuery) { _,value in
                    if !value.isEmpty { model.expanded=nil }
                    proxy.scrollTo("top",anchor:.top)
                }
                .onChange(of:model.visible) { _,visible in
                    if visible && model.activityQuery.isEmpty { proxy.scrollTo("start",anchor:.top) }
                }
                .onChange(of:model.page) { _,_ in proxy.scrollTo("start",anchor:.top) }
            }
        }
    }
    func processHeader(_ count:Int)->some View {
        VStack(spacing:0) {
            HStack(spacing:7) {
                if searching {
                    Image(systemName:"magnifyingglass").foregroundStyle(soft)
                    TextField("Process, PID, app or project",text:$model.activityQuery).focused($focus).textFieldStyle(.plain)
                    SmallButton(icon:"xmark.circle.fill",title:"Clear search") { model.activityQuery=""; searching=false }
                } else {
                    Rails().frame(width:26)
                    Lettering(title:model.timeline.current?.partial==true ? "Your processes" : "Top processes")
                    Rails()
                    Text("100% = 1 CORE").foregroundStyle(soft).font(mono(10,.bold))
                    SmallButton(icon:"magnifyingglass",title:"Search processes ⌘F") { searching=true;focus=true }.keyboardShortcut("f")
                }
            }.padding(.horizontal,6).frame(height:32).panel().padding(.top,5)
            HStack(spacing:0) {
                Text("PROCESS").tracking(0.6)
                Spacer()
                Text("CORES").frame(width:52,alignment:.trailing)
                ForEach([false,true],id:\.self) { memory in
                    Button { model.byMemory=memory;model.expanded=nil } label:{
                        HStack(spacing:4) {
                            if model.byMemory==memory { Image(systemName:"arrow.down").foregroundStyle(mint) }
                            Text(memory ? "RAM" : "CPU")
                        }.frame(width:memory ? 76 : 63,alignment:.trailing).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer().frame(width:21)
            }.font(mono(10,.bold)).foregroundStyle(soft).padding(.horizontal,10).frame(height:22).background(deck)
            Rectangle().fill(line).frame(height:1)
        }
    }
}

struct WorkRow:View {
    @ObservedObject var model:Model
    let item:Server
    let index:Int
    @State private var hover=false
    var expanded:Bool { model.expanded==item.id }
    var body:some View {
        VStack(spacing:0) {
            Button {
                model.expanded=expanded ? nil : item.id
            } label:{
                HStack(spacing:0) {
                    TrackNumber(index:index).padding(.trailing,6)
                    VStack(alignment:.leading,spacing:3) {
                        Text(item.displayName).font(processFont).foregroundStyle(item.processTint).lineLimit(1).truncationMode(.middle)
                        Text(item.context).font(contextFont).foregroundStyle(soft).lineLimit(1)
                    }
                    Spacer(minLength:3)
                    Text(item.cores).frame(width:52,alignment:.trailing).foregroundStyle(soft)
                    ProcessCPU(value:item.cpu).frame(width:63,alignment:.trailing)
                    Text(mem(item.bytes)).foregroundStyle(item.ramTint).frame(width:76,alignment:.trailing)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundStyle(expanded ? mint : muted)
                        .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width:21,alignment:.trailing)
                }.font(mono(11.5,.regular)).monospacedDigit().lineLimit(1).padding(.horizontal,6).frame(height:47).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded { Details(model:model,server:item) }
        }.background(hover || expanded ? selection : .clear)
        .onHover { hover=$0 }
    }
}

struct RecentView:View {
    @ObservedObject var model:Model
    @State private var picked:String?
    let clock:DateFormatter = {
        let f=DateFormatter(); f.dateFormat="HH:mm:ss"; return f
    }()
    var body:some View {
        let peaks=model.timeline.top
        let current=model.timeline.current?.items ?? []
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                FanHistory(ramps:model.timeline.ramps,clock:clock)
                Plate(title:"CPU peaks")
                Text("Highest sample per process above half a core. Select a peak to see its source.").font(.system(size:12)).foregroundStyle(soft).fixedSize(horizontal:false,vertical:true)
                if peaks.isEmpty {
                    Text("No peaks recorded yet").foregroundStyle(muted).frame(maxWidth:.infinity).padding(.vertical,20)
                }
                ForEach(Array(peaks.prefix(8).enumerated()),id:\.element.id) { i,peak in
                    let item=peak.item
                    let live=current.first(where:{$0.id==item.id})
                    Button { picked=picked==peak.id ? nil : peak.id } label:{
                        HStack(spacing:8) {
                            TrackNumber(index:i+1)
                            VStack(alignment:.leading,spacing:3) {
                                Text(item.displayName).font(processFont).foregroundStyle(item.processTint).lineLimit(1)
                                Text(clock.string(from:peak.time)+"  ·  "+(live == nil ? "Exited" : "Running")).foregroundStyle(soft).font(.system(size:11))
                            }
                            Spacer()
                            Text(item.cores+" cores").foregroundStyle(soft).fixedSize()
                            ProcessCPU(value:item.cpu).frame(width:55,alignment:.trailing)
                            Image(systemName:picked==peak.id ? "chevron.up" : "chevron.down").font(.system(size:10)).foregroundStyle(muted)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if picked==peak.id {
                        VStack(alignment:.leading,spacing:5) {
                            Text(item.context)
                            if !item.taskLabel.isEmpty { Text(item.taskLabel) }
                            if !item.directory.isEmpty && item.directory != "/" { Text(item.folder).textSelection(.enabled) }
                            Text("PID "+String(item.pid)+"  ·  "+mem(item.bytes)+" at peak")
                        }.font(.system(size:12)).foregroundStyle(soft).frame(maxWidth:.infinity,alignment:.leading).padding(10).background(selection)
                    }
                    Rectangle().fill(line).frame(height:1)
                }
                Plate(title:"System events")
                if model.timeline.events.isEmpty {
                    Text("Display, sleep, power and thermal changes will appear here.").font(.system(size:12)).foregroundStyle(soft)
                }
                ForEach(model.timeline.events) { event in
                    HStack(spacing:10) {
                        Image(systemName:event.icon).frame(width:18).foregroundStyle(mint)
                        Text(event.label)
                        Spacer()
                        Text(clock.string(from:event.time)).foregroundStyle(soft)
                    }.font(.system(size:12))
                }
            }.monospacedDigit().padding(10)
        }.well()
    }
}
