import SwiftUI
typealias LocalState<Value> = SwiftUI.State<Value>

let gold = Color(red:1,green:0.81,blue:0.25)
let muted = Color(white:0.73)
let soft = Color.white.opacity(0.078)
enum Finish {
    static let tile=RoundedRectangle(cornerRadius:14,style:.continuous)
    static let heading=Font.system(size:16,weight:.semibold,design:.rounded)
    static let secondary=Font.system(size:12,weight:.medium)
    static let touch=Animation.spring(duration:0.22,bounce:0.16)
}
struct Contour:Shape {
    var radius:CGFloat
    var animatableData:CGFloat {get{radius} set{radius=newValue}}
    func path(in r:CGRect)->Path {
        var p=Path()
        let w=r.width,h=r.height
        // The safe-area gap measures the entire top edge, including its
        // shoulders. Never shrink either corner radius to zero at rest.
        let a=min(10,h*0.20,w/4)
        let b=max(0,min(radius,h*0.55,w/2-a))
        p.move(to:.zero);p.addLine(to:.init(x:w,y:0))
        p.addQuadCurve(to:.init(x:w-a,y:a),control:.init(x:w-a,y:0))
        p.addLine(to:.init(x:w-a,y:h-b))
        p.addCurve(to:.init(x:w-a-b,y:h),control1:.init(x:w-a,y:h-b*0.32),control2:.init(x:w-a-b*0.32,y:h))
        p.addLine(to:.init(x:a+b,y:h))
        p.addCurve(to:.init(x:a,y:h-b),control1:.init(x:a+b*0.32,y:h),control2:.init(x:a,y:h-b*0.32))
        p.addLine(to:.init(x:a,y:a));p.addQuadCurve(to:.zero,control:.init(x:a,y:0))
        return p
    }
}
// Animate a drawing boundary inside a stable canvas. The text, controls and
// native views keep the same layout proposal throughout an interrupted spring.
struct ShellBoundary:Shape {
    var width:CGFloat,height:CGFloat,radius:CGFloat
    let camera:CGSize
    var animatableData:AnimatablePair<AnimatablePair<CGFloat,CGFloat>,CGFloat> {
        get{.init(.init(width,height),radius)}
        set{width=newValue.first.first;height=newValue.first.second;radius=newValue.second}
    }
    func path(in rect:CGRect)->Path {
        let dx=max(0,width-camera.width),dy=max(0,height-camera.height)
        guard camera.height>0 else{return Contour(radius:radius).path(in:CGRect(x:rect.midX-width/2,y:rect.minY,width:width,height:height))}
        // A single contour for both directions. Reserve the shoulder insets
        // outside the cutout and tuck the bottom in first on tall pages.
        guard dx>0.45 else{return Path()}
        let t=min(1,dx/64)
        let tail=(1-t)*(1-t)
        let h=camera.height+dy*(1-0.60*tail)*min(1,dx/6)
        let shoulder=min(10,h*0.20)
        let w=camera.width+dx+2*shoulder*tail
        return Contour(radius:radius).path(in:CGRect(x:0,y:0,width:w,height:h))
            .offsetBy(dx:rect.midX-w/2,dy:rect.minY)
    }
}
struct Touch:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduced
    func makeBody(configuration:Configuration)->some View {
        configuration.label.contentShape(Rectangle()).scaleEffect(!reduced && configuration.isPressed ? 0.95:1)
            .opacity(configuration.isPressed ? 0.78:1).animation(reduced ? nil:Finish.touch,value:configuration.isPressed)
    }
}
struct Symbol:View {
    @Environment(\.islandAccent) var accent
    let name:String, hint:String
    var size:CGFloat=14
    var box:CGFloat=28
    var active=false
    let action:()->Void
    @LocalState private var over=false
    @LocalState private var press=0
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View {
        Button {
            if !reduceMotion && (name=="forward.fill" || name=="backward.fill"){press &+= 1}
            action()
        } label:{
            Group {
                if name=="backward.fill" || name=="forward.fill" {
                    Image(systemName:name).keyframeAnimator(initialValue:CGFloat(0),trigger:press){view,x in
                        view.offset(x:name=="forward.fill" ? x:-x)
                    } keyframes:{ _ in CubicKeyframe(3.0,duration:0.075);SpringKeyframe(0,duration:0.20,spring:.snappy) }
                }else{Image(systemName:name)}
            }
                .font(.system(size:size,weight:.semibold)).foregroundStyle(active ? accent : (over ? .white:Color(white:0.78)))
                .scaleEffect(over && !reduceMotion ? 1.075:1).frame(width:box,height:box).background(over ? soft:active ? accent.opacity(0.11):.clear,in:Circle())
        }.help(hint).accessibilityLabel(hint).onHover{over=$0}.animation(reduceMotion ? nil:Finish.touch,value:over)
    }
}
struct Artwork:View {
    let song:Song
    let size:CGFloat
    var body:some View {
        ZStack {
            if let image=song.image {Image(nsImage:image).resizable().scaledToFill()}
            else {LinearGradient(colors:[gold,Color.orange],startPoint:.topLeading,endPoint:.bottomTrailing)
                Image(systemName:"music.note").font(.system(size:size*0.46,weight:.bold)).foregroundStyle(.black)}
        }.frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:size*0.19,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:size*0.19,style:.continuous).stroke(.white.opacity(0.12),lineWidth:0.6))
    }
}
private struct AccentKey:EnvironmentKey {static let defaultValue=Color.white}
extension EnvironmentValues {
    var islandAccent:Color { get {self[AccentKey.self]} set {self[AccentKey.self]=newValue} }
}
struct Header:View {
    @ObservedObject var island:Island
    @Environment(\.islandAccent) var accent
    var body:some View {
        let slot=min(26,floor((island.fullWidth-island.notch-42)/6))
        HStack(spacing:0){
            ZStack(alignment:.leading){
                RoundedRectangle(cornerRadius:8,style:.continuous).fill(accent.opacity(0.14)).frame(width:slot-1,height:21)
                    .offset(x:CGFloat(island.tabs.firstIndex(of:island.section) ?? 0)*slot)
                HStack(spacing:1){
                    ForEach(island.tabs,id:\.rawValue){tab in
                        Button{island.open(tab,via:.click)}label:{
                            Image(systemName:tab.icon).font(.system(size:11,weight:.semibold))
                                .foregroundStyle(island.section==tab ? accent : .white.opacity(0.65))
                                .frame(width:slot-1,height:25)
                        }.help(tab.name).accessibilityLabel(tab.name)
                    }
                }
            }
            Spacer(minLength:island.notch+2)
            Symbol(name:island.pinned ? "pin.fill":"pin",hint:island.pinned ? L10n.t("Открепить остров"):L10n.t("Закрепить остров"),size:11,box:slot,active:island.pinned){withAnimation(island.feedback){island.pinned.toggle()};island.autoClose()}
            Symbol(name:"gearshape",hint:L10n.t("Настройки"),size:12,box:slot){AppDelegate.current?.preferences()}
            if island.pinned {Symbol(name:"chevron.up",hint:L10n.t("Свернуть"),size:11,box:slot){island.close()}.transition(.scale.combined(with:.opacity))}
        }.frame(width:island.fullWidth-38,height:island.top)
    }
}
struct Root:View {
    @LocalState private var primed=false
    @LocalState private var priming=false
    @ObservedObject var island:Island
    @ObservedObject var music:Music
    var body:some View {
        if island.displaySleeping {Color.clear.frame(width:536,height:500)}
        else {visibleBody}
    }
    @ViewBuilder private var visibleBody:some View {
        let color=island.options.palette(music.song.palette)
        let boundary=ShellBoundary(width:island.width,height:island.height,radius:island.expanded ? 24:12,camera:CGSize(width:island.notch,height:island.cameraHeight))
        ZStack(alignment:.top){
            Color.clear
            ZStack(alignment:.top){
                if island.options.style==Style.glass.rawValue && island.expanded {
                    Rectangle().fill(.ultraThinMaterial).overlay(.black.opacity(0.48))
                }else{Color.black}
                layer(.tint){
                    ZStack {
                        RadialGradient(colors:[color.secondaryTint.opacity(0.25),.clear],center:UnitPoint(x:0.88,y:0.74),startRadius:0,endRadius:182*island.zoom)
                        LinearGradient(colors:[color.tint.opacity(0.145),color.tint.opacity(0.045),Color.black.opacity(0.52)],startPoint:.bottomLeading,endPoint:.topTrailing)
                        RadialGradient(colors:[color.tint.opacity(0.29),color.tint.opacity(0.09),.clear],center:UnitPoint(x:0.17,y:0.31),startRadius:0,endRadius:163*island.zoom)
                    }.mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.white,location:0.32),.init(color:.white,location:1)],startPoint:.top,endPoint:.bottom))
                    .opacity([Style.black.rawValue,Style.oled.rawValue,Style.minimal.rawValue].contains(island.options.style) ? 0:1).padding(.top,island.top-3).allowsHitTesting(false)
                    .animation(.easeInOut(duration:island.reduced ? 0.10:TrackBeat.duration(island.options)*0.55),value:color)
                }
                layer(.header){Header(island:island)}
                layer(.page){
                    ZStack(alignment:.top){
                            switch island.section {
                            case .music: Player(island:island,music:music)
                                .popover(isPresented:$island.queueOpen,arrowEdge:.bottom){QueuePanel(music:music)}
                            case .shelf:
                                if island.dragging {DropTargets(island:island).transition(.scale(scale:island.reduced ? 1:0.95).combined(with:.opacity))}
                                else {Shelf(island:island,store:island.store)}
                            case .clipboard: Clipboard(island:island,store:island.store)
                            }
                    }.frame(width:326,height:island.bodyHeight,alignment:.top)
                    .id(island.section)
                    .scaleEffect(island.zoom,anchor:.top)
                    .frame(width:island.fullWidth,height:ceil(island.bodyHeight*island.zoom),alignment:.top)
                    .padding(.top,island.top)
                    .transition(.opacity.combined(with:.scale(scale:island.reduced ? 1:0.975,anchor:.top)).combined(with:.offset(y:island.reduced ? 0:5)))
                }
                layer(.footer) {
                    if island.hasFooter {
                        Footer(island:island).scaleEffect(min(island.zoom,1.1),anchor:.bottom).padding(.bottom,7)
                    }
                }
            }.frame(width:536,height:500,alignment:.top)
            .overlay(alignment:.top) {
                if !music.song.title.isEmpty {PlayingAccessories(island:island,song:music.song).transition(.identity)}
            }
            .overlay(alignment:.top){
                if let notice=island.notice,island.expanded {
                    Text(notice).font(.system(size:12,weight:.medium)).foregroundStyle(.black).padding(.horizontal,13).padding(.vertical,7).background(color.ink,in:Capsule()).padding(.bottom,8).frame(height:island.top+island.unfoldedHeight,alignment:.bottom).allowsHitTesting(false)
                }
            }
            .overlay(alignment:.top){
                CompactSignals(island:island,musicOn:music.showsCompactPlayer)
                    .modifier(Reveal(phase:island.expanded || island.parked ? 0:1,layer:.compact,reduced:island.reduced))
                    .accessibilityHidden(island.expanded || island.parked)
            }
            .clipShape(boundary)
            .overlay {
                boundary
                    .stroke(LinearGradient(colors:[.clear,.white.opacity(0.055),color.ink.opacity(0.26)],startPoint:.top,endPoint:UnitPoint(x:0.5,y:island.height/500)),lineWidth:0.75)
                    .animation(island.feedback,value:color)
                    .opacity(island.expanded && ![Style.oled.rawValue,Style.minimal.rawValue].contains(island.options.style) ? 1:0).allowsHitTesting(false)
            }
            // The shell itself always has a real size and full opacity, even
            // when the compact player is tucked behind the physical camera.
            .animation(island.expanded ? island.motion:island.closingMotion,value:island.expanded)
            .animation(island.feedback,value:music.showsCompactPlayer)
            if !island.expanded {
                Button{island.activateButton()} label:{
                    Color.clear.frame(width:island.notch,height:island.top).contentShape(Rectangle())
                }.accessibilityLabel(L10n.t("Раскрыть остров")).transition(.identity)
            }
        }.frame(width:536,height:500,alignment:.top).buttonStyle(Touch()).foregroundStyle(.white).preferredColorScheme(.dark)
        .environment(\.islandAccent,color.ink)
        .environmentObject(island.pacer)
        // Pay the one-time SwiftUI player layout cost while hidden. The same
        // subtree is reused if the cursor arrives during this short window.
        .task(id:music.song.title.isEmpty) {
            guard !primed,!music.song.title.isEmpty else{return}
            do {try await Task.sleep(for:.milliseconds(125))}catch{return}
            guard !island.contentMounted,island.section == .music else{return}
            primed=true;priming=true
            defer {priming=false}
            try? await Task.sleep(for:.milliseconds(70))
        }
    }

    // Apply the animation outside the conditional insertion. The content
    // starts from the actual shell position, including on the very first hover.
    private func layer<V:View>(_ kind:Reveal.Layer,@ViewBuilder _ make:()->V)->some View {
        Color.clear
            .frame(width:island.fullWidth,height:kind == .header ? island.top:island.top+island.unfoldedHeight)
            .overlay(alignment:kind == .footer ? .bottom:.top) {
                if island.contentMounted || (priming && island.section == .music) {
                    ZStack {make()}.transition(.identity)
                }
            }
        .modifier(Reveal(phase:island.expanded ? 1:0,layer:kind,reduced:island.reduced))
        .allowsHitTesting(island.expanded && kind != .tint)
        .accessibilityHidden(!island.expanded)
    }
}
struct TrackTitle:View {
    let song:Song
    var body:some View {
        HStack(spacing:13) {
            Color.clear.frame(width:74,height:74)
            VStack(alignment:.leading,spacing:2) {
                RollingTitle(title:song.title).id(song.id)
                Text(song.artist).font(Finish.secondary).lineLimit(1).foregroundStyle(.white.opacity(0.74))
                Spacer(minLength:0)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(height:74)
    }
}
struct Player:View {
    @ObservedObject var island:Island
    @ObservedObject var music:Music
    var song:Song {music.song}
    var body:some View {
        if song.title.isEmpty {
            VStack(spacing:9){
                Text(music.failed ? L10n.t("Восстанавливаем связь с плеером") : L10n.t("Яндекс Музыка")).font(.system(size:14,weight:.semibold))
                HStack(spacing:13) {
                    Symbol(name:"backward.fill",hint:L10n.t("Предыдущий трек"),size:15,box:30){music.send("5")}
                    Button{music.send("2")}label:{
                        Image(systemName:"play.fill").font(.system(size:13,weight:.bold)).foregroundStyle(.black)
                            .frame(width:32,height:32).background(island.options.palette(song.palette).ink,in:Circle())
                    }.accessibilityLabel(L10n.t("Воспроизвести"))
                    Symbol(name:"forward.fill",hint:L10n.t("Следующий трек"),size:15,box:30){music.send("4")}
                }
                Button(action:launchMusic){Text(L10n.t("Открыть Яндекс Музыку")).font(.system(size:12,weight:.medium)).padding(.horizontal,13).padding(.vertical,6).background(soft,in:Capsule())}
            }.frame(maxWidth:.infinity,maxHeight:.infinity).help(L10n.t(music.playerStatus))
        }else{
            VStack(spacing:0){
                ZStack(alignment:.bottomLeading){
                    TrackSlot(frame:music.frame,prior:music.prior,role:.heading){f in
                        TrackTitle(song:f.song)
                    }.frame(height:74).clipped().allowsHitTesting(false)
                    Button(action:launchMusic){Color.clear.frame(width:74,height:74)}.accessibilityLabel(L10n.t("Открыть Яндекс Музыку")).help(L10n.t("Открыть Яндекс Музыку"))
                        .contextMenu{
                            Button(L10n.t("Очередь воспроизведения")){island.queueOpen=true}
                        }
                        .accessibilityAction(named:Text(L10n.t("Очередь воспроизведения"))){island.queueOpen=true}
                    HStack(spacing:7){
                        Symbol(name:"backward.fill",hint:L10n.t("Предыдущий трек"),size:15,box:30){music.send("5")}
                        Button{music.send("2")}label:{
                            Image(systemName:song.playing ? "pause.fill":"play.fill").font(.system(size:14,weight:.bold))
                                .contentTransition(.opacity)
                                .animation(.smooth(duration:0.18),value:song.playing)
                                .offset(x:song.playing ? 0:0.8).foregroundStyle(.black)
                                .frame(width:32,height:32)
                                .background(LinearGradient(colors:[.white.opacity(0.48),.clear],startPoint:.topLeading,endPoint:.bottomTrailing),in:Circle())
                                .background(island.options.palette(song.palette).ink,in:Circle())
                                .overlay(Circle().stroke(.white.opacity(0.24),lineWidth:0.6))
                                .shadow(color:island.options.palette(song.palette).ink.opacity(0.16),radius:6,y:1)
                                .animation(.easeInOut(duration:0.21),value:song.palette)
                        }.accessibilityLabel(song.playing ? L10n.t("Пауза"):L10n.t("Воспроизвести"))
                        Symbol(name:"forward.fill",hint:L10n.t("Следующий трек"),size:15,box:30){music.send("4")}
                        Spacer(minLength:4)
                        PlayerTools(island:island,music:music)
                    }.padding(.leading,86).padding(.trailing,3)
                    Color.clear.frame(height:37).frame(maxHeight:.infinity,alignment:.top).padding(.leading,87)
                        .help([song.title,song.artist,song.album].filter{!$0.isEmpty}.joined(separator:" · ")).allowsHitTesting(false)
                }.frame(height:74).padding(.top,4)
                TimelineView(PlayerSchedule(active:song.playing && island.expanded)){tick in
                    Progress(song:song,island:island,instant:tick.date,reduced:island.reduced)
                }.frame(height:20).padding(.top,3)
                TrackSlot(frame:music.frame,prior:music.prior,role:.words){f in
                    Lyrics(island:island,music:music,snapshot:f).id(f.song.revision)
                }
                    .frame(height:island.lyrics ? 171:23,alignment:.top)
            }
        }
    }
}
struct TimeLabel:View {
    let seconds:Double, duration:Double, remaining:Bool
    var body:some View {
        let elapsed=seconds
        let t=Int(max(0,remaining ? duration-elapsed:elapsed))
        Text(duration>0 ? (remaining ? "−":"")+String(format:"%d:%02d",t/60,t%60) : "—")
            .fixedSize().frame(width:(duration>=600 ? 33:26)+(remaining ? 8:0),alignment:remaining ? .trailing:.leading)
    }
}
struct ProgressTrack:View {
    let fraction:Double, ink:Color, showThumb:Bool
    var amount:Double
    var body:some View {
        GeometryReader { geo in
            let fill=min(1,max(0,fraction*amount))
            ZStack(alignment:.leading) {
                Capsule().fill(.white.opacity(0.21))
                Capsule().fill(LinearGradient(colors:[ink.opacity(0.78),ink],startPoint:.leading,endPoint:.trailing)).scaleEffect(x:fill,y:1,anchor:.leading)
                if showThumb {
                    Circle().fill(.white).frame(width:9,height:9).position(x:geo.size.width*fill,y:geo.size.height/2)
                }
            }
        }
        .frame(height:5)
    }
}
struct Progress:View {
    @EnvironmentObject private var clock:MotionPacer
    private var beat:TrackBeat {clock.beat}
    let song:Song,island:Island,instant:Date
    let reduced:Bool
    @LocalState var scrub:Double?
    @LocalState private var entered=false
    @LocalState private var keyboardFocus=false
    @LocalState var over=false
    var body:some View {
        let current=scrub ?? island.music.presentationTime(instant,for:song)
        let actual=min(1,current/max(song.duration,1))
        let last=island.music.prior?.song
        let oldTime=last?.time(instant) ?? current
        let oldDuration=last?.duration ?? song.duration
        let oldFraction=min(1,oldTime/max(oldDuration,1))
        let mix=scrub == nil ? beat.blend:1
        let fraction=oldFraction+(actual-oldFraction)*mix
        let shown=mix<0.5 ? oldTime:current
        let length=mix<0.5 ? oldDuration:song.duration
        let amount:Double = reduced || entered || scrub != nil || keyboardFocus ? 1:0
        HStack(spacing:8) {
            TimeLabel(seconds:shown,duration:length,remaining:false).accessibilityHidden(true)
            ZStack {
                ProgressTrack(fraction:fraction,ink:island.options.palette(song.palette).ink,showThumb:over || scrub != nil || keyboardFocus,amount:amount)
                    .frame(height:20).allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transaction{if scrub != nil {$0.animation=nil}}
                ScrubControl(revision:song.revision,duration:song.duration,position:current,
                    begin:{island.beginScrub()},
                    preview:{scrub=$0},
                    finish:{position,revision in
                        scrub=nil;island.finishScrub(position,revision:revision)
                    },hover:{over=$0},focus:{keyboardFocus=$0},relative:{offset,revision in island.music.seekRelative(offset,revision:revision)})
                    .frame(height:20)
            }.frame(height:20)
            TimeLabel(seconds:shown,duration:length,remaining:true).accessibilityHidden(true)
        }.font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.78))
        .task(id:island.contentMounted){
            guard island.contentMounted,!reduced,!entered else{return}
            await Task.yield()
            guard !Task.isCancelled else{return}
            withAnimation(.easeOut(duration:0.28)){entered=true}
        }
        .onChange(of:song.revision){_,_ in scrub=nil;if island.scrubbing {island.endScrub()}}
        .onChange(of:island.expanded){_,open in if !open {scrub=nil;keyboardFocus=false;over=false}}
        .onDisappear{if island.scrubbing {island.endScrub()}}

    }
}
extension Array where Element==Lyric {
    func activeIndex(at second:Double)->Int {
        var low=0, high=count
        while low<high {
            let mid=(low+high)/2
            if self[mid].at<=second+0.12 {low=mid+1}else{high=mid}
        }
        return Swift.max(0,low-1)
    }
}
struct Lyrics:View {
    @ObservedObject var island:Island
    @ObservedObject var music:Music
    let snapshot:TrackFrame
    @LocalState private var follow=true
    var accent:Color {island.options.palette(snapshot.song.palette).ink}
    func fold(_ title:String,active:Bool=true)->some View {
        Button {
            follow=true
            island.transition{island.lyrics.toggle()}
        } label:{
            HStack(spacing:7){
                Text(title).font(.system(size:13,weight:.medium))
                    .lineLimit(1).minimumScaleFactor(0.87).frame(maxWidth:.infinity,alignment:.leading)
                    .contentTransition(.opacity).animation(.easeOut(duration:0.22),value:title)
                Image(systemName:island.lyrics ? "chevron.up":"chevron.down").font(.system(size:9,weight:.bold)).frame(width:18,height:18)
            }.foregroundStyle(active ? accent : .white.opacity(0.6)).frame(height:23)
        }.help(title).accessibilityLabel(island.lyrics ? L10n.t("Свернуть текст"):L10n.t("Развернуть текст")).accessibilityValue(title)
    }
    var body:some View {
        switch snapshot.verse {
        case .loading,.waiting:
            VStack(alignment:.leading,spacing:14) {
                if island.lyrics {fold(L10n.t("Текст песни"))}
                HStack(spacing:8) {
                    ForEach([42,61,34],id:\.self){w in Capsule().fill(accent.opacity(0.18)).frame(width:CGFloat(w),height:4)}
                    Spacer()
                }.foregroundStyle(accent.opacity(0.7)).frame(height:23).accessibilityLabel(L10n.t("Загружаем текст песни"))
            }
        case .message(let text):
            VStack(spacing:10){
                fold(L10n.t("Текст недоступен"),active:false)
                if island.lyrics {
                    Text(text).font(.system(size:13)).foregroundStyle(muted).padding(.top,30)
                    Button{music.lyrics(force:true)}label:{Label(L10n.t("Повторить"),systemImage:"arrow.clockwise").foregroundStyle(accent)}
                }
            }
        case let .lines(lines,synced):
            TimelineView(LyricSchedule(lines:lines,song:snapshot.song,preview:music.seekPreview,active:synced && snapshot.song.playing && island.expanded)){clock in
                let active=synced ? lines.activeIndex(at:music.presentationTime(clock.date,for:snapshot.song)):0
                VStack(spacing:0){
                    if island.lyrics {
                        HStack(spacing:6){
                            fold(L10n.t("Текст песни"))
                            if synced && !follow {
                                Button{follow=true}label:{Image(systemName:"arrow.uturn.down").foregroundStyle(accent).frame(width:26,height:23)}
                                    .help(L10n.t("К текущей строке"))
                            }
                        }
                        ScrollViewReader{proxy in
                            ScrollView(.vertical,showsIndicators:false){
                                LazyVStack(alignment:.leading,spacing:9){
                                    ForEach(lines){line in
                                        Text(line.text).font(.system(size:14,weight:.medium))
                                            .scaleEffect(synced && active==line.id ? 1.07:1,anchor:.leading)
                                            .foregroundStyle(!synced ? .white : active==line.id ? accent:.white.opacity(active>line.id ? 0.38:0.65))
                                            .animation(island.reduced ? nil:.smooth(duration:0.25),value:active==line.id)
                                            .fixedSize(horizontal:false,vertical:true).padding(.trailing,23).frame(maxWidth:.infinity,alignment:.leading)
                                            .contentShape(Rectangle()).id(line.id).onTapGesture{
                                                if synced {music.seekAbsolute(line.at,revision:snapshot.song.revision);follow=true}
                                            }
                                    }
                                }.padding(.vertical,synced ? 68:9)
                            }.onScrollPhaseChange{_,next in if next == .interacting || next == .tracking {follow=false}}
                            .onChange(of:active,initial:true){old,new in
                                if synced && follow {withAnimation(.easeInOut(duration:old==new || island.reduced ? 0:0.35)){proxy.scrollTo(new,anchor:.center)}}
                            }.onChange(of:follow){_,f in if f {withAnimation(island.reduced ? nil:.smooth(duration:0.25)){proxy.scrollTo(active,anchor:.center)}}}
                            .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.white,location:0.08),.init(color:.white,location:0.9),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
                        }
                    } else {
                        let current=lines.indices.contains(active) ? lines[active].text:""
                        let preview=current.isEmpty || current=="♪" ? (lines.dropFirst(active).first{$0.text != "♪" && !$0.text.isEmpty}?.text ?? "♪") : current
                        fold(preview)
                    }
                }
            }
        }
    }
}

struct PlayerSchedule:TimelineSchedule {
    let active:Bool
    func entries(from startDate:Date,mode:TimelineScheduleMode)->AnySequence<Date>{
        if !active {return AnySequence([startDate])}
        return AnySequence(PeriodicTimelineSchedule(from:startDate,by:mode == .lowFrequency ? 1:0.25).entries(from:startDate,mode:mode))
    }
}

// The displayed lyric only changes at its next timecode. Schedule those
// boundaries directly rather than rebuilding the entire lyrics subtree 4x/sec.
struct LyricSchedule:TimelineSchedule {
    let lines:[Lyric],song:Song,preview:SeekPreview?,active:Bool
    func entries(from startDate:Date,mode:TimelineScheduleMode)->AnySequence<Date>{
        let seek=preview?.revision==song.revision ? preview:nil
        let speed=seek?.rate ?? song.rate
        guard active,speed.isFinite,speed>0 else{return AnySequence([startDate])}
        let current=seek?.time(startDate) ?? song.time(startDate)
        var dates=[startDate]
        for line in lines {
            let at=line.at-0.12
            guard at.isFinite,at>current,at<=song.duration || song.duration<=0 else{continue}
            let next=startDate.addingTimeInterval((at-current)/speed)
            if let last=dates.last,next>last {dates.append(next)}
        }
        return AnySequence(dates)
    }
}
