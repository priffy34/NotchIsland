import Foundation

@main
struct DiagnosticsCheck {
    static func main() {
        typealias D = DiagnosticsSnapshot
        precondition(D.player(enabled:false,installed:true,running:true,failed:false,hasTrack:true) == .disabled)
        precondition(D.player(enabled:true,installed:false,running:false,failed:false,hasTrack:false) == .missing)
        precondition(D.player(enabled:true,installed:true,running:false,failed:false,hasTrack:false) == .waiting)
        precondition(D.player(enabled:true,installed:true,running:true,failed:true,hasTrack:true) == .failed)
        precondition(D.player(enabled:true,installed:true,running:true,failed:false,hasTrack:true) == .ready)
        precondition(D.playerControls(enabled:true,running:true,trusted:false,hasTrack:true,status:"Связь с плеером установлена") == .needsAccess)
        precondition(D.playerControls(enabled:true,running:true,trusted:true,hasTrack:true,status:"Название недоступно") == .notChecked)
        precondition(D.playerControls(enabled:true,running:true,trusted:true,hasTrack:true,status:"Связь с плеером установлена") == .ready)
        precondition(D.playerControls(enabled:true,running:true,trusted:true,hasTrack:false,status:"Связь с плеером установлена") == .waiting)
        precondition(D.audio(enabled:true,status:"Bluetooth · декоративные полоски").module == .fallback)
        precondition(D.audio(enabled:true,status:"Проверьте доступ к системному аудио").permission == .notChecked)
        precondition(D.audio(enabled:false,status:"Анализ звука Яндекс Музыки").permission == .notChecked)
        precondition(D.clipboard(enabled:false,paused:true,behavior:.denied) == .disabled)
        precondition(D.clipboard(enabled:true,paused:true,behavior:.allowed) == .paused)
        precondition(D.clipboard(enabled:true,paused:false,behavior:.denied) == .denied)
        precondition(D.clipboard(enabled:true,paused:false,behavior:.ask) == .configured)
        let system = OperatingSystemVersion(majorVersion:26,minorVersion:1,patchVersion:0)
        let d = D(modules:[.player:.ready,.clipboard:.disabled],permissions:[.accessibility:.denied])
        let report = d.report(version:"3.2.1",system:system)
        precondition(report.contains("app_version=3.2.1\n"))
        precondition(report.contains("macos_version=26.1.0\n"))
        precondition(report.contains("module.player=ready\n"))
        precondition(report.contains("permission.accessibility=denied\n"))
        precondition(report.contains("permission.clipboard=notChecked\n"))
        precondition(report.split(separator:"\n").count == 4 + D.Module.allCases.count + D.Permission.allCases.count)
        let injected = d.report(version:"secret\n/Users/person/file",system:system)
        precondition(injected.contains("app_version=unknown\n"))
        precondition(!injected.contains("secret") && !injected.contains("/Users"))
        print("PASS diagnostics states and privacy-safe report schema")
    }
}
