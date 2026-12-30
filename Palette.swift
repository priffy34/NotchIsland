import SwiftUI
import CoreGraphics

// Downsample once per cover and score hues by chroma and coverage.
struct Palette:Equatable {
    let hue:Double, saturation:Double
    var secondaryHue:Double?=nil
    var secondaryTint:Color {
        Color(hue:secondaryHue ?? hue,saturation:min(0.89,saturation*1.35),brightness:saturation<0.13 ? 0.3:0.69)
    }
    static let neutral=Palette(hue:0.59,saturation:0.08)
    var ink:Color {Color(nsColor:ns)}
    private var raw:NSColor {NSColor(calibratedHue:hue,saturation:saturation,brightness:1,alpha:1).usingColorSpace(.sRGB) ?? .white}
    static func luminance(_ color:NSColor)->Double {
        let c=color.usingColorSpace(.sRGB) ?? .white
        func linear(_ v:Double)->Double {v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)}
        return 0.2126*linear(c.redComponent)+0.7152*linear(c.greenComponent)+0.0722*linear(c.blueComponent)
    }
    static func contrast(_ foreground:NSColor,against background:NSColor)->Double {
        let a=luminance(foreground),b=luminance(background)
        return (max(a,b)+0.05)/(min(a,b)+0.05)
    }
    // Preserve the cover hue but lift dark/saturated accents on the dark panel.
    // Bound the contrast cache to the currently rendered accent. Cover
    // sampling can run in parallel with the display's animation callbacks.
    private static let accentLock=NSLock()
    private static var accent:(Double,Double,NSColor)?
    var ns:NSColor {
        if let hit=Self.accentLock.withLock({Self.accent}),hit.0==hue,hit.1==saturation {return hit.2}
        let result=resolvedAccent()
        Self.accentLock.withLock {Self.accent=(hue,saturation,result)}
        return result
    }
    private func resolvedAccent()->NSColor {
        let background=NSColor(srgbRed:0.16,green:0.16,blue:0.16,alpha:1)
        let base=raw
        for i in 0...20 {
            let color=base.blended(withFraction:Double(i)/20,of:.white) ?? .white
            if Self.contrast(color,against:background)>=5.4{return color.usingColorSpace(.sRGB) ?? .white}
        }
        return .white
    }
    var tint:Color {Color(hue:hue,saturation:min(0.82,saturation*1.38),brightness:saturation<0.13 ? 0.50:0.77)}
    static func sample(_ image:CGImage)->Palette {
        let side=32
        var px=[UInt8](repeating:0,count:side*side*4)
        let valid=px.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx=CGContext(data:raw.baseAddress,width:side,height:side,bitsPerComponent:8,bytesPerRow:side*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else {return false}
            ctx.interpolationQuality = .medium
            ctx.draw(image,in:CGRect(x:0,y:0,width:side,height:side));return true
        }
        guard valid else {return .neutral}
        var bins=[Double](repeating:0,count:24),sats=bins
        for i in stride(from:0,to:px.count,by:4) {
            let r=Double(px[i])/255,g=Double(px[i+1])/255,b=Double(px[i+2])/255
            let v=max(r,g,b), c=v-min(r,g,b)
            guard v>0.095,c>0.034,px[i+3]>127 else {continue}
            let s=c/v
            let h = v==r ? (g-b)/c : (v==g ? 2+(b-r)/c : 4+(r-g)/c)
            let idx=Int(((h+6)*4).rounded())%24
            let weight=c*(0.45+s)*(1.12-abs(v-0.68)*0.46)
            for k in -1...1 {
                let j=(idx+k+24)%24, w=weight*(k==0 ? 1:0.43)
                bins[j]+=w;sats[j]+=w*s
            }
        }
        guard let i=bins.indices.max(by:{bins[$0]<bins[$1]}),bins[i]>5 else{return .neutral}
        let h=Double(i)/24
        var s=min(0.67,max(0.29,sats[i]/bins[i]*0.79))
        while s>0.20 {
            let c=Palette(hue:h,saturation:s).raw
            if c.redComponent*0.2126+c.greenComponent*0.7152+c.blueComponent*0.0722 >= 0.72 {break}
            s-=0.035
        }
        let candidates=bins.indices.filter { j in
            let distance=abs(j-i)
            return min(distance,24-distance)>=4 && bins[j]>bins[i]*0.22
        }
        let second=candidates.max{bins[$0]<bins[$1]}.map{(Double($0)+0.5)/24}
        return Palette(hue:h,saturation:s,secondaryHue:second)
    }
}
