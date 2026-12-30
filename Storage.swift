import SwiftUI
import UniformTypeIdentifiers
import CryptoKit
import ImageIO

enum Section: Int, CaseIterable {
    case music, shelf, clipboard
    var name:String { [L10n.t("Музыка"),L10n.t("Полка"),L10n.t("Буфер")][rawValue] }
    var icon:String { ["music.note","tray.full.fill","doc.on.clipboard.fill"][rawValue] }
}
struct Clip:Identifiable {
    enum Content {case text(String), files([URL]), picture(Data,NSImage)}
    let content:Content
    let id:String
    let bytes:Int
    var label:String {
        switch content {
        case .text(let s): return s.prefix(250).components(separatedBy:.newlines).joined(separator:" ")
        case .files(let urls): return urls.count==1 ? urls[0].lastPathComponent : L10n.format("Файлов: %@",String(urls.count))
        case .picture(_,let image):return L10n.format("Изображение   %@ × %@",String(Int(image.size.width)),String(Int(image.size.height)))
        }
    }
    var icon:String {
        switch content {
        case .text(let s):return s.hasPrefix("https://") || s.hasPrefix("http://") ? "link" : "text.alignleft"
        case .files:return "doc.fill"
        case .picture:return "photo"
        }
    }
    func writers() -> [NSPasteboardWriting] {
        switch content {
        case .text(let text):return [text as NSString]
        case .files(let urls):return urls.map{$0 as NSURL}
        case .picture(_,let image):return [image]
        }
    }
}
final class Storage: ObservableObject {
    @Published var files:[URL]=[]
    @Published var history:[Clip]=[]
    @Published var selected=Set<URL>()
    @Published var pinned=Set<String>()
    @Published var removed=[URL]()
    private var orderBeforeRemoval=[URL]()
    private var selectionBeforeRemoval=Set<URL>()
    @Published var cleanOnDrop=false {didSet{defaults.set(cleanOnDrop,forKey:"cleanOnDrop")}}
    @Published var excluded=[String]() {didSet{defaults.set(excluded,forKey:"clipboardExclusions")}}
    private var previousApp:String?,activation:NSObjectProtocol?
    var exportURLs:[URL] {selected.isEmpty ? files:files.filter{selected.contains($0)}}
    func select(_ url:URL,extend:Bool) {
        if extend {
            if !selected.insert(url).inserted {selected.remove(url)}
        }else{selected=selected==[url] ? []:[url]}
    }
    func filter(_ term:String,_ kind:ClipKind)->[Clip] {
        let term=term.trimmingCharacters(in:.whitespacesAndNewlines)
        let found=history.filter{item in
            guard kind == .all || (kind == .pinned ? pinned.contains(item.id):item.kind==kind) else{return false}
            if term.isEmpty {return true}
            switch item.content {
            case .text(let s):return s.localizedCaseInsensitiveContains(term)
            case .files(let urls):return urls.contains{$0.lastPathComponent.localizedCaseInsensitiveContains(term)}
            default:return item.label.localizedCaseInsensitiveContains(term)
            }
        }
        return found.filter{pinned.contains($0.id)} + found.filter{!pinned.contains($0.id)}
    }
    func pin(_ item:Clip) {
        guard history.contains(where:{$0.id==item.id}) else{return}
        if pinned.contains(item.id) {pinned.remove(item.id)}
        else if pinned.count<10 {pinned.insert(item.id)}
    }
    func forget(_ id:String){pinned.remove(id);history.removeAll{$0.id==id}}
    func clearHistory(){pinned=[];history=[]}
    @Published var paused:Bool {
        didSet {defaults.set(paused,forKey:"paused");change=board.changeCount;monitor()}
    }
    @Published var denied=false
    let board:NSPasteboard
    private var change:Int
    private var timer:Timer?
    private var sleeping=false
    private let defaults:UserDefaults
    init(_ board:NSPasteboard = .general, _ defaults:UserDefaults = .standard) {
        self.board=board;self.defaults=defaults;change=board.changeCount
        paused=defaults.bool(forKey:"paused")
        cleanOnDrop=defaults.bool(forKey:"cleanOnDrop")
        excluded=defaults.stringArray(forKey:"clipboardExclusions") ?? ["com.1password.1password","com.agilebits.onepassword7","com.apple.Passwords","com.bitwarden.desktop"]
        files=(defaults.stringArray(forKey:"paths") ?? []).map{URL(fileURLWithPath:$0)}
    }
    deinit {if let activation {NSWorkspace.shared.notificationCenter.removeObserver(activation)};timer?.invalidate()}
    func displaySleeping(_ value:Bool) {
        guard sleeping != value else{return}
        sleeping=value
        if timer != nil {monitor();if !sleeping {check()}}
    }
    func monitor() {
        timer?.invalidate();timer=nil
        if paused {
            if let activation {NSWorkspace.shared.notificationCenter.removeObserver(activation);self.activation=nil}
            previousApp=nil
            return
        }
        if board == .general && activation==nil {
            previousApp=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            activation=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in
                self?.check()
                self?.previousApp=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            }
        }
        let t=Timer(timeInterval:sleeping ? 2:0.65,repeats:true){[weak self] _ in self?.check()}
        t.tolerance=sleeping ? 0.55:0.16;RunLoop.main.add(t,forMode:.common);timer=t
    }
    func check(){
        guard !paused,board.changeCount != change else {return}
        change=board.changeCount
        let blocked:Set<String>=["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","org.nspasteboard.AutoGeneratedType","com.agilebits.onepassword","de.petermaurer.TransientPasteboardType","com.typeit4me.clipping","com.apple.is-remote-clipboard.secret"]
        if board == .general && board.accessBehavior == .alwaysDeny {denied=true;return}
        if board == .general && (excluded.contains(previousApp ?? "") || excluded.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")){return}
        if let source=board.string(forType:.init("org.nspasteboard.source")),excluded.contains(source){return}
        if denied {denied=false}
        let types=board.types ?? []
        guard blocked.isDisjoint(with:types.map(\.rawValue)) else {return}
        var clip:Clip?
        if types.contains(.fileURL),let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL], !urls.isEmpty {
            let paths=urls.map(\.path).joined(separator:"\u{0}")
            clip=Clip(content:.files(urls),id:"f"+paths,bytes:paths.utf8.count)
        }else if types.contains(.string),let s=board.string(forType:.string),!s.isEmpty,s.utf8.count<=512*1024 {
            clip=Clip(content:.text(s),id:"t"+Data(SHA256.hash(data:Data(s.utf8))).base64EncodedString(),bytes:s.utf8.count)
        }else if let type=board.availableType(from:[.png,.tiff]),let data=board.data(forType:type),data.count<=12*1024*1024,let cost=Self.imageCost(data),let img=NSImage(data:data) {
            clip=Clip(content:.picture(data,img),id:"i"+Data(SHA256.hash(data:data)).base64EncodedString(),bytes:cost)
        }
        if let clip {
            history.removeAll{$0.id==clip.id};history.insert(clip,at:0)
            trimHistory()
        }
    }
    static func imageCost(_ data:Data)->Int? {
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetCount(source)==1,
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=(props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h=(props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              w>0,h>0,w<=8192,h<=8192,w<=8_000_000/h else{return nil}
        let bytes=w*h*4+data.count
        return bytes<=32*1024*1024 ? bytes:nil
    }
    private func trimHistory(){
        while history.count>40 || history.reduce(0,{$0+$1.bytes})>32*1024*1024 {
            guard let index=history.lastIndex(where:{!pinned.contains($0.id)}) else{break}
            history.remove(at:index)
        }
    }
    @discardableResult func restore(_ item:Clip)->Bool {
        board.clearContents();guard board.writeObjects(item.writers()) else{return false};change=board.changeCount
        history.removeAll{$0.id==item.id};history.insert(item,at:0);trimHistory();return true
    }
    @discardableResult
    func receive(_ source:NSPasteboard)->Bool {
        guard let urls=source.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL], !urls.isEmpty else {return false}
        add(urls);return true
    }
    func copyFiles(_ files:[URL])->Bool {
        let writers=files.filter{FileManager.default.fileExists(atPath:$0.path)}.map{$0 as NSURL}
        guard !writers.isEmpty else {return false}
        board.clearContents()
        let success=board.writeObjects(writers)
        if timer != nil {check()}
        return success
    }
    func add(_ urls:[URL]) {
        var set=Set(files.map(\.standardizedFileURL))
        let new=urls.filter{$0.isFileURL && set.insert($0.standardizedFileURL).inserted}
        files.insert(contentsOf:new,at:0);save()
    }
    func reorder(_ group:[URL],at target:URL,after:Bool) {
        let moving=files.filter{group.contains($0)}
        var rest=files.filter{!group.contains($0)}
        guard !moving.isEmpty,let index=rest.firstIndex(of:target) else{return}
        rest.insert(contentsOf:moving,at:index+(after ? 1:0))
        guard rest != files else{return}
        files=rest;removed=[];orderBeforeRemoval=[];selectionBeforeRemoval=[];save()
    }
    func remove(_ url:URL){removeGroup([url])}
    func removeGroup(_ group:[URL]){
        let set=Set(group),snapshot=files.filter{set.contains($0)}
        guard !snapshot.isEmpty else{return}
        orderBeforeRemoval=files;selectionBeforeRemoval=selected.intersection(set)
        removed=snapshot;files.removeAll{set.contains($0)};selected.subtract(set);save()
    }
    func exported(_ urls:[URL],_ operation:NSDragOperation){
        if cleanOnDrop && operation.contains(.copy) {removeGroup(urls)}
    }
    func undo(){
        guard !removed.isEmpty else{return}
        let earlier=Set(orderBeforeRemoval.map(\.standardizedFileURL))
        let retained=Set((files+removed).map(\.standardizedFileURL))
        let newer=files.filter{!earlier.contains($0.standardizedFileURL)}
        files=newer+orderBeforeRemoval.filter{retained.contains($0.standardizedFileURL)}
        selected.formUnion(selectionBeforeRemoval)
        removed=[];orderBeforeRemoval=[];selectionBeforeRemoval=[];save()
    }
    func clear(){removeGroup(files)}
    private func save(){defaults.set(files.map(\.path),forKey:"paths")}
}
final class DragSource:NSView,NSDraggingSource {
    var urls:[URL]=[]
    weak var owner:Island?
    var target:URL?
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {draggingUpdated(sender)}
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        guard let source=sender.draggingSource as? DragSource,let target,let owner,source.owner===owner,!source.exported.contains(target) else{return []}
        let right=convert(sender.draggingLocation,from:nil).x>bounds.midX
        if owner.sortTarget != target {owner.sortTarget=target}
        if owner.sortAfter != right {owner.sortAfter=right}
        return .move
    }
    override func draggingExited(_ sender:NSDraggingInfo?) {owner?.sortTarget=nil}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        guard draggingUpdated(sender) == .move,let source=sender.draggingSource as? DragSource,let owner,let target else{return false}
        owner.sortTarget=nil
        withAnimation(owner.feedback){owner.store.reorder(source.exported,at:target,after:owner.sortAfter)}
        return true
    }
    var clicked:()->Void={}
    var ended:([URL],NSDragOperation)->Void={_,_ in}
    private var exported=[URL]()
    var began:()->Void={}
    var origin:NSPoint?
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func mouseDown(with event:NSEvent){origin=event.locationInWindow}
    override func mouseUp(with event:NSEvent){if origin != nil {clicked()};origin=nil}
    override func mouseDragged(with event:NSEvent){
        guard let origin,hypot(event.locationInWindow.x-origin.x,event.locationInWindow.y-origin.y)>3 else{return}
        self.origin=nil
        let point=convert(event.locationInWindow,from:nil)
        exported=urls.filter{FileManager.default.fileExists(atPath:$0.path)}
        let items=Self.items(exported,at:point)
        guard !items.isEmpty else {AppDelegate.current?.island.toast(L10n.t("Файл больше не доступен"));return}
        began()
        let session=beginDraggingSession(with:items,event:event,source:self)
        session.animatesToStartingPositionsOnCancelOrFail=true
    }
    static func items(_ urls:[URL],at point:NSPoint)->[NSDraggingItem] {
        urls.filter{FileManager.default.fileExists(atPath:$0.path)}.enumerated().map { n,url in
            let item=NSDraggingItem(pasteboardWriter:url as NSURL)
            let icon=NSWorkspace.shared.icon(forFile:url.path)
            let offset=CGFloat(min(5,n)*3)
            item.setDraggingFrame(NSRect(x:point.x-21+offset,y:point.y-21-offset,width:42,height:42),contents:icon)
            return item
        }
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation{context == .withinApplication ? [.copy,.move]:.copy}
    func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation){ended(exported,operation);exported=[]}
}
struct DragFiles:NSViewRepresentable {
    let urls:[URL]
    let island:Island
    var target:URL?=nil
    let click:()->Void
    func makeNSView(context:Context)->DragSource {DragSource()}
    func updateNSView(_ v:DragSource,context:Context){
        v.urls=urls;v.clicked=click;v.owner=island
        let destination=island.exporting ? target:nil
        if v.target != destination {
            v.target=destination
            if destination != nil {v.registerForDraggedTypes([.fileURL])}else{v.unregisterDraggedTypes()}
        }
        v.began={island.exporting=true}
        v.ended={urls,operation in island.sortTarget=nil;island.exporting=false;island.store.exported(urls,operation);island.autoClose()}
    }
}

enum ClipKind:String,CaseIterable {case all="Все",pinned="Закрепл.",text="Текст",link="Ссылки",image="Фото",files="Файлы"}
extension Clip {
    var kind:ClipKind {
        switch content {case .picture:return .image;case .files:return .files;case .text:return icon=="link" ? .link:.text}
    }
}
