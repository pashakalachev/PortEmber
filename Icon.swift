import AppKit
@main struct Icon {
 static func main() {
    var payload=Data()
    var tags=["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
    func chunk(_ tag:String,_ body:Data) -> Data {
        var len=UInt32(body.count+8).bigEndian
        return Data(tag.utf8)+Data(bytes:&len,count:4)+body
    }
    for base in [16,32,128,256,512] {
        for scale in 1...2 {
            let n=base*scale
            let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
            rackMark(CGFloat(n),appIcon:true).draw(in:NSRect(x:0,y:0,width:n,height:n))
            NSGraphicsContext.restoreGraphicsState()
            payload.append(chunk(tags.removeFirst(),rep.representation(using:.png,properties:[:])!))
        }
    }
    try! chunk("icns",payload).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
 }
}
