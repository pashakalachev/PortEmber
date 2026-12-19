import AppKit
func rackMark(_ size: CGFloat, appIcon: Bool = false) -> NSImage {
    let im=NSImage(size:NSSize(width:size,height:size),flipped:false) { _ in
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        let transform=NSAffineTransform()
        transform.scale(by:size/100)
        transform.concat()
        if appIcon {
            func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:UInt32) {
                NSColor(srgbRed:CGFloat(color >> 16)/255,green:CGFloat(color >> 8 & 255)/255,blue:CGFloat(color & 255)/255,alpha:1).setFill()
                NSBezierPath(rect:NSRect(x:x,y:y,width:w,height:h)).fill()
            }
            let tile=NSBezierPath(roundedRect:NSRect(x:9,y:9,width:82,height:82),xRadius:19,yRadius:19)
            let sh=NSShadow(); sh.shadowBlurRadius=size*0.028; sh.shadowOffset=NSSize(width:0,height:-size*0.016)
            sh.shadowColor=NSColor.black.withAlphaComponent(0.45)
            NSGraphicsContext.saveGraphicsState(); sh.set(); NSColor.black.setFill(); tile.fill(); NSGraphicsContext.restoreGraphicsState()
            NSGradient(starting:NSColor(srgbRed:0.13,green:0.13,blue:0.22,alpha:1),ending:NSColor(srgbRed:0.32,green:0.32,blue:0.46,alpha:1))!.draw(in:tile,angle:75)
            tile.lineWidth=1.25; NSColor.white.withAlphaComponent(0.45).setStroke(); tile.stroke()
            for i in 0..<3 {
                let y=CGFloat(72+i*3)
                rect(22,y-1,56,1,0x161426)
                rect(22,y,56,1.6,0xf0c972)
            }
            rect(17,22,66,45,0x757794)
            rect(17,24,64,44,0x111121)
            rect(19,24,62,42,0x030506)
            for (i,h) in [3,5,7,4,6,9,5].enumerated() {
                for j in 0..<h {
                    rect(CGFloat(23+i*8),CGFloat(28+j*4),6,3,j>=8 ? 0xff5622 : j>=6 ? 0xffda33 : 0x4ef553)
                }
            }
        } else {
            for y:CGFloat in [54,10] {
                let shape=NSBezierPath(roundedRect:NSRect(x:4,y:y,width:92,height:36),xRadius:11,yRadius:11)
                shape.append(NSBezierPath(ovalIn:NSRect(x:17,y:y+11,width:14,height:14)))
                shape.append(NSBezierPath(roundedRect:NSRect(x:48,y:y+14,width:34,height:8),xRadius:4,yRadius:4))
                shape.windingRule = .evenOdd
                NSColor.black.setFill(); shape.fill()
            }
        }
        return true
    }
    im.isTemplate = !appIcon
    return im
}
