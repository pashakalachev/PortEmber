import SwiftUI
import ServiceManagement

struct Details: View {
    @ObservedObject var model:Model
    let server:Server
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                Text(server.name).font(processFont).foregroundStyle(server.processTint).lineLimit(1)
                Text("PID \(String(server.pid))").foregroundStyle(soft).fixedSize()
                Spacer()
                Image(systemName:"clock")
                Text(server.elapsed).monospacedDigit()
            }
            if let engine=server.engine {
                Text(engine.title).font(processFont).foregroundStyle(server.processTint).lineLimit(2).textSelection(.enabled)
                if !engine.file.isEmpty { Text(engine.file).font(.system(size:11,design:.monospaced)).foregroundStyle(soft).lineLimit(2).textSelection(.enabled) }
                if model.page == .activity { Text(server.engineNote).font(.system(size:11.5)).foregroundStyle(soft).fixedSize(horizontal:false,vertical:true) }
            }
            if model.page == .activity {
                Text([server.context,server.taskLabel].filter{!$0.isEmpty}.joined(separator:"  ·  ")).foregroundStyle(soft).lineLimit(3)
                if server.endpoints.isEmpty && !server.system {
                    Text("No listening TCP ports").font(.system(size:11)).foregroundStyle(muted)
                }
            }
            if server.directory != "/" && !server.directory.isEmpty {
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath:server.directory,isDirectory:true))
                } label: {
                    HStack(spacing:6) {
                        Image(systemName:"folder")
                        Text(server.folder).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
                    }.foregroundStyle(soft)
                }.buttonStyle(.plain).help("Open \(server.folder) in Finder")
            }
            VStack(spacing:3) {
                ForEach(server.endpoints,id:\.self) { address in
                    HStack(spacing:6) {
                        Text(address.address).font(.system(size:11.5,design:.monospaced)).textSelection(.enabled)
                        Spacer()
                        Text(address.local ? "Local" : (["0.0.0.0","::"].contains(address.host) ? "All interfaces" : "Network")).foregroundStyle(soft)
                        SmallButton(icon:"doc.on.doc",title:"Copy address") { model.copy(address.address) }
                        if let url=address.browser,server.dev && !["PostgreSQL","Redis","MySQL","mongod"].contains(server.name) {
                            SmallButton(icon:"arrow.up.right.square",title:"Open \(url.absoluteString)") { NSWorkspace.shared.open(url) }
                        }
                    }
                }
            }
            HStack {
                Button("Copy PID") { model.copy(String(server.pid)) }.buttonStyle(.plain).foregroundStyle(soft)
                Spacer()
                if server.canStop {
                    Button { model.pending=server } label: {
                        Label(model.stopping.contains(server.id) ? "Stopping…" : "Stop process",systemImage:"stop.fill")
                            .font(.system(size:11.5,weight:.semibold)).padding(.horizontal,10).padding(.vertical,6)
                            .foregroundStyle(coral).well()
                    }.buttonStyle(.plain).disabled(model.stopping.contains(server.id))
                } else { Label("Read only",systemImage:"lock").foregroundStyle(soft) }
            }
        }.font(mono(11.5)).padding(12).well().padding(.horizontal,5).padding(.bottom,7)
    }
}
struct Row: View {
    @ObservedObject var model:Model
    let item:Server
    let index:Int
    @State private var over=false
    var expanded:Bool { model.expanded==item.id }
    var body: some View {
        VStack(spacing:0) {
            Button {
                withAnimation(.easeInOut(duration:0.14)) { model.expanded=expanded ? nil : item.id }
            } label: {
                HStack(spacing:0) {
                    HStack(spacing:9) {
                        TrackNumber(index:index)
                        VStack(alignment:.leading,spacing:3) {
                            Text(item.title).font(processFont).foregroundStyle(item.processTint).lineLimit(1).truncationMode(.middle)
                            Text(item.subtitle).font(contextFont).foregroundStyle(soft).lineLimit(1).minimumScaleFactor(0.87)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    HStack(spacing:2) {
                        Text(String(item.ports[0])).font(.system(size:11.5,weight:.medium,design:.monospaced))
                        if item.ports.count>1 { Text("+\(item.ports.count-1)").font(.system(size:10,weight:.semibold)).foregroundStyle(soft) }
                    }.foregroundStyle(readout).frame(width:72,alignment:.trailing)
                    ProcessCPU(value:item.cpu).frame(width:64,alignment:.trailing)
                    Text(mem(item.bytes)).frame(width:74,alignment:.trailing).foregroundStyle(item.ramTint)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundStyle(expanded ? mint : muted)
                        .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width:21,alignment:.trailing)
                }.font(mono(11.5,.regular)).monospacedDigit().frame(height:49).padding(.horizontal,6).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Show ports and controls for \(item.name) · PID \(String(item.pid))")
            if expanded { Details(model:model,server:item) }
        }.background(over || expanded ? selection : .clear)
        .onHover { over=$0 }
    }
}
struct Dashboard: View {
    @ObservedObject var model:Model
    let height: CGFloat
    @State private var searching=false
    @FocusState private var focused: Bool
    var rowsHeight: CGFloat {
        let items=model.matches
        guard !items.isEmpty else { return 135 }
        var result=CGFloat(items.count)*49.5+10
        if let item=items.first(where:{$0.id==model.expanded}) {
            result += 125+CGFloat(item.endpoints.count)*30+(item.engine==nil ? 0 : 55)
            if item.directory != "/" && !item.directory.isEmpty { result += 34 }
        }
        return result
    }
    var fittedHeight:CGFloat {
        if model.settings { return min(height,594) }
        if model.page != .servers { return height }
        return min(height,max(365,269+rowsHeight))
    }
    var body: some View {
        VStack(spacing:0) {
            header
            if model.settings { ScrollView { preferences }.frame(maxHeight:.infinity) }
            else {
                NavigationStrip(model:model).padding(.bottom,6)
                if model.page == .servers {
                    metrics
                    filters
                    headings
                    Rectangle().fill(line).frame(height:1).padding(.horizontal,17)
                    list.well()
                } else if model.page == .activity {
                    ActivityView(model:model)
                } else {
                    RecentView(model:model)
                }
            }
            footer
        }
        .padding(.horizontal,9).padding(.vertical,6)
        .frame(width:462,height:fittedHeight)
        .onChange(of:model.page) { _,_ in closeSearch(); model.activityQuery="" }
        .onChange(of:fittedHeight,initial:true) { _,h in model.resize?(h) }
        .disabled(model.pending != nil)
        .panel()
        .font(mono(12)).tint(gold)
        .foregroundStyle(Color(white:0.96)).preferredColorScheme(.dark)
        .overlay(alignment:.bottom) {
            if !model.notice.isEmpty || model.failed {
                Text(model.failed ? "Couldn’t refresh. Showing the last successful scan." : model.notice)
                    .font(.system(size:12,weight:.medium)).padding(.horizontal,15).padding(.vertical,10)
                    .well()
                    .padding(.bottom,46).allowsHitTesting(false)
            }
        }
        .overlay {
            if let pending=model.pending { confirm(pending) }
        }.environment(\.colorScheme, .dark)
        .onExitCommand {
            if model.pending != nil { model.pending=nil }
            else if !model.activityQuery.isEmpty { model.activityQuery="" }
            else if searching { closeSearch() }
            else if model.settings { model.settings=false }
            else if model.expanded != nil { model.expanded=nil }
            else { NSApp.keyWindow?.performClose(nil) }
        }
    }
    var header:some View {
        HStack(spacing:5) {
            HStack(spacing:4) {
                Image(systemName:"bolt.fill").font(.system(size:15,weight:.heavy)).foregroundStyle(gold).shadow(color:.black,radius:0,x:1,y:1)
                Lamp(tint:model.failed ? coral : mint)
                Text(model.failed ? "ERR" : "LIVE").font(mono(10,.bold))
            }
            Rails().padding(.horizontal,3)
            Lettering(title:"PortEmber",unit:2)
            Rails().padding(.horizontal,3)
            if model.settings {
                Button { model.settings=false } label:{
                    Text("DONE").font(mono(11,.bold)).frame(width:55,height:23)
                }.buttonStyle(KeyStyle())
            } else {
                SmallButton(icon:"arrow.clockwise",title:"Refresh now ⌘R") { model.refresh() }.focusable(false).keyboardShortcut("r")
                SmallButton(icon:"gearshape.fill",title:"Settings ⌘,") { model.settings=true }.keyboardShortcut(",")
            }
        }.padding(.horizontal,3).frame(height:33).padding(.bottom,3)
    }
    var metrics:some View {
        let samples=model.history.map { $0.values(model.group) }
        let cpus=samples.map { $0.reduce(0.0){$0+($1.cpu ?? 0)} }
        let ram=samples.map { $0.reduce(UInt64(0)){$0+$1.bytes} }
        let capacity=Double(max(1,model.capacity))
        let groupShare=cpus.dropFirst().map{$0/capacity}
        let cpuValue=percent(groupShare.last)
        let cores=String(format:"%.2f",(cpus.last ?? 0)/100)
        let memory=ram.isEmpty ? ["—",""] : mem(ram.last ?? 0).components(separatedBy:" ")
        return HStack(spacing:5) {
            Meter(label:"GROUP CPU",value:cpuValue.replacingOccurrences(of:"%",with:""),unit:"%",samples:groupShare,scale:100)
                .help("Selected servers use \(cores) of \(model.capacity) logical cores. The meter shows their share of the Mac. Each process row uses 100% per core.")
            Meter(label:"MEMORY",value:memory[0],unit:memory.last ?? "",samples:ram.map { Double($0) },scale:Double(ProcessInfo.processInfo.physicalMemory))
                .help("Total resident memory of listening processes in this group. The graph compares this with installed memory. Shared pages may be counted more than once.")
        }
    }
    func closeSearch() { searching=false; model.query=""; focused=false }
    var filters:some View {
        HStack(spacing:6) {
            if searching {
                Image(systemName:"magnifyingglass").foregroundStyle(soft)
                TextField("Find a process, project, PID or port",text:$model.query)
                    .textFieldStyle(.plain).focused($focused)
                SmallButton(icon:"xmark.circle.fill",title:"Close search") { closeSearch() }
            } else {
                HStack(spacing:2) {
                    ForEach(Group.allCases,id:\.self) { group in
                        Button { model.group=group } label: {
                            HStack(spacing:5) {
                                Text(group.rawValue.uppercased()).fontWeight(.bold)
                                Text("\(model.history.last?.values(group).count ?? 0)").font(.system(size:11,weight:.medium)).monospacedDigit()
                            }.frame(height:25).padding(.horizontal,12)
                                .contentShape(Rectangle())
                        }.buttonStyle(KeyStyle(selected:model.group==group))
                    }
                }.padding(2).well()
                Spacer()
                SmallButton(icon:"magnifyingglass",title:"Search this group ⌘F") { searching=true; focused=true }.keyboardShortcut("f")
            }
        }.font(mono(12)).padding(.horizontal,1).frame(height:41)
    }
    var headings:some View {
        HStack(spacing:0) {
            ForEach(Order.allCases,id:\.self) { key in
                Button { model.order(key) } label: {
                    HStack(spacing:3) {
                        if key != .server { Spacer(minLength:0) }
                        if key != .server && model.sort==key { sortIcon }
                        Text(key.rawValue.uppercased()).tracking(0.65)
                        if key == .server && model.sort==key { sortIcon }
                        if key == .server { Spacer(minLength:0) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).frame(width:key == .server ? nil : (key == .port ? 72 : key == .cpu ? 64 : 74))
            }
            Spacer().frame(width:21)
        }.padding(.horizontal,11)
        .padding(.trailing,NSScroller.preferredScrollerStyle == .legacy && rowsHeight > fittedHeight-255 ? 16 : 0)
        .font(mono(10,.bold)).foregroundStyle(soft).padding(.vertical,6).panel()
    }
    var sortIcon:some View {
        Image(systemName:model.descending ? "arrow.down" : "arrow.up").font(.system(size:9,weight:.semibold)).foregroundStyle(mint)
    }
    var list:some View {
        let rows=model.matches
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing:0) {
                    ForEach(Array(rows.enumerated()),id:\.element.id) { index,item in
                        Row(model:model,item:item,index:index+1).id(item.id)
                        if item.id != rows.last?.id {
                            Rectangle().fill(line).frame(height:0.5)
                        }
                    }
                }.padding(5)
            }
            .onChange(of:model.expanded) { _,value in
                guard let value=value else { return }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.16) {
                    withAnimation { proxy.scrollTo(value,anchor:nil) }
                }
            }
            .overlay {
                if rows.isEmpty {
                    VStack(spacing:8) {
                        Image(systemName:model.query.isEmpty ? "server.rack" : "magnifyingglass").font(.system(size:26)).foregroundStyle(muted)
                        Text(model.history.isEmpty ? "Scanning…" : model.query.isEmpty ? "No listeners in this group" : "No matching servers").foregroundStyle(soft)
                        if model.group != .all { Button("Show all groups") { model.group = .all }.buttonStyle(.plain).foregroundStyle(mint) }
                    }
                }
            }
        }
    }
    var footer:some View {
        let count=Set(model.matches.flatMap(\.ports)).count
        return HStack(spacing:7) {
            HStack(spacing:7) {
                if model.page == .servers {
                    Image(systemName:"point.3.connected.trianglepath.dotted").foregroundStyle(muted)
                    Text("\(count) TCP port\(count==1 ? "" : "s")")
                } else {
                    let a=model.timeline.current
                    Image(systemName:"thermometer.medium").foregroundStyle(["Critical","Serious"].contains(a?.thermal ?? "") ? coral : mint)
                    Text("Thermal · \(a?.thermal ?? "—")")
                    if let power=a?.power,power>0 {
                        Image(systemName:power==1 ? "powerplug" : "battery.75percent").padding(.leading,6)
                        Text(power==1 ? "AC power" : "Battery")
                    }
                }
                Text("·").foregroundStyle(muted)
                Text("Every \(model.interval)s")
                Spacer()
            }.padding(.horizontal,9).frame(height:26).well()
            SmallButton(icon:"power",title:"Quit PortEmber ⌘Q") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }.padding(.top,5).frame(height:37).font(mono(11,.medium)).foregroundStyle(soft)
    }
    var preferences:some View {
        VStack(alignment:.leading,spacing:20) {
            Plate(title:"Settings")
            HStack { Text("Open at login"); Spacer(); Toggle("Open at login",isOn:Binding(get:{model.login == .enabled},set:{model.setLogin($0)})).labelsHidden() }
            if model.login == .requiresApproval {
                Button("Allow PortEmber in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            HStack { Text("Show process count in menu bar"); Spacer(); Toggle("Show count",isOn:$model.showCount).labelsHidden() }
            HStack {
                Text("Refresh while open")
                Spacer()
                HStack(spacing:1) {
                    ForEach([1,3,5,10],id:\.self) { seconds in
                        Button { model.interval=seconds } label: {
                            Text("\(seconds)s").font(mono(11,.bold)).frame(width:39,height:24)
                        }.buttonStyle(KeyStyle(selected:model.interval==seconds))
                          .accessibilityAddTraits(model.interval==seconds ? .isSelected : [])
                    }
                }.padding(2).well()
            }
            Divider()
            Plate(title:"Usage colors")
            HStack {
                ForEach([0.2,0.6,0.9],id:\.self) { value in
                    let level=LoadLevel(value)
                    VStack(spacing:4) {
                        Text(level.label).foregroundStyle(level.tint).font(mono(12,.bold))
                        Text(value<0.4 ? "<40%" : value<0.8 ? "40–79%" : "80%+").foregroundStyle(soft)
                    }.frame(maxWidth:.infinity)
                }
            }
            Text("Process CPU bars fill at one core. The top meters use the whole Mac’s capacity. Memory is compared with installed RAM. Fan speed is relative to maximum RPM.").foregroundStyle(soft).fixedSize(horizontal:false,vertical:true)
            Plate(title:"About the readings")
            Text("Activity ranks processes across the Mac. Mac CPU is total utilization. In the list, 100% is one core. Other accounts use macOS CPU estimates and are read only. RAM is resident memory. Fan RPM and GPU activity appear when macOS exposes them. Likely causes use a minute of workload samples.\n\nLocal models are identified from runtime flags. Active means recent CPU or GPU work. Loaded means mapped weights. Standby is inferred from low memory and auto-sleep. No requests are sent to models.\n\nRecent keeps 10 minutes of sampled peaks of at least half a core and system events in memory. Short tasks may be missed. Sampling runs every 5 seconds when closed.\n\nServers shows TCP listeners visible to your account. Dev and launcher labels are estimates. Charts reflect the selected group. Stop sends SIGTERM to the whole process, including any ports.")
                .font(.system(size:12)).lineSpacing(3).foregroundStyle(soft).fixedSize(horizontal:false,vertical:true)
            Spacer()
            Text("PortEmber 1.2.1   ·   Runs locally on this Mac").font(.system(size:11)).foregroundStyle(muted)
        }.toggleStyle(.checkbox).tint(selection).padding(13).well().frame(maxWidth:.infinity,alignment:.leading)
    }
    func confirm(_ server:Server) -> some View {
        let portList=server.ports.map { String($0) }.joined(separator:", ")
        let context = portList.isEmpty ? server.context : "Ports "+portList
        let description = "PID "+String(server.pid)+"  ·  "+context
        return ZStack {
            Color.black.opacity(0.58).onTapGesture { model.pending=nil }
            VStack(alignment:.leading,spacing:13) {
                Text("Stop \(server.displayName)?").font(.system(size:18,weight:.semibold))
                Text(description).lineLimit(3).foregroundStyle(soft).font(.system(size:12,design:.monospaced))
                if server.directory != "/" && !server.directory.isEmpty { Text(server.folder).foregroundStyle(soft).lineLimit(3).truncationMode(.middle) }
                Text("This asks the whole process to quit. Unsaved work or in-progress jobs may be lost, and any ports it owns will close.").lineSpacing(3)
                HStack(spacing:12) {
                    Spacer()
                    Button { model.pending=nil } label: { Text("Cancel").padding(7) }.buttonStyle(KeyStyle()).keyboardShortcut(.cancelAction)
                    Button { model.stop(server) } label: {
                        Text("Stop process").fontWeight(.medium).padding(.vertical,5).padding(.horizontal,11).foregroundStyle(.white).background(Color(rgb:0x992b1a)).overlay(Bevel())
                    }.buttonStyle(.plain)
                }.padding(.top,5)
            }.padding(22).frame(width:350).panel().shadow(radius:20)
        }
    }
}
