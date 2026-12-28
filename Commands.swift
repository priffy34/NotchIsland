import SwiftUI
import Carbon.HIToolbox
import Quartz
import ApplicationServices

final class Shortcuts:ObservableObject {
    static let names=[L10n.t("Музыка"),L10n.t("Полка"),L10n.t("Буфер с поиском"),L10n.t("Быстрая вставка")]
    static let codes:[String:Int]=["A":0,"S":1,"D":2,"F":3,"H":4,"G":5,"Z":6,"X":7,"C":8,"V":9,"B":11,"Q":12,"W":13,"E":14,"R":15,"Y":16,"T":17,"O":31,"U":32,"I":34,"P":35,"L":37,"J":38,"K":40,"N":45,"M":46]
    static let signature:UInt32=0x4F535456
    @Published var assignments=UserDefaults.standard.stringArray(forKey:"shortcuts3").flatMap{$0.count==4 ? $0:nil} ?? ["M","F","V","P"]
    @Published var conflicts=Set<Int>()
    weak var owner:Island?
    private var refs=[EventHotKeyRef]()
    private var handler:EventHandlerRef?
    private var local:Any?
    private var escape:EventHotKeyRef?
    func localAction(code:UInt16,flags:NSEvent.ModifierFlags)->Int? {
        let modifiers=flags.intersection([.command,.option,.control,.shift,.function])
        guard modifiers == [.command,.option,.control],
              let n=assignments.firstIndex(where:{Self.codes[$0]==Int(code)}),!conflicts.contains(n) else{return nil}
        return n
    }
    func install(_ island:Island){
        owner=island
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{_,event,ptr in
            var id=EventHotKeyID()
            guard let event,let ptr,GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)==noErr,id.signature==Shortcuts.signature else{return OSStatus(eventNotHandledErr)}
            Unmanaged<Shortcuts>.fromOpaque(ptr).takeUnretainedValue().perform(Int(id.id))
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        local=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak island] e in
            guard let island else{return e}
            // A directed key event delivered to our own app can bypass Carbon.
            if let n=island.shortcuts.localAction(code:e.keyCode,flags:e.modifierFlags) {
                if !e.isARepeat {island.shortcuts.perform(n)}
                return nil
            }
            if let viewer=island.viewer,e.window===viewer,e.keyCode==53 || e.keyCode==49 {viewer.close();return nil}
            if e.keyCode==53 && island.expanded && e.window==nil && !island.choosing {PasteAction.cancel();island.close();return nil}
            guard e.window===island.panel,island.expanded else{return e}
            if e.keyCode==53 {PasteAction.cancel();island.close();return nil}
            // SwiftUI TextField uses AppKit's field editor, which consumes arrow
            // keys before SwiftUI's onKeyPress. Route only unmodified list keys
            // while editing the clipboard search; preserve normal text editing.
            if island.section == .clipboard,
               let editor=island.panel.firstResponder as? NSTextView,editor.isFieldEditor,!editor.hasMarkedText() {
                let flags=e.modifierFlags.intersection([.command,.option,.control,.shift])
                if flags.isEmpty,[126,125].contains(e.keyCode) {
                    NotificationCenter.default.post(name:.clipboardNavigation,object:island,userInfo:["step":e.keyCode==126 ? -1:1])
                    return nil
                }
                if flags == [.command,.shift],e.keyCode==35 {
                    if !e.isARepeat {NotificationCenter.default.post(name:.clipboardNavigation,object:island,userInfo:["pin":true])}
                    return nil
                }
            }
            if e.keyCode==49,island.section == .shelf,!island.store.selected.isEmpty {island.preview(island.store.exportURLs);return nil}
            return e
        }
        configure()
    }
    func configure(){
        guard let owner else{return}
        refs.forEach{UnregisterEventHotKey($0)};refs=[];conflicts=[]
        for (index,key) in assignments.enumerated() {
            guard owner.options[[Feature.music,.shelf,.clipboard,.clipboard][index]],let code=Self.codes[key] else{continue}
            var ref:EventHotKeyRef?
            if RegisterEventHotKey(UInt32(code),UInt32(controlKey|optionKey|cmdKey),EventHotKeyID(signature:Self.signature,id:UInt32(index)),GetApplicationEventTarget(),0,&ref)==noErr,let ref {refs.append(ref)}
            else{conflicts.insert(index)}
        }
    }
    func enableEscape(_ yes:Bool) {
        guard handler != nil else{return}
        if yes,escape==nil {
            RegisterEventHotKey(UInt32(kVK_Escape),0,EventHotKeyID(signature:Self.signature,id:4),GetApplicationEventTarget(),0,&escape)
        }else if !yes,let escape {UnregisterEventHotKey(escape);self.escape=nil}
    }
    func perform(_ index:Int){
        guard let i=owner else{return}
        if index==4 {PasteAction.cancel();i.close();return}
        guard (0..<4).contains(index),i.screen != nil,i.options[[Feature.music,.shelf,.clipboard,.clipboard][index]] else{return}
        if index==3,let item=i.store.history.first {i.paste(item);return}
        guard let tab=Section(rawValue:min(index,2)),i.tabs.contains(tab) else{return}
        i.pinned=true;i.focusSearch=tab == .clipboard
        i.open(tab,via:.shortcut)
        if i.focusSearch {i.searchRequest &+= 1}
    }
    deinit {
        refs.forEach{UnregisterEventHotKey($0)}
        if let escape {UnregisterEventHotKey(escape)}
        if let handler {RemoveEventHandler(handler)}
        if let local {NSEvent.removeMonitor(local)}
    }
}

struct ShortcutSettings:View {
    @ObservedObject var shortcuts:Shortcuts
    var body:some View {
        ForEach(0..<4,id:\.self){n in
            HStack{
                Text(Shortcuts.names[n]);Spacer()
                if shortcuts.conflicts.contains(n){Text(L10n.t("Занято")).foregroundStyle(.orange)}
                Text("⌃ ⌥ ⌘")
                Picker(L10n.t("Клавиша для ")+Shortcuts.names[n],selection:Binding(get:{shortcuts.assignments[n]},set:{key in
                    shortcuts.assignments[n]=key;UserDefaults.standard.set(shortcuts.assignments,forKey:"shortcuts3");shortcuts.configure()
                })){
                    Text(L10n.t("Выкл.")).tag("")
                    ForEach(Shortcuts.codes.keys.sorted(),id:\.self){Text($0).tag($0)}
                }.labelsHidden().frame(width:80)
            }
        }
    }
}

final class Viewer:NSPanel,NSWindowDelegate {
    var finished:(()->Void)?
    var urls=[URL](),index=0
    override var canBecomeKey:Bool {true}
    func windowWillClose(_ notification:Notification){finished?();finished=nil}
    override func keyDown(with event:NSEvent) {
        if urls.count>1,[123,124].contains(event.keyCode) {
            index=(index+(event.keyCode==123 ? -1:1)+urls.count)%urls.count
            renderFile()
        }else{super.keyDown(with:event)}
    }
    func renderFile(){
        title=urls[index].lastPathComponent+(urls.count==1 ? "":"   ·   \(index+1) / \(urls.count)")
        let preview=QLPreviewView(frame:NSRect(x:0,y:0,width:580,height:410),style:.normal)
        preview?.previewItem=urls[index] as NSURL;contentView=preview
    }
}
extension Island {
    private func viewerPanel()->Viewer {
        viewer?.close()
        let p=Viewer(contentRect:NSRect(x:0,y:0,width:580,height:410),styleMask:[.titled,.closable,.resizable,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.level = .floating;p.delegate=p;p.hidesOnDeactivate=false
        p.finished={ [weak self] in self?.choosing=false;self?.viewer=nil;self?.autoClose()}
        viewer=p;choosing=true;shortcuts.enableEscape(false)
        if let f=screen?.visibleFrame {p.setFrameOrigin(.init(x:f.midX-290,y:f.midY-210))}
        return p
    }
    func preview(_ urls:[URL]){
        let available=urls.filter{FileManager.default.fileExists(atPath:$0.path)}
        guard !available.isEmpty else{toast(L10n.t("Файл недоступен"));return}
        let p=viewerPanel();p.urls=available;p.renderFile();p.makeKeyAndOrderFront(nil)
    }
    func preview(_ item:Clip){
        if case .files(let urls)=item.content {preview(urls);return}
        let p=viewerPanel();p.title=L10n.t("Просмотр копии")
        switch item.content {
        case .text(let s):p.contentView=NSHostingView(rootView:ScrollView{Text(verbatim:s).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(18)}.frame(minWidth:360,minHeight:260))
        case .picture(_,let image):p.contentView=NSHostingView(rootView:Image(nsImage:image).resizable().scaledToFit().frame(minWidth:360,minHeight:260))
        default:break
        }
        p.makeKeyAndOrderFront(nil)
    }
    func paste(_ item:Clip){
        PasteAction.cancel()
        guard options[.clipboard],let app=NSWorkspace.shared.frontmostApplication,app != .current,!IsSecureEventInputEnabled() else{toast(L10n.t("Выберите окно для вставки"));return}
        let pid=app.processIdentifier
        // Capture the exact focused window and element before we change the
        // clipboard. If Accessibility cannot resolve the focus, copy only.
        let focus=PasteAction.focus(pid)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,!IsSecureEventInputEnabled() else{toast(L10n.t("Окно изменилось"));return}
        guard store.restore(item) else{toast(L10n.t("Не удалось скопировать"));return}
        let version=store.board.changeCount
        let token=PasteAction.begin()
        let wasExpanded=expanded
        let originalSection=section
        if panel.isKeyWindow {panel.resignKey()}
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            let menu=focus == nil ? nil:PasteAction.item(pid)
            DispatchQueue.main.async{
                guard let self,PasteAction.isCurrent(token),self.options[.clipboard],self.store.board.changeCount==version,
                      !wasExpanded || (self.expanded && self.section==originalSection) else{return}
                if let focus,let menu,!app.isTerminated,app.isActive,
                   NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,
                   !IsSecureEventInputEnabled(),focus.matches(PasteAction.focus(pid)),
                   NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,
                   self.store.board.changeCount==version,!IsSecureEventInputEnabled(),
                   AXUIElementPerformAction(menu,kAXPressAction as CFString) == .success {self.close()}
                else {
                    if !self.expanded {self.pinned=true;self.open(.clipboard,via:.shortcut)}
                    self.toast(L10n.t("Скопировано · вставьте через ⌘V"))
                }
            }
        }
    }
}
extension Notification.Name {
    static let clipboardNavigation=Self("OstrovClipboardNavigation")
}
enum PasteAction {
    // All token access is on the main thread. A queued previous paste must
    // not fire after Escape or after a second paste was requested.
    private static var generation:UInt64=0
    static func begin()->UInt64 {generation &+= 1;return generation}
    static func cancel(){generation &+= 1}
    static func isCurrent(_ token:UInt64)->Bool {token==generation}

    struct Focus {
        let window:AXUIElement
        let element:AXUIElement
        func matches(_ other:Self?)->Bool {
            guard let other else{return false}
            return CFEqual(window,other.window) && CFEqual(element,other.element)
        }
    }
    private static func attr(_ el:AXUIElement,_ name:String)->CFTypeRef? {
        var v:CFTypeRef?
        return AXUIElementCopyAttributeValue(el,name as CFString,&v) == .success ? v:nil
    }
    static func focus(_ pid:pid_t)->Focus? {
        guard AXIsProcessTrusted() else{return nil}
        let root=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root,0.12)
        guard let w=attr(root,kAXFocusedWindowAttribute),CFGetTypeID(w)==AXUIElementGetTypeID(),
              let e=attr(root,kAXFocusedUIElementAttribute),CFGetTypeID(e)==AXUIElementGetTypeID() else{return nil}
        return .init(window:w as! AXUIElement,element:e as! AXUIElement)
    }
    static func item(_ pid:pid_t)->AXUIElement? {
        guard AXIsProcessTrusted() else{return nil}
        func kids(_ el:AXUIElement)->[AXUIElement]{attr(el,kAXChildrenAttribute) as? [AXUIElement] ?? []}
        let root=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root,0.12)
        guard let raw=attr(root,kAXMenuBarAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID() else{return nil}
        for entry in kids(raw as! AXUIElement) where ["Edit","Правка","Редактирование"].contains(attr(entry,kAXTitleAttribute) as? String ?? "") {
            guard let menu=kids(entry).first else{continue}
            for el in kids(menu) where ["Paste","Вставить"].contains(attr(el,kAXTitleAttribute) as? String ?? "") && (attr(el,kAXEnabledAttribute) as? Bool)==true {return el}
        }
        return nil
    }
}
