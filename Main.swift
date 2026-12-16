import SwiftUI
import ServiceManagement

@main
struct Ostrov {
    static func main(){
        let app=NSApplication.shared
        let delegate=AppDelegate()
        AppDelegate.current=delegate;app.delegate=delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
final class AppDelegate:NSObject,NSApplicationDelegate,NSMenuDelegate {
    static var current:AppDelegate?
    let island=Island()
    var status:NSStatusItem!
    var observers:[NSObjectProtocol]=[]
    func applicationDidFinishLaunching(_ note:Notification){
        if let bundle=Bundle.main.bundleIdentifier,NSRunningApplication.runningApplications(withBundleIdentifier:bundle).count>1 {
            NSApp.terminate(nil);return
        }
        signal(SIGPIPE,SIG_IGN)
        island.setup()
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"capsule.tophalf.filled",accessibilityDescription:"NotchIsland") ?? NSImage(systemSymbolName:"capsule.fill",accessibilityDescription:"NotchIsland")
        status.button?.toolTip="NotchIsland"
        let menu=NSMenu();menu.delegate=self;status.menu=menu
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in self?.island.display()})
        let center=NSWorkspace.shared.notificationCenter
        for note in [NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification,NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName:note,object:nil,queue:.main){[weak self] _ in self?.island.display();self?.island.music.send("refresh")})
        }
        for note in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName:note,object:nil,queue:.main){[weak self] n in
                if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier==yandexID {self?.island.music.send("refresh")}
            })
        }
        observers.append(center.addObserver(forName:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil,queue:.main){[weak self] _ in self?.island.reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion})
    }
    func applicationWillTerminate(_ notification:Notification){island.music.stop()}
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ name:String,_ selector:Selector,_ checked:Bool=false,_ tag:Int=0){
            let item=menu.addItem(withTitle:name,action:selector,keyEquivalent:"")
            item.target=self;item.tag=tag;item.state=checked ? .on:.off
        }
        for tab in Section.allCases {add(tab.name,#selector(selectTab(_:)),island.expanded && island.section==tab,tab.rawValue)}
        menu.addItem(.separator())
        let sizes=NSMenu(title:"Размер острова")
        let holder=menu.addItem(withTitle:"Размер острова",action:nil,keyEquivalent:"")
        holder.submenu=sizes
        for size in IslandSize.allCases {
            let item=sizes.addItem(withTitle:size.name,action:#selector(setSize(_:)),keyEquivalent:"")
            item.target=self;item.tag=size.rawValue
            item.state=island.preferredSize==size ? .on:.off
        }
        add("Открывать при наведении",#selector(toggleHover),island.hover)
        add("Записывать историю буфера",#selector(toggleCapture),!island.store.paused)
        add("Открывать при входе",#selector(login),SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Открыть Яндекс Музыку",#selector(launch))
        add("Завершить «NotchIsland»",#selector(quit))
    }
    func showMenu(){
        island.choosing=true
        let m=NSMenu();m.delegate=self
        m.popUp(positioning:nil,at:NSPoint(x:42,y:island.top+2),in:island.surface)
        island.choosing=false;island.autoClose()
    }
    @objc func setSize(_ item:NSMenuItem) {
        if let size=IslandSize(rawValue:item.tag){island.chooseSize(size)}
    }
    @objc func selectTab(_ item:NSMenuItem){island.pinned=true;island.open(Section(rawValue:item.tag))}
    @objc func toggleHover(){island.hover.toggle();UserDefaults.standard.set(!island.hover,forKey:"clickOnly")}
    @objc func toggleCapture(){island.store.paused.toggle()}
    @objc func login(){
        do {
            if SMAppService.mainApp.status == .enabled {try SMAppService.mainApp.unregister()}
            else {try SMAppService.mainApp.register();if SMAppService.mainApp.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}}
        }catch{SMAppService.openSystemSettingsLoginItems()}
    }
    @objc func launch(){launchMusic()}
    @objc func quit(){NSApp.terminate(nil)}
}
