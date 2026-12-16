import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class FloatingPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
}
final class IslandHost:NSHostingView<Root> {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
}
final class Surface:NSView {
    weak var owner:Island?
    override var isFlipped:Bool {true}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect,.enabledDuringMouseDrag],owner:self,userInfo:nil))
    }
    override func mouseEntered(with event:NSEvent){owner?.enter()}
    override func mouseExited(with event:NSEvent){owner?.leave()}
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {
        guard let owner,!owner.exporting,sender.draggingPasteboard.availableType(from:[.fileURL]) != nil else {return []}
        guard owner.expanded || owner.overCamera(owner.panel.convertPoint(toScreen:sender.draggingLocation)) else {return []}
        owner.dragging=true;owner.open(.shelf);return .copy
    }
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        if owner?.dragging == true {return .copy}
        return draggingEntered(sender)
    }
    override func draggingExited(_ sender:NSDraggingInfo?){owner?.dragging=false;owner?.autoClose()}
    override func prepareForDragOperation(_ sender:NSDraggingInfo)->Bool {owner?.dragging == true && sender.draggingPasteboard.availableType(from:[.fileURL]) != nil}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        guard let owner,!owner.exporting else {return false}
        defer {owner.dragging=false;owner.autoClose()}
        guard owner.store.receive(sender.draggingPasteboard) else {return false}
        owner.open(.shelf);return true
    }
}
final class Island:ObservableObject {
    let music=Music(), store=Storage()
    let panel=FloatingPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let surface=Surface()
    var host:NSHostingView<Root>!
    @Published var expanded=false
    @Published private(set) var contentMounted=false
    @Published private(set) var preferredSize=IslandSize.saved()
    var zoom:CGFloat {preferredSize.factor}
    func chooseSize(_ size:IslandSize) {
        guard preferredSize != size else{return}
        UserDefaults.standard.set(size.rawValue,forKey:"expandedSize")
        if expanded {transition{preferredSize=size}}
        else {preferredSize=size}
    }
    @Published var section=Section.music
    @Published var lyrics=false
    @Published var pinned=false
    @Published var dragging=false
    @Published var notice:String?
    @Published var notch:CGFloat=185
    @Published var top:CGFloat=32
    @Published var hover = !UserDefaults.standard.bool(forKey:"clickOnly")
    @Published var reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var exporting=false,choosing=false,ignoreEnter=false
    var screen:NSScreen?
    var pending:DispatchWorkItem?,resize:DispatchWorkItem?,dismiss:DispatchWorkItem?
    private var edgeCheck:Timer?
    private var globalMonitor:Any?,localMonitor:Any?,scrollMonitor:Any?
    private var swipeX:CGFloat=0,swipeY:CGFloat=0,lastScroll=0.0,fired=false
    var fullWidth:CGFloat {preferredSize.width(for:notch)}
    var width:CGFloat {expanded ? fullWidth : notch+77}
    var bodyHeight:CGFloat {section == .music ? (lyrics ? 280:132) : 181}
    var height:CGFloat {expanded ? top + ceil(bodyHeight*zoom) : top+1}
    var motion:Animation {
        reduced ? .easeOut(duration:0.12) : .timingCurve(0.22,0.72,0.22,1,duration:Motion.duration)
    }
    private var closingMotion:Animation {
        reduced ? .easeOut(duration:0.12) : .timingCurve(0.64,0,0.34,1,duration:Motion.duration)
    }
    private var openTime=0.0
    func setup(){
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.hidesOnDeactivate=false
        panel.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.mainMenuWindow))+3)
        panel.collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        panel.isReleasedWhenClosed=false;panel.acceptsMouseMovedEvents=true;panel.animationBehavior = .none
        surface.owner=self;surface.wantsLayer=true;surface.layer?.masksToBounds=true
        surface.registerForDraggedTypes([.fileURL])
        host=IslandHost(rootView:Root(island:self,music:music))
        host.sizingOptions=[];host.frame=NSRect(x:0,y:0,width:536,height:500)
        surface.addSubview(host);panel.contentView=surface
        music.unavailable={ [weak self] in
            self?.toast("Включите песню в Яндекс Музыке")
            launchMusic()
        }
        display();installMonitors();store.monitor();music.start()
    }
    func display(){
        guard let builtIn=NSScreen.screens.first(where:{s in
            guard let id=s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {return false}
            return CGDisplayIsBuiltin(id.uint32Value) != 0
        }) else {screen=nil;panel.orderOut(nil);return}
        screen=builtIn
        top=max(28,builtIn.safeAreaInsets.top)
        if let left=builtIn.auxiliaryTopLeftArea,let right=builtIn.auxiliaryTopRightArea {notch=right.minX-left.maxX}
        positionPanel()
        routeMouse(NSEvent.mouseLocation)
        panel.orderFrontRegardless()
        DispatchQueue.main.async{[weak self] in self?.evaluate()}
    }
    // Keep the host and the backing window at the same origin throughout a
    // transition. Only SwiftUI draws the changing silhouette. Transparent areas
    // pass through to the underlying app, including while dragging files.
    func positionPanel() {
        guard let screen else{return}
        let f=screen.frame
        let box=NSRect(x:f.midX-268,y:f.maxY-500,width:536,height:500)
        if panel.frame != box {panel.setFrame(box,display:false)}
        host.frame=NSRect(x:0,y:0,width:536,height:500)
    }
    func routeMouse(_ p:NSPoint) {
        let active=dragging || exporting || (expanded ? inside(p,margin:0):overCamera(p))
        if panel.ignoresMouseEvents==active {panel.ignoresMouseEvents = !active}
    }
    func transition(closing:Bool=false,_ changes:()->Void) {
        resize?.cancel()
        let wasOpen=expanded
        withAnimation(closing ? closingMotion:motion){changes()}
        if expanded && !wasOpen {
            openTime=ProcessInfo.processInfo.systemUptime
            contentMounted=true
        }
        routeMouse(NSEvent.mouseLocation)
        let work=DispatchWorkItem{[weak self] in
            guard let self else{return}
            if !self.expanded {self.contentMounted=false;self.lyrics=false}
            self.autoClose()
        }
        resize=work;DispatchQueue.main.asyncAfter(deadline:.now()+(reduced ? 0.13:Motion.settleTime),execute:work)
        music.wanted=expanded && section == .music
        if expanded && section == .music {music.send("refresh")}
    }
    // Screen coordinates are independent of the animated panel's current frame.
    // The wings are decorative. Keep the top pixel addressable even at maxY.
    static func trigger(_ screen:NSRect,_ notch:CGFloat,_ top:CGFloat)->NSRect {
        NSRect(x:screen.midX-notch/2,y:screen.maxY-top,width:notch,height:top)
    }
    func overCamera(_ point:NSPoint)->Bool {
        guard let screen else{return false}
        let cutout=Self.trigger(screen.frame,notch,top)
        return point.x >= cutout.minX && point.x < cutout.maxX && point.y >= cutout.minY && point.y <= cutout.maxY
    }
    func installMonitors() {
        let events:NSEvent.EventTypeMask=[.mouseMoved,.leftMouseDragged,.leftMouseUp,.scrollWheel]
        globalMonitor=NSEvent.addGlobalMonitorForEvents(matching:events){[weak self] _ in self?.evaluate()}
        localMonitor=NSEvent.addLocalMonitorForEvents(matching:events){[weak self] event in
            if event.type != .scrollWheel {self?.evaluate(at:event.window?.convertPoint(toScreen:event.locationInWindow))}
            return event
        }
        scrollMonitor=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel){[weak self] event in
            guard let self else{return event}
            if event.window===self.panel && event.momentumPhase.isEmpty {
                self.evaluate(at:self.panel.convertPoint(toScreen:event.locationInWindow))
            }
            self.swipe(event);return event
        }
        // Some menu-bar and Space transitions suppress enter/exit entirely.
        // No published properties change on idle ticks, and no display link runs.
        let safety=Timer(timeInterval:0.18,repeats:true){[weak self] _ in
            guard let self,self.screen != nil else{return}
            self.evaluate()
        }
        safety.tolerance=0.04
        RunLoop.main.add(safety,forMode:.common);edgeCheck=safety
    }
    func swipe(_ e:NSEvent) {
        guard e.window===panel,expanded,section == .music,!choosing,e.hasPreciseScrollingDeltas,
              e.momentumPhase.isEmpty,!music.song.title.isEmpty else{return}
        if e.phase.contains(.began) || e.timestamp-lastScroll>0.38 {swipeX=0;swipeY=0;fired=false}
        lastScroll=e.timestamp
        guard !fired else{return}
        swipeX+=e.scrollingDeltaX;swipeY+=abs(e.scrollingDeltaY)
        if swipeY>17 && swipeY>abs(swipeX) {fired=true;return}
        if abs(swipeX)>48 && abs(swipeX)>swipeY*1.6 {
            fired=true;music.send(swipeX<0 ? "4":"5")
        }
    }
    func evaluate(at point:NSPoint?=nil) {
        guard screen != nil,!choosing,!exporting else{return}
        let p=point ?? NSEvent.mouseLocation
        routeMouse(p)
        let hot=overCamera(p)
        if !hot {ignoreEnter=false}
        if expanded {
            if inside(p) {pending?.cancel();pending=nil}
            else {autoClose()}
        } else if hot && hover && !ignoreEnter && NSEvent.pressedMouseButtons==0 {
            open()
        }
    }
    func inside(_ p:NSPoint,margin:CGFloat=6)->Bool {
        guard let screen else{return false}
        let f=screen.frame
        return abs(p.x-f.midX) <= width/2+margin && p.y>=f.maxY-height-margin && p.y<=f.maxY+margin
    }
    func open(_ target:Section?=nil){
        pending?.cancel();pending=nil
        if expanded && (target==nil || target==section){return}
        transition {expanded=true;if let target {section=target}}
    }
    func close(manual:Bool=true){
        pending?.cancel();pending=nil;guard expanded else{return}
        ignoreEnter=manual && overCamera(NSEvent.mouseLocation)
        transition(closing:true) {expanded=false;pinned=false;notice=nil}
    }
    func enter(){evaluate()}
    func leave(){evaluate()}
    func autoClose(){
        guard expanded,!pinned,!dragging,!exporting,!choosing,pending==nil,!inside(NSEvent.mouseLocation) else{return}
        let job=DispatchWorkItem{[weak self] in
            guard let self else{return}
            self.pending=nil
            guard !self.pinned,!self.dragging,!self.exporting,!self.choosing,!self.inside(NSEvent.mouseLocation) else{return}
            self.close(manual:false)
        }
        let elapsed=ProcessInfo.processInfo.systemUptime-openTime
        let delay=max(0.23,(reduced ? 0.16:Motion.settleTime)-elapsed)
        pending=job;DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:job)
    }
    func toast(_ message:String){
        dismiss?.cancel();withAnimation{notice=message}
        let work=DispatchWorkItem{[weak self] in withAnimation{self?.notice=nil}}
        dismiss=work;DispatchQueue.main.asyncAfter(deadline:.now()+2,execute:work)
    }
    func choose(){
        choosing=true
        let picker=NSOpenPanel();picker.allowsMultipleSelection=true;picker.canChooseDirectories=true
        picker.prompt="На полку";picker.title="Добавить на полку"
        if let f=screen?.visibleFrame {picker.setFrameOrigin(.init(x:f.midX-picker.frame.width/2,y:f.midY-picker.frame.height/2))}
        NSApp.activate(ignoringOtherApps:true)
        picker.begin{[weak self] result in
            guard let self else{return}
            if result == .OK { self.store.add(picker.urls) }
            self.choosing=false;self.autoClose()
        }
    }
}
