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
    var welcomeWindow:NSWindow?
    var settings:SettingsPanel?
    @objc func preferences(){
        if settings==nil {settings=SettingsPanel(island)}
        settings?.present(island.screen)
    }
    var status:NSStatusItem!
    var observers:[NSObjectProtocol]=[]
    private var memoryPressure:DispatchSourceMemoryPressure?
    func applicationDidFinishLaunching(_ note:Notification){
        if let bundle=Bundle.main.bundleIdentifier,NSRunningApplication.runningApplications(withBundleIdentifier:bundle).count>1 {
            NSApp.terminate(nil);return
        }
        signal(SIGPIPE,SIG_IGN)
        island.setup()
        let pressure=DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical],queue:.main)
        pressure.setEventHandler{[weak self] in self?.island.music.trimTransientCaches()}
        pressure.activate();memoryPressure=pressure
        let first = !UserDefaults.standard.bool(forKey:"seenTour16")
        let showKeySetup=island.options[.keys] && !UserDefaults.standard.bool(forKey:"seenKeySetup")
        if CommandLine.arguments.contains("--settings") || first || showKeySetup {
            UserDefaults.standard.set(true,forKey:"seenKeySetup")
            UserDefaults.standard.set(true,forKey:"seenModules")
            DispatchQueue.main.async{if first && !CommandLine.arguments.contains("--settings"){UserDefaults.standard.set(true,forKey:"seenTour16");self.guide()}else{self.preferences()}}
        }
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"capsule.tophalf.filled",accessibilityDescription:"NotchIsland") ?? NSImage(systemSymbolName:"capsule.fill",accessibilityDescription:"NotchIsland")
        status.button?.toolTip="NotchIsland"
        let menu=NSMenu();menu.delegate=self;status.menu=menu
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in self?.island.display()})
        observers.append(NotificationCenter.default.addObserver(forName:Notification.Name.NSProcessInfoPowerStateDidChange,object:nil,queue:.main){[weak self] _ in self?.island.services.syncAudioIfNeeded(force:true)})
        let center=NSWorkspace.shared.notificationCenter
        for note in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification] {
            observers.append(center.addObserver(forName:note,object:nil,queue:.main){[weak self] _ in self?.island.sleepDisplay()})
        }
        for note in [NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName:note,object:nil,queue:.main){[weak self] _ in self?.island.wakeDisplay();if self?.island.options[.music]==true {self?.island.music.recover()}})
        }
        observers.append(center.addObserver(forName:NSWorkspace.activeSpaceDidChangeNotification,object:nil,queue:.main){[weak self] _ in self?.island.display()})
        for note in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName:note,object:nil,queue:.main){[weak self] n in
                if self?.island.options[.music]==true,(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier==yandexID {
                    if note==NSWorkspace.didTerminateApplicationNotification {self?.island.music.playerClosed()}
                    self?.island.music.recover()
                }
            })
        }
        observers.append(center.addObserver(forName:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil,queue:.main){[weak self] _ in self?.island.reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion})
    }
    func applicationWillTerminate(_ notification:Notification){memoryPressure?.cancel();island.services.stop();island.pacer.stop();Spectrum.shared.stop();island.music.stop()}
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ name:String,_ selector:Selector,_ checked:Bool=false,_ tag:Int=0){
            let item=menu.addItem(withTitle:name,action:selector,keyEquivalent:"")
            item.target=self;item.tag=tag;item.state=checked ? .on:.off
        }
        for tab in island.tabs {add(tab.name,#selector(selectTab(_:)),island.expanded && island.section==tab,tab.rawValue)}
        menu.addItem(.separator())
        add(L10n.t("Настройки…"),#selector(preferences))
        add(L10n.t("Знакомство с островом…"),#selector(guide))
        let sizes=NSMenu(title:L10n.t("Размер острова"))
        let holder=menu.addItem(withTitle:L10n.t("Размер острова"),action:nil,keyEquivalent:"")
        holder.submenu=sizes
        for size in IslandSize.allCases {
            let item=sizes.addItem(withTitle:size.name,action:#selector(setSize(_:)),keyEquivalent:"")
            item.target=self;item.tag=size.rawValue
            item.state=island.preferredSize==size ? .on:.off
        }
        add(L10n.t("Открывать при наведении"),#selector(toggleHover),island.hover)
        if island.options[.clipboard] {add(L10n.t("Записывать историю буфера"),#selector(toggleCapture),!island.store.paused)}
        add(L10n.t("Открывать при входе"),#selector(login),SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        if island.options[.music] {add(L10n.t("Очередь воспроизведения"),#selector(showQueue))}
        add(L10n.t("Открыть Яндекс Музыку"),#selector(launch))
        add(L10n.t("Завершить «NotchIsland»"),#selector(quit))
    }
    @objc func showQueue(){
        guard island.options[.music],!island.displaySleeping else{return}
        island.open(.music,via:.click)
        island.queueOpen=true
    }
    @objc func setSize(_ item:NSMenuItem) {
        if let size=IslandSize(rawValue:item.tag){island.chooseSize(size)}
    }
    @objc func selectTab(_ item:NSMenuItem){island.pinned=true;island.open(Section(rawValue:item.tag),via:.click)}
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
