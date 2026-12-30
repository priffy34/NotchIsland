import SwiftUI

struct RollingTitle:View {
    let title:String
    private static let titleFont:NSFont = {
        let base=NSFont.systemFont(ofSize:16,weight:.semibold)
        return base.fontDescriptor.withDesign(.rounded).flatMap{NSFont(descriptor:$0,size:16)} ?? base
    }()
    @Environment(\.accessibilityReduceMotion) var reduced
    @LocalState private var offset:CGFloat=0
    var body:some View {
        GeometryReader { geo in
            let overflow=ceil((title as NSString).size(withAttributes:[.font:Self.titleFont]).width)-geo.size.width
            let travel=overflow>1 && !reduced ? overflow+3:0
            Text(title).font(Finish.heading).lineLimit(1)
                .fixedSize(horizontal:travel>0,vertical:true)
                .offset(x:offset).frame(width:geo.size.width,alignment:.leading).clipped()
                .mask {
                    if travel>0 {
                        LinearGradient(stops:[.init(color:offset<0 ? .clear:.white,location:0),.init(color:.white,location:0.055),.init(color:.white,location:0.945),.init(color:offset<0 ? .white:.clear,location:1)],startPoint:.leading,endPoint:.trailing)
                            .padding(.horizontal,-1)

                    }else{Rectangle()}
                }.help(title).task(id:travel) {
                    offset=0
                    guard travel>0 else{return}
                    let duration=max(0.65,Double(travel)/30)
                    while !Task.isCancelled {
                        do {try await Task.sleep(for:.seconds(1.65))} catch{return}
                        withAnimation(.linear(duration:duration)){offset=offset==0 ? -travel:0}
                        do {try await Task.sleep(for:.seconds(duration))}catch{return}
                    }
                }
        }.frame(height:20)
    }
}

struct PlayerTools:View {
    @ObservedObject var island:Island
    @ObservedObject var music:Music
    @Environment(\.islandAccent) var accent
    @LocalState var level=0.0
    @LocalState var dragging=false
    @LocalState var hover=false
    @LocalState var dismiss:DispatchWorkItem?
    func adjust(_ value:Double){
        let device=SoundDevice.device
        let amount=min(1,max(0,value))
        guard device != 0,SoundDevice.write(device,SoundDevice.volumeKey(device),Float(amount)) else{return}
        if amount>0 && SoundDevice.read(device,SoundDevice.mute,UInt32(0),true)==1 {
            _=SoundDevice.write(device,SoundDevice.mute,UInt32(0))
        }
        level=amount
    }
    func reveal(_ visible:Bool){
        dismiss?.cancel()
        if visible {
            guard island.expanded,!island.adjustingVolume,let current=SoundDevice.level() else{return}
            level=current
            withAnimation(island.feedback){island.adjustingVolume=true}
        }else if !dragging {
            let item=DispatchWorkItem{withAnimation(island.feedback){island.adjustingVolume=false}}
            dismiss=item;DispatchQueue.main.asyncAfter(deadline:.now()+0.36,execute:item)
        }
    }
    var body:some View {
        let liked=music.liked == true,reduce=island.reduced
        HStack(spacing:6){
            if island.adjustingVolume {
                GeometryReader{r in
                    ProgressTrack(fraction:level,ink:accent,showThumb:true,amount:1)
                        .frame(height:28).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).onChanged{v in
                            dragging=true;adjust(v.location.x/max(1,r.size.width))
                        }.onEnded{_ in dragging=false;if !hover {reveal(false)}})
                }.frame(width:46,height:28).transition(.opacity).accessibilityElement().accessibilityLabel(L10n.t("Громкость системы"))
                    .accessibilityValue("\(Int(level*100))%")
                    .accessibilityAdjustableAction{d in adjust(level+(d == .increment ? 0.05:-0.05))}
            }
            // The heart and meter have fixed right-aligned hit areas. Only
            // the volume track expands into the gap before the heart.
            Symbol(name:liked ? "heart.fill":"heart",
                   hint:liked ? L10n.t("Убрать из «Мне нравится»"):L10n.t("Мне нравится"),
                   size:14,box:29,active:liked){music.refreshLike(toggle:true)}
                .keyframeAnimator(initialValue:CGFloat(1),trigger:music.heartPulse){view,k in
                    view.scaleEffect(reduce ? 1:k)
                } keyframes:{_ in CubicKeyframe(1.19,duration:0.09);SpringKeyframe(1,duration:0.26,spring:.snappy)}
                .accessibilityIdentifier("player.favorite")
                .transaction{$0.animation=nil}
            ZStack {
                if island.adjustingVolume {
                    Image(systemName:level==0 ? "speaker.slash.fill":"speaker.wave.2.fill").font(.system(size:11)).transition(.opacity)
                }
            }.frame(width:24,height:28).contentShape(Rectangle())
                .onHover{if $0 {reveal(true)}}
                .accessibilityElement().accessibilityLabel(L10n.t("Громкость")).accessibilityAction{reveal(true)}
        }.frame(width:111,height:30,alignment:.trailing).contentShape(Rectangle())
        .onHover{v in hover=v;if island.adjustingVolume {reveal(v)}}
        .onChange(of:island.hud){_,b in if island.adjustingVolume,!dragging,b?.title=="Громкость",let l=b?.level {level=l}}
        .onDisappear{dismiss?.cancel()}
        .task(id:island.expanded ? music.song.id:nil){
            guard island.expanded else{return}
            do {try await Task.sleep(for:.milliseconds(75))}catch{return}
            music.refreshLike()
            // The accessibility tree can trail the track notification.
            // Retry an unconfirmed read once before normal background polling.
            do {try await Task.sleep(for:.milliseconds(340))}catch{return}
            if music.liked==nil {music.refreshLike()}
            while !Task.isCancelled {
                do {try await Task.sleep(for:.seconds(3))}catch{return}
                music.refreshLike()
            }
        }
    }
}


struct QueuePanel:View {
    @ObservedObject var music:Music
    @LocalState private var controls=YandexControl()
    @LocalState private var snapshot=YandexControl.QueueSnapshot()
    @LocalState private var loading=true
    @LocalState private var ready=false
    @LocalState private var changing=false
    @LocalState private var request:YandexControl.QueueRequest?
    func refresh(allowOpening:Bool){
        request?.cancel()
        let next=YandexControl.QueueRequest();request=next
        loading=true;ready=false
        controls.inspectQueue(next,allowOpening:allowOpening){value in snapshot=value;loading=false;ready=true}
    }
    func change(_ option:YandexControl.PlaybackOption,_ desired:Bool){
        changing=true
        controls.setOption(option,desired:desired){state in
            if option == .repeatTrack {snapshot.repeatEnabled=state}else{snapshot.shuffleEnabled=state}
            changing=false
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            HStack{Label(L10n.t("Далее в очереди"),systemImage:"list.bullet").font(.headline);Spacer();Button(action:{refresh(allowOpening:true)}){Image(systemName:"arrow.clockwise")}.help(L10n.t("Обновить очередь в Яндекс Музыке")).disabled(loading)}
            if loading {ProgressView().frame(maxWidth:.infinity);Text(L10n.t("Проверяю очередь Яндекс Музыки…")).font(.caption).foregroundStyle(.secondary)}
            else if let entries=snapshot.upcoming,!entries.isEmpty {
                ForEach(Array(entries.enumerated()),id:\.offset){index,item in
                    HStack(spacing:8){Text("\(index+1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        VStack(alignment:.leading,spacing:2){Text(verbatim:item.title).font(.system(size:12,weight:.medium)).lineLimit(1);if !item.artist.isEmpty {Text(verbatim:item.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)}};Spacer()}
                }
            }else{
                Text(snapshot.upcoming==nil ? L10n.t(snapshot.status):L10n.t("Следующие треки не отображаются")).font(.caption).foregroundStyle(.secondary)
                if snapshot.upcoming==nil {Button(L10n.t("Получить очередь"),action:{refresh(allowOpening:true)}).disabled(loading)}
            }
            if snapshot.repeatEnabled != nil || snapshot.shuffleEnabled != nil {
                Divider()
                if let repeats=snapshot.repeatEnabled {Toggle(L10n.t("Повтор"),isOn:Binding(get:{snapshot.repeatEnabled ?? repeats},set:{change(.repeatTrack,$0)})).disabled(changing || !ready)}
                if let shuffle=snapshot.shuffleEnabled {Toggle(L10n.t("Перемешивание"),isOn:Binding(get:{snapshot.shuffleEnabled ?? shuffle},set:{change(.shuffle,$0)})).disabled(changing || !ready)}
            }
            Button(L10n.t("Открыть Яндекс Музыку"),action:launchMusic)
        }.padding(14).frame(width:260).onAppear{refresh(allowOpening:false)}
            .onChange(of:music.song.id){_,_ in refresh(allowOpening:false)}
            .onDisappear{request?.cancel();request=nil}
    }
}
