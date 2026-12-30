import SwiftUI
import Combine
import IOBluetooth
import CoreAudio
import IOKit.ps

final class Services:NSObject {
    unowned let owner:Island
    let keys=KeyControl(),code=CodeWatch(),queue=DispatchQueue(label:"island.sources",qos:.utility)
    private enum Job:Hashable {case live,fullscreen,code,power,keys,spectrum,orders,updates}
    private var deadlines=[Job:Double]()
    private var started=false,reading=false,readingOrders=false
    private var codeWatcher:SourceWatcher?,orderWatcher:SourceWatcher?
    private var orderRoot:URL?
    private var lastWatcherRetry=0.0
    private var eventWork=[Job:DispatchWorkItem]()
    private var workspaceObserver:NSObjectProtocol?
    private let liveQueue=DispatchQueue(label:"island.continuity",qos:.utility)
    private var readingLive=false,emptyScans=0
    var plugged:Bool?
    var tickTimer:Timer?,connection:IOBluetoothUserNotification?
    var musicWatch:AnyCancellable?
    var revision=0
    private var outputListener:AudioObjectPropertyListenerBlock?
    private var processListener:AudioObjectPropertyListenerBlock?
    private var restart:DispatchWorkItem?,podRefresh:DispatchWorkItem?
    private var routeSettles=0.0
    private var currentOutput:UInt32=0
    private var lastConnection=Date.distantPast
    private var lastPods=""

    init(_ island:Island){owner=island}
    private var powerSource:CFRunLoopSource?
    func powerChanged(){
            if owner.options[.power],let (ac,percent,w)=Hardware.battery() {
                if let prev=plugged,prev != ac,!owner.displaySleeping {
                    owner.flash(Badge(id:"power",icon:ac ? "battery.100percent.bolt":"battery.\(min(100,max(0,(percent+12)/25*25)))percent",title:ac ? "Питание подключено":"От аккумулятора",detail:"\(percent)%"+(ac && w>0 ? " · \(w) Вт":""),tint:ac ? .green:percent<=20 ? .red:.white,level:Double(percent)/100),seconds:3)
                }
                plugged=ac
            }
    }
    func start(){
        guard !started else{return};started=true
        workspaceObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in self?.fullscreenChanged()}
        if let source=IOPSNotificationCreateRunLoopSource({ ptr in
            if let ptr {Unmanaged<Services>.fromOpaque(ptr).takeUnretainedValue().powerChanged()}
        },Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue(){
            powerSource=source;CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
        }
        var addr=SoundDevice.address(kAudioHardwarePropertyDefaultOutputDevice)
        currentOutput=SoundDevice.device
        let observe:AudioObjectPropertyListenerBlock={ [weak self] _,_ in self?.routeChanged() }
        outputListener=observe
        AudioObjectAddPropertyListenerBlock(1,&addr,.main,observe)
        configure()
        musicWatch=owner.music.$frame.combineLatest(owner.music.$failed)
            .map{frame,failed in !failed && frame.song.playing && !frame.song.title.isEmpty}
            .removeDuplicates().receive(on:DispatchQueue.main)
            .sink{[weak self] _ in self?.syncAudio();self?.scheduleTick()}

    }
    func routeChanged() {
        let newOutput=SoundDevice.device
        guard newOutput != currentOutput else{return}
        currentOutput=newOutput
        if owner.hud?.id=="level" {owner.fadeHUD?.cancel();owner.hud=nil}
        // Never start a new process tap while macOS is moving the audio stream.
        Spectrum.shared.sync(false)
        routeSettles=ProcessInfo.processInfo.systemUptime+1.25
        restart?.cancel()
        let work=DispatchWorkItem{[weak self] in self?.syncAudio();self?.owner.music.recover()}
        restart=work;DispatchQueue.main.asyncAfter(deadline:.now()+1.3,execute:work)
    }
    private var visibilitySync:DispatchWorkItem?
    private var pendingAudioForce=false
    private var checkingWindow=false
    func syncAudioIfNeeded(force:Bool=false){
        guard started,owner.host != nil,owner.options[.spectrum] else{return}
        visibilitySync?.cancel();pendingAudioForce=pendingAudioForce || force
        let work=DispatchWorkItem{[weak self] in
            guard let self else{return}
            let force=self.pendingAudioForce;self.pendingAudioForce=false;self.visibilitySync=nil
            self.syncAudio(force:force);self.scheduleTick()
        }
        visibilitySync=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.16,execute:work)
    }
    private func watchAudioProcesses(_ value:Bool) {
        var addr=SoundDevice.address(kAudioHardwarePropertyProcessObjectList)
        if value,processListener==nil {
            let listener:AudioObjectPropertyListenerBlock={ [weak self] _,_ in self?.syncAudioIfNeeded(force:true) }
            if AudioObjectAddPropertyListenerBlock(1,&addr,.main,listener)==0 {processListener=listener}
        }else if !value,let listener=processListener {
            AudioObjectRemovePropertyListenerBlock(1,&addr,.main,listener);processListener=nil
        }
    }
    private var audioWanted:Bool {
        let o=owner.options
        return started && owner.screen != nil && !owner.displaySleeping && o[.music] && o[.spectrum] && owner.music.showsCompactPlayer && (owner.expanded ? owner.section == .music && !owner.adjustingVolume:owner.compactActivity==nil && owner.hud==nil) && !owner.reduced && !(owner.concealed && !owner.expanded)
    }
    func syncAudio(force:Bool=false){
        let o=owner.options
        guard audioWanted,ProcessInfo.processInfo.systemUptime>=routeSettles else{watchAudioProcesses(false);Spectrum.shared.sync(false);return}
        watchAudioProcesses(true)
        Spectrum.shared.sync(true,device:currentOutput,quietBluetooth:o[.quietBluetooth],force:force)
    }
    func configure(){
        revision+=1
        emptyScans=0
        let o=owner.options
        keys.configure(owner)
        if !o[.airpods] {
            connection?.unregister();connection=nil;podRefresh?.cancel()
            if owner.hud?.id=="buds" {owner.fadeHUD?.cancel();owner.hud=nil}
        }
        if o[.airpods] && connection==nil {
            connection=IOBluetoothDevice.register(forConnectNotifications:self,selector:#selector(connected(_:device:)))
        }
        if !o[.codex] {owner.replace("code",[])}
        owner.replace("order.",[])
        if !o[.phone] {
            owner.liveSnapshot=LiveActivities.Snapshot();owner.replace("live.",[])
        }else{owner.replace("live.",LiveActivities.cards(owner.liveSnapshot.rows,options:o))}
        if !o[.fullscreen]{owner.concealed=false}
        if !o[.power] {plugged=nil}else{powerChanged()}
        syncAudio()
        configureWatchers()
        deadlines.removeAll()
        tick()
    }
    @objc func connected(_ note:IOBluetoothUserNotification,device:IOBluetoothDevice){
        guard owner.options[.airpods],(device.name ?? "").lowercased().contains("airpods") else{return}
        let identity=device.addressString ?? device.name ?? ""
        guard identity != lastPods || Date().timeIntervalSince(lastConnection)>6 else{return}
        lastPods=identity;lastConnection=Date()
        podRefresh?.cancel()
        let refresh=DispatchWorkItem{[weak self] in
            guard let self,device.isConnected(),self.owner.options[.airpods] else{return}
            self.owner.flash(Badge(id:"buds",icon:"airpodspro",title:"AirPods",detail:"Подключены",tint:.mint),seconds:3)
            let name=device.name
            DispatchQueue.global(qos:.utility).async{ [weak self] in
                let p=Process(),pipe=Pipe()
                p.executableURL=URL(fileURLWithPath:"/usr/sbin/system_profiler")
                p.arguments=["SPBluetoothDataType","-json"];p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
                guard (try? p.run()) != nil else{return}
                let info=Hardware.pods(pipe.fileHandleForReading.readDataToEndOfFile(),name:name)
                DispatchQueue.main.async {
                    guard let self,self.owner.options[.airpods],self.lastPods==identity,device.isConnected(),
                          (self.owner.hud?.id=="buds" || (self.owner.hud==nil && Date().timeIntervalSince(self.lastConnection)<10)),!info.isEmpty else{return}
                    self.owner.flash(Badge(id:"buds",icon:"airpodspro",title:"AirPods",detail:info,tint:.green),seconds:3)
                }
            }
        }
        podRefresh=refresh
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:refresh)
    }
    private var ordersEnabled:Bool {
        let o=owner.options
        return o.folder != nil && (o[.taxi] || o[.lavka] || o[.samokat])
    }
    private func configureWatchers(){
        guard !owner.displaySleeping else{return}
        let o=owner.options
        if !o[.codex] {
            codeWatcher?.stop();codeWatcher=nil;eventWork.removeValue(forKey:.code)?.cancel()
        }else if codeWatcher==nil {
            codeWatcher=SourceWatcher(root:code.base,queue:queue){[weak self] paths,rescan in
                guard let self else{return}
                self.code.noteChanges(paths,rescan:rescan)
                if rescan || paths.contains(where:{$0.hasSuffix(".jsonl")}) {
                    DispatchQueue.main.async{[weak self] in self?.sourceChanged(.code)}
                }
            }
        }
        let target=ordersEnabled ? o.folder:nil
        if target != orderRoot || (target != nil && orderWatcher==nil) {
            orderWatcher?.stop();orderWatcher=nil;orderRoot=target
            eventWork.removeValue(forKey:.orders)?.cancel()
            if let target {
                orderWatcher=SourceWatcher(root:target,queue:queue){[weak self] paths,rescan in
                    if rescan || paths.contains(where:{["taxi.txt","lavka.txt","samokat.txt","food.txt"].contains(URL(fileURLWithPath:$0).lastPathComponent)}) {
                        DispatchQueue.main.async{[weak self] in self?.sourceChanged(.orders)}
                    }
                }
            }
        }
    }
    private func sourceChanged(_ job:Job){
        guard started,!owner.displaySleeping,
              job != .code || owner.options[.codex],
              job != .orders || ordersEnabled else{return}
        // FSEvents already coalesces bursts. Cap UI refresh to one pending
        // request rather than enqueueing a scan for every append.
        if eventWork[job] != nil {return}
        let work=DispatchWorkItem{[weak self] in
            guard let self else{return}
            self.eventWork[job]=nil;self.deadlines[job]=0;self.tick()
        }
        eventWork[job]=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.12,execute:work)
    }
    func fullscreenChanged(){
        guard started,!owner.displaySleeping,owner.options[.fullscreen] else{return}
        sourceChanged(.fullscreen)
    }
    func suspendVisualWork(){
        tickTimer?.invalidate();tickTimer=nil
        for work in eventWork.values {work.cancel()};eventWork.removeAll()
        visibilitySync?.cancel();visibilitySync=nil;pendingAudioForce=false
        codeWatcher?.stop();codeWatcher=nil;orderWatcher?.stop();orderWatcher=nil;orderRoot=nil
        syncAudio()
    }
    func resumeVisualWork(){
        guard started else{return}
        configureWatchers()
        queue.async{[weak self] in self?.code.noteChanges([],rescan:true)}
        deadlines.removeAll();tick();syncAudio()
    }
    private func enabledJobs()->[Job:TimeInterval] {
        let o=owner.options
        var jobs=[Job:TimeInterval]()
        if o[.phone] && !readingLive {jobs[.live]=owner.liveSnapshot.visibleCount>0 ? 1:3}
        if o[.fullscreen] && !checkingWindow && owner.screen != nil {jobs[.fullscreen]=5}
        if o[.power] && powerSource==nil {jobs[.power]=5}
        if o[.codex] && !reading {
            let active=owner.activities.contains{$0.id=="code"}
            jobs[.code]=codeWatcher==nil ? 1:(active ? 3:10)
        }
        if o[.keys] && (o[.volume] || o[.brightness]) && !keys.active {jobs[.keys]=5}
        if audioWanted {jobs[.spectrum]=processListener != nil && Spectrum.shared.status=="Анализ звука Яндекс Музыки" ? 15:5}
        if ordersEnabled && !readingOrders {jobs[.orders]=orderWatcher==nil ? 5:10}
        if o[.updates] {jobs[.updates]=3600}
        return jobs
    }
    private func scheduleTick(){
        tickTimer?.invalidate();tickTimer=nil
        guard started,!owner.displaySleeping else{return}
        let now=ProcessInfo.processInfo.systemUptime
        let jobs=enabledJobs()
        guard let next=jobs.keys.map({deadlines[$0] ?? now}).min() else{return}
        let delay=max(0.18,next-now)
        let timer=Timer(timeInterval:delay,repeats:false){[weak self] _ in self?.tick()}
        timer.tolerance=min(0.5,max(0.045,delay*0.16))
        RunLoop.main.add(timer,forMode:.common);tickTimer=timer
    }
    func tick(){
        guard started,!owner.displaySleeping else{return}
        let o=owner.options,rev=revision,now=ProcessInfo.processInfo.systemUptime
        let jobs=enabledJobs()
        func ready(_ job:Job)->Bool {
            guard let interval=jobs[job],now >= deadlines[job,default:0] else{return false}
            deadlines[job]=now+interval;return true
        }
        defer{scheduleTick()}
        if ready(.live) {
            readingLive=true
            liveQueue.async{[weak self] in
                let snap=LiveActivities.scan()
                DispatchQueue.main.async{
                    guard let self else{return}
                    self.readingLive=false;defer{self.scheduleTick()}
                    guard rev==self.revision,self.owner.options[.phone],!self.owner.displaySleeping else{return}
                    if snap.visibleCount==0 && snap.connected && !snap.denied && self.owner.liveSnapshot.visibleCount>0 {
                        self.emptyScans+=1
                        if self.emptyScans<2 {return}
                    }
                    self.emptyScans=0
                    guard snap != self.owner.liveSnapshot else{return}
                    let appeared=snap.visibleCount>0 && self.owner.liveSnapshot.visibleCount==0
                    self.owner.liveSnapshot=snap
                    self.owner.replace("live.",LiveActivities.cards(snap.rows,options:o))
                    if appeared {self.deadlines[.live]=0}
                }
            }
        }
        if ready(.fullscreen),let s=owner.screen,
           let id=s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            checkingWindow=true
            let displayID=id.uint32Value
            queue.async{[weak self] in
                let hide=Hardware.fullscreen(displayID)
                DispatchQueue.main.async{
                    guard let self else{return}
                    self.checkingWindow=false;defer{self.scheduleTick()}
                    guard rev==self.revision,self.owner.screen===s,!self.owner.displaySleeping,self.owner.concealed != hide else{return}
                    withAnimation(.easeInOut(duration:0.22)){self.owner.concealed=hide}
                    self.syncAudioIfNeeded()
                }
            }
        }
        if ready(.power) {powerChanged()}
        if ready(.code) {
            if codeWatcher==nil,now-lastWatcherRetry>30 {lastWatcherRetry=now;configureWatchers()}
            reading=true
            let watching=codeWatcher != nil
            queue.async{[weak self] in
                guard let self else{return}
                let rows=self.code.read(eventWatching:watching)
                DispatchQueue.main.async{
                    self.reading=false;defer{self.scheduleTick()}
                    guard rev==self.revision,self.owner.options[.codex],!self.owner.displaySleeping else{return}
                    let hadCard=self.owner.activities.contains{$0.id=="code"}
                    self.owner.replace("code",rows)
                    if !hadCard && !rows.isEmpty {self.deadlines[.code]=0}
                }
            }
        }
        if ready(.keys),AXIsProcessTrusted() {keys.configure(owner)}
        if ready(.spectrum) {syncAudio(force:true)}
        if ready(.orders) {
            readingOrders=true;queue.async{[weak self] in
                let rows=Orders.scan(o)
                DispatchQueue.main.async{
                    guard let self else{return}
                    self.readingOrders=false;defer{self.scheduleTick()}
                    if rev==self.revision,self.ordersEnabled,!self.owner.displaySleeping{self.owner.replace("order.",rows)}
                }
            }
        }
        if ready(.updates) {Updates.shared.daily()}
    }
    func stop(){
        started=false
        suspendVisualWork()
        codeWatcher?.stop();codeWatcher=nil;orderWatcher?.stop();orderWatcher=nil
        connection?.unregister();connection=nil
        podRefresh?.cancel();restart?.cancel();musicWatch?.cancel();musicWatch=nil
        if let workspaceObserver{NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver);self.workspaceObserver=nil}
        if let powerSource{CFRunLoopRemoveSource(CFRunLoopGetMain(),powerSource,.commonModes);self.powerSource=nil}
        if let outputListener {
            var addr=SoundDevice.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(1,&addr,.main,outputListener);self.outputListener=nil
        }
    }
}
