import SwiftUI

extension Color {
    init(rgb:UInt32) {
        self.init(red:Double(rgb >> 16)/255, green:Double((rgb >> 8)&255)/255, blue:Double(rgb&255)/255)
    }
}
let mint=Color(rgb:0x7ae7ad), lavender=Color(rgb:0xa7d6f8), gold=Color(rgb:0xebc67a)
let soft=Color(rgb:0xacb6cc), muted=Color(rgb:0x929fb9), coral=Color(rgb:0xff9482)
let line=Color(rgb:0x272d3d), surface=Color(rgb:0x10131d), selection=Color(rgb:0x223355)
let deck=LinearGradient(colors:[Color(rgb:0x3e425e),Color(rgb:0x292c45),Color(rgb:0x333850)],startPoint:.top,endPoint:.bottom)
let steel=LinearGradient(colors:[Color(rgb:0xd4dce9),Color(rgb:0xb8c3d6),Color(rgb:0x9eacc3)],startPoint:.top,endPoint:.bottom)
let ink=Color(rgb:0x13152b)
let readout=Color(rgb:0xdbe3f2)
let processFont=Font.system(size:13,weight:.semibold)
let contextFont=Font.system(size:11.5,weight:.regular)

// The accent follows the executable family across tabs, independent of rank and load.
extension Server {
    var processTint:Color {
        if engine != nil { return Color(rgb:0xc8adff) }
        let key=name.lowercased()
        switch key {
        case "postgresql","postgres","mysql","mysqld","mongod","redis","redis-server","sqlite3":
            return Color(rgb:0xf2aaca)
        case "node","node.js","next.js","next-server","vite","nuxt","astro","webpack","bun","deno":
            return Color(rgb:0x80dfc5)
        case "python","python http","uvicorn","flask","gunicorn":
            return Color(rgb:0x8ecaff)
        default: break
        }
        if key.hasPrefix("python3") { return Color(rgb:0x8ecaff) }
        if key.hasPrefix("claude") { return Color(rgb:0xffb697) }
        if key.hasPrefix("codex") || key.hasPrefix("chatgpt") { return Color(rgb:0x89dce7) }
        if key.hasPrefix("antigravity") || key.hasPrefix("cursor") || key.hasPrefix("code helper") {
            return Color(rgb:0xacb8ff)
        }
        if system || executable.hasPrefix("/System/") || executable.hasPrefix("/usr/libexec/") {
            return Color(rgb:0xc0c9dc)
        }
        return dev ? Color(rgb:0xa9cbff) : Color(rgb:0xe4e8f2)
    }
    var ramTint:Color {
        let share=Double(bytes)/Double(ProcessInfo.processInfo.physicalMemory)
        return share<LoadLevel.mediumStart ? readout : LoadLevel(share).tint
    }
}

// All meters use the same thresholds relative to their own full scale.
struct LoadLevel {
    static let mediumStart=0.4, highStart=0.8
    let fraction:Double?
    init(_ fraction:Double?) {
        self.fraction=fraction.flatMap { $0.isFinite ? max(0,min(1,$0)) : nil }
    }
    var label:String {
        guard let f=fraction else { return "Unavailable" }
        return f<Self.mediumStart ? "Low" : f<Self.highStart ? "Medium" : "High"
    }
    var tint:Color {
        guard let f=fraction else { return muted }
        if f<Self.mediumStart {
            // Keep idle rows quieter than active ones.
            let t=f/Self.mediumStart
            return Color(red:0.56-0.11*t,green:0.78+0.15*t,blue:0.66+0.04*t)
        }
        if f<Self.highStart {
            let t=(f-Self.mediumStart)/(Self.highStart-Self.mediumStart)
            return Color(red:1,green:0.91-0.08*t,blue:0.49-0.09*t)
        }
        let t=(f-Self.highStart)/(1-Self.highStart)
        return Color(red:1,green:0.58-0.12*t,blue:0.50-0.04*t)
    }
    static func percent(_ value:Double?) -> Self { Self(value.map{$0/100}) }
}

struct ProcessCPU:View {
    let value:Double?
    var body:some View {
        let level=LoadLevel.percent(value)
        VStack(alignment:.trailing,spacing:4) {
            Text(percent(value)).font(mono(11.5,.semibold)).foregroundStyle(level.tint)
                .lineLimit(1).minimumScaleFactor(0.84)
            ZStack(alignment:.leading) {
                Capsule().fill(soft.opacity(0.15))
                if let fraction=level.fraction,fraction>0 {
                    Capsule().fill(level.tint).frame(width:max(1,43*fraction))
                }
            }.frame(width:43,height:3)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("CPU "+percent(value)+", "+level.label)
        .help(level.label+" CPU · 100% is one core. Yellow from 40%, red from 80%.")
    }
}

func mono(_ size:CGFloat,_ weight:Font.Weight = .medium) -> Font {
    .system(size:size,weight:weight,design:.monospaced)
}

// Two concentric, split-tone edges. Draw only the perimeter so content stays sharp.
struct Bevel:View {
    var inset=false
    var light=false
    var body:some View {
        Canvas { ctx,size in
            let dark=Color(rgb:0x090912), shade=Color(rgb:light ? 0x53596d : 0x1d1d31)
            let bright=Color(rgb:light ? 0xebeff9 : 0x6f779a)
            let mid=Color(rgb:light ? 0xc5d0df : 0x525273)
            func edge(_ offset:CGFloat,_ top:Color,_ bottom:Color) {
                let w=size.width-offset*2,h=size.height-offset*2
                guard w>1,h>1 else { return }
                ctx.fill(Path(CGRect(x:offset,y:offset,width:w,height:1)),with:.color(top))
                ctx.fill(Path(CGRect(x:offset,y:offset,width:1,height:h)),with:.color(top))
                ctx.fill(Path(CGRect(x:offset+1,y:offset+h-1,width:w-1,height:1)),with:.color(bottom))
                ctx.fill(Path(CGRect(x:offset+w-1,y:offset+1,width:1,height:h-1)),with:.color(bottom))
            }
            edge(0,inset ? shade : bright,inset ? bright : dark)
            edge(1,inset ? dark : mid,inset ? mid : shade)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
extension View {
    func well() -> some View { background(surface).overlay(Bevel(inset:true)) }
    func panel() -> some View { background(deck).overlay(Bevel()) }
    func keyFace(_ down:Bool=false) -> some View {
        background { if down { Color(rgb:0x17192e) } else { steel } }
            .overlay(Bevel(inset:down,light:!down))
    }
}
struct KeyStyle:ButtonStyle {
    var selected=false
    func makeBody(configuration:Configuration) -> some View {
        let down=configuration.isPressed || selected
        return configuration.label
            .foregroundStyle(down ? mint : ink)
            .offset(x:configuration.isPressed ? 1 : 0,y:configuration.isPressed ? 1 : 0)
            .keyFace(down)
    }
}
struct SmallButton:View {
    let icon:String, title:String
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:12,weight:.bold)).frame(width:25,height:23)
                .contentShape(Rectangle())
        }.buttonStyle(KeyStyle()).brightness(hover ? 0.10 : 0)
            .help(title).accessibilityLabel(title).onHover {hover=$0}
    }
}

struct Rails:View {
    var body:some View {
        VStack(spacing:1) {
            ForEach(0..<3,id:\.self) { _ in
                LinearGradient(colors:[Color(rgb:0xecd19a),Color(rgb:0xaf8d53)],startPoint:.top,endPoint:.bottom)
                    .frame(height:2).shadow(color:.black,radius:0,x:0,y:1)
            }
        }.accessibilityHidden(true)
    }
}

// Five-column bitmap lettering for the faceplate. Keep data as selectable native text.
struct Lettering:View {
    let title:String
    var unit:CGFloat=1.5
    private static let alphabet:[[Int]]=[
        [14,17,17,31,17,17,17],[30,17,17,30,17,17,30],[15,16,16,16,16,16,15],
        [30,17,17,17,17,17,30],[31,16,16,30,16,16,31],[31,16,16,30,16,16,16],
        [15,16,16,23,17,17,15],[17,17,17,31,17,17,17],[31,4,4,4,4,4,31],
        [7,2,2,2,2,18,12],[17,18,20,24,20,18,17],[16,16,16,16,16,16,31],
        [17,27,21,21,17,17,17],[17,25,21,19,17,17,17],[14,17,17,17,17,17,14],
        [30,17,17,30,16,16,16],[14,17,17,17,21,18,13],[30,17,17,30,20,18,17],
        [15,16,16,14,1,1,30],[31,4,4,4,4,4,4],[17,17,17,17,17,17,14],
        [17,17,17,17,17,10,4],[17,17,17,21,21,21,10],[17,17,10,4,10,17,17],
        [17,17,10,4,4,4,4],[31,1,2,4,8,16,31]]
    var body:some View {
        Canvas { ctx,_ in
            var path=Path()
            for (i,c) in title.uppercased().utf8.enumerated() where (65...90).contains(c) {
                for (y,bits) in Self.alphabet[Int(c)-65].enumerated() {
                    for x in 0..<5 where bits & (16 >> x) != 0 {
                        path.addRect(CGRect(x:CGFloat(i*6+x)*unit,y:CGFloat(y)*unit,width:unit,height:unit))
                    }
                }
            }
            ctx.fill(path,with:.color(.white),style:FillStyle(antialiased:false))
        }.frame(width:CGFloat(title.count*6-1)*unit,height:unit*7)
            .shadow(color:.black,radius:0,x:1,y:1).accessibilityLabel(title)
    }
}
struct Plate:View {
    let title:String
    var body:some View {
        HStack(spacing:8) {
            Rails()
            Lettering(title:title)
            Rails()
        }.padding(.horizontal,10).frame(height:25).panel()
    }
}
struct Lamp:View {
    var tint:Color=mint
    var body:some View {
        Rectangle().fill(tint).frame(width:6,height:6).shadow(color:tint.opacity(0.6),radius:2)
            .padding(3).well().accessibilityHidden(true)
    }
}

// A true seven-segment display. Each number uses the same width as its value changes.
struct Digits:View {
    let number:String
    let tint:Color
    private static let masks=[63,6,91,79,102,109,125,7,127,111]
    var body:some View {
        Canvas { ctx,size in
            let height=size.height, w=height*0.54, b=height*0.105
            var x:CGFloat=0
            for ch in number {
                if ch=="." || ch=="," {
                    ctx.fill(Path(CGRect(x:x,y:height-b,width:b,height:b)),with:.color(tint))
                    x+=2*b
                    continue
                }
                let mask=ch.wholeNumberValue.map{ Self.masks[$0] } ?? 64
                func segment(_ bit:Int,_ a:CGPoint,_ z:CGPoint) {
                    let v=a.x==z.x, dx=v ? 0 : b/2, dy=v ? b/2 : 0
                    var p=Path()
                    p.move(to:a)
                    p.addLine(to:CGPoint(x:a.x+dx-dy,y:a.y+dy+dx))
                    p.addLine(to:CGPoint(x:z.x-dx-dy,y:z.y-dy+dx))
                    p.addLine(to:z)
                    p.addLine(to:CGPoint(x:z.x-dx+dy,y:z.y-dy-dx))
                    p.addLine(to:CGPoint(x:a.x+dx+dy,y:a.y+dy-dx))
                    p.closeSubpath()
                    ctx.fill(p,with:.color(mask & bit == 0 ? tint.opacity(0.10) : tint))
                }
                let l=x+b/2,r=x+w-b/2,t=b/2,m=height/2,d=height-b/2
                for (bit,y) in [(1,t),(64,m),(8,d)] {
                    segment(bit,.init(x:l+0.5,y:y),.init(x:r-0.5,y:y))
                }
                for (bit,q) in [(32,l),(2,r)] {
                    segment(bit,.init(x:q,y:t+0.5),.init(x:q,y:m-0.5))
                }
                for (bit,q) in [(16,l),(4,r)] {
                    segment(bit,.init(x:q,y:m+0.5),.init(x:q,y:d-0.5))
                }
                x+=w+b
            }
        }.frame(width:CGFloat(number.filter{$0 != "." && $0 != ","}.count)*19+(number.contains(".") ? 6 : 0),height:29)
            .shadow(color:tint.opacity(0.14),radius:2).accessibilityLabel(number)
    }
}

// Each column represents a real sample, with newest at the right.
struct Trend:View {
    let values:[Double]
    let scale:Double
    var body:some View {
        Canvas { ctx,size in
            let columns=max(1,Int(size.width/5)), rows=max(1,Int(size.height/3))
            let step=size.width/CGFloat(columns)
            let cap=max(scale,0.001)
            var bars=Array(repeating:Path(),count:rows+2)
            for col in 0..<columns {
                let i=values.count-columns+col
                let value=i<0 ? 0 : values[i]/cap
                let lit=value<=0 ? 0 : min(rows,max(1,Int((value*Double(rows)).rounded())))
                let x=(CGFloat(col)*step).rounded()
                let w=(CGFloat(col+1)*step).rounded()-x-1
                for j in 0..<rows {
                    let index=j>=lit ? 0 : j+1
                    bars[index].addRect(CGRect(x:x,y:size.height-CGFloat(j+1)*3,width:w,height:2))
                }
                if lit>0 && lit<rows-1 {
                    bars[rows+1].addRect(CGRect(x:x,y:size.height-CGFloat(lit+2)*3,width:w,height:1))
                }
            }
            ctx.fill(bars[0],with:.color(Color(rgb:0x1d2732)))
            for i in 1...rows {
                let tint=LoadLevel(Double(i)/Double(rows)).tint
                ctx.fill(bars[i],with:.color(tint.opacity(0.93)))
            }
            ctx.fill(bars[rows+1],with:.color(soft))
        }.accessibilityHidden(true)
    }
}
struct Meter:View {
    let label:String, value:String, unit:String, samples:[Double]
    let scale:Double
    var body:some View {
        let level=LoadLevel(value=="—" ? nil : samples.last.map{$0/max(0.001,scale)})
        HStack(alignment:.bottom,spacing:8) {
            VStack(alignment:.leading,spacing:4) {
                Text(label).font(mono(10,.bold)).tracking(1).foregroundStyle(soft)
                HStack(alignment:.bottom,spacing:1) {
                    if value.count<=5 { Digits(number:value,tint:level.tint) }
                    else {Text(value).font(mono(18,.bold)).foregroundStyle(level.tint)}
                    Text(unit).font(mono(13,.bold)).foregroundStyle(level.tint)
                }.fixedSize()
            }
            Trend(values:samples,scale:scale).frame(height:45)
        }.frame(maxWidth:.infinity).padding(.horizontal,10).padding(.vertical,9).well()
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(label+" "+value+unit+", "+level.label)
    }
}
struct TrackNumber:View {
    let index:Int
    var body:some View {
        Text(String(format:"%02d.",index)).font(mono(10.5,.regular)).foregroundStyle(muted)
            .frame(minWidth:23,alignment:.leading).accessibilityHidden(true)
    }
}
