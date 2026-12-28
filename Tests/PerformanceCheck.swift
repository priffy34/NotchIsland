import Foundation
import AppKit

@main struct PerformanceCheck {
    static func main() {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("ostrov-source-test-"+UUID().uuidString)
        try! FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let watch=CodeWatch(base:root)
        precondition(watch.read(eventWatching:true).isEmpty)
        let oldFolder=root.appendingPathComponent("2020/01/01")
        try! FileManager.default.createDirectory(at:oldFolder,withIntermediateDirectories:true)
        let file=oldFolder.appendingPathComponent("rollout-fixture.jsonl")
        let done=DispatchSemaphore(value:0)
        let observer=SourceWatcher(root:root,queue:DispatchQueue(label:"ostrov.fsevents-test")) { events,_ in
            if events.contains(where:{$0.hasSuffix("rollout-fixture.jsonl")}) {done.signal()}
        }
        try! Data(#"{"type":"event_msg","payload":{"type":"task_started"}}"#.utf8).write(to:file)
        if let observer {
            let received=done.wait(timeout:.now()+5) == .success
            observer.stop()
            precondition(received,"FSEvents should receive a synthetic file creation")
        }else{print("SKIP FSEvents unavailable; polling fallback tested")}
        watch.noteChanges([file.path])
        precondition(watch.read(eventWatching:true).first?.running==true)
        try! Data(#"{"type":"event_msg","payload":{"type":"task_complete"}}"#.utf8).write(to:file)
        watch.noteChanges([file.path])
        precondition(watch.read(eventWatching:true).first?.detail=="Готово")
        let longLog=oldFolder.appendingPathComponent("large-fixture.jsonl")
        let noise=String(repeating:#"{"type":"event_msg","payload":{"type":"token_count"}}"#+"\n",count:3500)
        let initial=Data((#"{"type":"event_msg","payload":{"type":"task_started"}}"#+"\n"+noise).utf8)
        try! initial.write(to:longLog)
        watch.noteChanges([longLog.path]);_=watch.read(eventWatching:true)
        let firstRead=watch.bytesReadLastPass
        let handle=try! FileHandle(forWritingTo:longLog);try! handle.seekToEnd()
        try! handle.write(contentsOf:Data((#"{"type":"event_msg","payload":{"type":"request_user_input"}}"#+"\n").utf8));try! handle.close()
        try! FileManager.default.setAttributes([.modificationDate:Date().addingTimeInterval(0.1)],ofItemAtPath:longLog.path)
        watch.noteChanges([longLog.path])
        precondition(watch.read(eventWatching:true).first?.detail=="Нужен ответ")
        let appendRead=watch.bytesReadLastPass
        precondition(firstRead>100_000 && appendRead<1024)
        print("PASS incremental event scan: fixture initial \(firstRead) bytes, append \(appendRead) bytes")

        let start=Date(timeIntervalSince1970:1000)
        let song=Song(title:"Fixture",duration:20,elapsed:1,stamp:start,rate:1,playing:true,revision:7)
        let lines=[Lyric(id:0,at:0,text:"a"),Lyric(id:1,at:3,text:"b"),Lyric(id:2,at:5,text:"c")]
        let events=Array(LyricSchedule(lines:lines,song:song,preview:nil,active:true).entries(from:start,mode:.normal))
        precondition(events.count==3 && abs(events[1].timeIntervalSince(start)-1.88)<0.01)
        let preview=SeekPreview(revision:7,target:4,duration:20,issued:start,playing:true,rate:1)
        let afterSeek=Array(LyricSchedule(lines:lines,song:song,preview:preview,active:true).entries(from:start,mode:.normal))
        precondition(afterSeek.count==2 && abs(afterSeek[1].timeIntervalSince(start)-0.88)<0.01)
        precondition(Array(LyricSchedule(lines:lines,song:song,preview:nil,active:false).entries(from:start,mode:.normal)).count==1)
        let meter=Bands(48000),silent=[Float](repeating:0,count:1920)
        let emissions=(0..<25).filter{_ in silent.withUnsafeBufferPointer{meter.consume($0) != nil}}.count
        precondition(emissions>=4 && emissions<=5)
        print("PASS exact lyric timecode boundaries, pending seek, pause and suppressed silent meter updates")
        let pipe=Pipe(),lock=NSLock(),received=DispatchSemaphore(value:0),ended=DispatchSemaphore(value:0)
        var packets=[String]()
        let reader=BridgeReader(pipe.fileHandleForReading,maxPacketBytes:128,packet:{metadata,_,_ in
            if let title=metadata["title"] as? String {lock.lock();packets.append(title);lock.unlock();received.signal()}
        },ended:{ended.signal()})!
        try! pipe.fileHandleForWriting.write(contentsOf:Data("{\"title\":".utf8))
        try! pipe.fileHandleForWriting.write(contentsOf:Data("\"first\"}\n".utf8))
        try! pipe.fileHandleForWriting.write(contentsOf:Data(repeating:65,count:256))
        try! pipe.fileHandleForWriting.write(contentsOf:Data("\n{\"title\":\"second\"}\n".utf8))
        try! pipe.fileHandleForWriting.close()
        precondition(received.wait(timeout:.now()+3) == .success && received.wait(timeout:.now()+3) == .success)
        precondition(ended.wait(timeout:.now()+3) == .success)
        lock.lock();let names=packets;lock.unlock();precondition(names==["first","second"])
        reader.stop()
        print("PASS event-driven bridge reader: fragmented packets, oversized input recovery and EOF")
        let music=Music()
        music.playerRunning={false}
        music.suspendDisplay();music.start();music.recover();music.resumeDisplay();music.recover()
        precondition(!music.failed && music.song.title.isEmpty)
        music.stop()
        precondition(music.stopped)
        print("PASS event discovery for resumed old-folder sessions, fallback, absent player and module shutdown")
    }
}
