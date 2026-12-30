import SwiftUI
import QuartzCore
import Combine

// Core Animation composites the five bars without a SwiftUI refresh loop.
final class Bars:NSView {
    private var subscription:AnyCancellable?
    private var live=false
    private var lastLevels:[Float]?
    private var bars=[CALayer]()
    private var previous:Int = -1
    private var lastColor:Palette?
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        subscription=Spectrum.shared.values.sink{[weak self] levels in
            guard let self else{return}
            guard let levels else{
                if self.live,let c=self.lastColor {
                    self.live=false
                    let playing=self.previous==2
                    self.previous = -1;self.update(playing,false,c)
                }
                return
            }
            guard self.previous==2,levels.count==self.bars.count else{return}
            let past=self.lastLevels
            if self.live,let past,zip(past,levels).allSatisfy({abs($0.0-$0.1)<0.02}) {return}
            CATransaction.begin();CATransaction.setAnimationDuration(0.065)
            var painted=past ?? levels
            for (i,b) in self.bars.enumerated(){
                if !self.live {b.removeAllAnimations()}
                if !self.live || past==nil || abs(painted[i]-levels[i])>=0.02 {
                    b.transform=CATransform3DMakeScale(1,CGFloat(levels[i]),1);painted[i]=levels[i]
                }
            }
            self.live=true;self.lastLevels=painted;CATransaction.commit()
        }
        for i in 0..<5 {
            let bar=CALayer()
            bar.bounds=CGRect(x:0,y:0,width:2.5,height:18)
            bar.position=CGPoint(x:2.5+Double(i)*4.5,y:11)
            bar.cornerRadius=1.25
            layer?.addSublayer(bar);bars.append(bar)
        }
    }
    required init?(coder:NSCoder){fatalError()}
    func update(_ playing:Bool,_ reduced:Bool,_ color:Palette) {
        let state=playing ? (reduced ? 1:2):0
        guard previous != state || color != lastColor else {return}
        live=false;lastLevels=nil;lastColor=color
        previous=state
        CATransaction.begin();CATransaction.setDisableActions(true)
        let fill=color.ns.withAlphaComponent(playing ? 1:0.74).cgColor
        for (i,bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.backgroundColor=fill
            bar.transform=CATransform3DMakeScale(1,[0.3,0.6,0.88,0.53,0.3][i],1)
            if state==2 {
                let a=CAKeyframeAnimation(keyPath:"transform.scale.y")
                a.values=[0.35,0.92,0.46,0.74,0.22,0.82,0.35]
                a.duration=[1.11,0.94,1.27,0.86,1.17][i]
                a.timeOffset=Double(i)*0.27;a.repeatCount = .infinity
                a.calculationMode = .cubic
                bar.add(a,forKey:"pulse")
            }
        }
        CATransaction.commit()
    }
}
struct Meter:NSViewRepresentable {
    let playing:Bool
    let color:Palette
    @Environment(\.accessibilityReduceMotion) var reduced
    func makeNSView(context:Context)->Bars { Bars(frame:NSRect(x:0,y:0,width:23,height:22)) }
    func updateNSView(_ v:Bars,context:Context){v.update(playing,reduced,color)}
}
