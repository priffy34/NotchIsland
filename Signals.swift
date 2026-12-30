import SwiftUI

extension Badge {
    var running:Bool {id=="code" && (detail=="В работе" || detail.hasPrefix("В работе · "))}
    var symbol:String {
        guard id=="code" else{return icon}
        switch detail {
        case "Ошибка":return "xmark"
        case "Готово":return "checkmark"
        case "Нужен ответ":return "exclamationmark"
        case "Остановлено":return "stop.fill"
        default:return "chevron.left.forwardslash.chevron.right"
        }
    }
    var compactText:String {
        if id=="code" {
            if running && detail.contains(" · ") {return "×"+String(detail.split(separator:" ").last ?? "")}
            switch detail {
            case "В работе":return "Codex"
            case "Нужен ответ":return "Ответ"
            case "Остановлено":return "Стоп"
            default:return detail
            }
        }
        if isLive {
            if let r=detail.range(of:#"\b(?:\d{1,2}:)?\d{1,2}:\d{2}\b|\b\d{1,3}\s?(?:мин|min|%)"#,options:.regularExpression) {return String(detail[r])}
            return detail=="Нет данных" ? title:detail.components(separatedBy:" · ").first ?? title
        }
        if end != nil {return short(Date())}
        return detail.components(separatedBy:" · ").first ?? title
    }
    var ink:Color {
        if id=="code" {
            if detail=="Нужен ответ" {return Color(red:1,green:0.77,blue:0.38)}
            if detail=="Остановлено" {return .secondary}
            if detail=="Ошибка" {return .red}
            return detail=="Готово" ? .cyan:.green
        }
        return tint
    }
}

private struct ActivityMark:View {
    let item:Badge,reduced:Bool
    var body:some View {
        ZStack {
            Circle().fill(item.ink.opacity(0.13))
            if item.running {
                ActivityRing(reduced:reduced).frame(width:21,height:21)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if item.running {
                Path{p in
                    p.move(to:CGPoint(x:6.7,y:8));p.addLine(to:CGPoint(x:4.2,y:10.5));p.addLine(to:CGPoint(x:6.7,y:13))
                    p.move(to:CGPoint(x:11.7,y:7.2));p.addLine(to:CGPoint(x:9.3,y:13.8))
                    p.move(to:CGPoint(x:14.3,y:8));p.addLine(to:CGPoint(x:16.8,y:10.5));p.addLine(to:CGPoint(x:14.3,y:13))
                }.stroke(item.ink,style:StrokeStyle(lineWidth:1.5,lineCap:.round,lineJoin:.round))
            }else{
                Image(systemName:item.symbol).font(.system(size:11,weight:.bold)).foregroundStyle(item.ink)
            }
        }.frame(width:21,height:21)
            .accessibilityLabel(item.displayTitle+" · "+item.displayDetail)
    }
}

private struct LevelRail:View {
    let level:Double,ink:Color,reduced:Bool
    var body:some View {
        GeometryReader{r in
            ZStack(alignment:.leading){
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(LinearGradient(colors:[ink.opacity(0.83),ink],startPoint:.leading,endPoint:.trailing))
                    .frame(width:r.size.width*max(0,min(1,level)))
                    .shadow(color:ink.opacity(0.26),radius:3)
                    .animation(reduced ? nil:.smooth(duration:0.135),value:level)
            }
        }.frame(height:4.5)
            .transition(.opacity)
            .accessibilityHidden(true)
    }
}
private struct IndicatorIcon:View {
    let badge:Badge,reduced:Bool
    var body:some View {
        Image(systemName:badge.symbol).font(.system(size:14,weight:.semibold))
            .symbolRenderingMode(.hierarchical).foregroundStyle(badge.ink)
            .rotationEffect(.degrees(!reduced && badge.icon=="sun.max.fill" ? (badge.level ?? 0)*86:0))
            .frame(width:24,height:22)
            .contentTransition(reduced ? .opacity:.symbolEffect(.replace))
            .animation(reduced ? nil:.smooth(duration:0.16),value:badge.icon)
            .animation(reduced ? nil:.smooth(duration:0.16),value:badge.level)
    }
}
private struct Reading:View {
    let badge:Badge,reduced:Bool
    var body:some View {
        Text(badge.displayDetail).font(.system(size:12,weight:.semibold)).monospacedDigit()
            .foregroundStyle(badge.ink).lineLimit(1).minimumScaleFactor(0.82)
            .contentTransition(reduced ? .identity:.numericText(value:badge.level ?? 0))
            .animation(reduced ? nil:.easeOut(duration:0.105),value:badge.displayDetail)
    }
}
struct CompactSignals:View {
    @ObservedObject var island:Island
    let musicOn:Bool
    var body:some View {
        let half=island.notch/2
        let lift:AnyTransition=island.reduced ? .opacity:.offset(y:-14).combined(with:.opacity)
        let reduced=island.reduced
        ZStack(alignment:.top){
            if let h=island.hud {
                VStack(spacing:0){
                    HStack(spacing:0) {
                        IndicatorIcon(badge:h,reduced:reduced).frame(width:42)
                        Color.clear.frame(width:island.notch)
                        Group {
                            if h.id=="level" {Reading(badge:h,reduced:reduced)}
                            else if h.id=="code" {Image(systemName:"chevron.left.forwardslash.chevron.right").foregroundStyle(h.ink)}
                            else {Image(systemName:h.icon=="exclamationmark.triangle" ? "exclamationmark":"checkmark").font(.system(size:11,weight:.bold)).foregroundStyle(h.ink)}
                        }.frame(width:42)
                    }.frame(height:island.top)
                    if h.id=="level" {
                        LevelRail(level:h.level ?? 0,ink:h.ink,reduced:reduced)
                            .padding(.horizontal,23).padding(.top,1)
                    }else{
                        HStack(spacing:7) {
                            Text(h.displayTitle).font(.system(size:12,weight:.medium)).lineLimit(1)
                            Spacer(minLength:2)
                            Reading(badge:h,reduced:reduced).layoutPriority(1)
                        }.padding(.horizontal,22).frame(height:26)
                        if h.id=="power",let value=h.level {
                            LevelRail(level:value,ink:h.ink,reduced:reduced).padding(.horizontal,23)
                        }
                    }
                }.frame(width:max(326,island.notch+110)).background(LinearGradient(colors:[.clear,h.ink.opacity(0.065)],startPoint:.top,endPoint:.bottom))
                .id(h.id).transition(lift)
                .accessibilityElement(children:.combine).accessibilityLabel(h.displayTitle+" · "+h.displayDetail)
            }else if let b=island.compactActivity,b.isLive {
                ZStack {
                    if !musicOn {ActivityMark(item:b,reduced:reduced || island.expanded || island.parked).offset(x: -half-28)}
                    HStack(spacing:3) {
                        if musicOn {Image(systemName:b.symbol).font(.system(size:10,weight:.semibold))}
                        Text(b.displayCompactText).font(.system(size:11,weight:.bold))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.82)
                            .contentTransition(reduced ? .identity:.numericText(countsDown:true))
                            .animation(reduced ? nil:.easeOut(duration:0.14),value:b.displayCompactText)
                    }.foregroundStyle(b.ink).frame(width:55).offset(x:half+29)
                }.frame(width:0,height:island.top).id(b.id).transition(lift)
                .accessibilityElement(children:.ignore).accessibilityLabel(b.displayTitle+" · "+b.displayDetail)
            }else if let b=island.compactActivity {
                ZStack {
                    ActivityMark(item:b,reduced:reduced || island.expanded || island.parked)
                        .id(musicOn).transition(lift).offset(x:musicOn ? half+14 : -half-21)
                        .id(b.symbol).transition(reduced ? .opacity:.scale(scale:0.55).combined(with:.opacity))
                    if !musicOn {
                        Text(b.displayCompactText).font(.system(size:11,weight:.bold))
                            .foregroundStyle(b.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.74)
                            .frame(width:40).offset(x:half+21)
                            .transition(.opacity)
                    }
                }.frame(width:0,height:island.top).id(b.id)
                .transition(lift)
                .accessibilityElement(children:.ignore).accessibilityLabel(b.displayTitle+" · "+b.displayDetail)
                .help(b.displayTitle+" · "+b.displayDetail)
            }
        }.frame(width:536,alignment:.top).allowsHitTesting(false)
    }
}

struct Footer:View {
    @ObservedObject var island:Island
    @LocalState var showing=false
    var body:some View {
        let list=island.cards
        if let b=island.hud ?? island.currentCard {
            HStack(spacing:4) {
                Button {showing=true} label:{
                    HStack(spacing:8){
                        if island.hud==nil {ActivityMark(item:b,reduced:island.reduced || !island.expanded)}
                        else {IndicatorIcon(badge:b,reduced:island.reduced)}
                        Text(b.displayTitle).font(Finish.secondary).lineLimit(1).frame(maxWidth:b.isLive ? 135:nil,alignment:.leading)
                        if b.id=="level" || b.id=="power" {LevelRail(level:b.level ?? 0,ink:b.ink,reduced:island.reduced)}
                        else {Spacer(minLength:4)}
                        Reading(badge:b,reduced:island.reduced).layoutPriority(1)
                    }.frame(height:32).contentShape(Rectangle())
                }.disabled(island.hud != nil).help(L10n.t("Подробнее")).accessibilityLabel(b.displayTitle+" · "+b.displayDetail)
                .popover(isPresented:$showing,arrowEdge:.bottom){
                    VStack(alignment:.leading,spacing:9){
                        Label(b.displayTitle,systemImage:b.symbol).font(.headline).foregroundStyle(b.ink)
                        Text(b.displayDetail).fixedSize(horizontal:false,vertical:true)
                        Text(b.displaySource).font(.caption).foregroundStyle(.secondary)
                        if list.count>1 {
                            Divider()
                            ScrollView {
                                VStack(spacing:4) {
                                    ForEach(list){item in
                                        Button {
                                            showing=false
                                            withAnimation(island.feedback){island.selectedActivity=item.id}
                                        } label:{
                                            HStack(spacing:7){
                                                ActivityMark(item:item,reduced:island.reduced)
                                                VStack(alignment:.leading,spacing:2) {
                                                    Text(item.displayTitle).font(.system(size:12,weight:.semibold))
                                                    Text(item.displayDetail).font(.caption).foregroundStyle(.secondary)
                                                }.lineLimit(1)
                                                Spacer()
                                                if item.id==b.id {Image(systemName:"checkmark").foregroundStyle(item.ink)}
                                            }.padding(6).background(item.id==b.id ? item.ink.opacity(0.12):.clear,in:Finish.tile)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }.frame(height:min(192,CGFloat(list.count)*50))
                        }
                        if let id=b.thread {
                            Button(L10n.t("Открыть задачу")){
                                showing=false
                                guard let link=URL(string:"codex://threads/"+id.uuidString.lowercased()) else{return}
                                if !NSWorkspace.shared.open(link) {island.toast(L10n.t("Приложение недоступно"))}
                            }.buttonStyle(.bordered)
                        } else if b.isLive && b.appID != LiveActivities.privacyAgent {
                            Button(L10n.t("Открыть карточку macOS")){
                                showing=false
                                DispatchQueue.global(qos:.userInitiated).async {
                                    var ok=false
                                    _=LiveActivities.scan(open:b){ok=true}
                                    if !ok {DispatchQueue.main.async{island.toast(L10n.t("Карточка недоступна"))}}
                                }
                            }.buttonStyle(.bordered)
                        }
                    }.frame(width:235,alignment:.leading).padding(16)
                }.onChange(of:showing){_,open in island.choosing=open;if !open {island.autoClose()}}
                .onDisappear{if showing {island.choosing=false;island.autoClose()}}
                .onChange(of:b.id){_,_ in showing=false}
                if island.hud==nil && list.count>1 {
                    Button{island.nextCard()}label:{
                        HStack(spacing:3){
                            Text("\((list.firstIndex{$0.id==b.id} ?? 0)+1)/\(list.count)").monospacedDigit()
                            Image(systemName:"chevron.right")
                        }.font(.system(size:10,weight:.medium)).foregroundStyle(muted).padding(.leading,6).frame(height:28)
                    }.accessibilityLabel(L10n.t("Следующая активность"))
                }
            }.font(.system(size:12,weight:.medium)).frame(width:326,height:33)
                .overlay(alignment:.top){Divider().opacity(0.55)}
                .simultaneousGesture(DragGesture(minimumDistance:16).onEnded{v in
                    if island.hud==nil && abs(v.translation.width)>abs(v.translation.height) {island.nextCard(v.translation.width<0 ? 1:-1)}
                })
        }
    }
}

// A compositor animation keeps the SwiftUI hierarchy asleep between events.
// Keep AppKit's backing layer untouched. AppKit can reset its transform
// and anchor point when the hosting view is clipped, scaled or reparented.
final class TaskRingView:NSView {
    let arc=CAShapeLayer()
    var reduced=false
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        arc.fillColor=nil
        arc.strokeColor=NSColor.systemGreen.cgColor
        arc.lineWidth=1.5;arc.lineCap = .round;arc.strokeEnd=0.73
        layer?.addSublayer(arc)
        updateGeometry()
    }
    required init?(coder:NSCoder){fatalError()}
    override func layout(){super.layout();updateGeometry()}
    private func updateGeometry(){
        let size=bounds.size
        guard size.width>2,size.height>2 else{return}
        CATransaction.begin();CATransaction.setDisableActions(true)
        arc.anchorPoint=CGPoint(x:0.5,y:0.5)
        arc.bounds=CGRect(origin:.zero,size:size)
        arc.position=CGPoint(x:bounds.midX,y:bounds.midY)
        arc.path=CGPath(ellipseIn:arc.bounds.insetBy(dx:0.85,dy:0.85),transform:nil)
        arc.contentsScale=window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();updateGeometry();sync()}
    func sync(){
        guard window != nil,!reduced else{arc.removeAnimation(forKey:"orbit");return}
        guard arc.animation(forKey:"orbit")==nil else{return}
        let a=CABasicAnimation(keyPath:"transform.rotation.z")
        a.fromValue=0;a.toValue=2*Double.pi;a.duration=1.5;a.repeatCount = .infinity
        a.timingFunction=CAMediaTimingFunction(name:.linear)
        a.beginTime=floor(CACurrentMediaTime()/a.duration)*a.duration
        arc.add(a,forKey:"orbit")
    }
}
private struct ActivityRing:NSViewRepresentable {
    let reduced:Bool
    func makeNSView(context:Context)->TaskRingView {TaskRingView(frame:.init(x:0,y:0,width:21,height:21))}
    func updateNSView(_ v:TaskRingView,context:Context){v.reduced=reduced;v.sync()}
}
