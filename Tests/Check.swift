import SwiftUI
@main struct Check {
 static func main() {
    let board=NSPasteboard.withUniqueName()
    defer {board.releaseGlobally()}
    let suite="ostrov.tests."+UUID().uuidString
    let prefs=UserDefaults(suiteName:suite)!
    defer {prefs.removePersistentDomain(forName:suite)}
    let s=Storage(board,prefs)
    func put(_ str:String){
        board.clearContents();board.setString(str,forType:.string);s.check()
    }
    put("Тест 1");put("Тест 2");put("Тест 1")
    precondition(s.history.count==2 && s.history.first?.label=="Тест 1")
    s.restore(s.history[1]);precondition(board.string(forType:.string)=="Тест 2")
    board.clearContents();board.setString("sensitive",forType:.string);board.setString("yes",forType:.init("org.nspasteboard.ConcealedType"));s.check()
    precondition(s.history.count==2)
    s.paused=true;put("skipped");s.paused=false;s.check();precondition(s.history.count==2)
    for i in 1...45 {put("строка \(i)")}
    precondition(s.history.count==40)
    let file=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Info.plist")
    s.add([file,file]);precondition(s.files.count==1 && Storage(board,prefs).files==[file])
    board.clearContents();board.writeObjects([file as NSURL]);s.check()
    precondition(s.history[0].label=="Info.plist")
    s.restore(s.history[0]);precondition(board.availableType(from:[.fileURL]) != nil)
    s.remove(file);precondition(s.files.isEmpty && FileManager.default.fileExists(atPath:file.path))
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:dir)}
    let files=[file,URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Bridge.pl")]
    let items=DragSource.items(files,at:.zero)
    precondition(items.count==2)
    board.clearContents()
    precondition(board.writeObjects(items.map{$0.item as! NSPasteboardWriting}))
    precondition(s.receive(board) && s.files==files)
    precondition(s.copyFiles(s.files))
    let paste=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as! [URL]
    precondition(paste==files)
    for url in paste {
        let out=dir.appendingPathComponent(url.lastPathComponent)
        try! FileManager.default.copyItem(at:url,to:out)
        precondition(FileManager.default.contentsEqual(atPath:url.path,andPath:out.path))
    }
    s.clear()
    print("PASS: NSDraggingItem, file URL pasteboard, shelf import and export, two identical copies")
    let img=NSImage(size:NSSize(width:8,height:8));img.lockFocus();NSColor.blue.setFill();NSRect(x:0,y:0,width:8,height:8).fill();img.unlockFocus()
    board.clearContents();board.writeObjects([img]);s.check()
    guard case .picture = s.history.first?.content else {fatalError("image")}
    s.restore(s.history[0]);precondition(board.availableType(from:[.tiff,.png]) != nil)
    let lines=Library.parse("[00:05.50][00:13.12]Вторая\n[00:02.03]Первая\n[01:23.456]Третья")
    precondition(lines.count==4 && lines[0].text=="Первая" && lines[1].at==5.5 && lines[3].at==83.456)
    let m=Music()
    m.update(["title":"Первый","artist":"Автор","durationMicros":70_000_000,"elapsedTimeMicros":5_000_000,"playing":true,"timestampEpochMicros":Date().addingTimeInterval(-3).timeIntervalSince1970*1e6],nil)
    precondition(abs(m.song.time()-8)<0.2)
    m.verse = .lines(lines,true)
    m.update(["title":"Следующий","artist":"Автор","durationMicros":190_000_000,"elapsedTimeMicros":3_000_000,"playing":false],nil)
    RunLoop.main.run(until:Date().addingTimeInterval(0.38))
    guard case .waiting=m.verse else {fatalError("stale lyrics")}
    precondition(m.song.time()==3)
    func settle(_ seconds:Double){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
    let r=Music()
    let red=NSImage(size:NSSize(width:8,height:8)),blue=NSImage(size:NSSize(width:8,height:8))
    func sample(_ color:NSColor)->Palette {
        let c=CGContext(data:nil,width:12,height:12,bitsPerComponent:8,bytesPerRow:48,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(color.cgColor);c.fill(CGRect(x:0,y:0,width:12,height:12))
        return Palette.sample(c.makeImage()!)
    }
    let warm=sample(.red),cool=sample(.blue)
    precondition(warm.hue<0.05 && cool.hue>0.6 && cool.hue<0.7 && sample(.black) == .neutral)
    let a=Song(title:"Alpha",artist:"A",album:"Red",image:red,palette:warm)
    let b=Song(title:"Beta",artist:"B",album:"Blue",image:blue,palette:cool)
    r.ingest(a);r.ingest(Song());r.ingest(Song(title:"Beta",artist:"A",album:"Red",image:red,palette:warm))
    settle(0.06);precondition(r.song.revision==1)
    r.ingest(b);settle(0.08)
    precondition(r.song.revision==2 && r.song.palette==cool && r.song.image===blue)
    var corrected=b;corrected.artist="B, гостевой артист";corrected.album="Deluxe";corrected.title=" BETA "
    r.ingest(corrected);r.ingest(a);settle(0.12);r.ingest(b);settle(0.34)
    precondition(r.song.revision==2 && r.song.title=="Beta")
    var early=b;early.image=red;early.palette=warm
    r.ingest(early);settle(0.07);precondition(r.song.image===blue)
    r.send("5");r.ingest(a);settle(0.09)
    precondition(r.song.revision==3 && r.song.direction == -1 && r.song.image===red)
    let rect=Island.trigger(NSRect(x:2560,y:0,width:1512,height:982),185,32)
    precondition(rect==NSRect(x:3223.5,y:950,width:185,height:32))
    precondition(!rect.contains(.init(x:3200,y:946)) && !rect.contains(.init(x:3420,y:959)))
    precondition(!rect.contains(.init(x:1280,y:1440)) && !rect.contains(.init(x:3316,y:910)))
    precondition(lines.activeIndex(at:0)==0 && lines.activeIndex(at:13.12)==2)
    for size in IslandSize.allCases {
        prefs.set(size.rawValue,forKey:"expandedSize")
        precondition(IslandSize.saved(in:prefs)==size)
        let start=Flight(notch:185,top:32,zoom:size.factor,phase:0)
        let end=Flight(notch:185,top:32,zoom:size.factor,phase:1)
        precondition(start.artSide==20 && start.artY==16 && start.artX == -107)
        precondition(abs(end.artSide-74*size.factor)<0.001 && end.artY==32+41*size.factor)
        for n in 0...100 {
            let f=Flight(notch:185,top:32,zoom:size.factor,phase:CGFloat(n)/100)
            precondition(f.artY-f.artSide/2>=32 || f.artX+f.artSide/2 <= -92.5)
            precondition(f.artX-f.artSide/2 > -size.width(for:185)/2+9)
        }
    }
    print("PASS: four saved sizes and 404 intermediate artwork positions")
    let ui=Island()
    ui.screen=NSScreen.screens.first{$0.safeAreaInsets.top>0}
    if let screen=ui.screen {
        ui.host=IslandHost(rootView:Root(island:ui,music:ui.music))
        ui.positionPanel()
        let fixed=ui.panel.frame
        ui.hover=true
        let edge=NSPoint(x:screen.frame.midX,y:screen.frame.maxY)
        for _ in 0..<20 {
            ui.evaluate(at:edge)
            precondition(ui.expanded && ui.panel.frame==fixed && ui.height>ui.top)
            ui.close(manual:false)
            precondition(!ui.expanded && ui.panel.frame==fixed)
        }
        let x=screen.frame.midX,y=screen.frame.maxY
        for dx in [-125.0,-107,-93,92.5,93,106,125] {
            ui.evaluate(at:NSPoint(x:x+dx,y:y-16))
            precondition(!ui.expanded && ui.panel.ignoresMouseEvents)
        }
        ui.evaluate(at:NSPoint(x:x,y:y-32.5))
        precondition(!ui.expanded)
        ui.evaluate(at:NSPoint(x:x,y:y-31.5))
        precondition(ui.expanded && ui.music.wanted)
        ui.close(manual:false);ui.hover=false;ui.evaluate(at:edge)
        precondition(!ui.expanded)
        precondition(ui.contentMounted)
        settle(0.48)
        precondition(!ui.contentMounted && ui.panel.frame==fixed)
        let delegate=AppDelegate(), menu=NSMenu()
        let previous=UserDefaults.standard.object(forKey:"expandedSize")
        defer { UserDefaults.standard.set(previous,forKey:"expandedSize") }
        for size in IslandSize.allCases {
            delegate.menuNeedsUpdate(menu)
            let choices=menu.item(withTitle:"Размер острова")!.submenu!
            precondition(choices.items.count==4)
            delegate.setSize(choices.items[size.rawValue])
            precondition(delegate.island.preferredSize==size && IslandSize.saved()==size)
            delegate.menuNeedsUpdate(menu)
            let selected=menu.item(withTitle:"Размер острова")!.submenu!.items.filter{$0.state == .on}
            precondition(selected.count==1 && selected[0].title==size.name)
        }
        print("PASS: all menu size actions, checkmarks, persistence, content retained through fade, stable window frame")
        print("PASS: 20 immediate close/reopen cycles at physical top edge, left + right wings excluded, bottom edge, hover disabled")
    }
    print("PASS: red, blue and neutral palettes, partial metadata, old track echo, early art, intentional skip back, top edge and external display, lyric timing")
    print("PASS: text, deduplication, restore, concealed, pause, limit, file URLs, image, shelf persistence and removal, timecodes, clock, song replacement")
 }
}
