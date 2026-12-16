import SwiftUI
import QuartzCore

// Core Animation composites the five bars without a SwiftUI refresh loop.
final class Bars:NSView {
    private var bars=[CALayer]()
    private var previous:Int = -1
    private var lastColor:Palette?
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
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
        lastColor=color
        previous=state
        CATransaction.begin();CATransaction.setDisableActions(true)
        for (i,bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.backgroundColor=color.ns.withAlphaComponent(playing ? 1:0.74).cgColor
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
