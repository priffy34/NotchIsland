import SwiftUI

enum IslandSize:Int,CaseIterable {
    case compact, regular, large, extraLarge
    var name:String {[L10n.t("Компактный"),L10n.t("Обычный"),L10n.t("Крупный"),L10n.t("Очень крупный")][rawValue]}
    var factor:CGFloat {[0.9,1,1.2,1.35][rawValue]}
    func width(for notch:CGFloat)->CGFloat {
        max(notch+163, (326*factor/2).rounded()*2+54)
    }
    static func saved(in defaults:UserDefaults = .standard)->Self {
        guard let n=defaults.object(forKey:"expandedSize") as? Int else{return .regular}
        return Self(rawValue:n) ?? .regular
    }
}
// These layers stay in the view tree even while their expensive contents
// are unmounted. SwiftUI retargets the current presentation value on reversal.
// Phase is shared with the shell, so no delayed onAppear animations can restart.
struct Reveal:AnimatableModifier {
    enum Layer:CaseIterable {
        case tint,header,page,footer,compact
        var start:CGFloat {
            switch self {
            case .tint:return 0
            case .header:return 0.39
            case .page:return 0.34
            case .footer:return 0.58
            case .compact:return 0.56
            }
        }
        var rise:CGFloat {
            switch self {
            case .tint:return 0
            case .header:return -6
            case .page:return -16
            case .footer:return -4
            case .compact:return 0
            }
        }
        func amount(_ phase:CGFloat)->CGFloat {
            let t=min(1,max(0,(phase-start)/(1-start)))
            return t*t*(3-2*t)
        }
    }
    var phase:CGFloat
    let layer:Layer,reduced:Bool
    var animatableData:CGFloat {get {phase} set {phase=newValue}}
    func body(content:Content)->some View {
        let v=reduced ? min(1,max(0,phase)):layer.amount(phase)
        content.opacity(v)
            .scaleEffect(reduced || layer.rise==0 ? 1:0.94+0.06*v,anchor:.top)
            .offset(y:reduced ? 0:layer.rise*(1-v))
    }
}

// Both endpoints use coordinates relative to the top centre of the physical notch.
// The horizontal arc takes the expanding sleeve around the corner of the camera.
struct Flight {
    var notch:CGFloat, top:CGFloat, zoom:CGFloat, phase:CGFloat
    // Distances are in screen points, outside the cover's scale transform.
    // With no visible wings, move both origins behind the camera so the
    // narrower retracting shell cannot cut through a partly visible cover.
    static let parkingInset:CGFloat=40
    static let liveInset:CGFloat=13
    var bend:CGFloat {4*phase*(1-phase)}
    var artSide:CGFloat {20+(74*zoom-20)*phase}
    var artX:CGFloat {-(notch/2+14.5)*(1-phase)-126*zoom*phase-7*bend}
    var artY:CGFloat {top/2+(top/2+41*zoom)*phase+9*bend}
    var meterX:CGFloat {(notch/2+13)*(1-phase)+148.5*zoom*phase+5*bend}
    var meterY:CGFloat {top/2+(top/2+62*zoom)*phase}
}
struct Travel:GeometryEffect {
    let notch:CGFloat,top:CGFloat
    var phase:CGFloat,zoom:CGFloat
    let cover:Bool,reduced:Bool
    var animatableData:AnimatablePair<CGFloat,CGFloat> {
        get{.init(phase,zoom)}
        set{phase=newValue.first;zoom=newValue.second}
    }
    func effectValue(size:CGSize)->ProjectionTransform {
        let f=Flight(notch:notch,top:top,zoom:zoom,phase:phase)
        let tilt=cover && !reduced ? -3.5*f.bend*CGFloat.pi/180:0
        let scale=cover ? f.artSide/74:1+(zoom-1)*phase
        let x=cover ? f.artX:f.meterX,y=cover ? f.artY:f.meterY
        let cx=size.width*0.5,cy=size.height*0.5
        let matrix=CGAffineTransform(translationX:cx+x,y:cy+y)
            .rotated(by:tilt).scaledBy(x:scale,y:scale).translatedBy(x:-cx,y:-cy)
        return ProjectionTransform(matrix)
    }
}
struct PlayingAccessories:View {
    @ObservedObject var island:Island
    let song:Song
    var body:some View {
        let show = island.expanded ? island.section == .music && !song.title.isEmpty : !island.parked && island.music.showsCompactPlayer && island.hud==nil
        let travel:CGFloat = island.expanded && island.section == .music ? 1:0
        let liveWing = !island.expanded && island.compactActivity?.isLive==true
        let inset = island.parked ? Flight.parkingInset:0
        ZStack {
            Sleeve(song:song,prior:island.music.prior)
                .shadow(color:.black.opacity(island.expanded ? 0.27:0),radius:5,y:2)
                .scaleEffect(island.parked ? 0:1)
                .modifier(Travel(notch:island.notch,top:island.top,phase:travel,zoom:island.zoom,cover:true,reduced:island.reduced))
                .offset(x:inset-(liveWing ? Flight.liveInset:0))
            let meter = !island.adjustingVolume && (island.expanded || island.compactActivity==nil)
            Meter(playing:song.playing && meter && show,color:island.options.palette(song.palette)).frame(width:23,height:22)
                // Keep the local fade inside Travel. Scaling the translated
                // layer also scaled its distance from the camera.
                .opacity(meter ? 1:0)
                .animation(island.reduced ? nil:.easeInOut(duration:0.13),value:meter)
                .scaleEffect(island.parked ? 0:1)
                .modifier(Travel(notch:island.notch,top:island.top,phase:travel,zoom:island.zoom,cover:false,reduced:island.reduced))
                .offset(x:-inset)
        }.frame(width:0,height:0).opacity(show ? 1:0)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum Opening {
    case hover,click,drag,shortcut
    var factor:Double {
        switch self {case .hover:return 1;case .click,.shortcut:return 0.81;case .drag:return 0.59}
    }
}
enum Preset:String,CaseIterable {
    case classic="Классика",dynamic="Динамика",smooth="Плавность"
    var timing:(Double,Double,Double) {
        switch self {case .classic:return (0.4,0.10,0.23);case .dynamic:return (0.29,0.16,0.16);case .smooth:return (0.52,0.04,0.29)}
    }
    func apply(_ original:Options)->Options {
        var o=original
        (o.duration,o.bounce,o.closeDelay)=timing;o.hoverDelay=0
        return o
    }
}

// A short-lived request to the built-in panel. The window never drives a
// display link in steady state. Track changes use the display's *target*
// time so a late callback cannot stretch the transition by a frame.
private final class FrameTarget:NSObject {
    weak var owner:MotionPacer?
    @objc func displayTick(_ sender:CADisplayLink){
        if let owner {owner.tick(sender)}else{sender.invalidate()}
    }
}
final class MotionPacer:NSObject,ObservableObject {
    private let receiver=FrameTarget()
    deinit {deadlineWork?.cancel();link?.invalidate()}
    @Published private(set) var beat=TrackBeat()
    private var link:CADisplayLink?
    private weak var screen:NSScreen?
    private var until=0.0
    private var deadlineWork:DispatchWorkItem?
    private var track:TrackRun?
    private var direction=1
    private var options=Options()
    private var reduced=false
    var active:Bool {link?.isPaused == false}
    func request(_ display:NSScreen?,duration:Double){
        guard let display,duration>0 else{return}
        prepare(display)
        let next=max(until,CACurrentMediaTime()+duration)
        if next != until || deadlineWork==nil {
            until=next;deadlineWork?.cancel()
            // An asleep / disconnected screen may stop delivering display
            // callbacks. A one-shot watchdog settles the clock in that case.
            let expected=next
            let work=DispatchWorkItem{[weak self] in
                guard let self,self.until==expected else{return}
                self.settle()
            }
            deadlineWork=work
            DispatchQueue.main.asyncAfter(deadline:.now()+max(0,next-CACurrentMediaTime())+0.07,execute:work)
        }
        if let link,link.isPaused {link.isPaused=false}
    }
    private var requestedHz:Float=0
    func prepare(_ display:NSScreen){
        let allowed = !ProcessInfo.processInfo.isLowPowerModeEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let rate=Float(min(allowed ? 120:60,max(1,display.maximumFramesPerSecond)))
        if screen === display && link != nil && requestedHz==rate {return}
        stop();screen=display;requestedHz=rate
        receiver.owner=self
        let driver=display.displayLink(target:receiver,selector:#selector(FrameTarget.displayTick(_:)))
        driver.isPaused=true
        if rate>60 {
            driver.preferredFrameRateRange=CAFrameRateRange(minimum:rate,maximum:rate,preferred:rate)
        }else{
            driver.preferredFrameRateRange=CAFrameRateRange(minimum:min(30,rate),maximum:rate,preferred:rate)
        }
        driver.add(to:.main,forMode:.common)
        link=driver
    }
    func begin(_ run:TrackRun,on display:NSScreen?,options:Options,direction:Int,reduced:Bool){
        guard display != nil else{return}
        request(display,duration:reduced ? 0.16:0.47)
        self.options=options;self.direction=direction;self.reduced=reduced
        track=run
        _=run.elapsed(at:CACurrentMediaTime())
        beat=TrackBeat.sample(elapsed:0,options:options,direction:direction,reduced:reduced)
    }
    fileprivate func tick(_ sender:CADisplayLink){
        let now=sender.targetTimestamp
        if let track {
            let frame=TrackBeat.sample(elapsed:track.elapsed(at:now),options:options,direction:direction,reduced:reduced)
            if frame != beat {beat=frame}
            if frame.arrival==1 && frame.blend==1 {self.track=nil}
        }
        if now>=until {settle()}
    }
    private func settle(){
        deadlineWork?.cancel();deadlineWork=nil
        link?.isPaused=true;track=nil;until=0
        if beat != TrackBeat() {beat=TrackBeat()}
    }
    func stop(){
        settle();link?.invalidate();link=nil
    }
}
