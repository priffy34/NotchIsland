import AppKit
import SwiftUI
import ApplicationServices

// The mirrored Live Activity is rendered by macOS, independently of
// the iPhone Mirroring window. Read its accessibility labels only.
enum LiveActivities {
    static let marker="live-activity-pill-"
    static let privacyAgent="com.apple.accessibility.AXVisualSupportAgent"
    struct Entry:Equatable {
        var bundle:String
        var title:String
        var fields:[String]
        var service:Bool {bundle==privacyAgent}
    }
    static func clean(_ s:String)->String {
        String(s.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ").prefix(160))
    }
    static func entry(identifier:String,title:String,fields:[String])->Entry? {
        guard identifier.hasPrefix(marker) else{return nil}
        let bundle=String(identifier.dropFirst(marker.count))
        guard !bundle.isEmpty else{return nil}
        let ignored=Set(["развернуто","развёрнуто","свернуто","свёрнуто","expanded","collapsed","эфир активности","live activity","live activities","показать подробности","show details","iphone"])
        var parts=[String]()
        for v in [title]+fields {
            let item=clean(v)
            guard !item.isEmpty,!ignored.contains(item.lowercased()),!parts.contains(item) else{continue}
            parts.append(item)
        }
        let name=parts.isEmpty ? (bundle.split(separator:".").last.map(String.init) ?? "Эфир активности"):parts.removeFirst()
        return Entry(bundle:bundle,title:name,fields:parts)
    }
    static func cards(_ rows:[Entry],options:Options)->[Badge] {
        guard options[.phone] else{return []}
        var items=[Badge](),counts=[String:Int]()
        for row in rows {
            if row.service && !options[.systemLive] {continue}
            let body=([row.title]+row.fields).joined(separator:" ")
            let text=(row.bundle+" "+body).lowercased()
            let detail=Array(row.fields.prefix(4)).joined(separator:" · ")
            let kind:Feature?
            if text.contains("samokat") || text.contains("самокат") {kind = .samokat}
            else if ["лавка","lavka","яндекс еда","яндекс.еда","yandex eats","yandex.eats"].contains(where:text.contains) {kind = .lavka}
            else if ["такси","taxi","яндекс go","yandex go"].contains(where:text.contains) {kind = .taxi}
            else {kind=nil}
            if let kind,!options[kind]{continue}
            let key="live."+row.bundle
            let count=counts[key,default:0]
            counts[key]=count+1
            let id=key+"."+String(count)
            let symbol:String,tint:Color
            if row.service {symbol="hand.raised.fill";tint = .indigo}
            else if ["входящий вызов","звонок","incoming call","facetime","phone call"].contains(where:text.contains) {symbol="phone.fill";tint = .green}
            else if ["таймер","timer","mobiletimer"].contains(where:text.contains) {symbol="timer";tint = .orange}
            else if kind == .taxi {symbol="car.fill";tint = .yellow}
            else if kind == .lavka || kind == .samokat {symbol="bag.fill";tint = .mint}
            else if ["рейс","flight","airline"].contains(where:text.contains){symbol="airplane";tint = .cyan}
            else if ["трениров","workout","fitness"].contains(where:text.contains){symbol="figure.run";tint = .green}
            else {symbol="waveform.path.ecg";tint = Color(red:0.5,green:0.8,blue:1)}
            items.append(Badge(id:id,icon:symbol,title:row.title,detail:detail,tint:tint,source:"Эфир активности macOS",appID:row.bundle))
        }
        return items
    }
    struct Snapshot:Equatable {
        var rows=[Entry]()
        var connected=false
        var denied=false
        var visibleCount:Int {rows.filter{!$0.service}.count}
        var summary:String {
            if denied {return L10n.t("Для чтения карточек нужен универсальный доступ")}
            if !connected {return L10n.t("Строка меню macOS недоступна · связь с iPhone не подтверждена")}
            if visibleCount==0 {return L10n.t("В строке меню нет карточек приложений iPhone")}
            return L10n.t("Карточек приложений в строке меню · ")+String(visibleCount)
        }
    }
    static func scan(open target:Badge?=nil,pressed:()->Void={})->Snapshot {
        guard AXIsProcessTrusted() else{return Snapshot(denied:true)}
        var result=Snapshot()
        func attr(_ item:AXUIElement,_ key:String)->CFTypeRef? {
            var v:CFTypeRef?
            return AXUIElementCopyAttributeValue(item,key as CFString,&v) == .success ? v:nil
        }
        func list(_ e:AXUIElement,_ k:String=kAXChildrenAttribute)->[AXUIElement] {
            attr(e,k) as? [AXUIElement] ?? []
        }
        func strings(_ e:AXUIElement)->[String] {
            [kAXTitleAttribute,kAXDescriptionAttribute,kAXValueAttribute].compactMap{attr(e,$0) as? String}
        }
        // On current macOS releases the status strip is a separate agent.
        // Fall back to the older menu hosts only when it isn't running.
        let primary=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.MenuBarAgent")
        let hosts=primary.isEmpty ? ["com.apple.controlcenter","com.apple.systemuiserver"].flatMap{NSRunningApplication.runningApplications(withBundleIdentifier:$0)}:primary
        var best=[Entry](),seen=Set<AXUIElement>()
        for app in hosts {
            let root=AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root,0.10)
            var containers=list(root,kAXWindowsAttribute)
            if let bar=attr(root,kAXExtrasMenuBarAttribute),CFGetTypeID(bar)==AXUIElementGetTypeID(){containers.append(bar as! AXUIElement)}
            if containers.isEmpty {containers=list(root)}
            for window in containers.prefix(8) {
                guard seen.insert(window).inserted else{continue}
                let children=list(window)
                if !children.isEmpty {result.connected=true}
                var entries=[Entry]()
                for el in children.prefix(100) {
                    guard let ident=attr(el,kAXIdentifierAttribute) as? String,ident.hasPrefix(marker) else{continue}
                    var budget=28,parts=strings(el)
                    func gather(_ e:AXUIElement,_ depth:Int){
                        guard depth>0,budget>0 else{return}
                        for kid in list(e).prefix(budget) {
                            if budget<=0 {return}
                            budget-=1;parts+=strings(kid);gather(kid,depth-1)
                        }
                    }
                    gather(el,4)
                    let label=parts.first ?? ""
                    if let row=entry(identifier:ident,title:label,fields:Array(parts.dropFirst())) {
                        if let target,!row.service,target.appID==row.bundle,target.title==row.title,
                           target.id=="live."+row.bundle+"."+String(entries.filter{$0.bundle==row.bundle}.count),
                           AXUIElementPerformAction(el,kAXPressAction as CFString) == .success {
                            pressed();return result
                        }
                        entries.append(row)
                    }
                }
                // Each connected monitor may own a copy of the same strip.
                if entries.count>best.count {best=entries}
            }
        }
        result.rows=best
        return result
    }
}
