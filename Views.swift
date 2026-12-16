import SwiftUI
typealias LocalState<Value> = SwiftUI.State<Value>

let gold = Color(red:1,green:0.81,blue:0.25)
let muted = Color(white:0.66)
let soft = Color.white.opacity(0.085)
struct Contour:Shape {
    var radius:CGFloat
    var animatableData:CGFloat {get{radius} set{radius=newValue}}
    func path(in r:CGRect)->Path {
        var p=Path()
        let w=r.width,h=r.height,a=min(10,h/4),b=min(radius,h*0.55)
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
struct Touch:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.contentShape(Rectangle()).scaleEffect(configuration.isPressed ? 0.91:1)
            .opacity(configuration.isPressed ? 0.72:1).animation(.easeOut(duration:0.12),value:configuration.isPressed)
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
    var body:some View {
        Button(action:action){
            Image(systemName:name).font(.system(size:size,weight:.semibold)).foregroundStyle(active ? accent : (over ? .white:Color(white:0.78)))
                .frame(width:box,height:box).background(over || active ? soft:.clear,in:Circle())
        }.help(hint).accessibilityLabel(hint).onHover{over=$0}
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
        let slot=min(25,floor((island.fullWidth-island.notch-42)/6))
        HStack(spacing:0){
            ZStack(alignment:.leading){
                RoundedRectangle(cornerRadius:8,style:.continuous).fill(accent.opacity(0.17)).frame(width:slot-1,height:22)
                    .offset(x:CGFloat(island.section.rawValue)*slot)
                HStack(spacing:1){
                    ForEach(Section.allCases,id:\.rawValue){tab in
                        Button{island.open(tab)}label:{
                            Image(systemName:tab.icon).font(.system(size:11,weight:.semibold))
                                .foregroundStyle(island.section==tab ? accent : .white.opacity(0.53))
                                .frame(width:slot-1,height:25)
                        }.help(tab.name).accessibilityLabel(tab.name)
                    }
                }
            }
            Spacer(minLength:island.notch+2)
            Symbol(name:island.pinned ? "pin.fill":"pin",hint:"Закрепить остров",size:11,box:slot,active:island.pinned){island.pinned.toggle();island.autoClose()}
            Symbol(name:"ellipsis",hint:"Настройки",size:12,box:slot){AppDelegate.current?.showMenu()}
            Symbol(name:"chevron.up",hint:"Свернуть",size:11,box:slot){island.close()}
        }.frame(width:island.fullWidth-38,height:island.top)
    }
}
struct Root:View {
    @ObservedObject var island:Island
    @ObservedObject var music:Music
    var body:some View {
        let color=music.song.palette
        ZStack(alignment:.top){
            Color.clear
            ZStack(alignment:.top){
                Color.black
                if island.contentMounted {
                    ZStack {
                        LinearGradient(colors:[color.tint.opacity(0.28),color.tint.opacity(0.10)],startPoint:.bottomLeading,endPoint:.topTrailing)
                        RadialGradient(colors:[color.tint.opacity(0.34),.clear],center:UnitPoint(x:0.14,y:0.35),startRadius:0,endRadius:172)
                    }.mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.white,location:0.32),.init(color:.white,location:1)],startPoint:.top,endPoint:.bottom))
                    .padding(.top,island.top-3).allowsHitTesting(false)
                    .modifier(Reveal(open:island.expanded,reduced:island.reduced,delay:0,rise:0,fadeOut:0.35))
                    .animation(.easeInOut(duration:Motion.trackDuration),value:color)
                    Header(island:island)
                        .modifier(Reveal(open:island.expanded,reduced:island.reduced,delay:0.11,rise:-6))
                    ZStack(alignment:.top){
                            switch island.section {
                            case .music: Player(island:island,music:music)
                            case .shelf: Shelf(island:island,store:island.store)
                            case .clipboard: Clipboard(island:island,store:island.store)
                            }
                    }.frame(width:326,height:island.bodyHeight,alignment:.top)
                    .id(island.section)
                    .scaleEffect(island.zoom,anchor:.top)
                    .frame(width:island.fullWidth,height:ceil(island.bodyHeight*island.zoom),alignment:.top)
                    .padding(.top,island.top)
                    .transition(.opacity)
                    .modifier(Reveal(open:island.expanded,reduced:island.reduced,delay:0.055,rise:-16))
                }
                if !island.expanded {
                    Button{island.open()} label:{Color.clear.frame(width:island.notch,height:island.top)}
                    .accessibilityLabel("Раскрыть остров").transition(.identity)
                }
            }.frame(width:island.width,height:island.height,alignment:.top)
            .overlay(alignment:.top) {
                PlayingAccessories(island:island,song:music.song)
            }
            .overlay(alignment:.bottom){
                if let notice=island.notice,island.expanded {
                    Text(notice).font(.system(size:12,weight:.medium)).foregroundStyle(.black).padding(.horizontal,13).padding(.vertical,7).background(color.ink,in:Capsule()).padding(.bottom,8).allowsHitTesting(false)
                }
            }
            .clipShape(Contour(radius:island.expanded ? 24:12))
        }.frame(width:536,height:500,alignment:.top).buttonStyle(Touch()).foregroundStyle(.white).preferredColorScheme(.dark)
        .environment(\.islandAccent,color.ink)
    }
}
struct TrackTitle:View {
    let song:Song
    var body:some View {
        HStack(spacing:13) {
            Color.clear.frame(width:74,height:74)
            VStack(alignment:.leading,spacing:2) {
                Text(song.title).font(.system(size:16,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.87)
                Text(song.artist).font(.system(size:12,weight:.medium)).lineLimit(1).foregroundStyle(.white.opacity(0.69))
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
                Image(systemName:"music.note.list").font(.system(size:22)).foregroundStyle(song.palette.ink)
                Text(music.failed ? "Восстанавливаем связь с плеером" : "Включите песню в Яндекс Музыке").font(.system(size:14,weight:.medium))
                Button(action:launchMusic){Text("Открыть Яндекс Музыку").font(.system(size:12,weight:.medium)).padding(.horizontal,13).padding(.vertical,6).background(soft,in:Capsule())}
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }else{
            let dx:CGFloat=island.reduced ? 0:CGFloat(song.direction)*16
            VStack(spacing:0){
                ZStack(alignment:.bottomLeading){
                    ZStack {
                        TrackTitle(song:song).id(song.revision)
                            .transition(.asymmetric(insertion:.opacity.combined(with:.offset(x:dx)),removal:.opacity.combined(with:.offset(x:-dx))))
                    }.clipped().allowsHitTesting(false)
                    .animation(.easeInOut(duration:island.reduced ? 0.1:Motion.trackDuration),value:song.revision)
                    Button(action:launchMusic){Color.clear.frame(width:74,height:74)}.accessibilityLabel("Открыть Яндекс Музыку").help("Открыть Яндекс Музыку")
                    HStack(spacing:10){
                        Symbol(name:"backward.fill",hint:"Предыдущий трек",size:15,box:30){music.send("5")}
                        Button{music.send("2")}label:{
                            Image(systemName:song.playing ? "pause.fill":"play.fill").font(.system(size:14,weight:.bold))
                                .offset(x:song.playing ? 0:0.8).foregroundStyle(.black)
                                .frame(width:32,height:32).background(song.palette.ink,in:Circle())
                        }.accessibilityLabel(song.playing ? "Пауза":"Воспроизвести")
                        Symbol(name:"forward.fill",hint:"Следующий трек",size:15,box:30){music.send("4")}
                        Spacer(minLength:4)
                        Color.clear.frame(width:23,height:22)
                    }.padding(.leading,86).padding(.trailing,3)
                    Color.clear.frame(height:37).frame(maxHeight:.infinity,alignment:.top).padding(.leading,87)
                        .help([song.title,song.artist,song.album].filter{!$0.isEmpty}.joined(separator:" · ")).allowsHitTesting(false)
                }.frame(height:74).padding(.top,4)
                TimelineView(.animation(minimumInterval:0.25,paused:!song.playing)){tick in
                    Progress(song:song,instant:tick.date,reduced:island.reduced){music.send("24 "+String($0))}
                }.frame(height:20).padding(.top,3)
                Lyrics(island:island,music:music).id(song.revision)
                    .frame(height:island.lyrics ? 171:23,alignment:.top)
                    // The bottom row clears the moving edge before it reaches the glyphs.
                    .modifier(Reveal(open:island.expanded,reduced:island.reduced,delay:0.155,rise:-4,fadeOut:0.18))
            }
        }
    }
}
struct TimeLabel:View,Animatable {
    let seconds:Double, duration:Double, remaining:Bool
    var amount:Double
    var animatableData:Double {
        get { amount }
        set { amount=newValue }
    }
    var body:some View {
        let elapsed=seconds*min(1,max(0,amount))
        let t=Int(max(0,remaining ? duration-elapsed:elapsed))
        Text((remaining ? "−":"")+String(format:"%d:%02d",t/60,t%60))
            .fixedSize().frame(width:(duration>=600 ? 33:26)+(remaining ? 8:0),alignment:remaining ? .trailing:.leading)
    }
}
struct ProgressTrack:View,Animatable {
    let fraction:Double, ink:Color, showThumb:Bool
    var amount:Double
    var animatableData:Double {
        get {amount}
        set {amount=newValue}
    }
    var body:some View {
        GeometryReader { geo in
            let x=geo.size.width*fraction*min(1,max(0,amount))
            ZStack(alignment:.leading) {
                Capsule().fill(.white.opacity(0.21))
                Capsule().fill(ink).frame(width:x)
                if showThumb {
                    Circle().fill(.white).frame(width:9,height:9).position(x:x,y:geo.size.height/2)
                }
            }
        }
        .frame(height:showThumb ? 5:3.5)
    }
}
struct Progress:View {
    let song:Song,instant:Date
    let reduced:Bool
    @LocalState private var entered=false
    @LocalState private var interacted=false
    let seek:(Double)->Void
    @LocalState var scrub:Double?
    @LocalState var over=false
    var body:some View {
        let current=scrub ?? song.time(instant)
        let fraction=min(1,current/max(song.duration,1))
        let amount:Double = reduced || entered || interacted ? 1:0
        HStack(spacing:8) {
            TimeLabel(seconds:current,duration:song.duration,remaining:false,amount:amount)
            GeometryReader{geo in
                let w=geo.size.width
                ProgressTrack(fraction:fraction,ink:song.palette.ink,showThumb:over || scrub != nil,amount:amount)
                    .frame(height:20).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged{v in interacted=true;scrub=song.duration*min(1,max(0,v.location.x/max(1,w)))}
                    .onEnded{_ in if let scrub {seek(scrub)};scrub=nil})
                .onHover{over=$0}
            }.frame(height:20)
            TimeLabel(seconds:current,duration:song.duration,remaining:true,amount:amount)
        }.font(.system(size:10,weight:.medium,design:.rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.62))
        .accessibilityLabel("Позиция воспроизведения")
        .task {
            guard !reduced else{return}
            // The entrance changes only drawing. Never seek the player.
            try? await Task.sleep(nanoseconds:UInt64(Motion.progressDelay*1e9))
            guard !Task.isCancelled,!interacted else{return}
            withAnimation(.timingCurve(0.20,0.78,0.22,1,duration:Motion.progressDuration)){entered=true}
        }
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
    @LocalState private var follow=true
    var accent:Color {music.song.palette.ink}
    func fold(_ title:String,symbol:String="quote.opening",active:Bool=true)->some View {
        Button {
            follow=true
            island.transition{island.lyrics.toggle()}
        } label:{
            HStack(spacing:7){
                Image(systemName:symbol).font(.system(size:11,weight:.bold))
                Text(title).font(.system(size:12.5,weight:.semibold,design:.rounded))
                    .lineLimit(1).minimumScaleFactor(0.87).frame(maxWidth:.infinity,alignment:.leading)
                    .contentTransition(.opacity).animation(.easeOut(duration:0.22),value:title)
                Image(systemName:island.lyrics ? "chevron.up":"chevron.down").font(.system(size:10,weight:.bold))
            }.foregroundStyle(active ? accent : .white.opacity(0.6)).frame(height:23)
        }.help(title).accessibilityLabel(island.lyrics ? "Свернуть текст":"Развернуть текст").accessibilityValue(title)
    }
    var body:some View {
        switch music.verse {
        case .loading,.waiting:
            fold("Загружаем текст…",symbol:"text.quote",active:false)
        case .message(let text):
            VStack(spacing:10){
                fold("Текст недоступен",symbol:"text.quote",active:false)
                if island.lyrics {
                    Text(text).font(.system(size:13)).foregroundStyle(muted).padding(.top,30)
                    Button{music.lyrics(force:true)}label:{Label("Повторить",systemImage:"arrow.clockwise").foregroundStyle(accent)}
                }
            }
        case let .lines(lines,synced):
            TimelineView(.animation(minimumInterval:0.20,paused:!synced || !music.song.playing)){clock in
                let active=synced ? lines.activeIndex(at:music.song.time(clock.date)):0
                VStack(spacing:0){
                    if island.lyrics {
                        HStack(spacing:6){
                            fold("Текст песни",symbol:"text.quote")
                            if synced && !follow {
                                Button{follow=true}label:{Image(systemName:"arrow.uturn.down").foregroundStyle(accent).frame(width:26,height:23)}
                                    .help("К текущей строке")
                            }
                        }
                        ScrollViewReader{proxy in
                            ScrollView(.vertical,showsIndicators:false){
                                LazyVStack(alignment:.leading,spacing:9){
                                    ForEach(lines){line in
                                        Text(line.text).font(.system(size:15,weight:.semibold,design:.rounded))
                                            .foregroundStyle(!synced ? .white : active==line.id ? accent:.white.opacity(0.55))
                                            .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                                            .contentShape(Rectangle()).id(line.id).onTapGesture{
                                                if synced {music.send("24 "+String(line.at));follow=true}
                                            }
                                    }
                                }.padding(.vertical,synced ? 52:9)
                            }.onScrollPhaseChange{_,next in if next == .interacting || next == .tracking {follow=false}}
                            .onChange(of:active,initial:true){old,new in
                                if synced && follow {withAnimation(.easeInOut(duration:old==new || island.reduced ? 0:0.35)){proxy.scrollTo(new,anchor:.center)}}
                            }.onChange(of:follow){_,f in if f {withAnimation{proxy.scrollTo(active,anchor:.center)}}}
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
