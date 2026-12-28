import SwiftUI
import AppKit

// A stable AppKit hit area owns each mouse sequence through mouse-up. The
// decorative SwiftUI bar can redraw at any rate without replacing the input.
struct ScrubSession {
    let revision:Int,duration:Double
    func position(x:CGFloat,width:CGFloat)->Double? {
        guard duration.isFinite,duration>0,width.isFinite,width>0,x.isFinite else{return nil}
        return min(1,max(0,Double(x/width)))*duration
    }
}
enum SeekPreferences {
    static let steps=[5,10,15,30]
    static func step(_ defaults:UserDefaults = .standard)->Double {
        let saved=defaults.integer(forKey:"seekKeyboardStep")
        return Double(steps.contains(saved) ? saved:5)
    }
}
final class ScrubSurface:NSView {
    var revision=0,duration=0.0,position=0.0
    var begin:()->Void={}
    var preview:(Double)->Void={_ in}
    var finish:(Double?,Int)->Void={_,_ in}
    var hover:(Bool)->Void={_ in}
    var focus:(Bool)->Void={_ in}
    var relative:(Double,Int)->Void={_,_ in}
    private var session:ScrubSession?
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override var needsPanelToBecomeKey:Bool {true}
    override func becomeFirstResponder()->Bool {focus(true);return true}
    override func resignFirstResponder()->Bool {focus(false);return true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func updateTrackingAreas(){
        super.updateTrackingAreas();trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited],owner:self,userInfo:nil))
    }
    override func mouseEntered(with event:NSEvent){hover(true)}
    override func mouseExited(with event:NSEvent){hover(false)}
    private func point(_ event:NSEvent,_ s:ScrubSession)->Double? {s.position(x:convert(event.locationInWindow,from:nil).x,width:bounds.width)}
    override func mouseDown(with event:NSEvent){
        let s=ScrubSession(revision:revision,duration:duration)
        guard let target=point(event,s) else{return}
        window?.makeFirstResponder(self);session=s;begin();preview(target)
    }
    override func mouseDragged(with event:NSEvent){
        guard let session,session.revision==revision,let target=point(event,session) else{return}
        preview(target)
    }
    override func mouseUp(with event:NSEvent){
        guard let session else{return};self.session=nil
        finish(session.revision==revision ? point(event,session):nil,session.revision)
    }
    override func keyDown(with event:NSEvent){
        guard duration>0,event.modifierFlags.intersection([.command,.control,.option]).isEmpty else{super.keyDown(with:event);return}
        let step=SeekPreferences.step()*(event.modifierFlags.contains(.shift) ? 3:1)
        switch event.keyCode {
        case 123:relative(-step,revision)
        case 124:relative(step,revision)
        case 115,119:
            begin();let target=event.keyCode==115 ? 0:duration;preview(target);finish(target,revision)
        default:super.keyDown(with:event)
        }
    }
    override func isAccessibilityElement()->Bool {true}
    override func accessibilityRole()->NSAccessibility.Role? {.slider}
    override func accessibilityLabel()->String? {L10n.t("Позиция воспроизведения")}
    override func accessibilityValue()->Any? {NSNumber(value:position)}
    override func accessibilityMinValue()->Any? {NSNumber(value:0)}
    override func accessibilityMaxValue()->Any? {NSNumber(value:max(0,duration))}
    override func accessibilityValueDescription()->String? {
        guard duration.isFinite,position.isFinite,duration>=0,position>=0 else{return "—"}
        let t=Int(position),d=Int(duration)
        return String(format:L10n.t("%d:%02d из %d:%02d"),t/60,t%60,d/60,d%60)
    }
    override func setAccessibilityValue(_ accessibilityValue:Any?) {
        guard let value=(accessibilityValue as? NSNumber)?.doubleValue ?? (accessibilityValue as? String).flatMap(Double.init),duration>0,value.isFinite else{return}
        begin();preview(min(duration,max(0,value)));finish(min(duration,max(0,value)),revision)
    }
    override func accessibilityPerformIncrement()->Bool {guard duration>0 else{return false};relative(SeekPreferences.step(),revision);return true}
    override func accessibilityPerformDecrement()->Bool {guard duration>0 else{return false};relative(-SeekPreferences.step(),revision);return true}
}
struct ScrubControl:NSViewRepresentable {
    let revision:Int,duration:Double,position:Double
    let begin:()->Void,preview:(Double)->Void,finish:(Double?,Int)->Void,hover:(Bool)->Void,focus:(Bool)->Void,relative:(Double,Int)->Void
    func makeNSView(context:Context)->ScrubSurface {ScrubSurface()}
    func updateNSView(_ v:ScrubSurface,context:Context){
        v.revision=revision;v.duration=duration;v.position=position
        v.begin=begin;v.preview=preview;v.finish=finish;v.hover=hover;v.focus=focus;v.relative=relative
    }
}
