import SwiftUI

enum IslandSize:Int,CaseIterable {
    case compact, regular, large, extraLarge
    var name:String {["Компактный","Обычный","Крупный","Очень крупный"][rawValue]}
    var factor:CGFloat {[0.9,1,1.2,1.35][rawValue]}
    func width(for notch:CGFloat)->CGFloat {
        max(notch+163, (326*factor/2).rounded()*2+54)
    }
    static func saved(in defaults:UserDefaults = .standard)->Self {
        guard let n=defaults.object(forKey:"expandedSize") as? Int else{return .regular}
        return Self(rawValue:n) ?? .regular
    }
}
enum Motion {
    static let speed=0.70
    static let duration=0.28/speed
    static let settleTime=0.43
    static let progressDelay=0.18
    static let progressDuration=0.51
    static let trackDuration=0.245/speed
}

// Keep the subtree mounted until the shell has settled. A single interpolated
// value controls opacity, translation and scale, even when direction changes.
private struct FadeLayer:AnimatableModifier {
    var visibility:Double
    let rise:CGFloat
    var animatableData:Double {
        get { visibility }
        set { visibility=newValue }
    }
    func body(content:Content)->some View {
        let v=max(0,min(1,visibility))
        content.opacity(v)
            .scaleEffect(rise==0 ? 1:0.94+0.06*v,anchor:.top)
            .offset(y:rise*(1-v))
    }
}
struct Reveal:ViewModifier {
    let open:Bool,reduced:Bool
    let delay:Double,rise:CGFloat
    var fadeOut:Double=0.285
    @LocalState private var appeared=false
    private var curve:Animation {
        if reduced {return .easeInOut(duration:0.11)}
        if open {return .timingCurve(0.20,0.65,0.32,1,duration:0.29).delay(delay)}
        return .timingCurve(0.36,0,0.46,1,duration:fadeOut)
    }
    func body(content:Content)->some View {
        let visible=appeared && open
        content.modifier(FadeLayer(visibility:visible ? 1:0,rise:reduced ? 0:rise))
            .animation(curve,value:visible)
            .allowsHitTesting(open).accessibilityHidden(!open)
            .onAppear {appeared=true}
    }
}

// Both endpoints use coordinates relative to the top centre of the physical notch.
// The horizontal arc takes the expanding sleeve around the corner of the camera.
struct Flight {
    var notch:CGFloat, top:CGFloat, zoom:CGFloat, phase:CGFloat
    var bend:CGFloat {4*phase*(1-phase)}
    var artSide:CGFloat {20+(74*zoom-20)*phase}
    var artX:CGFloat {-(notch/2+14.5)*(1-phase)-126*zoom*phase-7*bend}
    var artY:CGFloat {top/2+(top/2+41*zoom)*phase+9*bend}
    var meterX:CGFloat {(notch/2+13)*(1-phase)+148.5*zoom*phase+5*bend}
    var meterY:CGFloat {top/2+(top/2+62*zoom)*phase}
}
struct Travel:AnimatableModifier {
    let notch:CGFloat,top:CGFloat
    var phase:CGFloat,zoom:CGFloat
    let cover:Bool,reduced:Bool
    var animatableData:AnimatablePair<CGFloat,CGFloat> {
        get{.init(phase,zoom)}
        set{phase=newValue.first;zoom=newValue.second}
    }
    func body(content:Content)->some View {
        let f=Flight(notch:notch,top:top,zoom:zoom,phase:phase)
        let tilt=cover && !reduced ? Double(f.bend):0
        content
            .scaleEffect(cover ? f.artSide/74:1+(zoom-1)*phase)
            .rotationEffect(.degrees(-3.5*tilt))
            .offset(x:cover ? f.artX:f.meterX,y:cover ? f.artY:f.meterY)
    }
}
struct PlayingAccessories:View {
    @ObservedObject var island:Island
    let song:Song
    var body:some View {
        let show = !island.expanded || (island.section == .music && !song.title.isEmpty)
        let travel:CGFloat = island.expanded && island.section == .music ? 1:0
        let dx:CGFloat = island.reduced ? 0:CGFloat(song.direction)*13
        ZStack {
            ZStack {
                Artwork(song:song,size:74).id(song.revision)
                    .transition(.asymmetric(insertion:.opacity.combined(with:.offset(x:dx)),removal:.opacity.combined(with:.offset(x:-dx))))
            }
            .frame(width:74,height:74)
            .clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))
            .animation(.easeInOut(duration:island.reduced ? 0.1:Motion.trackDuration),value:song.revision)
            .modifier(Travel(notch:island.notch,top:island.top,phase:travel,zoom:island.zoom,cover:true,reduced:island.reduced))
            Meter(playing:song.playing,color:song.palette).frame(width:23,height:22)
                .modifier(Travel(notch:island.notch,top:island.top,phase:travel,zoom:island.zoom,cover:false,reduced:island.reduced))
        }.frame(width:0,height:0).opacity(show ? 1:0)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
