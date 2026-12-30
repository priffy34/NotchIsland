import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class FloatingPanel:NSPanel {
    override var canBecomeKey:Bool {true}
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
    override func mouseEntered(with event:NSEvent){owner?.evaluate()}
    override func mouseExited(with event:NSEvent){owner?.evaluate()}
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {
        guard let owner,owner.options[.shelf],!owner.exporting,sender.draggingPasteboard.availableType(from:[.fileURL]) != nil else {return []}
        let location=owner.panel.convertPoint(toScreen:sender.draggingLocation)
        guard owner.expanded ? owner.inside(location,margin:0) : owner.overCamera(location) else {return []}
        withAnimation(owner.feedback){owner.dragging=true};owner.open(.shelf,via:.drag)
        return draggingUpdated(sender)
    }
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        if let owner,owner.dragging {
            let p=convert(sender.draggingLocation,from:nil)
            let choice=p.y<owner.top && abs(p.x-bounds.midX)<=owner.fullWidth/2 ? DropChoice.shelf :
                DropChoice.locate(CGPoint(x:p.x-bounds.midX,y:p.y),top:owner.top,zoom:owner.zoom)
            if owner.destination != choice {owner.destination=choice}
            return choice == nil ? []:.copy
        }
        return draggingEntered(sender)
    }
    override func draggingExited(_ sender:NSDraggingInfo?){
        guard let owner,owner.dragging else{return}
        withAnimation(owner.feedback){owner.dragging=false}
        owner.autoClose()
    }
    override func prepareForDragOperation(_ sender:NSDraggingInfo)->Bool {
        guard owner?.dragging==true,draggingUpdated(sender) == .copy else{draggingExited(sender);return false}
        return true
    }
    override func draggingEnded(_ sender:NSDraggingInfo) {draggingExited(sender)}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        guard let owner,!owner.exporting else {return false}
        defer {withAnimation(owner.feedback){owner.dragging=false};owner.autoClose()}
        guard owner.dragging,owner.expanded,owner.section == .shelf,draggingUpdated(sender) == .copy,let choice=owner.destination,
              let urls=sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty else{return false}
        owner.fileAction(choice,urls)
        owner.open(.shelf,via:.drag);return true
    }
}
// Movement is handled by NSEvent monitors. A slower watchdog is sufficient
// far from the hotspot, but preserves the fast fallback if monitoring fails.
enum EdgePolling {
    static func interval(global:Bool,near:Bool,expanded:Bool)->TimeInterval {
        !global ? 0.12 : (near || expanded ? 0.45:1.75)
    }
}
final class Island:ObservableObject {
    @Published var options=Options.saved() {didSet {preferencesChanged(oldValue)}}
    @Published var activities=[Badge]()
    @Published var liveSnapshot=LiveActivities.Snapshot()
    @Published var selectedActivity:String?
    @Published var hud:Badge? {
        didSet {if (oldValue == nil) != (hud == nil) {services.syncAudioIfNeeded()}}
    }
    @Published var concealed=false
    @Published private(set) var displaySleeping=false
    var fadeHUD:DispatchWorkItem?,hoverWork:DispatchWorkItem?
    lazy var services=Services(self)
    let music=Music(), store=Storage()
    let pacer=MotionPacer()
    let shortcuts=Shortcuts()
    var viewer:Viewer?,focusSearch=false
    @Published var searchRequest=0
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
    @Published var queueOpen=false {
        didSet {
            guard oldValue != queueOpen else{return}
            if queueOpen {pending?.cancel();pending=nil}
            else {autoClose()}
        }
    }
    @Published var lyrics=false
    @Published var pinned=false
    @Published var dragging=false
    @Published var destination:DropChoice? = .shelf
    @Published var converting=false
    @Published var sortTarget:URL?
    @Published var sortAfter=false
    @Published var notice:String?
    @Published var notch:CGFloat=185
    @Published var top:CGFloat=32
    @Published var hover = !UserDefaults.standard.bool(forKey:"clickOnly")
    @Published var reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        didSet {if oldValue != reduced {services.syncAudioIfNeeded()}}
    }
    @Published var exporting=false
    var choosing=false,ignoreEnter=false
    private(set) var scrubbing=false
    func beginScrub(){
        scrubbing=true;pending?.cancel();pending=nil;routeMouse(pointer())
    }
    func finishScrub(_ position:Double?,revision:Int){
        guard scrubbing else{return}
        if expanded,section == .music,let position {music.seekAbsolute(position,revision:revision)}
        endScrub()
    }
    func endScrub(){
        scrubbing=false;routeMouse(pointer());autoClose()
    }
    var screen:NSScreen?
    var pending:DispatchWorkItem?,resize:DispatchWorkItem?,dismiss:DispatchWorkItem?
    private var edgeCheck:Timer?
    private var edgeInterval:TimeInterval=0
    private var monitorsInstalled=false
    private var globalMonitor:Any?,localMonitor:Any?,scrollMonitor:Any?
    private var swipeX:CGFloat=0,swipeY:CGFloat=0,lastScroll=0.0,fired=false
    var fullWidth:CGFloat {preferredSize.width(for:notch)}
    // A parked shell starts at the physical safe area. The drawing path
    // budgets the corner insets separately from the mouse target.
    var cameraHeight:CGFloat {screen?.safeAreaInsets.top ?? 0}
    var parked:Bool {
        !expanded && (concealed || (!music.showsCompactPlayer && hud==nil && compactActivity==nil))
    }
    var width:CGFloat {
        if expanded {return fullWidth}
        return compactWidth
    }
    var compactWidth:CGFloat {
        if parked {return notch}
        if hud != nil {return max(326,notch+110)}
        if compactActivity?.isLive==true {return notch+138}
        return notch+(compactActivity != nil && !music.showsCompactPlayer ? 110:77)
    }
    var bodyHeight:CGFloat {section == .music ? (lyrics ? 280:132) : 181}
    var unfoldedHeight:CGFloat {ceil(bodyHeight*zoom)+extra}
    var height:CGFloat {
        if expanded {return top+unfoldedHeight}
        if parked {return cameraHeight}
        return top+(hud == nil ? 1:(hud?.id=="level" ? 15:38))
    }
    @Published var adjustingVolume=false {
        didSet {if oldValue != adjustingVolume {services.syncAudioIfNeeded()}}
    }
    var opening=Opening.hover
    var motion:Animation {
        reduced ? .easeOut(duration:0.12) : .spring(duration:options.duration*opening.factor,bounce:opening == .drag ? 0:options.bounce,blendDuration:0.08)
    }
    var closingMotion:Animation {
        reduced ? .easeOut(duration:0.12) : .spring(duration:options.duration,bounce:min(0.035,options.bounce),blendDuration:0.08)
    }
    private let pointer:()->NSPoint
    var pressedButtons:()->Int = {NSEvent.pressedMouseButtons}
    init(pointer:@escaping ()->NSPoint = {NSEvent.mouseLocation}) {
        self.pointer=pointer
        music.onTransition={ [weak self] run,direction in
            guard let self,!self.displaySleeping,self.screen != nil,
                  self.expanded ? self.section == .music : (self.music.showsCompactPlayer && !self.concealed && self.hud==nil) else{return}
            self.pacer.begin(run,on:self.screen,options:self.options,direction:direction,reduced:self.reduced)
        }
    }
    func animateDisplay(_ seconds:Double){
        if !reduced && !displaySleeping {pacer.request(screen,duration:seconds)}
    }
    func setup(){
        panel.becomesKeyOnlyIfNeeded=true;panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.hidesOnDeactivate=false
        panel.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.mainMenuWindow))+3)
        panel.collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        panel.isReleasedWhenClosed=false;panel.acceptsMouseMovedEvents=true;panel.animationBehavior = .none
        surface.owner=self;surface.wantsLayer=true;surface.layer?.masksToBounds=true
        surface.registerForDraggedTypes([.fileURL])
        host=IslandHost(rootView:Root(island:self,music:music))
        host.sizingOptions=[];host.frame=NSRect(x:0,y:0,width:536,height:500)
        surface.addSubview(host);panel.contentView=surface
        music.unavailable={ [weak self] message in self?.toast(L10n.t(message)) }
        if !tabs.contains(section) {section=tabs.first ?? .music}
        display();installMonitors();shortcuts.install(self)
        if options[.clipboard] {store.monitor()}
        if options[.music] {music.start()}
        services.start()
    }
    func display(){
        guard !displaySleeping else{return}
        guard let builtIn=NSScreen.screens.first(where:{s in
            guard let id=s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {return false}
            return CGDisplayIsBuiltin(id.uint32Value) != 0
        }) else {if expanded {close()};shortcuts.enableEscape(false);pacer.stop();screen=nil;updateEdgeCheck(pointer());panel.orderOut(nil);services.syncAudioIfNeeded();return}
        if let n=builtIn.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,CGDisplayIsAsleep(n.uint32Value) != 0 {sleepDisplay();return}
        if screen !== builtIn {pacer.stop()}
        screen=builtIn
        pacer.prepare(builtIn)
        top=max(28,builtIn.safeAreaInsets.top)
        if let left=builtIn.auxiliaryTopLeftArea,let right=builtIn.auxiliaryTopRightArea {notch=right.minX-left.maxX}
        positionPanel()
        routeMouse(pointer())
        panel.orderFrontRegardless()
        updateEdgeCheck(pointer());services.syncAudioIfNeeded();services.fullscreenChanged()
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
    func nearDrop(_ p:NSPoint)->Bool {
        guard let screen else{return false}
        let f=screen.frame
        return abs(p.x-f.midX)<fullWidth/2 && p.y<=f.maxY && p.y>=f.maxY-top-66
    }
    func routeMouse(_ p:NSPoint) {
        shortcuts.enableEscape(expanded && !choosing && (scrubbing || inside(p,margin:0) || panel.isKeyWindow || opening == .shortcut && pinned))
        // Open the drag destination before Finder crosses the cutout.
        // Ordinary hover still uses only the physical camera bounds.
        let approaching = options[.shelf] && pressedButtons() & 1 != 0 && nearDrop(p)
        let active=dragging || exporting || scrubbing || approaching || (expanded ? inside(p,margin:0):overCamera(p))
        if panel.ignoresMouseEvents==active {panel.ignoresMouseEvents = !active}
    }
    func transition(closing:Bool=false,_ changes:()->Void) {
        resize?.cancel()
        animateDisplay(settle)
        let wasOpen=expanded
        let changingTab=expanded && !closing
        let curve=changingTab ? feedback:motion
        withAnimation(closing ? closingMotion:curve){
            if !wasOpen && !closing {contentMounted=true}
            changes()
        }
        routeMouse(pointer())
        let work=DispatchWorkItem{[weak self] in
            guard let self else{return}
            if !self.expanded {self.contentMounted=false;self.lyrics=false}
            self.autoClose()
        }
        resize=work;DispatchQueue.main.asyncAfter(deadline:.now()+(reduced ? 0.13:settle),execute:work)
        music.wanted=expanded && section == .music
        services.syncAudioIfNeeded()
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
        let events:NSEvent.EventTypeMask=[.mouseMoved,.leftMouseDragged,.leftMouseUp]
        globalMonitor=NSEvent.addGlobalMonitorForEvents(matching:events){[weak self] _ in self?.evaluate()}
        localMonitor=NSEvent.addLocalMonitorForEvents(matching:events){[weak self] event in
            self?.evaluate(at:event.window?.convertPoint(toScreen:event.locationInWindow))
            return event
        }
        scrollMonitor=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel){[weak self] event in
            guard let self else{return event}
            if event.window===self.panel && event.momentumPhase.isEmpty {
                self.evaluate(at:self.panel.convertPoint(toScreen:event.locationInWindow))
            }
            self.swipe(event);return event
        }
        monitorsInstalled=true
        updateEdgeCheck(pointer())
    }
    private func updateEdgeCheck(_ point:NSPoint) {
        guard monitorsInstalled,!displaySleeping,let screen else {
            edgeCheck?.invalidate();edgeCheck=nil;edgeInterval=0;return
        }
        let target=Self.trigger(screen.frame,notch,top).insetBy(dx:-55,dy:-45)
        let interval=EdgePolling.interval(global:globalMonitor != nil,near:target.contains(point),expanded:expanded)
        guard edgeCheck==nil || edgeInterval != interval else{return}
        edgeCheck?.invalidate();edgeInterval=interval
        let safety=Timer(timeInterval:interval,repeats:true){[weak self] _ in self?.evaluate()}
        safety.tolerance=interval>1 ? 0.3:0.04
        RunLoop.main.add(safety,forMode:.common);edgeCheck=safety
    }
    func sleepDisplay(){
        guard !displaySleeping else{return}
        displaySleeping=true
        edgeCheck?.invalidate();edgeCheck=nil;edgeInterval=0
        hoverWork?.cancel();hoverWork=nil;pending?.cancel();pending=nil
        resize?.cancel();resize=nil;dismiss?.cancel();dismiss=nil
        fadeHUD?.cancel();fadeHUD=nil
        PasteAction.cancel()
        expanded=false;contentMounted=false;lyrics=false;pinned=false;queueOpen=false
        scrubbing=false;focusSearch=false;adjustingVolume=false;notice=nil;hud=nil
        shortcuts.enableEscape(false);pacer.stop();music.wanted=false;music.suspendDisplay()
        panel.orderOut(nil)
        services.suspendVisualWork()
        store.displaySleeping(true)
    }
    func wakeDisplay(){
        let wasSleeping=displaySleeping
        displaySleeping=false
        display()
        guard !displaySleeping else{return}
        if wasSleeping {store.displaySleeping(false);music.resumeDisplay()}
        services.resumeVisualWork()
    }
    func swipe(_ e:NSEvent) {
        guard e.window===panel,expanded,!queueOpen,!choosing,!scrubbing,e.hasPreciseScrollingDeltas,e.momentumPhase.isEmpty else{return}
        let footer=hasFooter && e.locationInWindow.y <= 500-height+extra
        guard footer || (section == .music && !music.song.title.isEmpty) else{return}
        if e.phase.contains(.began) || e.timestamp-lastScroll>0.38 {swipeX=0;swipeY=0;fired=false}
        lastScroll=e.timestamp
        guard !fired else{return}
        swipeX+=e.scrollingDeltaX;swipeY+=abs(e.scrollingDeltaY)
        if swipeY>17 && swipeY>abs(swipeX) {fired=true;return}
        if abs(swipeX)>48 && abs(swipeX)>swipeY*1.6 {
            fired=true;if footer {if hud==nil {nextCard(swipeX<0 ? 1:-1)};return};music.send(swipeX<0 ? "4":"5")
        }
    }
    func evaluate(at point:NSPoint?=nil) {
        guard screen != nil,!displaySleeping else{return}
        let p=point ?? pointer()
        updateEdgeCheck(p)
        guard !choosing,!exporting else{return}
        let hot=overCamera(p)
        // Far-away pointer movement cannot affect a closed, click-through
        // island; leave menu registration and AppKit properties untouched.
        if !expanded,!hot,!nearDrop(p),panel.ignoresMouseEvents,hoverWork==nil,!ignoreEnter,!dragging,!scrubbing {return}
        routeMouse(p)
        if !hot {ignoreEnter=false}
        if !hot || !hover || pressedButtons() != 0 {
            hoverWork?.cancel();hoverWork=nil
        }
        if expanded {
            if inside(p) {pending?.cancel();pending=nil}
            else {autoClose()}
        } else if hot && hover && !ignoreEnter && self.pressedButtons()==0 {
            if options.hoverDelay<0.01 {open()}
            else if hoverWork==nil {
                let w=DispatchWorkItem{[weak self] in
                    guard let self else{return}
                    self.hoverWork=nil
                    if self.hover && !self.expanded && !self.ignoreEnter && !self.choosing && !self.exporting && self.overCamera(self.pointer()) && self.pressedButtons()==0 {self.open()}
                }
                hoverWork=w;DispatchQueue.main.asyncAfter(deadline:.now()+options.hoverDelay,execute:w)
            }
        }
    }
    func inside(_ p:NSPoint,margin:CGFloat=6)->Bool {
        guard let screen else{return false}
        let f=screen.frame
        return abs(p.x-f.midX) <= width/2+margin && p.y>=f.maxY-height-margin && p.y<=f.maxY+margin
    }
    func activateButton() {
        // Accessibility can press the button while the pointer is on a
        // different screen. Keep it open like a selection in the menu.
        guard !expanded else{return}
        if !overCamera(pointer()) {pinned=true}
        open(via:.click)
    }
    func open(_ target:Section?=nil,via source:Opening = .hover){
        guard !displaySleeping else{return}
        pending?.cancel();pending=nil
        if let target,!tabs.contains(target){return}
        hoverWork?.cancel();hoverWork=nil
        if expanded && (target==nil || target==section){
            if source == .shortcut {opening=source;routeMouse(pointer())}
            return
        }
        PasteAction.cancel()
        if !expanded {opening=source}
        if source == .shortcut && expanded {opening=source}
        if let target,target != section {scrubbing=false;queueOpen=false}
        if let target,target != .clipboard,panel.isKeyWindow {panel.resignKey()}
        transition {expanded=true;adjustingVolume=false;if let target {section=target}}
    }
    func close(manual:Bool=true){
        PasteAction.cancel()
        hoverWork?.cancel();hoverWork=nil
        pending?.cancel();pending=nil;guard expanded else{return}
        ignoreEnter=manual && overCamera(pointer())
        if panel.isKeyWindow {panel.resignKey()}
        focusSearch=false;scrubbing=false;dragging=false
        transition(closing:true) {expanded=false;adjustingVolume=false;pinned=false;notice=nil;queueOpen=false}
    }
    func autoClose(){
        guard expanded,!queueOpen,!pinned,!dragging,!exporting,!choosing,!scrubbing,pending==nil,!inside(pointer()) else{return}
        let job=DispatchWorkItem{[weak self] in
            guard let self else{return}
            self.pending=nil
            guard !self.pinned,!self.queueOpen,!self.dragging,!self.exporting,!self.choosing,!self.scrubbing,!self.inside(self.pointer()) else{return}
            self.close(manual:false)
        }
        // The grace period starts on exit. Waiting for the opening spring
        // to finish first makes a short hover linger longer than a long one.
        let delay=options.closeDelay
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
        picker.prompt=L10n.t("На полку");picker.title=L10n.t("Добавить на полку")
        if let f=screen?.visibleFrame {picker.setFrameOrigin(.init(x:f.midX-picker.frame.width/2,y:f.midY-picker.frame.height/2))}
        NSApp.activate(ignoringOtherApps:true)
        picker.begin{[weak self] result in
            guard let self else{return}
            if result == .OK { self.store.add(picker.urls) }
            self.choosing=false;self.autoClose()
        }
    }
}
