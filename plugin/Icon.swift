import AppKit

let target = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,
                                    samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                    bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        NSGraphicsContext.current?.cgContext.scaleBy(x:CGFloat(n)/100, y:CGFloat(n)/100)
        let tile = NSBezierPath(roundedRect:NSRect(x:9,y:9,width:82,height:82),xRadius:19,yRadius:19)
        NSGradient(starting:NSColor(srgbRed:0,green:0.58,blue:0.45,alpha:1),
                   ending:NSColor(srgbRed:0,green:0.32,blue:0.31,alpha:1))!.draw(in:tile,angle:-65)
        let shield = NSBezierPath()
        shield.move(to:NSPoint(x:50,y:75))
        shield.line(to:NSPoint(x:71,y:67))
        shield.line(to:NSPoint(x:71,y:50))
        shield.curve(to:NSPoint(x:50,y:25),controlPoint1:NSPoint(x:71,y:38),controlPoint2:NSPoint(x:64,y:32))
        shield.curve(to:NSPoint(x:29,y:50),controlPoint1:NSPoint(x:36,y:32),controlPoint2:NSPoint(x:29,y:38))
        shield.line(to:NSPoint(x:29,y:67))
        shield.close()
        NSColor.white.set()
        shield.lineWidth = 5
        shield.lineJoinStyle = .round
        shield.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let url = target.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using:.png,properties:[:])!.write(to:url)
    }
}
