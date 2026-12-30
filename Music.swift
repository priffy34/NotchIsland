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
        let length=Self.safeDuration(duration),base=elapsed.isFinite ? elapsed:0
        let delta=now.timeIntervalSince(stamp)
        let speed=rate.isFinite ? max(0,min(8,rate)):0
        let advance=playing && delta.isFinite ? max(0,delta)*speed:0
        return min(length,max(0,base+advance))
    }
    static func safeDuration(_ seconds:Double)->Double {seconds.isFinite ? min(604_800,max(0,seconds)):0}
    // The progress view already interpolates against the clock. Repeated
    // MediaRemote snapshots with effectively the same position should not
    // invalidate the entire root, player, artwork and lyrics tree.
    func equivalentPresentation(to other: Song, at now: Date = Date()) -> Bool {
        title == other.title && artist == other.artist && album == other.album &&
        duration == other.duration && playing == other.playing && rate == other.rate &&
        image === other.image && palette == other.palette && revision == other.revision &&
        direction == other.direction && abs(time(now)-other.time(now)) < (playing ? 0.08 : 0.001)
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
        guard let link = url.url else { return .message(L10n.t("Не удалось найти песню")) }
        var req = URLRequest(url:link,timeoutInterval:10)
        req.setValue("NotchIsland/1.0 (macOS, LRCLIB client)", forHTTPHeaderField:"User-Agent")
        do {
            let (data,reply) = try await URLSession.shared.data(for:req)
            let status = (reply as? HTTPURLResponse)?.statusCode
            if status == 404 { return .message(L10n.t("Для этой песни пока нет текста в LRCLIB")) }
            guard status == 200 else { return .message(L10n.t("Сервис текстов временно недоступен")) }
            let r = try JSONDecoder().decode(Result.self,from:data)
            if r.instrumental == true {return .message(L10n.t("Инструментальная композиция"))}
            if let raw = r.syncedLyrics {
                let lines = parse(raw)
                if !lines.isEmpty { return .lines(lines,true) }
            }
            if let raw = r.plainLyrics, !raw.isEmpty {
                return .lines(raw.components(separatedBy:.newlines).enumerated().map{ Lyric(id:$0.offset,at:0,text:$0.element) },false)
            }
            return .message(L10n.t("Текст пока недоступен"))
        } catch { return .message(L10n.t("Не удалось загрузить текст. Проверьте сеть")) }
    }
}

// Approximate the requested position while the real player confirms it.
// A stale MediaRemote packet must not snap the visible progress backward.
struct SeekPreview {
    let revision:Int,target:Double,duration:Double,issued:Date,playing:Bool,rate:Double
    func time(_ now:Date)->Double {
        min(duration,max(0,target+(playing ? max(0,now.timeIntervalSince(issued))*rate:0)))
    }
    func acknowledges(_ song:Song,now:Date)->Bool {
        guard song.revision==revision else{return false}
        return abs(song.time(now)-time(now)) <= 1.10 || abs(song.time(now)-target) <= 0.75
    }
}
struct TrackFrame {
    var song=Song()
    var verse=Verse.waiting
}

final class Music: ObservableObject {
    // All four moving elements read the same atomic publication.
    @Published var frame=TrackFrame()
    var song:Song {get{frame.song} set{frame.song=newValue}}
    var verse:Verse {get{frame.verse} set{frame.verse=newValue}}
    private(set) var prior:TrackFrame?
    private(set) var began=0.0
    var onTransition:((TrackRun,Int)->Void)?
    private var retire:DispatchWorkItem?
    private var prefetch:Task<Void,Never>?
    private var pendingID=""
    private var pendingVerse:Verse?
    var lookup:(String,String,Double) async -> Verse = {await Library.get(title:$0,artist:$1,duration:$2)}
    private func cancelPending(){
        prefetch?.cancel();prefetch=nil;pendingID="";pendingVerse=nil
    }
    // Bound the recoverable lyric cache by memory as well as entry count.
    // The current verse remains available even when a large result isn't cached.
    private func cached(_ id:String)->Verse? {
        guard let value=cache[id] else{return nil}
        cacheOrder.removeAll{$0==id};cacheOrder.append(id)
        return value
    }
    private func removeCached(_ id:String) {
        cache[id]=nil;cacheOrder.removeAll{$0==id}
        cacheBytes-=cacheCosts.removeValue(forKey:id) ?? 0
    }
    private func remember(_ result:Verse,for id:String){
        guard case .lines(let lines,_)=result else{return}
        let cost=lines.reduce(0){min(2_097_153,$0+$1.text.utf8.count+96)}
        guard cost<=2_097_152 else{return}
        removeCached(id)
        while cache.count>=30 || cacheBytes+cost>2_097_152 {
            guard let first=cacheOrder.first else{break}
            removeCached(first)
        }
        cache[id]=result;cacheCosts[id]=cost;cacheOrder.append(id);cacheBytes+=cost
    }
    func trimTransientCaches() {
        cache.removeAll();cacheCosts.removeAll();cacheOrder.removeAll();cacheBytes=0
        recent.removeAll()
    }
    private func prepare(_ candidate:Song) {
        guard wanted,!candidate.artist.isEmpty,pendingID != candidate.id else{return}
        cancelPending()
        let id=candidate.id
        guard cached(id)==nil else{return}
        pendingID=id
        let request=lookup
        prefetch=Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds:9_000_000)
            guard !Task.isCancelled else{return}
            let result=await request(candidate.title,candidate.artist,candidate.duration)
            guard !Task.isCancelled,let self else{return}
            if self.song.id==id {
                self.remember(result,for:id)
                self.verse=result
            } else if self.pendingID==id {
                self.remember(result,for:id)
                self.pendingVerse=result
            }
        }
    }
    private func clearTransition(){
        retire?.cancel();retire=nil;prior=nil
    }
    @Published var failed = false
    var showsCompactPlayer:Bool { !failed && song.playing && !song.title.isEmpty }
    private var started=false
    private var displaySuspended=false
    private var worker: Process?
    private var restartWork: DispatchWorkItem?
    private var generation = 0
    private func retryBridge() {
        guard !stopped,!displaySuspended,playerRunning() else{return}
        restartWork?.cancel()
        let token=generation
        let work=DispatchWorkItem{[weak self] in
            guard let self,!self.stopped,self.generation==token else{return}
            self.restartWork=nil;self.start()
        }
        restartWork=work;DispatchQueue.main.asyncAfter(deadline:.now()+8,execute:work)
    }
    private var input: FileHandle?
    private var reader:BridgeReader?
    private var task: Task<Void,Never>?
    private var cache = [String:Verse]()
    private var cacheCosts=[String:Int](),cacheOrder=[String]()
    private var cacheBytes=0
    private let controls=YandexControl()
    var playerRunning:()->Bool = {!NSRunningApplication.runningApplications(withBundleIdentifier:yandexID).isEmpty}
    @Published var playerStatus="Ожидаем плеер"
    // Album / artwork often arrive in a later packet for the same track.
    // Keep confirmed states for a bounded set of recent tracks only.
    private struct HeartKey:Hashable {
        let title:String,artist:String
        init(_ song:Song){title=song.key;artist=Song(title:song.artist).key}
    }
    private var hearts=[HeartKey:Bool]()
    private var pendingHeart:(key:HeartKey,revision:Int,write:Bool)?
    private var heartSequence=0
    lazy var likeRequest=controls.like
    var liked:Bool? {hearts[HeartKey(song)]}
    private func resetHearts(){
        heartSequence &+= 1;pendingHeart=nil
        if !hearts.isEmpty {objectWillChange.send();hearts.removeAll()}
    }
    @Published private(set) var heartPulse=0
    func refreshLike(toggle:Bool=false) {
        guard !stopped,!displaySuspended,!song.key.isEmpty else{return}
        let key=HeartKey(song),revision=song.revision
        if let pending=pendingHeart,pending.key==key,pending.revision==revision,
           pending.write || !toggle {return}
        // A hollow heart always means "add". YandexControl checks the real
        // track and current state before pressing, including on first use.
        let desired:Bool? = toggle ? hearts[key] != true:nil
        heartSequence &+= 1
        let sequence=heartSequence
        pendingHeart=(key,revision,toggle)
        likeRequest(song.title,song.artist,desired){[weak self] value,status in
            guard let self,self.heartSequence==sequence else{return}
            self.pendingHeart=nil
            guard self.song.revision==revision,HeartKey(self.song)==key,!self.stopped,!self.displaySuspended else{return}
            if self.playerStatus != status {self.playerStatus=status}
            if let value,self.hearts[key] != value {
                self.objectWillChange.send()
                if self.hearts[key]==nil,self.hearts.count>=32,let entry=self.hearts.keys.first {
                    self.hearts[entry]=nil
                }
                self.hearts[key]=value
            }
            if desired==true,value==true {self.heartPulse &+= 1}
            if let desired,value != desired {
                self.unavailable?(value==nil && status != "Связь с плеером установлена" ? status:"Не удалось подтвердить лайк")
            }
        }
    }
    private var readingSnapshot=false
    func restoreSession(){
        guard started,!stopped,!displaySuspended,playerRunning(),!readingSnapshot,wanted,song.key.isEmpty else{return}
        readingSnapshot=true
        controls.snapshot{[weak self] track,message in
            guard let self else{return}
            self.readingSnapshot=false
            guard self.song.key.isEmpty,self.wanted,!self.stopped else{return}
            if self.playerStatus != message {self.playerStatus=message}
            if let track,!track.key.isEmpty {self.ingest(track)}
        }
    }
    @Published private(set) var seekPreview:SeekPreview?
    private var seekExpiry:DispatchWorkItem?
    private var seekRetry:DispatchWorkItem?
    private func clearSeek(){
        seekExpiry?.cancel();seekExpiry=nil;seekRetry?.cancel();seekRetry=nil
        if seekPreview != nil {seekPreview=nil}
    }
    func presentationTime(_ now:Date=Date(),for snapshot:Song?=nil)->Double {
        let track=snapshot ?? song
        if let preview=seekPreview,preview.revision==track.revision {return preview.time(now)}
        return track.time(now)
    }
    private var reconnect:DispatchWorkItem?
    private var transportRefresh:DispatchWorkItem?
    func playerClosed(){
        clearing?.cancel();clearing=nil;clearSeek()
        controls.reset();resetHearts()
        if failed {failed=false};playerStatus="Ожидаем плеер"
        detachBridge();trimTransientCaches()
        ingest(Song())
    }
    func recover() {
        guard !stopped,!displaySuspended,started,playerRunning() else{return}
        if worker==nil {start()}
        controls.reset();send("refresh");reconnect?.cancel()
        let w=DispatchWorkItem{[weak self] in self?.send("refresh")}
        reconnect=w;DispatchQueue.main.asyncAfter(deadline:.now()+1.4,execute:w)
    }
    var unavailable: ((String) -> Void)?
    var wanted = false { didSet {
        guard wanted != oldValue else{return}
        if wanted {lyrics();restoreSession()}
        else {
            task?.cancel();task=nil;cancelPending()
            if case .loading=verse {verse = .waiting}
        }
    } }
    private var lastWireImage:NSImage?
    private var lastPalette=Palette.neutral
    private var queued:Song?
    private var publication:DispatchWorkItem?
    private var firstSeen=0.0, lastCommit=0.0, commanded=0.0
    private var previousKey=""
    private var recent=[Song]()
    private var lastSkip=0.0
    private(set) var skipCount=0
    private var burst=false
    private func rememberSong(_ s:Song) {
        guard s.image != nil,!s.artist.isEmpty,s.duration>0 else{return}
        recent.removeAll{$0.id==s.id}
        recent.insert(s,at:0)
        if recent.count>12 {recent.removeLast()}
    }
    private func knownTrack(_ s:Song)->Song? {
        guard s.duration>0 else{return nil}
        let hits=recent.filter{$0.key==s.key && abs($0.duration-s.duration)<0.6}
        return hits.count==1 ? hits.first:nil
    }
    private var direction=1
    private var artworkWait:DispatchWorkItem?
    private weak var rejectedCover:NSImage?
    private var awaitingCover=false
    private var coverTimeout:DispatchWorkItem?
    private func clearCoverWait(){
        coverTimeout?.cancel();coverTimeout=nil;awaitingCover=false
    }
    private var clearing:DispatchWorkItem?
    private var clock:Double {ProcessInfo.processInfo.systemUptime}
    private var lastLookup="", lookupTime=0.0
    var stopped = false
    private func detachBridge(){
        generation &+= 1
        restartWork?.cancel();restartWork=nil;reconnect?.cancel();reconnect=nil;transportRefresh?.cancel();transportRefresh=nil
        let process=worker;worker=nil
        reader?.stop();reader=nil
        try? input?.close();input=nil
        if process?.isRunning==true {process?.terminate()}
        lastWireImage=nil;lastPalette = .neutral
    }
    func suspendDisplay(){
        guard !displaySuspended else{return}
        displaySuspended=true;heartSequence &+= 1;pendingHeart=nil
        detachBridge();clearSeek()
    }
    func resumeDisplay(){
        guard displaySuspended else{return}
        displaySuspended=false
        if started,!stopped {start()}
    }
    func start() {
        guard !stopped else{return}
        started=true
        // The helper only exists while its supported desktop player is open.
        // NSWorkspace launch notifications re-establish it on demand.
        guard !displaySuspended,playerRunning(),worker==nil,let res=Bundle.main.resourceURL else{return}
        restartWork?.cancel();restartWork=nil
        generation &+= 1;let token=generation
        let p=Process(), out=Pipe(), pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/perl")
        p.arguments=[res.appendingPathComponent("Bridge.pl").path,res.appendingPathComponent("Bridge.dylib").path]
        p.standardInput=pipe; p.standardOutput=out
        p.terminationHandler = { [weak self] p in
            DispatchQueue.main.async {
                guard let self, !self.stopped,self.worker === p else {return}
                self.detachBridge();self.failed=true
                self.retryBridge()
            }
        }
        do { try p.run() } catch {failed=true;retryBridge();return}
        lastWireImage=nil;lastPalette = .neutral
        worker=p;input=pipe.fileHandleForWriting
        reader=BridgeReader(out.fileHandleForReading,packet:{[weak self] metadata,image,palette in
            DispatchQueue.main.async{[weak self] in
                guard let self,!self.stopped,self.generation==token,self.worker === p else{return}
                self.update(metadata,image,palette)
            }
        },ended:{[weak self] in
            DispatchQueue.main.async {
                guard let self,!self.stopped,self.generation==token,self.worker === p else{return}
                self.detachBridge();self.failed=true;self.retryBridge()
            }
        })
        if reader==nil {detachBridge();failed=true;retryBridge()}
    }
    func relativeSeekTarget(_ offset:Double,revision:Int,now:Date=Date())->Double? {
        guard song.revision==revision,song.duration>0,offset.isFinite else{return nil}
        return min(song.duration,max(0,presentationTime(now)+offset))
    }
    func seekRelative(_ offset:Double,revision:Int) {
        guard let target=relativeSeekTarget(offset,revision:revision) else{return}
        seekAbsolute(target,revision:revision)
    }
    func seekAbsolute(_ position:Double,revision:Int,now:Date=Date()) {
        guard !stopped,!displaySuspended,queued==nil,song.revision==revision,song.duration.isFinite,song.duration>0,position.isFinite else{return}
        let target=min(song.duration,max(0,position)),expectedID=song.id
        seekExpiry?.cancel();seekRetry?.cancel();seekRetry=nil
        let request=SeekPreview(revision:revision,target:target,duration:song.duration,issued:now,playing:song.playing,rate:song.rate)
        seekPreview=request
        let work=DispatchWorkItem{[weak self] in
            guard let self,self.seekPreview?.issued==request.issued else{return}
            self.clearSeek();self.send("refresh")
            if self.worker != nil {self.unavailable?("Плеер не подтвердил перемотку")}
        }
        seekExpiry=work;DispatchQueue.main.asyncAfter(deadline:.now()+2,execute:work)
        send("24 "+String(target))
        if worker != nil {
            // A MediaRemote path can still be settling immediately after a
            // confirmed skip. Retry once only for this exact pending position
            // and track; a newer seek, a queued track or sleep invalidates it.
            let retry=DispatchWorkItem{[weak self] in
                guard let self,!self.stopped,!self.displaySuspended,self.worker != nil,
                      self.seekPreview?.issued==request.issued,self.song.revision==revision,self.song.id==expectedID,self.queued==nil else{return}
                self.seekRetry=nil
                self.send("24 "+String(request.time(Date())))
            }
            seekRetry=retry;DispatchQueue.main.asyncAfter(deadline:.now()+0.68,execute:retry)
        }
    }
    private func backgroundControl(_ action:YandexControl.Action) {
        controls.send(action){[weak self] response in
            guard let self,!self.stopped else{return}
            switch response {
            case .sent:
                self.send("refresh")
                DispatchQueue.main.asyncAfter(deadline:.now()+0.62){[weak self] in self?.send("refresh")}
            case .permission:self.unavailable?("Разрешите универсальный доступ")
            case .closed:self.unavailable?("Яндекс Музыка закрыта")
            case .missing:self.unavailable?("Не удалось найти кнопки плеера")
            }
        }
    }
    func send(_ line:String) {
        guard !displaySuspended else{return}
        if line=="4" || line=="5" {
            let now=clock
            burst=now-lastSkip<0.44
            lastSkip=now;skipCount &+= 1
            commanded=now;direction=line=="5" ? -1:1
        }
        guard let input else {
            if started,!stopped,let code=Int(line),let action=YandexControl.Action(rawValue:code) {backgroundControl(action)}
            return
        }
        try? input.write(contentsOf:Data((line+"\n").utf8))
        if ["0","1","2"].contains(line) {
            transportRefresh?.cancel()
            let expected=line=="0" ? true:line=="1" ? false:!song.playing
            let revision=song.revision,id=song.id
            let refresh=DispatchWorkItem{[weak self] in
                guard let self,!self.displaySuspended,!self.stopped,self.song.id==id,self.song.revision==revision,self.song.playing != expected else{return}
                self.transportRefresh=nil;self.send("refresh")
            }
            transportRefresh=refresh;DispatchQueue.main.asyncAfter(deadline:.now()+1.1,execute:refresh)
        }
    }
    func stop(){
        stopped=true;started=false
        detachBridge();clearSeek();controls.reset();resetHearts();cancelPending();clearTransition();clearCoverWait()
        artworkWait?.cancel();artworkWait=nil;clearing?.cancel();clearing=nil
        publication?.cancel();publication=nil;queued=nil;task?.cancel();task=nil
        trimTransientCaches();verse = .waiting
    }
    func update(_ obj:[String:Any],_ art:CGImage?,_ palette:Palette?=nil) {
        if failed {failed=false}
        if let n=obj["localControl"] as? Int,let action=YandexControl.Action(rawValue:n) {
            backgroundControl(action)
            return
        }
        if obj["unavailable"] as? Bool == true {clearSeek();unavailable?("Перемотка сейчас недоступна");return}
        var next=Song()
        next.title=obj["title"] as? String ?? ""
        next.artist=obj["artist"] as? String ?? ""
        next.album=obj["album"] as? String ?? ""
        next.duration=Song.safeDuration(((obj["durationMicros"] as? NSNumber)?.doubleValue ?? 0)/1e6)
        next.elapsed=Song.safeDuration(((obj["elapsedTimeMicros"] as? NSNumber)?.doubleValue ?? 0)/1e6)
        if let t=(obj["timestampEpochMicros"] as? NSNumber)?.doubleValue,t.isFinite {next.stamp=Date(timeIntervalSince1970:t/1e6)}
        next.playing=(obj["playing"] as? NSNumber)?.boolValue ?? false
        next.rate=((obj["playbackRate"] as? NSNumber)?.doubleValue ?? 1)
        if !next.rate.isFinite || next.rate<=0 && next.playing {next.rate=next.playing ? 1:0}
        next.rate=max(0,min(8,next.rate))
        // sameArt refers to the previous wire packet, not necessarily the
        // song on screen. Only the commit below advances the animation ID.
        if let art {
            lastWireImage=NSImage(cgImage:art,size:NSSize(width:art.width,height:art.height))
            lastPalette=palette ?? Palette.sample(art)
        }
        if art != nil || obj["sameArt"] as? Bool == true {
            next.image=lastWireImage;next.palette=lastPalette
        }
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
                if !self.song.playing,!self.song.key.isEmpty,
                   self.playerRunning() {return}
                self.artworkWait?.cancel();self.clearCoverWait();self.task?.cancel()
                self.cancelPending();self.clearTransition();self.clearSeek();self.frame=TrackFrame();self.previousKey="";self.restoreSession()
            }
            clearing=work;DispatchQueue.main.asyncAfter(deadline:.now()+1.1,execute:work)
            return
        }
        clearing?.cancel();clearing=nil
        if song.key.isEmpty { commit(next);return }
        // A title alone is not a track identity. Two unrelated recordings
        // can share it. Require strong evidence to distinguish a real switch
        // from the normal staggered metadata corrections within one track.
        let differentRecording = next.key==song.key && !next.artist.isEmpty && !song.artist.isEmpty &&
            !next.album.isEmpty && !song.album.isEmpty && next.artist != song.artist && next.album != song.album &&
            next.duration>0 && song.duration>0 &&
            (abs(next.duration-song.duration)>1 || (commanded>lastCommit && next.image != nil && next.image !== song.image))
        if next.key==song.key && !differentRecording {
            if queued != nil {cancelPending()}
            publication?.cancel();queued=nil
            if let prior=prior?.song,prior.artist==next.artist,prior.album==next.album,
               (next.image == nil || next.image === prior.image),song.album != prior.album {
                next.artist=song.artist;next.album=song.album;next.image=song.image;next.palette=song.palette
            }
            if next.artist.isEmpty {next.artist=song.artist}
            if next.album.isEmpty {next.album=song.album}
            if next.duration<=0 {next.duration=song.duration}
            next.revision=song.revision;next.direction=song.direction
            if next.image == nil || next.image === rejectedCover {next.image=song.image;next.palette=song.palette}
            if awaitingCover && next.image != nil && next.image !== song.image {
                // Metadata arrived before this cover. Paint it in this run loop.
                clearCoverWait();artworkWait?.cancel()
            } else if next.image !== song.image && song.image != nil {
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
            if refresh {
                cancelPending();task?.cancel()
                frame=TrackFrame(song:next,verse:cached(next.id) ?? .waiting)
                if wanted {lyrics()}
            } else if !song.equivalentPresentation(to:next) {song=next}
            if let preview=seekPreview,preview.acknowledges(next,now:Date()) {clearSeek()}
            return
        }
        artworkWait?.cancel()
        if queued?.key != next.key {firstSeen=now}
        else if let buffered=queued {
            if buffered.image != nil,next.image==nil,buffered.artist==next.artist,buffered.album==next.album {
                next.image=buffered.image;next.palette=buffered.palette
            }
            if next.artist.isEmpty {next.artist=buffered.artist}
            if next.album.isEmpty {next.album=buffered.album}
            if next.duration<=0 {next.duration=buffered.duration}
        }
        // A new title frequently arrives with the previous album, artist
        // and even the previous bitmap for another 350–550 ms. Only accept
        // the cached version when the duration also matches unambiguously.
        let oldRecord = !song.album.isEmpty && next.album==song.album && next.artist==song.artist
        let mixed = oldRecord && (next.image==nil || next.image===song.image)
        if (mixed || next.image==nil),let hit=knownTrack(next),
           mixed || (next.artist==hit.artist && next.album==hit.album) {
            next.artist=hit.artist;next.album=hit.album;next.image=hit.image;next.palette=hit.palette
        }
        queued=next
        let suspect=mixed && next.artist==song.artist && next.album==song.album && (next.image==nil || next.image===song.image)
        let ready=next.image != nil && next.image !== song.image && !next.artist.isEmpty
        let echo=next.key==previousKey && commanded<=lastCommit && now-lastCommit<0.32
        if !suspect && !echo {prepare(next)}
        let rapid=(burst && now-lastSkip<0.9) || now-lastCommit<0.34
        let budget:Double
        // Yandex sometimes sends just a title during a rapid skip. Keep the
        // last complete frame until the corrected packet or a bounded timeout.
        // A complete packet still uses the original firstSeen deadline.
        let titleOnly=next.artist.isEmpty && next.duration<=0
        if suspect || titleOnly {budget=0.62}
        else if ready {budget=rapid || cache[next.id] != nil ? 0.016:0.036}
        else {budget=0.19}
        var time=firstSeen+budget
        if echo {time=max(time,firstSeen+0.145)}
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
        clearSeek()
        clearCoverWait()
        rejectedCover=nil
        let unresolved=next.image==nil || (next.image===song.image && !song.key.isEmpty)
        if unresolved {
            awaitingCover=true
            // Never pair a known old cover with a different album.
            if next.image===song.image && (!next.album.isEmpty && !song.album.isEmpty && next.album != song.album) {
                rejectedCover=song.image;next.image=nil;next.palette = .neutral
            }
            let key=next.key
            let timeout=DispatchWorkItem{[weak self] in
                guard let self,self.awaitingCover,self.song.key==key else{return}
                self.clearCoverWait()

                self.send("refresh")
            }
            coverTimeout=timeout
            DispatchQueue.main.asyncAfter(deadline:.now()+1.0,execute:timeout)
            if worker != nil {send("refresh")}
        }
        rememberSong(song)
        previousKey=song.key
        next.revision=song.revision+1
        next.direction=clock-commanded<1.6 ? direction:1
        publication?.cancel();queued=nil;lastCommit=clock
        task?.cancel()
        let pending=pendingID==next.id
        let result=cached(next.id) ?? (pending ? pendingVerse:nil)
        let inFlight=pending && result==nil && prefetch != nil
        // The committed request now belongs to the visible song. A transient
        // packet for another song may cancel speculation, never this request.
        if inFlight {task=prefetch;prefetch=nil}
        cancelPending()
        if pending {lastLookup=next.id;lookupTime=clock}
        // An interrupted crossfade must leave from the last visible title.
        let outgoing=(clock-began<0.065 ? prior:nil) ?? frame
        clearTransition()
        if !outgoing.song.title.isEmpty {
            prior=outgoing;began=clock;onTransition?(TrackRun(),next.direction)
            let revision=next.revision
            let done=DispatchWorkItem{[weak self] in
                guard let self,self.song.revision==revision else{return}
                self.objectWillChange.send();self.prior=nil;self.retire=nil
            }
            retire=done;DispatchQueue.main.asyncAfter(deadline:.now()+0.48,execute:done)
        }
        frame=TrackFrame(song:next,verse:result ?? (inFlight ? .loading:.waiting))
        if wanted && !inFlight && result==nil {lyrics()}
    }
    func lyrics(force:Bool=false) {
        guard !displaySuspended else{return}
        let s=song
        guard !s.title.isEmpty else {return}
        if !force {
            if case .lines=verse {return}
            if let saved=cached(s.id) {verse=saved;return}
            if case .loading=verse {return}
            if case .message=verse, lastLookup==s.id,clock-lookupTime<45 {return}
        }
        cancelPending();lastLookup=s.id;lookupTime=clock;task?.cancel();verse = .loading
        let request=lookup
        task=Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds:20_000_000)
            guard !Task.isCancelled else {return}
            let result=await request(s.title,s.artist,s.duration)
            guard !Task.isCancelled,let self,self.song.id==s.id else {return}
            self.remember(result,for:s.id)
            self.verse=result
        }
    }
}
