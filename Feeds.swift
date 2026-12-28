import SwiftUI
import ApplicationServices
import CryptoKit

enum Orders {
    static func parse(_ text:String,source:String,options:Options,stamp:Date=Date(),now:Date=Date())->Badge? {
        let lower=text.lowercased()
        let kind:Feature, name:String, icon:String, color:Color
        if lower.contains("самокат") || lower.contains("samokat") {kind = .samokat;name="Самокат";icon="bag.fill";color = .pink}
        else if ["лавка","lavka","яндекс еда","яндекс.еда","yandex eats"].contains(where:lower.contains) {kind = .lavka;name=lower.contains("еда") || lower.contains("eats") ? "Яндекс Еда":"Лавка";icon="basket.fill";color = .cyan}
        else if ["яндекс go","yandex go","яндекс такси","такси","taxi"].contains(where:lower.contains) {kind = .taxi;name="Такси";icon="car.fill";color = .yellow}
        else{return nil}
        guard options[kind],now.timeIntervalSince(stamp)<7200,stamp.timeIntervalSince(now)<60,
        !["отмен","доставлен","завершен","завершён","получен"].contains(where:lower.contains) else{return nil}
        func match(_ pattern:String)->String? {
            guard let r=lower.range(of:pattern,options:.regularExpression) else{return nil}
            return String(lower[r])
        }
        let minutes=match(#"\b\d{1,3}\s*(?:мин|minutes?|min|м\b)"#).flatMap{Int($0.prefix(while:{$0.isNumber}))}
        var end:Date?
        if let m=minutes,m<=180 {end=stamp.addingTimeInterval(Double(m)*60)}
        else if let time=match(#"\b(?:[01]?\d|2[0-3]):[0-5]\d\b"#) {
            let parts=time.split(separator:":").compactMap{Int($0)}
            if parts.count==2 {end=Calendar.current.nextDate(after:stamp.addingTimeInterval(-60),matching:DateComponents(hour:parts[0],minute:parts[1]),matchingPolicy:.nextTime)}
        }
        if let deadline=end,deadline.timeIntervalSince(now) > 10800 || deadline.timeIntervalSince(now) < -300 {return nil}
        let status=[("на месте","На месте"),("прибыл","Прибыло"),("у двери","У двери"),("собира","Сборка"),("сборк","Сборка"),("в пути","В пути"),("едет","В пути"),("ищем","Поиск")].first{lower.contains($0.0)}?.1
        guard end != nil || status != nil else{return nil}
        var detail=status ?? ""
        if let end {
            let m=Int(ceil(end.timeIntervalSince(now)/60))
            detail += (detail.isEmpty ? "":" · ")+(m>0 ? "\(m) мин":"по плану сейчас")
        }
        if kind == .taxi,let shade=match(#"\b(?:белый|белая|чёрный|черный|черная|чёрная|серый|серая|синий|синяя|красный|красная|жёлтый|желтый|жёлтая|желтая|серебристый|серебристая)\b"#) {
            detail += " · "+shade
        }
        if kind == .taxi,let plate=match(#"\b[авекмнорстухa-z]\s?\d{3}\s?[авекмнорстухa-z]{2}(?:\s?\d{2,3})?\b"#) {detail += " · "+plate.uppercased()}
        return Badge(id:"order."+kind.rawValue+(name=="Яндекс Еда" ? ".food":""),icon:icon,title:name,detail:detail,tint:color,end:end,source:source)
    }
    static func scan(_ opts:Options)->[Badge] {
        var items=[String:Badge]()
        if let folder=opts.folder,opts[.taxi] || opts[.lavka] || opts[.samokat] {
            for name in ["taxi","lavka","samokat","food"] {
                let url=folder.appendingPathComponent(name+".txt")
                guard let info=try? url.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? 9999)<2048,let stamp=info.contentModificationDate,let raw=try? String(contentsOf:url,encoding:.utf8),
                let b=parse((name=="food" ? "Яндекс Еда":name)+" "+raw,source:"Команды · "+name+".txt",options:opts,stamp:stamp) else{continue}
                if items[b.id]==nil {items[b.id]=b}
            }
        }
        return Array(items.values)
    }
}
final class CodeWatch {
    let base:URL
    private var files=[URL:Date](),lastScan=Date.distantPast,lastFolderStamp=Date.distantPast
    private var stamps=[URL:Date]()
    private var changedFiles=Set<URL>()
    private var forceScan=false
    private struct Cursor {
        let end:UInt64,lineStart:UInt64,anchorLength:Int,digest:Data
    }
    private var cursors=[URL:Cursor]()
    private(set) var bytesReadLastPass=0
    init(base:URL=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")){
        self.base=base
    }
    private var states=[URL:(Date,String)]()
    static func state(_ data:Data)->String? {
        // A wait remains pending until an explicit response, new turn or
        // terminal lifecycle event. Token counts and completed tools are
        // observational activity, not acknowledgement of a permission prompt.
        for line in data.split(separator:10).reversed() {
            if line.count>=65536 {
                // Very long final summaries may exceed the normal JSON budget.
                // Match only the event envelope, never message text.
                let head=String(decoding:line.prefix(400),as:UTF8.self)
                if head.range(of:#"^\{(?:\s*"timestamp"\s*:\s*"[^"]+",)?\s*"type"\s*:\s*"event_msg",\s*"payload"\s*:\s*\{\s*"type"\s*:\s*"(task_complete|turn_complete)""#,options:.regularExpression) != nil {return "Готово"}
                continue
            }
            guard line.prefix(200).containsSequence("event_msg"),let json=try? JSONSerialization.jsonObject(with:Data(line)) as? [String:Any],json["type"] as? String=="event_msg",let payload=json["payload"] as? [String:Any],let type=payload["type"] as? String else{continue}
            switch type {
            case "turn_failed","task_failed","error":return "Ошибка"
            case "task_started","turn_started","user_input_response","request_user_input_response","exec_approval_response","apply_patch_approval_response":return "В работе"
            case "task_complete","turn_complete":return "Готово"
            case "turn_aborted","task_aborted":return "Остановлено"
            case "request_user_input","exec_approval_request","apply_patch_approval_request":return "Нужен ответ"
            default:continue
            }
        }
        // Without a lifecycle signal don't infer a running task from noise.
        return nil
    }
    func noteChanges(_ paths:[String],rescan:Bool=false) {
        forceScan=forceScan || rescan
        let prefix=base.standardizedFileURL.path+"/"
        for path in paths {
            let url=URL(fileURLWithPath:path).standardizedFileURL
            guard url.path.hasPrefix(prefix),url.pathExtension=="jsonl" else{continue}
            if changedFiles.count>=256 {changedFiles.removeAll();forceScan=true;break}
            changedFiles.insert(url)
        }
    }
    func read(eventWatching:Bool=false)->[Badge] {
        let now=Date(), fm=FileManager.default
        bytesReadLastPass=0
        let parts=Calendar.current.dateComponents([.year,.month,.day],from:now)
        let today=base.appendingPathComponent(String(format:"%04d/%02d/%02d",parts.year!,parts.month!,parts.day!))
        func modified(_ url:URL)->Date? {
            // Values prefetched by a directory enumerator can stay cached on URL.
            (try? fm.attributesOfItem(atPath:url.path))?[.modificationDate] as? Date
        }
        let folderStamp=modified(today) ?? .distantPast
        let full=forceScan || now.timeIntervalSince(lastScan)>(eventWatching ? 120:30)
        forceScan=false
        if full || folderStamp != lastFolderStamp || !changedFiles.isEmpty {
            var found=files
            if full || folderStamp != lastFolderStamp {
                if full {lastScan=now}
                lastFolderStamp=folderStamp
                if let it=fm.enumerator(at:full ? base:today,includingPropertiesForKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey],options:.skipsHiddenFiles) {
                    if full {found.removeAll()}
                    for case let u as URL in it where u.pathExtension=="jsonl" {
                        if let info=try? u.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
                           info.isRegularFile==true,info.isSymbolicLink != true,let d=info.contentModificationDate,now.timeIntervalSince(d)<3600 {found[u]=d}
                    }
                }
            }
            // A resumed session can live in an older date folder. FSEvents
            // supplies that exact file so we needn't enumerate all history.
            for u in changedFiles {
                if let info=try? u.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                   info.isRegularFile==true,info.isSymbolicLink != true,let d=modified(u),now.timeIntervalSince(d)<3600 {found[u]=d}
                else {found[u]=nil}
            }
            changedFiles.removeAll(keepingCapacity:true)
            files=Dictionary(uniqueKeysWithValues:found.sorted{$0.value>$1.value}.prefix(8).map{($0.key,$0.value)})
            states=states.filter{files[$0.key] != nil}
            stamps=stamps.filter{files[$0.key] != nil}
            cursors=cursors.filter{files[$0.key] != nil}
        }
        for u in Array(files.keys) {
            guard let d=modified(u) else{files[u]=nil;stamps[u]=nil;states[u]=nil;cursors[u]=nil;continue}
            guard stamps[u] != d,let h=try? FileHandle(forReadingFrom:u) else{continue}
            defer{try? h.close()}
            guard let end=try? h.seekToEnd() else{continue}
            if end==0 {
                cursors[u]=nil;states[u]=nil;files[u]=d;stamps[u]=d
                continue
            }
            let limit:UInt64=262144
            var start=end>limit ? end-limit:0,incremental=false
            if let cursor=cursors[u],end>cursor.end,cursor.lineStart<=cursor.end,
               end-cursor.lineStart<=limit,cursor.end>=UInt64(cursor.anchorLength),cursor.anchorLength>0 {
                // Verify the old tail so truncation/rewrite/rotation cannot
                // masquerade as an append. No session text is retained.
                try? h.seek(toOffset:cursor.end-UInt64(cursor.anchorLength))
                if let check=try? h.read(upToCount:cursor.anchorLength) {
                    bytesReadLastPass+=check.count
                    if check.count==cursor.anchorLength,Data(SHA256.hash(data:check))==cursor.digest {start=cursor.lineStart;incremental=true}
                }
            }
            try? h.seek(toOffset:start)
            guard let data=try? h.read(upToCount:Int(min(limit,end-start))) else{continue}
            bytesReadLastPass+=data.count
            let observedEnd=start+UInt64(data.count)
            var anchor=Data(data.suffix(64))
            if anchor.count<64,observedEnd>=64 {
                try? h.seek(toOffset:observedEnd-64)
                if let tail=try? h.read(upToCount:64) {anchor=tail;bytesReadLastPass+=tail.count}
            }
            let lineStart=data.lastIndex(of:10).map{start+UInt64(data.distance(from:data.startIndex,to:$0)+1)} ?? start
            cursors[u]=Cursor(end:observedEnd,lineStart:lineStart,anchorLength:anchor.count,digest:Data(SHA256.hash(data:anchor)))
            stamps[u]=d;files[u]=d
            if let s=Self.state(data){states[u]=(d,s)}
            else if !incremental {states[u]=nil}
            else if let prior=states[u],["В работе","Нужен ответ"].contains(prior.1) {
                // New observational activity extends a running/waiting
                // session, but cannot create or replace a lifecycle state.
                states[u]=(d,prior.1)
            }
        }
        let current=states.filter{now.timeIntervalSince($0.value.0)<(["Готово","Остановлено"].contains($0.value.1) ? 16:$0.value.1=="Ошибка" ? 60:600)}
        func rank(_ status:String)->Int {status=="Нужен ответ" ? 4:status=="Ошибка" ? 3:status=="В работе" ? 2:1}
        guard let latest=current.max(by:{(rank($0.value.1),$0.value.0)<(rank($1.value.1),$1.value.0)}) else{return []}
        let n=current.values.filter{$0.1=="В работе"}.count
        let label=latest.value.1=="В работе" && n>1 ? "В работе · \(n)":latest.value.1
        // Do not label an aggregate as a single identifiable task.
        let name=latest.key.deletingPathExtension().lastPathComponent
        let thread=latest.value.1=="В работе" && n>1 ? nil:
            (name.hasPrefix("rollout-") ? UUID(uuidString:String(name.suffix(36))):nil)
        return [Badge(id:"code",icon:"terminal.fill",title:"Codex",detail:label,tint:.green,source:"Локальные события Codex",thread:thread)]
    }
}
private extension Data {
    func containsSequence(_ s:String)->Bool {range(of:Data(s.utf8)) != nil}
}
