import SwiftUI
import ImageIO

let yandexID = "ru.yandex.desktop.music"
func launchMusic() {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: yandexID) {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}
struct Song {
    var title = "", artist = "", album = ""
    var duration = 0.0, elapsed = 0.0, stamp = Date(), rate = 0.0
    var playing = false
    var image: NSImage?
    var palette = Palette.neutral
    var revision=0, direction=1
    var key:String {
        title.folding(options:[.caseInsensitive,.widthInsensitive],locale:nil)
            .components(separatedBy:.whitespacesAndNewlines).filter{!$0.isEmpty}.joined(separator:" ")
    }
    var id: String { [title,artist,album].joined(separator:"\u{1f}") }
    func time(_ now: Date = Date()) -> Double {
        min(duration, max(0, elapsed + (playing ? now.timeIntervalSince(stamp) * rate : 0)))
    }
}
struct Lyric: Identifiable {
    let id: Int
    let at: Double
    let text: String
}
enum Verse {
    case waiting, loading, message(String), lines([Lyric],Bool)
}
struct Library {
    struct Result: Decodable {
        let trackName: String, artistName: String
        let duration: Double?
        let syncedLyrics: String?, plainLyrics: String?, instrumental: Bool?
    }
    static func parse(_ raw: String) -> [Lyric] {
        let re = try! NSRegularExpression(pattern: #"\[(\d+):(\d{1,2}(?:[.:]\d+)?)\]"#)
        var parts = [(Double,String)]()
        for row in raw.components(separatedBy:.newlines) {
            let str = row as NSString
            let matches = re.matches(in:row,range:NSRange(location:0,length:str.length))
            guard let last = matches.last else { continue }
            let text = str.substring(from:NSMaxRange(last.range)).trimmingCharacters(in:.whitespaces)
            for m in matches {
                let min = Double(str.substring(with:m.range(at:1))) ?? 0
                let sec = Double(str.substring(with:m.range(at:2)).replacingOccurrences(of:":",with:".")) ?? 0
                parts.append((min*60+sec,text.isEmpty ? "♪" : text))
            }
        }
        return parts.sorted{$0.0<$1.0}.enumerated().map { Lyric(id:$0.offset,at:$0.element.0,text:$0.element.1) }
    }
    static func get(title:String,artist:String,duration:Double) async -> Verse {
        var url = URLComponents(string:"https://lrclib.net/api/get")!
        var items = [URLQueryItem(name:"track_name",value:title),URLQueryItem(name:"artist_name",value:artist)]
        if duration >= 1 && duration < 3600 { items.append(.init(name:"duration",value:String(Int(duration.rounded())))) }
        url.queryItems = items
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let link = url.url else { return .message("Не удалось найти песню") }
        var req = URLRequest(url:link,timeoutInterval:10)
        req.setValue("NotchIsland/1.0 (macOS, LRCLIB client)", forHTTPHeaderField:"User-Agent")
        do {
            let (data,reply) = try await URLSession.shared.data(for:req)
            let status = (reply as? HTTPURLResponse)?.statusCode
            if status == 404 { return .message("Для этой песни пока нет текста в LRCLIB") }
            guard status == 200 else { return .message("Сервис текстов временно недоступен") }
            let r = try JSONDecoder().decode(Result.self,from:data)
            if r.instrumental == true {return .message("Инструментальная композиция")}
            if let raw = r.syncedLyrics {
                let lines = parse(raw)
                if !lines.isEmpty { return .lines(lines,true) }
            }
            if let raw = r.plainLyrics, !raw.isEmpty {
                return .lines(raw.components(separatedBy:.newlines).enumerated().map{ Lyric(id:$0.offset,at:0,text:$0.element) },false)
            }
            return .message("Текст пока недоступен")
        } catch { return .message("Не удалось загрузить текст. Проверьте сеть") }
    }
}

final class Music: ObservableObject {
    @Published var song = Song()
    @Published var verse = Verse.waiting
    @Published var failed = false
    private var worker: Process?
    private var input: FileHandle?
    private var task: Task<Void,Never>?
    private var cache = [String:Verse]()
    var unavailable: (() -> Void)?
    var wanted = false { didSet { if wanted && !oldValue { lyrics() } } }
    private var lastWireImage:NSImage?
    private var lastPalette=Palette.neutral
    private var queued:Song?
    private var publication:DispatchWorkItem?
    private var firstSeen=0.0, lastCommit=0.0, commanded=0.0
    private var previousKey=""
    private var direction=1
    private var artworkWait:DispatchWorkItem?
    private var clearing:DispatchWorkItem?
    private var clock:Double {ProcessInfo.processInfo.systemUptime}
    private var lastLookup="", lookupTime=0.0
    var stopped = false
    func start() {
        guard !stopped, worker == nil, let res=Bundle.main.resourceURL else {return}
        let p=Process(), out=Pipe(), pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/perl")
        p.arguments=[res.appendingPathComponent("Bridge.pl").path,res.appendingPathComponent("Bridge.dylib").path]
        p.standardInput=pipe; p.standardOutput=out
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, !self.stopped else {return}
                self.worker=nil; self.input=nil; self.failed=true
                DispatchQueue.main.asyncAfter(deadline:.now()+8){self.start()}
            }
        }
        do { try p.run() } catch {failed=true;return}
        worker=p;input=pipe.fileHandleForWriting
        DispatchQueue.global(qos:.utility).async { [weak self] in
            var buffer=Data()
            while true {
                let data=out.fileHandleForReading.availableData
                if data.isEmpty {break}
                buffer.append(data)
                while let i=buffer.firstIndex(of:10) {
                    let line=buffer[..<i];buffer.removeSubrange(...i)
                    guard let obj=try? JSONSerialization.jsonObject(with:line) as? [String:Any] else {continue}
                    var art: CGImage?
                    if let s=obj["artworkData"] as? String,let d=Data(base64Encoded:s),
                       let src=CGImageSourceCreateWithData(d as CFData,nil) {
                        art=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:320,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
                    }
                    let image=art, palette=art.map(Palette.sample)
                    DispatchQueue.main.async { [weak self] in self?.update(obj,image,palette) }
                }
            }
        }
    }
    func send(_ line:String) {
        if line=="4" || line=="5" {
            guard clock-commanded>0.16 else {return}
            commanded=clock;direction=line=="5" ? -1:1
        }
        try? input?.write(contentsOf:Data((line+"\n").utf8)) }
    func stop(){stopped=true;try? input?.close();worker?.terminate();task?.cancel()}
    func update(_ obj:[String:Any],_ art:CGImage?,_ palette:Palette?=nil) {
        failed=false
        if obj["unavailable"] as? Bool == true {unavailable?();return}
        var next=Song()
        next.title=obj["title"] as? String ?? ""
        next.artist=obj["artist"] as? String ?? ""
        next.album=obj["album"] as? String ?? ""
        next.duration=((obj["durationMicros"] as? NSNumber)?.doubleValue ?? 0)/1e6
        next.elapsed=((obj["elapsedTimeMicros"] as? NSNumber)?.doubleValue ?? 0)/1e6
        if let t=(obj["timestampEpochMicros"] as? NSNumber)?.doubleValue {next.stamp=Date(timeIntervalSince1970:t/1e6)}
        next.playing=(obj["playing"] as? NSNumber)?.boolValue ?? false
        next.rate=((obj["playbackRate"] as? NSNumber)?.doubleValue ?? 1)
        if next.rate<=0 && next.playing {next.rate=1}
        // sameArt refers to the previous wire packet, not necessarily the
        // song on screen. Only the commit below advances the animation ID.
        if let art {
            lastWireImage=NSImage(cgImage:art,size:NSSize(width:art.width,height:art.height))
            lastPalette=palette ?? Palette.sample(art)
        } else if obj["sameArt"] as? Bool != true {
            lastWireImage=nil;lastPalette = .neutral
        }
        next.image=lastWireImage;next.palette=lastPalette
        ingest(next)
    }
    func ingest(_ incoming:Song) {
        let now=clock
        var next=incoming
        guard !next.key.isEmpty else {
            guard clearing==nil else{return}
            let work=DispatchWorkItem { [weak self] in
                guard let self else{return}
                self.clearing=nil;self.publication?.cancel();self.queued=nil
                self.artworkWait?.cancel();self.task?.cancel()
                self.verse = .waiting;self.song=Song();self.previousKey=""
            }
            clearing=work;DispatchQueue.main.asyncAfter(deadline:.now()+1.1,execute:work)
            return
        }
        clearing?.cancel();clearing=nil
        if song.key.isEmpty { commit(next);return }
        if next.key==song.key {
            publication?.cancel();queued=nil
            if next.artist.isEmpty {next.artist=song.artist}
            if next.album.isEmpty {next.album=song.album}
            if next.duration<=0 {next.duration=song.duration}
            next.revision=song.revision;next.direction=song.direction
            if next.image == nil {next.image=song.image;next.palette=song.palette}
            if next.image !== song.image && song.image != nil {
                let art=next.image, color=next.palette, key=next.key
                artworkWait?.cancel()
                let work=DispatchWorkItem{[weak self] in
                    guard let self,self.song.key==key,self.queued==nil else{return}
                    var value=self.song;value.image=art;value.palette=color;self.song=value
                }
                artworkWait=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.24,execute:work)
                next.image=song.image;next.palette=song.palette
            } else {artworkWait?.cancel()}
            let refresh=song.id != next.id || (song.duration==0 && next.duration>0)
            song=next
            if refresh { resetLyrics() }
            return
        }
        artworkWait?.cancel()
        if queued?.key != next.key {firstSeen=now}
        queued=next
        // One deadline for a burst. Partial snapshots never move it later.
        let ready=next.image != nil && next.image !== song.image && !next.artist.isEmpty
        let sameRecord = !next.album.isEmpty && next.album==song.album && next.image != nil
        var time=firstSeen+(ready ? 0.048 : (sameRecord ? 0.12:0.32))
        if next.key==previousKey && commanded<=lastCommit { time=max(time,lastCommit+0.9) }
        publication?.cancel()
        let work=DispatchWorkItem{[weak self] in
            guard let self,let next=self.queued else{return}
            self.commit(next)
        }
        publication=work
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,time-now),execute:work)
    }
    private func commit(_ candidate:Song) {
        var next=candidate
        previousKey=song.key
        next.revision=song.revision+1
        next.direction=clock-commanded<1.6 ? direction:1
        publication?.cancel();queued=nil;lastCommit=clock
        song=next;resetLyrics()
    }
    private func resetLyrics() {
        task?.cancel();verse = .waiting
        if wanted { lyrics() }
    }
    func lyrics(force:Bool=false) {
        let s=song
        guard !s.title.isEmpty else {return}
        if !force {
            if let saved=cache[s.id] {verse=saved;return}
            if case .loading=verse {return}
            if case .message=verse, lastLookup==s.id,clock-lookupTime<45 {return}
        }
        lastLookup=s.id;lookupTime=clock;task?.cancel();verse = .loading
        task=Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds:60_000_000)
            guard !Task.isCancelled else {return}
            let result=await Library.get(title:s.title,artist:s.artist,duration:s.duration)
            guard !Task.isCancelled,let self,self.song.id==s.id else {return}
            if case .lines = result {
                if self.cache.count>=20,let key=self.cache.keys.first { self.cache[key]=nil }
                self.cache[s.id]=result
            }
            self.verse=result
        }
    }
}
