import SwiftUI
import Combine

enum Feature:String,CaseIterable,Identifiable {
    case music,shelf,clipboard,spectrum,quietBluetooth,power,airpods,volume,brightness,keys,phone,systemLive,taxi,lavka,samokat,codex,inlineActivity,fullscreen,updates
    var id:String { rawValue }
    var name:String { switch self {
    case .music:return L10n.t("Яндекс Музыка")
    case .shelf:return L10n.t("Полка файлов")
    case .clipboard:return L10n.t("Буфер обмена")
    case .spectrum:return L10n.t("Эквалайзер по звуку Яндекс Музыки")
    case .quietBluetooth:return L10n.t("Без захвата звука в Bluetooth-наушниках")
    case .power:return L10n.t("Зарядка MacBook")
    case .airpods:return L10n.t("AirPods и заряд наушников")
    case .volume:return L10n.t("Громкость")
    case .brightness:return L10n.t("Яркость экрана")
    case .keys:return L10n.t("Заменять системные индикаторы клавиш")
    case .phone:return L10n.t("Эфир активности с iPhone и Mac")
    case .systemLive:return L10n.t("Показывать служебные статусы macOS")
    case .taxi:return L10n.t("Яндекс Go · Такси")
    case .lavka:return L10n.t("Яндекс Лавка и Еда")
    case .samokat:return L10n.t("Самокат")
    case .codex:return L10n.t("Активность Codex")
    case .inlineActivity:return L10n.t("Активности у камеры")
    case .fullscreen:return L10n.t("Скрывать в полноэкранных приложениях")
    case .updates:return L10n.t("Ежедневно проверять GitHub")
    }}
    var initial:Bool { ![.keys,.phone,.systemLive,.spectrum].contains(self) }
}
enum Style:String,CaseIterable {
    case adaptive="Обложка",minimal="Чёрная с акцентом",black="Чёрная",glass="Стекло",oled="AMOLED",custom="Свой цвет"
}
struct Options:Codable,Equatable {
    var flags=[String:Bool]()
    var duration=0.40, bounce=0.10, hoverDelay=0.0, closeDelay=0.23, hue=0.71
    var style=Style.adaptive.rawValue
    var folder:URL?
    subscript(_ f:Feature)->Bool {
        get { flags[f.rawValue] ?? f.initial }
        set { flags[f.rawValue]=newValue }
    }
    static func initial(forPublicInstall publicInstall:Bool)->Self {
        var result=Self()
        if publicInstall {
            // New users opt into modules which read the clipboard, local
            // Codex events or Bluetooth information. Keep existing preferences.
            for f:Feature in [.clipboard,.codex,.airpods,.phone,.spectrum,.keys] {result[f]=false}
        }
        return result
    }
    static func saved()->Self {
        guard let d=UserDefaults.standard.data(forKey:"options2"),let o=try? JSONDecoder().decode(Self.self,from:d) else{
            return initial(forPublicInstall:Bundle.main.bundleIdentifier == "io.github.priffy34.NotchIsland")
        }
        return o.sanitized()
    }
    func sanitized()->Self {
        var result=self
        func clamp(_ value:Double,_ range:ClosedRange<Double>,_ fallback:Double)->Double {
            value.isFinite ? min(range.upperBound,max(range.lowerBound,value)):fallback
        }
        result.duration=clamp(duration,0.22...0.8,0.4)
        result.bounce=clamp(bounce,0...0.26,0.1)
        result.hoverDelay=clamp(hoverDelay,0...0.7,0)
        result.closeDelay=clamp(closeDelay,0.08...1.2,0.23)
        result.hue=clamp(hue,0...1,0.71)
        if Style(rawValue:style)==nil {result.style=Style.adaptive.rawValue}
        if !Section.allCases.contains(where:{result[$0.feature]}) {result[.music]=true}
        return result
    }
    func palette(_ source:Palette)->Palette {
        switch Style(rawValue:style) {
        case .black:return .neutral
        case .oled:return Palette(hue:0,saturation:0)
        case .custom:return Palette(hue:hue,saturation:0.51)
        default:return source
        }
    }
}
extension Section {
    var feature:Feature { [Feature.music,.shelf,.clipboard][rawValue] }
}
struct Badge:Identifiable,Equatable {
    let id:String, icon:String, title:String, detail:String, tint:Color
    var end:Date?=nil
    var source:String=""
    var level:Double?=nil
    var appID:String?=nil
    var thread:UUID?=nil
    var isLive:Bool {appID != nil}
    var priority:Int {
        if appID==LiveActivities.privacyAgent {return 8}
        if icon=="phone.fill" {return 0}
        let text=(title+" "+detail).lowercased()
        if icon=="timer",let r=text.range(of:#"\b(?:\d{1,2}:)?\d{1,2}:\d{2}\b"#,options:.regularExpression),
           text[r].split(separator:":").compactMap({Int($0)}).reduce(0,{$0*60+$1})<=60 {return 0}
        if ["на месте","у двери","прибыл","arrived","at the door"].contains(where:text.contains){return 1}
        if id=="code" {return ["Нужен ответ","Ошибка"].contains(detail) ? 2:6}
        if icon=="timer" || id.hasPrefix("order.") || ["car.fill","bag.fill"].contains(icon) {return 3}
        return 4
    }
    func short(_ now:Date)->String {
        if let end { return "\(max(0,Int(ceil(end.timeIntervalSince(now)/60))))м" }
        return detail
    }
}
extension Island {
    var tabs:[Section] {Section.allCases.filter{options[$0.feature]}}
    var cards:[Badge] {
        let live=activities.filter(\.isLive)
        return activities.filter { b in
            guard b.id.hasPrefix("order.") else{return true}
            return !live.contains{a in
                let name=(a.title+" "+(a.appID ?? "")).lowercased()
                if b.id=="order.taxi" {return a.icon=="car.fill"}
                if b.id=="order.samokat" {return name.contains("самокат") || name.contains("samokat")}
                return name.contains("лавка") || name.contains("lavka") || name.contains("еда") || name.contains("eats")
            }
        }
    }
    var currentCard:Badge? {
        let list=cards
        return list.first{$0.id==selectedActivity} ?? list.first
    }
    var compactActivity:Badge? {options[.inlineActivity] ? currentCard:nil}
    var hasFooter:Bool {hud != nil || !cards.isEmpty}
    var extra:CGFloat {hasFooter ? ceil(42*min(zoom,1.1)):0}
    var feedback:Animation {reduced ? .easeOut(duration:0.11):.spring(duration:min(0.39,options.duration*0.8),bounce:options.bounce)}
    func nextCard(_ step:Int=1) {
        let list=cards
        guard list.count>1 else{return}
        let current=list.firstIndex{$0.id==currentCard?.id} ?? 0
        animateDisplay(0.43)
        withAnimation(feedback){selectedActivity=list[(current+step+list.count)%list.count].id}
    }
    var settle:Double {options.duration*(1+0.65*options.bounce)+0.05}
    func preferencesChanged(_ old:Options) {
        UserDefaults.standard.set(try? JSONEncoder().encode(options),forKey:"options2")
        guard host != nil else{return}
        if !tabs.contains(section),let first=tabs.first {if expanded {open(first)} else{section=first}}
        if old[.clipboard] != options[.clipboard] {
            if !options[.clipboard] {
                UserDefaults.standard.set(store.paused,forKey:"pausedBeforeDisabling")
                store.paused=true
            } else {store.paused=UserDefaults.standard.bool(forKey:"pausedBeforeDisabling")}
        }
        if old[.music] != options[.music] {
            if options[.music] {music.stopped=false;music.start()}
            else {music.stop();music.song=Song()}
        }
        if old.flags != options.flags || old.folder != options.folder { services.configure();shortcuts.configure() }
    }
    func replace(_ group:String,_ list:[Badge]) {
        let next=activities.filter{!$0.id.hasPrefix(group)}+list
        let ordered=next.sorted{($0.priority,$0.id)<($1.priority,$1.id)}
        guard ordered != activities else{return}
        let finished=group=="code" && list.first?.detail=="Готово" && activities.contains{$0.running && $0.thread==list.first?.thread}
        let changedCode=group=="code" && activities.first(where:{$0.id=="code"})?.detail != list.first?.detail
        let onlyValues = !changedCode && activities.map(\.id)==ordered.map(\.id)
        if !onlyValues {animateDisplay(0.43)}
        withAnimation(onlyValues ? nil:feedback){
            if let urgent=ordered.first,urgent.priority<=2,
               !activities.contains(where:{$0.id==urgent.id && $0.priority==urgent.priority}),
               (currentCard?.priority ?? Int.max)>urgent.priority {selectedActivity=nil}
            if changedCode && hud?.id=="code" {
                fadeHUD?.cancel();fadeHUD=nil;hud=nil
            }
            activities=ordered

            if !ordered.contains(where:{$0.id==selectedActivity}) {selectedActivity=nil}
        }
        if (finished || (changedCode && ["Ошибка","Нужен ответ"].contains(list.first?.detail ?? ""))) && !expanded && !concealed && options[.inlineActivity] && hud==nil && currentCard?.id=="code",let done=list.first {
            flash(done,seconds:1.75)
        }
        services.syncAudioIfNeeded()
    }
    func flash(_ b:Badge,seconds:Double=1.65) {
        animateDisplay(0.43)
        fadeHUD?.cancel()
        let entering=hud==nil || hud?.id != b.id
        if entering {
            withAnimation(feedback){hud=b}
        }else if hud != b {hud=b}
        let task=DispatchWorkItem{[weak self] in
            guard let self else{return}
            self.animateDisplay(0.28)
            withAnimation(self.feedback){self.hud=nil}
        }
        fadeHUD=task;DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:task)
    }
}
