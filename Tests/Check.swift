import SwiftUI
import Combine
@main struct Check {
 static func main() {
    precondition(EdgePolling.interval(global:false,near:false,expanded:false)==0.12)
    precondition(EdgePolling.interval(global:true,near:true,expanded:false)==0.45)
    precondition(EdgePolling.interval(global:true,near:false,expanded:false)==1.75)
    let fresh=Options.initial(forPublicInstall:true),local=Options.initial(forPublicInstall:false)
    precondition(fresh[.music] && fresh[.shelf] && !fresh[.clipboard] && !fresh[.codex] && !fresh[.airpods] && !fresh[.phone] && !fresh[.spectrum] && !fresh[.keys])
    precondition(local[.clipboard] && local[.codex] && local[.airpods])
    print("PASS: privacy-friendly fresh public defaults; local settings remain unchanged")
    var broken=Options();broken.duration = -8;broken.bounce=99;broken.hue = .nan;broken.style="invalid";broken[.music]=false;broken[.shelf]=false;broken[.clipboard]=false
    let repaired=broken.sanitized()
    precondition(repaired.duration==0.22 && repaired.bounce==0.26 && repaired.hue==0.71 && repaired.style==Style.adaptive.rawValue && repaired[.music])
    let nowTest=Date();let untrusted=Song(title:"Malformed",duration:.nan,elapsed:.infinity,stamp:nowTest,rate:.nan,playing:true)
    precondition(untrusted.time(nowTest)==0 && Song.safeDuration(.infinity)==0 && Song.safeDuration(-10)==0)
    let future=Song(title:"Future",duration:200,elapsed:20,stamp:nowTest.addingTimeInterval(60),rate:1,playing:true)
    precondition(future.time(nowTest)==20)
    print("PASS: invalid saved animation options and non-finite media timestamps fail safely")
    for i in 0..<72 {let hue=Double(i)/72;let ink=Palette(hue:hue,saturation:0.9).ns
        precondition(Palette.contrast(ink,against:NSColor(srgbRed:0.16,green:0.16,blue:0.16,alpha:1))>=4.5)
    }
    precondition(YandexControl.upcomingLabel("Далее в очереди") && YandexControl.upcomingLabel("Up next") && !YandexControl.upcomingLabel("Сейчас играет"))
    precondition(YandexControl.trackPart("Трек Demo",artist:false)=="Demo" && YandexControl.trackPart("Artist Demo",artist:true)=="Demo" && YandexControl.trackPart("Play",artist:false)==nil)
    print("PASS: contrast-safe accents and strict queue labels")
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
    s.reorder([files[0]],at:files[1],after:true)
    precondition(Storage(board,prefs).files==Array(files.reversed()))
    s.reorder([files[0]],at:files[1],after:false)
    precondition(s.files==files)
    for z in IslandSize.allCases.map(\.factor) {
        for (index,x) in [-109,0,109].enumerated() {
            precondition(DropChoice.locate(CGPoint(x:CGFloat(x)*z,y:32+100*z),top:32,zoom:z)?.rawValue==index)
        }
        precondition(DropChoice.locate(CGPoint(x:170*z,y:45),top:32,zoom:z)==nil)
    }
    print("PASS: file action hit areas at four sizes and shelf ordering across launches")
    let disabledStore=Storage(board,prefs)
    precondition(disabledStore.copyFiles(s.files) && disabledStore.history.isEmpty)
    precondition(s.copyFiles(s.files))
    let paste=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as! [URL]
    precondition(paste==files)
    for url in paste {
        let out=dir.appendingPathComponent(url.lastPathComponent)
        try! FileManager.default.copyItem(at:url,to:out)
        precondition(FileManager.default.contentsEqual(atPath:url.path,andPath:out.path))
    }
    s.select(files[0],extend:false);s.select(files[1],extend:true)
    precondition(s.exportURLs==files)
    s.exported(files,.copy);precondition(s.files==files)
    s.cleanOnDrop=true;s.exported(files,[]);precondition(s.files==files)
    s.exported([file],.copy);precondition(s.files==[files[1]] && s.selected==[files[1]])
    s.undo();precondition(s.files==files && s.removed.isEmpty)
    precondition(files.allSatisfy{FileManager.default.fileExists(atPath:$0.path)})
    s.select(files[1],extend:false)
    let additional=dir.appendingPathComponent("new.txt")
    s.remove(files[1]);s.add([additional]);s.undo()
    precondition(s.files==[additional,files[0],files[1]] && s.selected==[files[1]])
    precondition(Storage(board,prefs).files==s.files)
    s.remove(additional)
    print("PASS: group select, cancelled and successful exports, undo with original order, new files, selection and persistence")
    s.clear()
    print("PASS: NSDraggingItem, file URL pasteboard, shelf import and export, two identical copies")
    let img=NSImage(size:NSSize(width:8,height:8));img.lockFocus();NSColor.blue.setFill();NSRect(x:0,y:0,width:8,height:8).fill();img.unlockFocus()
    board.clearContents();board.writeObjects([img]);s.check()
    guard case .picture = s.history.first?.content else {fatalError("image")}
    s.restore(s.history[0]);precondition(board.availableType(from:[.tiff,.png]) != nil)
    let lines=Library.parse("[00:05.50][00:13.12]Вторая\n[00:02.03]Первая\n[01:23.456]Третья")
    precondition(lines.count==4 && lines[0].text=="Первая" && lines[1].at==5.5 && lines[3].at==83.456)
    var opts=Options();opts.folder=dir
    for (name,value) in [("taxi","Едет 8 мин белый А123ВС77"),("lavka","Сборка 14 мин"),("samokat","В пути 6 мин"),("food","В пути 35 мин")] {
        try! value.write(to:dir.appendingPathComponent(name+".txt"),atomically:true,encoding:.utf8)
    }
    let testOrders=Orders.scan(opts)
    precondition(testOrders.count==4 && testOrders.contains{$0.detail.contains("А123ВС77") && $0.detail.contains("белый")})
    opts[.taxi]=false;precondition(Orders.scan(opts).count==3)
    precondition(Orders.parse("Самокат заказ доставлен 3 мин",source:"",options:opts)==nil)
    precondition(Orders.parse("Лавка 10 мин",source:"",options:opts,stamp:Date().addingTimeInterval(-1200))==nil)
    for (event,label) in [("task_started","В работе"),("task_complete","Готово"),("request_user_input","Нужен ответ"),("turn_aborted","Остановлено")] {
        let line=try! JSONSerialization.data(withJSONObject:["type":"event_msg","payload":["type":event]])
        precondition(CodeWatch.state(line)==label)
    }
    let eventDir=dir.appendingPathComponent("codex")
    try! FileManager.default.createDirectory(at:eventDir,withIntermediateDirectories:true)
    let watch=CodeWatch(base:eventDir)
    func writeEvents(_ n:Int,_ events:[String],_ age:Double){
        let log=eventDir.appendingPathComponent("session-\(n).jsonl")
        let data=events.map{event in
            let body=event=="task_complete" ? String(repeating:"x",count:70000):""
            return #"{"type":"event_msg","payload":{"type":"\#(event)","message":"\#(body)"}}"#
        }.joined(separator:"\n")
        try! data.write(to:log,atomically:false,encoding:.utf8)
        try! FileManager.default.setAttributes([.modificationDate:Date().addingTimeInterval(-age)],ofItemAtPath:log.path)
    }
    writeEvents(1,["task_started"],12);writeEvents(2,["task_aborted"],11)
    precondition(watch.read().first?.running==true)
    writeEvents(1,["task_started","task_complete"],10)
    precondition(watch.read().first?.detail=="Готово")
    writeEvents(1,["task_started","request_user_input","token_count"],9)
    precondition(watch.read().first?.detail=="Нужен ответ")
    writeEvents(1,["request_user_input","request_user_input_response"],8)
    writeEvents(2,["task_started"],7)
    precondition(watch.read().first?.detail=="В работе · 2")
    writeEvents(2,["task_complete"],6)
    precondition(watch.read().first?.detail=="В работе")
    writeEvents(1,["turn_aborted"],5)
    precondition(watch.read().first?.detail=="Остановлено")
    writeEvents(1,["task_started"],4)
    precondition(watch.read().first?.running==true)
    writeEvents(1,["unrelated"],3)
    precondition(watch.read().first?.running==false)
    writeEvents(1,["task_started"],2)
    precondition(watch.read().first?.running==true)
    writeEvents(1,[],1)
    precondition(watch.read().first?.running==false)
    print("PASS: cleared or overwritten Codex session discards obsolete busy state")
    print("PASS: live Codex file changes, large completion, wait, resume, concurrent sessions and cancellation")
    let pods=Data(#"{"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro":{"device_batteryLevelLeft":"87%","device_batteryLevelRight":"80%","device_batteryLevelCase":"68%"}}]}]}"#.utf8)
    precondition(Hardware.pods(pods,name:"Different AirPods").isEmpty)
    precondition(Hardware.pods(pods).contains("Кейс 68%"))
    precondition(Updates.version("v1.2.3")=="1.2.3" && Updates.version("v1.1-beta")==nil)
    func signal(_ hz:Double)->[Float]{
        let samples=(0..<2200).map{Float(sin(Double($0)*2*Double.pi*hz/48000)*0.25)}
        return samples.withUnsafeBufferPointer{Bands(48000).consume($0)!}
    }
    let bass=signal(60),high=signal(9000)
    precondition(bass[0]>high[0] && high[4]>bass[4] && signal(0).allSatisfy{$0<0.15})
    print("PASS: four order feeds, ETA expiry, plate, module filter, AirPods format, Codex events, five audio bands, release version")
    s.clearHistory()
    put("Тест Закрепления");let pin=s.history[0];s.pin(pin)
    for n in 0..<45 {put("строка \(n)")}
    put("https://example.com")
    precondition(s.history.count==40 && s.filter("",.all).first?.id==pin.id)
    precondition(s.filter("закреп",.text).count==1 && s.filter("example",.link).count==1 && s.filter("",.files).isEmpty)
    s.excluded=["org.example.private"]
    board.clearContents();board.setString("sensitive",forType:.string);board.setString("org.example.private",forType:.init("org.nspasteboard.source"));s.check()
    precondition(s.filter("sensitive",.all).isEmpty)
    s.forget(pin.id);precondition(s.pinned.isEmpty && Storage(board,prefs).history.isEmpty)
    s.clearHistory()
    print("PASS: search, type filters, pin eviction protection, excluded source and volatile history")
    let m=Music()
    m.update(["title":"Первый","artist":"Автор","durationMicros":70_000_000,"elapsedTimeMicros":5_000_000,"playing":true,"timestampEpochMicros":Date().addingTimeInterval(-3).timeIntervalSince1970*1e6],nil)
    precondition(abs(m.song.time()-8)<0.2)
    m.verse = .lines(lines,true)
    m.update(["title":"Следующий","artist":"Автор","durationMicros":190_000_000,"elapsedTimeMicros":3_000_000,"playing":false],nil)
    RunLoop.main.run(until:Date().addingTimeInterval(0.38))
    guard case .waiting=m.verse else {fatalError("stale lyrics")}
    precondition(m.song.time()==3)
    func settle(_ seconds:Double){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
    let idle=Music()
    precondition(!idle.showsCompactPlayer)
    idle.ingest(Song(title:"Demo",playing:true))
    precondition(idle.showsCompactPlayer)
    idle.ingest(Song(title:"Demo",playing:false))
    precondition(!idle.showsCompactPlayer && idle.song.title=="Demo")
    idle.ingest(Song(title:"Demo",playing:true))
    precondition(idle.showsCompactPlayer)
    idle.ingest(Song());settle(0.10)
    precondition(idle.showsCompactPlayer)
    idle.ingest(Song(title:"Demo",playing:true));settle(1.05)
    precondition(idle.showsCompactPlayer)
    idle.failed=true
    precondition(!idle.showsCompactPlayer)
    idle.failed=false;idle.ingest(Song());settle(1.20)
    precondition(!idle.showsCompactPlayer && idle.song.title.isEmpty)
    print("PASS: idle, play, pause, resume, track gap, bridge failure and stop")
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
    r.ingest(corrected);r.ingest(a);settle(0.025);r.ingest(b);settle(0.34)
    precondition(r.song.revision==2 && r.song.title=="Beta")
    var early=b;early.image=red;early.palette=warm
    r.ingest(early);settle(0.07);precondition(r.song.image===blue)
    r.send("5");r.ingest(a);settle(0.09)
    precondition(r.song.revision==3 && r.song.direction == -1 && r.song.image===red)
    // Real packet order: new title + old record, temporary loss of the
    // player, same cover again, corrected record 539 ms after the title.
    let live=Music()
    var one=a,two=b
    one.duration=143;two.duration=124
    live.ingest(one)
    var partial=one;partial.title=two.title;partial.duration=124;partial.elapsed=0.4
    live.send("4");live.ingest(partial);settle(0.055)
    live.ingest(Song());settle(0.07);live.ingest(partial);settle(0.2)
    precondition(live.song.revision==1 && live.song.id==one.id)
    live.ingest(two);settle(0.045)
    precondition(live.song.id==two.id && live.song.image===blue && live.song.revision==2)
    live.send("4");live.send("5");live.send("5")
    precondition(live.skipCount==4)
    var back=two;back.title=one.title;back.duration=143
    live.ingest(back);settle(0.048)
    precondition(live.song.id==one.id && live.song.image===red && live.song.direction == -1)
    live.ingest(one);settle(0.08)
    precondition(live.song.revision==3)
    print("PASS: real 539 ms metadata split, repeated skips, cached return, no duplicate transition")
    // A previous-track burst can publish only the title for >190 ms.
    // The superseded packet must never become a separate visible track.
    let sparse=Music()
    sparse.ingest(one)
    sparse.send("5");sparse.ingest(Song(title:"Interim",playing:true))
    settle(0.30)
    precondition(sparse.song.id==one.id && sparse.song.duration==143)
    sparse.send("5");sparse.ingest(Song(title:two.title,playing:true));settle(0.27)
    precondition(sparse.song.revision==1)
    sparse.ingest(two);settle(0.09)
    precondition(sparse.song.id==two.id && sparse.song.revision==2 && sparse.song.duration==124)
    sparse.ingest(Song(title:"Unknown duration"));settle(0.75)
    precondition(sparse.song.title=="Unknown duration" && sparse.song.artist.isEmpty)
    print("PASS: title-only packets stay pending during skip bursts and eventually fall back")
    let sameTitle=Music()
    sameTitle.ingest(one)
    var coverVersion=two;coverVersion.title=one.title
    sameTitle.send("4");sameTitle.ingest(coverVersion);settle(0.12)
    precondition(sameTitle.song.revision==2 && sameTitle.song.artist==two.artist && sameTitle.song.image===blue)
    print("PASS: separate recordings with identical titles get a new synchronized transition")
    let delayed=Music()
    delayed.ingest(a)
    var stale=b;stale.image=red;stale.palette=warm
    delayed.ingest(stale);settle(0.37)
    precondition(delayed.song.title==b.title && delayed.song.image==nil)
    let id=delayed.song.revision
    delayed.ingest(b)
    precondition(delayed.song.image===blue && delayed.song.revision==id)
    settle(0.29);precondition(delayed.song.image===blue)
    var controls=Options()
    var written=0
    func event(_ key:Int,_ flags:NSEvent.ModifierFlags=[],hidden:Bool=false,fail:Bool=false)->Badge? {
        MediaControl.resolve(key,flags:flags,options:controls,hidden:hidden){key,fine in
            written+=1
            if fail{return nil}
            return key == .mute ? 0:Double(key.next(0.5,fine ? 1/64:1/16))
        }
    }
    precondition(event(0)==nil && event(2)==nil && written==0)
    controls[.keys]=true
    precondition(event(0)?.level==0.5625 && event(1)?.level==0.4375 && event(7)?.level==0)
    precondition(event(2)?.level==0.5625 && event(3)?.level==0.4375 && event(0,[.shift,.option])?.level==0.515625)
    precondition(event(0,[.option])==nil && event(2,hidden:true)==nil && event(16)==nil && written==6)
    controls[.brightness]=false
    precondition(event(3)==nil && written==6 && event(0,fail:true)==nil && written==7)
    precondition(controls[.quietBluetooth] && MediaControl.louder.next(1,1/16)==1 && MediaControl.dimmer.next(0,1/16)==0)
    print("PASS: synchronous HUD, system-only fallback, disabled controls, fine steps, fullscreen, silent Bluetooth default, immediate late artwork")
    let quiet=Music()
    let now=Date().addingTimeInterval(-20)
    let initial=Song(title:"Clock",artist:"Demo",duration:180,elapsed:20,stamp:now,rate:1,playing:true)
    quiet.ingest(initial)
    var publications=0
    let observer=quiet.$frame.dropFirst().sink{_ in publications+=1}
    for i in 1...100 {
        var snapshot=initial;snapshot.stamp=now.addingTimeInterval(Double(i)*0.1);snapshot.elapsed+=Double(i)*0.1
        quiet.ingest(snapshot)
    }
    precondition(publications==0)
    precondition(quiet.relativeSeekTarget(5,revision:quiet.song.revision,now:now.addingTimeInterval(30))==55)
    precondition(quiet.relativeSeekTarget(-500,revision:quiet.song.revision,now:now)==0)
    precondition(quiet.relativeSeekTarget(500,revision:quiet.song.revision,now:now)==180)
    precondition(quiet.relativeSeekTarget(5,revision:quiet.song.revision+1,now:now)==nil)
    var jumped=initial;jumped.elapsed=70;quiet.ingest(jumped)
    precondition(publications==1 && quiet.song.elapsed==70)
    var paused=jumped;paused.playing=false;quiet.ingest(paused)
    precondition(publications==2 && !quiet.song.playing)
    withExtendedLifetime(observer){}
    print("PASS: duplicate playback snapshots do not invalidate views; seeking and pausing still publish")
    let seekModel=Music();var original=Song(title:"Position",artist:"Demo",duration:200,elapsed:20,playing:false)
    seekModel.ingest(original);let seekRev=seekModel.song.revision
    seekModel.seekAbsolute(150,revision:seekRev)
    precondition(seekModel.presentationTime()==150)
    seekModel.ingest(original);precondition(seekModel.presentationTime()==150 && seekModel.seekPreview != nil)
    seekModel.seekAbsolute(50,revision:seekRev);seekModel.seekAbsolute(180,revision:seekRev)
    original.elapsed=50;seekModel.ingest(original)
    precondition(seekModel.presentationTime()==180 && seekModel.seekPreview != nil)
    original.elapsed=180;seekModel.ingest(original)
    precondition(seekModel.seekPreview==nil && seekModel.song.elapsed==180)
    seekModel.seekAbsolute(0,revision:seekRev);original.elapsed=0;seekModel.ingest(original)
    precondition(seekModel.seekPreview==nil && seekModel.song.elapsed==0)
    seekModel.seekAbsolute(190,revision:seekRev);seekModel.ingest(Song(title:"Other",duration:100));settle(0.35)
    precondition(seekModel.seekPreview==nil && seekModel.song.title=="Other")
    let input=ScrubSurface(frame:NSRect(x:0,y:0,width:200,height:20))
    input.revision=7;input.duration=200
    var previews=[Double](),ends=[Double?](),started=0,endedRevision=0
    input.begin={started+=1};input.preview={previews.append($0)};input.finish={target,revision in ends.append(target);endedRevision=revision}
    func pointer(_ type:NSEvent.EventType,_ x:CGFloat)->NSEvent {
        NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:10),modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    }
    input.mouseDown(with:pointer(.leftMouseDown,40));input.mouseDragged(with:pointer(.leftMouseDragged,160));input.mouseDragged(with:pointer(.leftMouseDragged,-20));input.mouseUp(with:pointer(.leftMouseUp,240))
    precondition(started==1 && previews==[40,160,0] && ends==[200] && endedRevision==7)
    input.mouseDown(with:pointer(.leftMouseDown,100));input.revision=8;input.mouseDragged(with:pointer(.leftMouseDragged,150));input.mouseUp(with:pointer(.leftMouseUp,150))
    precondition(ends.count==2 && ends.last! == nil && endedRevision==7)
    input.setAccessibilityValue(NSNumber(value:75));precondition(ends.last! == 75 && endedRevision==8)
    print("PASS: native input click, drag, edge clamping, interrupted song, exact AX seek and stale/rapid seek acknowledgements")
    let deck=Music()
    deck.lookup={title,_,_ in
        if title=="Slow" {try? await Task.sleep(nanoseconds:350_000_000)}
        return .lines([Lyric(id:0,at:0,text:title)],true)
    }
    deck.ingest(a);deck.wanted=true;settle(0.05)
    deck.ingest(b);settle(0.14)
    guard case .lines(let fresh,_)=deck.verse,case .lines(let former,_)=deck.prior?.verse else{fatalError("frames")}
    precondition(fresh[0].text=="Beta" && former[0].text=="Alpha" && deck.prior?.song.image===red && deck.song.image===blue)
    var slow=a;slow.title="Slow"
    deck.ingest(slow);settle(0.14)
    guard case .loading=deck.verse else{fatalError("old words visible")}
    var fast=b;fast.title="Fast"
    deck.ingest(fast);settle(0.41)
    guard case .lines(let finalLines,_)=deck.verse else{fatalError("out of order")}
    precondition(deck.song.title=="Fast" && finalLines.first?.text=="Fast" && deck.song.revision==4)
    settle(0.23);precondition(deck.prior==nil)
    let echo=Music()
    echo.lookup=deck.lookup
    echo.ingest(a);echo.wanted=true;settle(0.06)
    slow.image=blue;slow.palette=cool
    echo.ingest(slow);settle(0.15)
    echo.ingest(a);settle(0.025);echo.ingest(slow);settle(0.32)
    guard case .lines(let recovered,_)=echo.verse else{fatalError("echo interrupted current lookup")}
    precondition(echo.song.revision==2 && recovered.first?.text=="Slow")
    print("PASS: delayed lyrics survive a transient echo of the old track")
    for n in 0...120 {
        let beat=TrackBeat.sample(elapsed:Double(n)/240,options:Options(),direction:1,reduced:false)
        precondition(abs(beat.oldAlpha+beat.newAlpha-1)<0.00001 && min(beat.oldAlpha,beat.newAlpha)>=0 && beat.arrival<1.17 && beat.arrival>=0)
    }
    print("PASS: synchronized song, cover, artist and lyrics; superseded lookup; settling and spring limits")
    let middle=TrackBeat.sample(elapsed:0.4*0.88*0.22,options:Options(),direction:-1,reduced:false)
    precondition(abs(middle.newAlpha-0.5)<0.001 && abs(middle.oldAlpha-0.5)<0.001)
    for p in Preset.allCases {
        let o=p.apply(Options());precondition(o.duration>0.22 && o.closeDelay>0.08 && p.apply(o)==o)
    }
    precondition(Opening.drag.factor<Opening.click.factor && Opening.click.factor<Opening.hover.factor)
    print("PASS: non-blank overlap, three motion presets, source-specific timing")
    precondition(YandexControl.checked("0")==false && YandexControl.checked(NSNumber(value:1))==true && YandexControl.checked("2")==nil)
    precondition(YandexControl.waveTitle(["Плеер","Тест"],sliders:2)=="Тест")
    precondition(YandexControl.waveTitle(["Два","Названия"],sliders:2)==nil)
    precondition(YandexControl.waveTitle(["Тест"],sliders:0)==nil)
    let held=Music()
    held.playerRunning={true}
    held.ingest(Song(title:"На паузе",artist:"Тест",duration:225,elapsed:72,playing:false))
    held.ingest(Song());settle(1.18)
    precondition(held.song.title=="На паузе" && held.song.time()==72 && !held.showsCompactPlayer)
    held.playerRunning={false};held.playerClosed();settle(1.18)
    precondition(held.song.key.isEmpty)
    print("PASS: paused session retention, app termination, Wave title selection, ambiguity rejection")
    let likeModel=Music()
    var replies=[(Bool?,String)->Void](),requests=[Bool?]()
    likeModel.likeRequest={_,_,desired,reply in requests.append(desired);replies.append(reply)}
    likeModel.song=Song(title:"Alpha",artist:"First",revision:1)
    likeModel.refreshLike()
    likeModel.refreshLike(toggle:true)
    likeModel.refreshLike(toggle:true)
    precondition(requests.count==2 && requests[0]==nil && requests[1]==true)
    replies[1](true,"ok");replies[0](false,"old")
    precondition(likeModel.liked==true)
    likeModel.refreshLike();replies[2](nil,"temporary")
    precondition(likeModel.liked==true)
    likeModel.refreshLike(toggle:true);precondition(requests[3]==false)
    likeModel.song=Song(title:"Beta",artist:"Second",revision:2)
    likeModel.refreshLike();replies[4](true,"ok");replies[3](false,"old")
    precondition(likeModel.liked==true)
    likeModel.song=Song(title:"Beta",artist:"Second",album:"New metadata",revision:2)
    precondition(likeModel.liked==true)
    likeModel.playerClosed();precondition(likeModel.liked==nil)
    likeModel.stop()
    let menuModel=AppDelegate()
    menuModel.island.options[.music]=true
    menuModel.island.music.stopped=true
    menuModel.showQueue()
    precondition(menuModel.island.expanded && menuModel.island.section == .music && menuModel.island.queueOpen)
    menuModel.island.open(.shelf)
    precondition(!menuModel.island.queueOpen)
    menuModel.showQueue();menuModel.island.close()
    precondition(!menuModel.island.queueOpen)
    print("PASS: queue in the menu dismisses on tab change and collapse")
    print("PASS: fixed favorite on unknown state, double-click, delayed reply, probe failure, skip and metadata changes")
    precondition(YandexControl.heartLabel("Мне нравится") && YandexControl.heartLabel("Like"))
    precondition(!YandexControl.heartLabel("Не нравится") && !YandexControl.heartLabel("Dislike"))
    let wave=["Трек Курточка","Артист Моя Мишель","Артист ЛСП"]
    precondition(YandexControl.uniqueTrack(wave)=="Трек Курточка")
    precondition(YandexControl.uniqueTrack(wave+["Трек Из очереди"])==nil)
    precondition(YandexControl.uniqueTrack(["Артист ЛСП"])==nil)
    precondition(YandexControl.matches(labels:wave.map{$0.lowercased()},title:"Курточка",artist:"Моя Мишель, ЛСП"))
    print("PASS: current track link, multiple artists and ambiguous adjacent queue rows")
    let heart=["трек проверка","артист группа","нравится"]
    precondition(YandexControl.matches(labels:heart,title:"Проверка",artist:"Группа"))
    precondition(!YandexControl.matches(labels:heart,title:"Другая",artist:"Группа"))
    precondition(!YandexControl.matches(labels:heart,title:"Проверка",artist:"Чужой"))
    let names=["воспроизведение","предыдущая песня","воспроизведение","следующая песня","очередь воспроизведения"]
    precondition(YandexControl.Action.index(names,for:.toggle)==2)
    precondition(YandexControl.Action.index(names,for:.previous)==1 && YandexControl.Action.index(names,for:.next)==3)
    precondition(YandexControl.Action.index(["previous","pause","next"],for:.toggle)==1)
    precondition(YandexControl.Action.index(["воспроизведение","следующая песня"],for:.toggle)==nil)
    print("PASS: localized Yandex controls, unrelated play buttons excluded")
    let islandCheck=Island()
    islandCheck.options[.inlineActivity]=true
    let busy=Badge(id:"code",icon:"terminal.fill",title:"Codex",detail:"В работе",tint:.mint)
    let ride=Badge(id:"order.taxi",icon:"car.fill",title:"Такси",detail:"5 мин",tint:.yellow)
    islandCheck.replace("code",[busy]);islandCheck.replace("order.",[ride])
    precondition(islandCheck.compactActivity==ride && busy.running)
    islandCheck.nextCard();precondition(islandCheck.compactActivity==busy)
    islandCheck.replace("order.",[]);precondition(islandCheck.currentCard==busy)
    var feeds=Options();feeds[.phone]=true
    let privacy=LiveActivities.entry(identifier:LiveActivities.marker+LiveActivities.privacyAgent,title:"Система",fields:["5 приложений"])!
    let timer=LiveActivities.entry(identifier:"live-activity-pill-com.example.timer",title:"Таймер",fields:["01:39","Развернуто","01:39"])!
    let race=LiveActivities.entry(identifier:"live-activity-pill-net.example.sport",title:"Футбол",fields:["2 – 1","Expanded"])!
    precondition(LiveActivities.entry(identifier:"com.apple.menuextra.clock",title:"Часы",fields:["03:56"])==nil)
    precondition(LiveActivities.entry(identifier:"av-module-pill-id",title:"Звук",fields:[])==nil)
    let native=LiveActivities.cards([privacy,timer,race,race],options:feeds)
    precondition(native.count==3 && native.first?.compactText=="01:39" && native.last?.detail=="2 – 1")
    precondition(Set(native.map(\.id)).count==3)
    feeds[.systemLive]=true
    precondition(LiveActivities.cards([privacy],options:feeds).count==1)
    feeds[.phone]=false
    precondition(LiveActivities.cards([privacy,race],options:feeds).isEmpty)
    islandCheck.replace("live.",native)
    precondition(islandCheck.currentCard==busy && islandCheck.cards.count==4)
    islandCheck.nextCard()
    let page=islandCheck.currentCard?.id
    islandCheck.replace("live.",native)
    precondition(islandCheck.currentCard?.id==page)
    islandCheck.replace("live.",[])
    precondition(islandCheck.currentCard==busy)
    print("PASS: system Live Activity IDs, unknown app, multi-activity, privacy indicators, timer, removal and fallback")
    let imminent=Badge(id:"live.1",icon:"timer",title:"Таймер",detail:"00:39",tint:.orange,appID:"clock")
    let arrived=Badge(id:"order.taxi",icon:"car.fill",title:"Такси",detail:"На месте",tint:.yellow)
    let reply=Badge(id:"code",icon:"",title:"Codex",detail:"Нужен ответ",tint:.yellow)
    precondition(imminent.priority<arrived.priority && arrived.priority<reply.priority && reply.priority<ride.priority && ride.priority<busy.priority)
    islandCheck.replace("live.",[imminent]);precondition(islandCheck.currentCard==imminent)
    islandCheck.nextCard();precondition(islandCheck.currentCard==busy)
    islandCheck.replace("live.",[]);precondition(islandCheck.currentCard==busy)
    precondition(CodeWatch.state(Data(#"{"type":"event_msg","payload":{"type":"turn_failed"}}"#.utf8))=="Ошибка")
    print("PASS: timer, arrival, reply and active ride priority, explicit selection and error state")
    let doneCode=Badge(id:"code",icon:"terminal.fill",title:"Codex",detail:"Готово",tint:.green)
    islandCheck.replace("code",[doneCode])
    precondition(islandCheck.hud==doneCode)
    islandCheck.replace("code",[busy])
    precondition(islandCheck.hud==nil && islandCheck.compactActivity?.running==true)
    let ring=TaskRingView(frame:NSRect(x:0,y:0,width:21,height:21))
    precondition(ring.arc.anchorPoint==CGPoint(x:0.5,y:0.5) && ring.arc.position==CGPoint(x:10.5,y:10.5))
    ring.frame.size=NSSize(width:30,height:30);ring.layout()
    precondition(ring.arc.position==CGPoint(x:15,y:15))
    print("PASS: Codex completion immediately superseded by next task, ring pivot and resize")
    let smallHeight=islandCheck.height
    islandCheck.flash(Badge(id:"level",icon:"sun.max.fill",title:"Яркость",detail:"50%",tint:.yellow,level:0.5),seconds:0.05)
    precondition(islandCheck.height>smallHeight)
    islandCheck.flash(Badge(id:"level",icon:"speaker.fill",title:"Громкость",detail:"75%",tint:.white,level:0.75),seconds:0.20)
    settle(0.09);precondition(islandCheck.hud?.level==0.75)
    settle(0.15);precondition(islandCheck.hud==nil && islandCheck.compactActivity==busy && islandCheck.height==smallHeight)
    print("PASS: inline activity, page selection, HUD replacement, timeout and restore")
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
    for size in IslandSize.allCases {
        let w=size.width(for:185)
        for (closed,offset) in [(CGFloat(185),Flight.parkingInset),(262,0),(323,-Flight.liveInset)] {
            for n in 0...100 {
                let t=CGFloat(n)/100
                let f=Flight(notch:185,top:32,zoom:size.factor,phase:t)
                let edge=(closed+(w-closed)*t)/2-10
                let tilt=3.5*f.bend*CGFloat.pi/180
                let scale:CGFloat=offset>0 ? t:1
                let extent=f.artSide*scale*(cos(tilt)+sin(tilt))/2
                precondition(abs(f.artX+offset*(1-t))+extent<=edge)
                let barOffset=offset>0 ? offset*(1-t):0
                precondition(f.meterX-barOffset+11.5*scale*(1+(size.factor-1)*t)<=edge)
                let reveal=Reveal.Layer.page.amount(t)
                if reveal>0 {
                    let titleStart = -76*size.factor*(0.94+0.06*reveal)
                    precondition(f.artX+offset*(1-t)+extent<titleStart)
                }
            }
        }
    }
    print("PASS: artwork and meter remain within the moving sides in 1212 positions")
    for size in IslandSize.allCases {
        for page:CGFloat in [132,181,280] {
            var last=CGSize.zero
            for n in 0...400 {
                let t=CGFloat(n)/400
                let dx=(size.width(for:185)-185)*t
                let dy=(ceil(page*size.factor)+46)*t
                let shape=ShellBoundary(width:185+dx,height:32+dy,radius:12+12*t,camera:CGSize(width:185,height:32))
                let path=shape.path(in:CGRect(x:0,y:0,width:536,height:500))
                if path.isEmpty {precondition(dx<=0.45);continue}
                let box=path.boundingRect
                precondition(box.width>=last.width && box.height>=last.height && abs(box.midX-268)<0.001)
                for side:CGFloat in [-1,1] {
                    let center=CGFloat(268)
                    precondition(path.contains(CGPoint(x:center+side*92.5,y:16)))
                }
                if dx<2 {precondition(box.height<32.8)}
                last=box.size
            }
        }
    }
    print("PASS: synchronized camera contour across 4812 samples including tall pages")
    for notch:CGFloat in [158,185,210] {
        for size in IslandSize.allCases {
            let model=Island()
            model.screen=NSScreen.screens.first{$0.safeAreaInsets.top>0}
            model.notch=notch;model.top=32
            if model.screen != nil {
                precondition(model.height==model.top && model.width==notch)
                for n in 1...100 {
                    let t=CGFloat(n)/100
                    let w=model.width+(size.width(for:notch)-model.width)*t
                    let h=model.height+132*size.factor*t
                    let shell=ShellBoundary(width:w,height:h,radius:12+12*t,camera:CGSize(width:notch,height:32))
                    let path=shell.path(in:CGRect(x:0,y:0,width:536,height:500))
                    for sign:CGFloat in [-1,1] {
                        let edge=268+sign*path.boundingRect.width/2
                        precondition(path.contains(CGPoint(x:268+sign*(notch/2-21),y:31.9)))
                        precondition(path.contains(CGPoint(x:268+sign*(notch/2-0.1),y:16)))
                        precondition(abs(path.boundingRect.midX-268)<0.001)
                        precondition(!path.contains(CGPoint(x:edge-sign*2,y:path.boundingRect.height/2)))
                        precondition(!path.contains(CGPoint(x:edge-sign*9,y:path.boundingRect.height-0.1)))
                    }
                }
            }
        }
    }
    print("PASS: rounded shoulders and lower arcs throughout retraction at all four sizes")
    let parkedIsland=Island()
    precondition(parkedIsland.parked && parkedIsland.width==parkedIsland.notch)
    parkedIsland.music.song=Song(title:"Test",artist:"Artist",playing:true)
    precondition(!parkedIsland.parked && parkedIsland.width>parkedIsland.notch)
    parkedIsland.concealed=true
    precondition(parkedIsland.parked && parkedIsland.width==parkedIsland.notch)
    parkedIsland.pinned=true;parkedIsland.open()
    precondition(!parkedIsland.parked && parkedIsland.height==parkedIsland.top+parkedIsland.unfoldedHeight)
    parkedIsland.music.song=Song(title:"Test",duration:120,revision:7)
    parkedIsland.beginScrub();parkedIsland.close();parkedIsland.open()
    parkedIsland.finishScrub(74,revision:7)
    precondition(parkedIsland.music.seekPreview==nil)
    parkedIsland.close();parkedIsland.open(.shelf)
    precondition(parkedIsland.contentMounted && parkedIsland.section == .shelf)
    parkedIsland.close()
    for layer in Reveal.Layer.allCases {
        precondition(layer.amount(-0.2)==0 && layer.amount(1.2)==1)
        var previous:CGFloat=0
        for n in 0...100 {
            let p=CGFloat(n)/100
            let current=layer.amount(p)
            precondition(current>=previous && current-previous<0.04)
            precondition(abs(current-layer.amount(1-CGFloat(100-n)/100))<0.0001)
            previous=current
        }
    }
    print("PASS: parked and hidden camera bounds, interrupted retraction, continuous layer motion")
    // Options persist in the check executable's preferences across runs.
    // Always start the edge test with zero hover delay and restore the suite.
    let savedOptions=UserDefaults.standard.object(forKey:"options2")
    defer {UserDefaults.standard.set(savedOptions,forKey:"options2")}
    let ui=Island();ui.pressedButtons={0}
    ui.options=Options()
    ui.screen=NSScreen.screens.first{$0.safeAreaInsets.top>0}
    if let screen=ui.screen {
        let pacing=MotionPacer()
        pacing.prepare(screen);precondition(!pacing.active)
        pacing.request(screen,duration:0.14);precondition(pacing.active)
        settle(0.35);precondition(!pacing.active)
        pacing.stop()
        print("PASS: display link prepared paused, active during motion, suspended after settling")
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
        // The animation completion dispatch runs on the main queue. Allow a
        // bounded scheduling margin on loaded hardware without changing motion.
        let settleDeadline=ProcessInfo.processInfo.systemUptime+ui.settle+0.20
        while ui.contentMounted && ProcessInfo.processInfo.systemUptime<settleDeadline {settle(0.02)}
        precondition(!ui.contentMounted && ui.panel.frame==fixed)
        let far=NSPoint(x:edge.x+390,y:edge.y-140)
        var cursor=far
        let probe=Island(pointer:{cursor})
        probe.screen=screen;probe.hover=true;probe.reduced=false;probe.pressedButtons={0}
        probe.options=Options();probe.options.closeDelay=0.08
        probe.music.lookup={_,_,_ in .message("Local test")}
        func moveTo(_ p:NSPoint) {cursor=p;probe.evaluate()}
        probe.pressedButtons={1};moveTo(edge);precondition(!probe.expanded);probe.pressedButtons={0}
        moveTo(edge);precondition(probe.expanded)
        probe.beginScrub();moveTo(far);settle(0.35)
        precondition(probe.scrubbing && probe.expanded && !probe.panel.ignoresMouseEvents)
        probe.endScrub();settle(0.25)
        precondition(!probe.scrubbing && !probe.expanded && probe.panel.ignoresMouseEvents)
        print("PASS: drag outside island retains mouse input; releasing outside dismisses normally")
        for playing in [true,false] {
            for cards in [[Badge](),[busy],Array(native.prefix(1))] {
                probe.music.song=Song(title:"Local",artist:"Player",playing:playing)
                probe.replace("",cards)
                moveTo(edge)
                precondition(probe.expanded && probe.contentMounted && !probe.panel.ignoresMouseEvents)
                // Brief departures must cancel as soon as the mouse returns.
                for _ in 0..<8 {
                    moveTo(far);precondition(probe.pending != nil)
                    settle(0.006)
                    moveTo(edge);precondition(probe.pending == nil)
                }
                settle(0.11);precondition(probe.expanded)
                moveTo(far);settle(0.13)
                precondition(!probe.expanded && probe.contentMounted && probe.panel.ignoresMouseEvents)
                moveTo(edge);settle(0.03)
                precondition(probe.expanded && probe.contentMounted)
                moveTo(far);settle(0.12)
                precondition(!probe.expanded && probe.contentMounted)
            }
        }
        settle(probe.settle+0.05)
        precondition(!probe.contentMounted && !probe.expanded)
        probe.options.hoverDelay=0.05
        moveTo(edge);moveTo(far);settle(0.09)
        precondition(!probe.expanded && probe.hoverWork==nil)
        moveTo(edge);settle(0.09);precondition(probe.expanded)
        probe.pinned=true;moveTo(far);settle(0.12)
        precondition(probe.expanded && probe.pending==nil)
        probe.close()
        probe.activateButton()
        settle(probe.settle+0.13)
        precondition(probe.expanded && probe.pinned && probe.pending==nil)
        probe.close()
        probe.hover=false
        moveTo(edge)
        probe.activateButton()
        precondition(probe.expanded && !probe.pinned)
        moveTo(far);settle(0.13)
        precondition(!probe.expanded)
        print("PASS: explicit activation away from the screen, normal click on camera and automatic dismissal")
        print("PASS: 48 rapid exits and returns, 12 interrupted hovers, delayed entry, pin and cleanup")
        let hotkeys=probe.shortcuts
        hotkeys.owner=probe
        hotkeys.assignments=["M","F","V","P"]
        let modifiers:NSEvent.ModifierFlags=[.command,.option,.control]
        for (index,key) in [46,3,9,35].enumerated() {
            precondition(hotkeys.localAction(code:UInt16(key),flags:modifiers)==index)
            precondition(hotkeys.localAction(code:UInt16(key),flags:[.command])==nil)
        }
        hotkeys.perform(1);precondition(probe.expanded && probe.pinned && probe.section == .shelf)
        hotkeys.perform(2);precondition(probe.focusSearch && probe.section == .clipboard)
        hotkeys.perform(0);precondition(probe.section == .music)
        hotkeys.perform(4);precondition(!probe.expanded && !probe.pinned)
        print("PASS: shortcut routing, modifier safety, keyboard tab switching, search request and Escape")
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
        print("PASS: all menu size actions, checkmarks, persistence, content retained through retraction, stable window frame")
        print("PASS: 20 immediate close/reopen cycles at physical top edge, left + right wings excluded, bottom edge, hover disabled")
    }
    print("PASS: red, blue and neutral palettes, partial metadata, old track echo, early art, intentional skip back, top edge and external display, lyric timing")
    print("PASS: text, deduplication, restore, concealed, pause, limit, file URLs, image, shelf persistence and removal, timecodes, clock, song replacement")
 }
}
