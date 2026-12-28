import AppKit
import Combine
import CryptoKit
import Security

final class Updates:ObservableObject {
    static let shared=Updates()
    struct Release:Decodable {
        struct Asset:Decodable {let name:String,digest:String?,size:Int,browser_download_url:String}
        let tag_name:String,assets:[Asset]
    }
    static let home="https://github.com/priffy34/NotchIsland"
    static let isLocal=Bundle.main.object(forInfoDictionaryKey:"PublicVersion") != nil
    static let assetName=isLocal ? "Ostrov-arm64.zip":"NotchIsland-arm64.zip"
    // Require a candidate to satisfy this installation’s signing policy.
    // Never re-sign a downloaded binary with a private local identity.
    static func sameSigner(_ candidate:URL,as current:URL)->Bool {
        var old:SecStaticCode?,new:SecStaticCode?,requirement:SecRequirement?
        let flags=SecCSFlags()
        guard SecStaticCodeCreateWithPath(current as CFURL,flags,&old)==errSecSuccess,let old,
              SecStaticCodeCreateWithPath(candidate as CFURL,flags,&new)==errSecSuccess,let new,
              SecCodeCopyDesignatedRequirement(old,flags,&requirement)==errSecSuccess,let requirement else{return false}
        return SecStaticCodeCheckValidity(new,flags,requirement)==errSecSuccess
    }
    let local=Bundle.main.object(forInfoDictionaryKey:"PublicVersion") as? String ?? Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.1"
    @Published var note=L10n.t("Проверка ещё не выполнялась")
    @Published var busy=false
    @Published var available:Release?
    static func version(_ tag:String)->String? {
        guard tag.range(of:#"^v[0-9]+\.[0-9]+(\.[0-9]+)?$"#,options:.regularExpression) != nil else{return nil}
        return String(tag.dropFirst())
    }
    func daily(){
        if Date().timeIntervalSince(UserDefaults.standard.object(forKey:"checked") as? Date ?? .distantPast)>86400 {check()}
    }
    func check(){
        guard !busy else{return}
        note=L10n.t("Проверяю GitHub…");busy=true
        Task { @MainActor in
            defer {busy=false}
            do {
                let (data,response)=try await URLSession.shared.data(from:URL(string:"https://api.github.com/repos/priffy34/NotchIsland/releases/latest")!)
                guard (response as? HTTPURLResponse)?.statusCode==200 else{throw URLError(.badServerResponse)}
                let r=try JSONDecoder().decode(Release.self,from:data)
                guard let v=Self.version(r.tag_name) else{throw URLError(.cannotParseResponse)}
                UserDefaults.standard.set(Date(),forKey:"checked")
                available=v.compare(local,options:.numeric) == .orderedDescending ? r:nil
                note=available==nil ? L10n.format("Новых версий нет · GitHub %@",v):L10n.format("Доступна версия %@",v)
                if Self.isLocal,available != nil,!r.assets.contains(where:{$0.name==Self.assetName}) {
                    note=L10n.t("На GitHub вышла версия ")+v+L10n.t(". Это отдельная сборка с другими разрешениями.")
                    available=nil
                }
                if available != nil {AppDelegate.current?.island.flash(Badge(id:"update",icon:"arrow.down.circle.fill",title:"NotchIsland",detail:note,tint:.mint),seconds:5)}
            }catch{note=L10n.t("Не удалось проверить GitHub. Повторите позже.")}
        }
    }
    func install(){
        guard !busy,let r=available,let v=Self.version(r.tag_name),
        let a=r.assets.first(where:{$0.name==Self.assetName}),let digest=a.digest,a.size>0,a.size<50_000_000,
        a.browser_download_url==Self.home+"/releases/download/"+r.tag_name+"/"+a.name,let url=URL(string:a.browser_download_url) else{note=L10n.t("Нет совместимого архива с контрольной суммой");return}
        let alert=NSAlert()
        alert.messageText=L10n.format("Установить NotchIsland %@ с GitHub?",v)
        alert.informativeText=Self.isLocal ? L10n.t("Сборка должна иметь ту же подпись. Остров перезапустится, временная история буфера очистится. Предыдущая версия останется рядом как резервная копия.") : L10n.t("Источник — priffy34/NotchIsland. Сборка подписана локально. Приложение перезапустится, временная история буфера очистится. Предыдущая версия останется рядом как резервная копия. У публичной версии могут быть отдельные настройки и разрешения.")
        alert.addButton(withTitle:L10n.t("Установить"));alert.addButton(withTitle:L10n.t("Отмена"))
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        busy=true;note=L10n.t("Загрузка и проверка…")
        Task { @MainActor in
            defer{busy=false}
            do {
                let (data,res)=try await URLSession.shared.data(from:url)
                guard (res as? HTTPURLResponse)?.statusCode==200,data.count==a.size else{throw URLError(.badServerResponse)}
                let target=Bundle.main.bundleURL
                let backup="NotchIsland-backup-"+UUID().uuidString.prefix(6)+".app"
                try await Task.detached(priority:.utility){
                    guard "sha256:"+SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==digest else{throw URLError(.cannotDecodeRawData)}
                    let fm=FileManager.default
                    let dir=try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
                    defer{try? fm.removeItem(at:dir)}
                    let zip=dir.appendingPathComponent("update.zip"),app=dir.appendingPathComponent(Self.isLocal ? "Остров.app":"NotchIsland.app")
                    try data.write(to:zip)
                    func run(_ path:String,_ args:[String])throws{
                        let p=Process();p.executableURL=URL(fileURLWithPath:path);p.arguments=args;try p.run();p.waitUntilExit()
                        if p.terminationStatus != 0 {throw URLError(.cannotDecodeContentData)}
                    }
                    try run("/usr/bin/ditto",["-x","-k",zip.path,dir.path])
                    try run("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
                    guard let info=Bundle(url:app),info.bundleIdentifier==Bundle.main.bundleIdentifier,(!Self.isLocal || Self.sameSigner(app,as:target)),info.object(forInfoDictionaryKey:Self.isLocal ? "PublicVersion":"CFBundleShortVersionString") as? String==v,try app.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else{throw URLError(.cannotParseResponse)}
                    _=try fm.replaceItemAt(target,withItemAt:app,backupItemName:String(backup),options:[.withoutDeletingBackupItem,.usingNewMetadataOnly])
                }.value
                let p=Process();p.executableURL=URL(fileURLWithPath:"/bin/sh")
                p.arguments=["-c","while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"","restart",String(ProcessInfo.processInfo.processIdentifier),target.path]
                try p.run();NSApp.terminate(nil)
            }catch{note=L10n.t("Не удалось установить обновление. Проверьте релиз на GitHub.")}
        }
    }
}
