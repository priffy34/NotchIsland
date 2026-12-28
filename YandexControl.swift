import AppKit
import ApplicationServices

// The OS media keys follow the active application. If that application is
// not Yandex, address only the three adjacent buttons in Yandex's player.
final class YandexControl {
    enum Result { case sent, permission, closed, missing }
    enum Action:Int {
        case toggle=2,next=4,previous=5
        static func index(_ labels:[String],for action:Self)->Int? {
            guard labels.count>=3 else{return nil}
            for mid in 1..<(labels.count-1) {
                guard ["предыдущая песня","предыдущий трек","previous track","previous song","previous"].contains(labels[mid-1]),
                      ["воспроизведение","воспроизвести","пауза","play","pause","resume"].contains(labels[mid]),
                      ["следующая песня","следующий трек","next song","next track","next"].contains(labels[mid+1]) else{continue}
                return mid+(action == .next ? 1:action == .previous ? -1:0)
            }
            return nil
        }
    }
    private let queue=DispatchQueue(label:"island.yandex.transport",qos:.userInitiated)
    private var pid:pid_t=0
    private var cached:[AXUIElement]=[]
    private var group:AXUIElement?
    private var status="Поиск плеера"
    func reset(){queue.async{self.cached=[];self.group=nil;self.pid=0}}
    func send(_ action:Action,completion:@escaping(Result)->Void){
        let enqueued=ProcessInfo.processInfo.systemUptime
        queue.async{ [self] in
            guard ProcessInfo.processInfo.systemUptime-enqueued<1.6 else{return}
            let status=press(action)
            DispatchQueue.main.async{completion(status)}
        }
    }
    private func value(_ el:AXUIElement,_ attr:String)->CFTypeRef? {
        var obj:CFTypeRef?
        return AXUIElementCopyAttributeValue(el,attr as CFString,&obj) == .success ? obj:nil
    }
    private func children(_ el:AXUIElement)->[AXUIElement] {
        value(el,kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    private func label(_ el:AXUIElement)->String {
        for key in [kAXDescriptionAttribute,kAXTitleAttribute] {
            if let text=value(el,key) as? String,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {return LiveActivities.clean(text)}
        }
        return ""
    }
    private func name(_ el:AXUIElement)->String {label(el).lowercased()}
    private func press(_ action:Action,probe:Bool=false)->Result {
        guard let app=NSRunningApplication.runningApplications(withBundleIdentifier:yandexID).first(where:{!$0.isTerminated}) else{return .closed}
        guard AXIsProcessTrusted() else{return .permission}
        if pid != app.processIdentifier {cached=[];group=nil;pid=app.processIdentifier}
        func match(_ buttons:[AXUIElement])->AXUIElement? {
            guard buttons.count>=3,let pos=Action.index(buttons.map(name),for:action) else{return nil}
            return buttons[pos]
        }
        var control=match(cached)
        if control==nil {
            let root=AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root,0.12)
            // Electron populates its accessibility tree lazily.
            AXUIElementSetAttributeValue(root,"AXManualAccessibility" as CFString,kCFBooleanTrue)
            let limit=ProcessInfo.processInfo.systemUptime+1.5
            let windows=value(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
            var next=windows.isEmpty ? children(root):windows
            var scanned=0
            let ignore:Set<String>=["AXMenuBar","AXMenu","AXLink","AXImage","AXStaticText","AXSlider","AXList","AXTable","AXRow"]
            // Electron can wrap the web area in an unnamed accessibility role.
            // Search by the transport group, never by the first Play button.
            outer:for _ in 0..<15 {
                if next.isEmpty {break}
                let parents=next;next=[]
                for parent in parents {
                    guard scanned<135,ProcessInfo.processInfo.systemUptime<limit else{break outer}
                    scanned+=1
                    let nodes=children(parent)
                    guard !nodes.isEmpty,nodes.count<96 else{continue}
                    var buttons=[AXUIElement](),branches=[AXUIElement]()
                    for el in nodes {
                        let role=value(el,kAXRoleAttribute) as? String ?? ""
                        if role=="AXButton" || role=="AXCheckBox" || role=="AXToggleButton" {buttons.append(el)}
                        else if !ignore.contains(role) {branches.append(el)}
                    }
                    if let button=match(buttons) {
                        cached=buttons;group=parent;control=button;break outer
                    }
                    next.append(contentsOf:branches.reversed())
                }
            }
        }
        if probe {return control==nil ? .missing:.sent}
        var target:pid_t=0
        guard let control,!app.isTerminated,AXUIElementGetPid(control,&target) == .success,target==pid,
              AXUIElementPerformAction(control,kAXPressAction as CFString) == .success else{
            cached=[];return .missing
        }
        return .sent
    }

    static func matches(labels:[String],title:String,artist:String)->Bool {
        let title=Song(title:title).key
        let artists=labels.filter{$0.hasPrefix("артист ") || $0.hasPrefix("artist ")}
        let by=Song(title:artist).key
        return !title.isEmpty && labels.contains(where:{["трек "+title,"track "+title].contains(Song(title:$0).key)}) &&
            (artists.isEmpty || by.isEmpty || artists.contains {label in
                let part=Song(title:String(label.dropFirst(7))).key
                return !part.isEmpty && (by==part || by.hasPrefix(part+",") || by.hasPrefix(part+" &"))
            })
    }
    static func waveTitle(_ labels:[String],sliders:Int)->String? {
        let titles=labels.filter{!$0.isEmpty && !["плеер","player"].contains($0.lowercased())}
        guard sliders>0,titles.count==1 else{return nil}
        return titles.first
    }
    static func heartLabel(_ text:String)->Bool {
        switch text.lowercased() {
        case "нравится","мне нравится","like","liked","unlike","убрать из «мне нравится»","убрать из мне нравится","remove from likes":return true
        default:return false
        }
    }
    static func uniqueTrack(_ labels:[String])->String? {
        let tracks=labels.filter{trackPart($0,artist:false) != nil}
        guard let first=tracks.first,tracks.allSatisfy({$0==first}) else{return nil}
        return first
    }
    private func info()->([AXUIElement],[String],Song)? {
        let found=press(.toggle,probe:true)
        guard found == .sent,let group else{
            status=found == .permission ? "Нужен универсальный доступ":found == .closed ? "Плеер закрыт":"Кнопки плеера недоступны"
            return nil
        }
        let direct=children(group)
        let flat=direct.map(name)
        var nodes=[AXUIElement](),labels=[String](),artists=[String]()
        var song=Song(),timeControl:AXUIElement?
        var titles=[String](),sliders=[AXUIElement]()
        func field(_ el:AXUIElement)->String {
            let text=label(el)
            if !text.isEmpty {return text}
            return LiveActivities.clean(value(el,kAXValueAttribute) as? String ?? "")
        }
        func add(_ el:AXUIElement,_ text:String){
            nodes.append(el);labels.append(text)
            let normalized=text.lowercased()
            if normalized.hasPrefix("трек ") || normalized.hasPrefix("track ") {
                song.title=String(text.drop(while:{$0 != " "}).dropFirst())
            }
            if normalized.hasPrefix("артист ") || normalized.hasPrefix("artist ") {
                let artist=String(text.dropFirst(7))
                if !artists.contains(artist) {artists.append(artist)}
            }
        }
        // In My Wave the time slider and the title are siblings in a nested
        // group. Only accept a bare text label from that exact group.
        func walk(_ childrenHere:[AXUIElement],_ depth:Int) {
            guard depth<=12,nodes.count<80,childrenHere.count<=32 else{return}
            var localTitle="",slider:AXUIElement?
            for el in childrenHere {
                let role=value(el,kAXRoleAttribute) as? String ?? ""
                let text=field(el)
                let toggle=role=="AXCheckBox" || role=="AXToggleButton" || role=="AXButton"
                if (role=="AXLink" && text.isEmpty) || (toggle && !Self.heartLabel(text)) {
                    for key in [kAXTitleAttribute,kAXDescriptionAttribute,kAXHelpAttribute] {
                        guard let raw=value(el,key) as? String else{continue}
                        let entry=LiveActivities.clean(raw),normalized=entry.lowercased()
                        if entry != text && (normalized.hasPrefix("трек ") || normalized.hasPrefix("track ") || toggle && Self.heartLabel(normalized)) {add(el,entry)}
                    }
                }
                add(el,text)
                if role=="AXStaticText" {
                    let actual=LiveActivities.clean(value(el,kAXValueAttribute) as? String ?? text)
                    if !actual.isEmpty {localTitle=actual;titles.append(actual)}
                }
                if role=="AXSlider" {
                    sliders.append(el)
                    let limit=(value(el,kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 0
                    if limit>1 || text.lowercased().contains("таймкод") || text.lowercased().contains("seek") {slider=el}
                }
                if !["AXStaticText","AXButton","AXSlider","AXCheckBox","AXLink","AXImage","AXPopUpButton"].contains(role) {
                    walk(children(el),depth+1)
                }
            }
            if let slider {
                timeControl=slider
                if song.title.isEmpty,!localTitle.isEmpty {
                    song.title=localTitle
                    add(slider,"Трек "+localTitle)
                }
            }
        }
        walk(direct,0)
        // Chromium has additional anonymous containers around links and
        // text. Inspect only nearby siblings of the validated player.
        if song.title.isEmpty || artists.isEmpty || timeControl==nil {
            var parent=group
            for _ in 0..<4 {
                guard let raw=value(parent,kAXParentAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID() else{break}
                let host=raw as! AXUIElement,outer=children(host)
                guard outer.count<=24,let index=outer.firstIndex(where:{CFEqual(parent,$0)}) else{break}
                // The expanded Yandex player lays out transport, title,
                // artist links and seek slider as siblings. The queue lives
                // beyond the slider and has a heart in every row.
                var adjacent=[(AXUIElement,String)]()
                var localSlider:AXUIElement?
                var budget=22
                func inspect(_ el:AXUIElement,_ depth:Int){
                    guard depth<=3,budget>0,localSlider==nil else{return}
                    budget-=1
                    let role=value(el,kAXRoleAttribute) as? String ?? ""
                    if role=="AXLink" {
                        let entry=label(el)
                        if Self.trackPart(entry,artist:false) != nil || Self.trackPart(entry,artist:true) != nil {
                            adjacent.append((el,entry))
                        }
                    }else if role=="AXSlider" {
                        let limit=(value(el,kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 0
                        let text=name(el)
                        if limit>1 || text.contains("таймкод") || text.contains("seek") {localSlider=el}
                    }else if role=="AXGroup" || role=="AXUnknown" {
                        let kids=children(el)
                        if kids.count<=8 {for kid in kids {inspect(kid,depth+1)}}
                    }
                }
                for el in outer.dropFirst(index+1).prefix(10) {
                    inspect(el,0)
                    if localSlider != nil {break}
                }
                if let localSlider {
                    if timeControl==nil {timeControl=localSlider}
                    let entries=adjacent.map{$0.1}
                    if song.title.isEmpty,let title=Self.uniqueTrack(entries),
                       let link=adjacent.first(where:{$0.1==title}) {
                        add(link.0,title)
                    }
                    if !song.title.isEmpty {
                        for (node,text) in adjacent where Self.trackPart(text,artist:true) != nil {add(node,text)}
                    }
                    break
                }
                if outer.count>5 {break}
                parent=host
            }
        }
        if song.title.isEmpty,let text=Self.waveTitle(titles,sliders:sliders.count) {
            song.title=text;add(group,"Трек "+text)
        }
        if timeControl==nil && sliders.count==2 {timeControl=sliders.last}
        song.artist=artists.joined(separator:", ")
        if let timeControl {
            func number(_ key:String)->Double {
                let v=value(timeControl,key)
                let n=(v as? NSNumber)?.doubleValue ?? Double((v as? String) ?? "") ?? 0
                return n.isFinite && n>=0 && n<86400 ? n:0
            }
            song.duration=number(kAXMaxValueAttribute);song.elapsed=number(kAXValueAttribute)
        }
        song.playing=flat.contains("пауза") || flat.contains("pause");song.rate=song.playing ? 1:0
        status="Связь с плеером установлена"
        return (nodes,labels.map{$0.lowercased()},song)
    }
    func snapshot(_ done:@escaping(Song?,String)->Void){
        queue.async { [self] in
            let track=info()?.2,message=status
            DispatchQueue.main.async{done(track,message)}
        }
    }
    private func heart(_ title:String,_ artist:String)->(AXUIElement,Bool)? {
        guard let (nodes,labels,current)=info() else{return nil}
        guard Self.matches(labels:labels,title:title,artist:artist) else{
            status=Self.matches(labels:labels,title:title,artist:"") ? "Уточняем исполнителя":(current.title.isEmpty ? "Название недоступно":"Уточняем текущий трек")
            return nil
        }
        let candidates=labels.indices.filter{Self.heartLabel(labels[$0])}
        let buttons=candidates.compactMap{index -> AXUIElement? in
            let node=nodes[index]
            guard let role=value(node,kAXRoleAttribute) as? String,
                  ["AXCheckBox","AXToggleButton","AXButton"].contains(role) else{return nil}
            return node
        }
        guard let button=buttons.first,buttons.allSatisfy({CFEqual(button,$0)}) else{
            status="Кнопка «Нравится» недоступна";return nil
        }
        let raw=value(button,kAXValueAttribute)
        guard let state=Self.checked(raw) else{status="Состояние лайка недоступно";return nil}
        status="Связь с плеером установлена"
        return (button,state)
    }
    static func checked(_ raw:Any?)->Bool? {
        let v=(raw as? NSNumber)?.stringValue ?? (raw as? String)?.lowercased()
        switch v {case "1","true":return true;case "0","false":return false;default:return nil}
    }
    func like(title:String,artist:String,desired:Bool?,done:@escaping(Bool?,String)->Void) {
        queue.async { [self] in
            var state:Bool?
            if let (button,old)=heart(title,artist) {
                state=old
                if let desired,desired != old,
                   AXUIElementPerformAction(button,kAXPressAction as CFString) == .success {
                    for _ in 0..<4 {
                        Thread.sleep(forTimeInterval:0.065)
                        state=heart(title,artist)?.1
                        if state==desired {break}
                    }
                }
            }
            let answer=state,info=status
            DispatchQueue.main.async{done(answer,info)}
        }
    }
    struct QueueEntry:Equatable {let title:String,artist:String}
    struct QueueSnapshot {
        var upcoming:[QueueEntry]?=nil
        var repeatEnabled:Bool?=nil,shuffleEnabled:Bool?=nil
        var status="Очередь недоступна"
    }
    enum PlaybackOption {case repeatTrack,shuffle}
    private func text(_ element:AXUIElement)->String {
        let named=label(element)
        if !named.isEmpty{return named}
        return LiveActivities.clean(value(element,kAXValueAttribute) as? String ?? "")
    }
    private func search(_ root:AXUIElement,limit:Int=240,deadline:Double=ProcessInfo.processInfo.systemUptime+1.5,where predicate:(AXUIElement)->Bool)->AXUIElement? {
        var layer=[root],seen=0
        for _ in 0..<18 {
            var next=[AXUIElement]()
            for e in layer {
                guard seen<limit,ProcessInfo.processInfo.systemUptime<deadline else{return nil}
                seen+=1
                if predicate(e){return e}
                let role=value(e,kAXRoleAttribute) as? String ?? ""
                if ["AXStaticText","AXLink","AXImage","AXButton","AXCheckBox","AXToggleButton","AXSlider","AXMenu","AXMenuBar"].contains(role){continue}
                // The queue is a standalone visible panel. Do not descend into playlists or arbitrary lists.
                let name=text(e).lowercased()
                if name.hasPrefix("список треков плейлиста") || name.hasPrefix("playlist track list"){continue}
                next.append(contentsOf:children(e).prefix(32))
            }
            if next.isEmpty{return nil};layer=next
        }
        return nil
    }
    static func queueLabel(_ text:String)->Bool { ["очередь воспроизведения","playback queue","queue"].contains(text.lowercased()) }
    static func upcomingLabel(_ text:String)->Bool { ["далее в очереди","next in queue","up next","next up"].contains(text.lowercased()) }
    static func trackPart(_ text:String,artist:Bool)->String? {
        let prefixes=artist ? ["артист ","artist "]:["трек ","track "]
        guard let prefix=prefixes.first(where:{text.lowercased().hasPrefix($0)}) else{return nil}
        let result=text.dropFirst(prefix.count).trimmingCharacters(in:.whitespacesAndNewlines)
        return result.isEmpty ? nil:String(result.prefix(180))
    }
    private func queueRoot()->AXUIElement? {
        guard AXIsProcessTrusted(),let app=NSRunningApplication.runningApplications(withBundleIdentifier:yandexID).first(where:{!$0.isTerminated}) else{return nil}
        let root=AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.12)
        let windows=value(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first ?? root
    }
    private func queueButton(_ root:AXUIElement,deadline:Double)->AXUIElement? {
        guard press(.toggle,probe:true) == .sent,let transport=group else{return nil}
        return search(transport,limit:64,deadline:deadline){e in
            let role=value(e,kAXRoleAttribute) as? String ?? ""
            return ["AXButton","AXCheckBox","AXToggleButton"].contains(role) && Self.queueLabel(text(e))
        }
    }
    private func upcoming(_ root:AXUIElement,deadline:Double)->[QueueEntry]? {
        guard let header=search(root,deadline:deadline,where:{e in
            value(e,kAXRoleAttribute) as? String=="AXStaticText" && Self.upcomingLabel(text(e))
        }) else{return nil}
        var anchor=header
        // Some Electron versions wrap the header in an anonymous group.
        for _ in 0..<2 {
            guard ProcessInfo.processInfo.systemUptime<deadline,
                  let raw=value(anchor,kAXParentAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID() else{return nil}
            let parent=raw as! AXUIElement,items=children(parent)
            guard let index=items.firstIndex(where:{CFEqual($0,anchor)}) else{return nil}
            var result=[QueueEntry]()
            // Inspect only following rows, not the history or playlist.
            for row in items.dropFirst(index+1).prefix(12) {
                guard ProcessInfo.processInfo.systemUptime<deadline else{break}
                let role=value(row,kAXRoleAttribute) as? String ?? ""
                if role=="AXHeading" || role=="AXStaticText" {
                    if !text(row).isEmpty {break};continue
                }
                var title:String?,artists=[String](),budget=32
                func read(_ e:AXUIElement,_ depth:Int){
                    guard budget>0,depth<5,ProcessInfo.processInfo.systemUptime<deadline else{return};budget-=1
                    let role=value(e,kAXRoleAttribute) as? String ?? ""
                    if role=="AXLink" {
                        // Electron can place accessible names in title,
                        // description or help; never parse the URL itself.
                        let names=[kAXTitleAttribute,kAXDescriptionAttribute,kAXHelpAttribute].compactMap{value(e,$0) as? String}.map(LiveActivities.clean)
                        for n in names {
                            if let t=Self.trackPart(n,artist:false),title==nil {title=t}
                            if let a=Self.trackPart(n,artist:true),!artists.contains(a){artists.append(a)}
                        }
                        return
                    }
                    if ["AXButton","AXImage","AXStaticText","AXSlider","AXCheckBox","AXToggleButton","AXPopUpButton"].contains(role){return}
                    for child in children(e).prefix(12){read(child,depth+1)}
                }
                read(row,0)
                if let title {result.append(QueueEntry(title:title,artist:artists.joined(separator:", ")))}
                if result.count>=3{break}
            }
            if !result.isEmpty {return result}
            if items.count>index+1 && !CFEqual(anchor,header) {return result}
            anchor=parent
        }
        return []
    }
    private func dismissQueueOverlay(_ owner:pid_t,wasButton:Bool){
        cached=[];group=nil
        guard let current=queueRoot(),let opened=queueButton(current,deadline:ProcessInfo.processInfo.systemUptime+2),
              Self.checked(value(opened,kAXValueAttribute))==true else{return}
        var actual:pid_t=0
        guard AXUIElementGetPid(opened,&actual) == .success,actual==owner else{return}
        if wasButton,let transport=group {
            // The desktop queue opens a fullscreen overlay. The Close button
            // can be several anonymous AX wrappers away from the transport.
            var anchor=transport
            for _ in 0..<4 {
                guard let raw=value(anchor,kAXParentAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID() else{break}
                let parent=raw as! AXUIElement,kids=children(parent)
                if kids.count>24{break}
                let close=kids.filter {value($0,kAXRoleAttribute) as? String=="AXButton" && ["закрыть","close"].contains(name($0))}
                if close.count==1,AXUIElementPerformAction(close[0],kAXPressAction as CFString) == .success {
                    cached=[];group=nil;return
                }
                anchor=parent
            }
            // If Close is unavailable, return the confirmed queue switch to
            // off. Never click an unrelated Close in another window.
        }
        _ = AXUIElementPerformAction(opened,kAXPressAction as CFString)
        cached=[];group=nil
    }
    private func optionButton(_ root:AXUIElement,_ option:PlaybackOption)->(AXUIElement,Bool)? {
        let names=option == .repeatTrack ? ["повтор","repeat"]:["перемешать","перемешивание","shuffle"]
        guard press(.toggle,probe:true) == .sent,let transport=group,let button=search(transport,limit:64,where:{ e in
            let role=value(e,kAXRoleAttribute) as? String ?? ""
            return ["AXButton","AXCheckBox","AXToggleButton"].contains(role) && names.contains(text(e).lowercased())
        }),let checked=Self.checked(value(button,kAXValueAttribute)) else{return nil}
        return (button,checked)
    }
    final class QueueRequest {
        private let lock=NSLock()
        private var valid=true
        func cancel(){lock.lock();valid=false;lock.unlock()}
        var active:Bool {lock.lock();defer{lock.unlock()};return valid}
    }
    func inspectQueue(_ request:QueueRequest,allowOpening:Bool,_ done:@escaping(QueueSnapshot)->Void){queue.async{ [self] in
        guard request.active else{return}
        var result=QueueSnapshot()
        guard let root=queueRoot() else{
            result.status=AXIsProcessTrusted() ? "Яндекс Музыка закрыта":"Нужен универсальный доступ"
            let response=result;DispatchQueue.main.async{if request.active{done(response)}};return
        }
        let deadline=ProcessInfo.processInfo.systemUptime+4.0
        result.upcoming=upcoming(root,deadline:deadline)
        var owner:pid_t=0
        if request.active,allowOpening,result.upcoming==nil,AXUIElementGetPid(root,&owner) == .success,
           let b=queueButton(root,deadline:ProcessInfo.processInfo.systemUptime+2) {
            let raw=value(b,kAXValueAttribute),role=value(b,kAXRoleAttribute) as? String ?? ""
            // In the normal Yandex transport, this exact control is a plain
            // button; in the fullscreen overlay it is a stateful toggle.
            let wasButton=role=="AXButton" && Self.checked(raw) != true
            if (Self.checked(raw)==false || wasButton),request.active,
               AXUIElementPerformAction(b,kAXPressAction as CFString) == .success {
                cached=[];group=nil
                let readDeadline=ProcessInfo.processInfo.systemUptime+3
                for _ in 0..<3 {
                    Thread.sleep(forTimeInterval:0.16)
                    guard request.active,ProcessInfo.processInfo.systemUptime<readDeadline,
                          let updated=queueRoot() else{break}
                    result.upcoming=upcoming(updated,deadline:readDeadline)
                    if result.upcoming != nil {break}
                }
                dismissQueueOverlay(owner,wasButton:wasButton)
            }
        }
        if request.active {
            result.repeatEnabled=optionButton(root,.repeatTrack)?.1
            result.shuffleEnabled=optionButton(root,.shuffle)?.1
        }
        result.status=result.upcoming==nil ? "Нет подтверждённых данных очереди":"Очередь обновлена"
        let response=result;DispatchQueue.main.async{if request.active{done(response)}}
    }}
    func setOption(_ option:PlaybackOption,desired:Bool,done:@escaping(Bool?)->Void){queue.async{[self] in
        var confirmed:Bool?
        if let root=queueRoot(),let (button,old)=optionButton(root,option) {
            confirmed=old
            if old != desired,AXUIElementPerformAction(button,kAXPressAction as CFString) == .success{
                for _ in 0..<4 {
                    Thread.sleep(forTimeInterval:0.065)
                    confirmed=queueRoot().flatMap{optionButton($0,option)?.1}
                    if confirmed==desired{break}
                }
            }
        }
        let state=confirmed;DispatchQueue.main.async{done(state)}
    }}

}
