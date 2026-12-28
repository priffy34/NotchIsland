import SwiftUI
import ApplicationServices
import UniformTypeIdentifiers

// The exported report is built from fixed status tokens, never from content.
struct DiagnosticsSnapshot: Equatable {
    enum Status: String {
        case disabled, ready, configured, waiting, missing, denied, needsAccess, paused, failed, fallback, allowed, ask, notChecked, checking
        var title: String {
            switch self {
            case .disabled: return L10n.t("Выключено")
            case .ready: return L10n.t("Работает")
            case .configured: return L10n.t("Включено")
            case .waiting: return L10n.t("Ожидание")
            case .missing: return L10n.t("Не установлено")
            case .denied: return L10n.t("Запрещено")
            case .needsAccess: return L10n.t("Нужен доступ")
            case .paused: return L10n.t("Пауза")
            case .failed: return L10n.t("Недоступно")
            case .fallback: return L10n.t("Без захвата")
            case .allowed: return L10n.t("Разрешено")
            case .ask: return L10n.t("По запросу")
            case .notChecked: return L10n.t("Не проверено")
            case .checking: return L10n.t("Проверка")
            }
        }
        var color: Color {
            switch self {
            case .ready,.allowed: return .green
            case .missing,.denied,.needsAccess,.failed: return .orange
            default: return .secondary
            }
        }
        var icon: String {
            switch self {
            case .ready,.allowed: return "checkmark.circle.fill"
            case .missing,.denied,.needsAccess,.failed: return "exclamationmark.triangle.fill"
            case .paused: return "pause.circle"
            case .waiting,.checking: return "clock"
            default: return "circle"
            }
        }
    }
    enum Module: String, CaseIterable {
        case player, playerControls, shelf, clipboard, spectrum, power, airpods, keys, phone, codex, updates
        var title: String {
            switch self {
            case .player: return L10n.t("Яндекс Музыка")
            case .playerControls: return L10n.t("Управление плеером")
            case .shelf: return L10n.t("Полка файлов")
            case .clipboard: return L10n.t("История буфера")
            case .spectrum: return L10n.t("Анализ звука")
            case .power: return L10n.t("Зарядка MacBook")
            case .airpods: return "AirPods"
            case .keys: return L10n.t("Индикаторы клавиш")
            case .phone: return L10n.t("Активности iPhone и Mac")
            case .codex: return L10n.t("Активность Codex")
            case .updates: return L10n.t("Проверка обновлений")
            }
        }
    }
    enum Permission: String, CaseIterable {
        case accessibility, clipboard, systemAudio
        var title: String {
            switch self {
            case .accessibility: return L10n.t("Универсальный доступ")
            case .clipboard: return L10n.t("Буфер обмена")
            case .systemAudio: return L10n.t("Захват системного звука")
            }
        }
    }
    var modules: [Module: Status]
    var permissions: [Permission: Status]
    static func reportVersion(_ raw: String?) -> String {
        guard let raw,!raw.isEmpty,raw.count <= 30,raw.unicodeScalars.allSatisfy({ "0123456789.".unicodeScalars.contains($0) }) else {return "unknown"}
        return raw
    }
    func report(version: String?, system: OperatingSystemVersion) -> String {
        let version = Self.reportVersion(version)
        var lines = ["NotchIsland diagnostics", "schema=1", "app_version=\(version)", "macos_version=\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"]
        lines += Module.allCases.map { "module.\($0.rawValue)=\((modules[$0] ?? .notChecked).rawValue)" }
        lines += Permission.allCases.map { "permission.\($0.rawValue)=\((permissions[$0] ?? .notChecked).rawValue)" }
        return lines.joined(separator:"\n") + "\n"
    }
    static func player(enabled: Bool, installed: Bool, running: Bool, failed: Bool, hasTrack: Bool) -> Status {
        if !enabled {return .disabled}
        if !installed && !running {return .missing}
        if !running {return .waiting}
        if failed {return .failed}
        return hasTrack ? .ready:.waiting
    }
    static func playerControls(enabled: Bool, running: Bool, trusted: Bool, hasTrack: Bool, status: String) -> Status {
        guard enabled else{return .disabled}
        guard running else{return .waiting}
        guard trusted else{return .needsAccess}
        guard hasTrack else{return .waiting}
        switch status {
        case "Связь с плеером установлена":return .ready
        case "Кнопки плеера недоступны","Кнопка «Нравится» недоступна","Состояние лайка недоступно":return .failed
        default:return .notChecked
        }
    }
    static func audio(enabled: Bool, status: String) -> (module: Status, permission: Status) {
        guard enabled else{return (.disabled,.notChecked)}
        switch status {
        case "Анализ звука Яндекс Музыки":return (.ready,.allowed)
        case "Bluetooth · декоративные полоски":return (.fallback,.notChecked)
        case "Проверьте доступ к системному аудио","Проверьте разрешение на захват звука":return (.failed,.notChecked)
        case "Источник звука недоступен":return (.failed,.notChecked)
        default:return (.waiting,.notChecked)
        }
    }
    static func clipboard(enabled: Bool, paused: Bool, behavior: Status) -> Status {
        guard enabled else{return .disabled}
        if paused {return .paused}
        if behavior == .denied {return .denied}
        return behavior == .allowed ? .ready:.configured
    }
    private static func configured(_ on: Bool) -> Status {on ? .configured:.disabled}
    static func capture(_ island: Island) -> Self {
        let o = island.options, music = island.music, trusted = AXIsProcessTrusted()
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier:yandexID) != nil
        let running = music.playerRunning()
        let audio = Self.audio(enabled:o[.music] && o[.spectrum],status:Spectrum.shared.status)
        let clipboardAccess: Status
        switch NSPasteboard.general.accessBehavior {
        case .alwaysDeny:clipboardAccess = .denied
        case .alwaysAllow:clipboardAccess = .allowed
        case .ask:clipboardAccess = .ask
        default:clipboardAccess = .notChecked
        }
        return Self(
            modules: [
                .player:player(enabled:o[.music],installed:installed,running:running,failed:music.failed,hasTrack:!music.song.title.isEmpty),
                .playerControls:playerControls(enabled:o[.music],running:running,trusted:trusted,hasTrack:!music.song.title.isEmpty,status:music.playerStatus),
                .shelf:configured(o[.shelf]),.clipboard:clipboard(enabled:o[.clipboard],paused:island.store.paused,behavior:clipboardAccess),
                .spectrum:audio.module,.power:configured(o[.power]),.airpods:configured(o[.airpods]),
                .keys:!o[.keys] ? .disabled:!trusted ? .needsAccess:island.services.keys.active ? .ready:.failed,
                .phone:!o[.phone] ? .disabled:(!trusted || island.liveSnapshot.denied) ? .needsAccess:island.liveSnapshot.connected ? .ready:.waiting,
                .codex:configured(o[.codex]),.updates:!o[.updates] ? .disabled:Updates.shared.busy ? .checking:.configured
            ],
            permissions:[.accessibility:trusted ? .allowed:.denied,.clipboard:clipboardAccess,.systemAudio:audio.permission]
        )
    }
}

struct DiagnosticsScreen: View {
    @ObservedObject var island: Island
    var openAccess: () -> Void
    @LocalState private var snapshot = DiagnosticsSnapshot(modules:[:],permissions:[:])
    @LocalState private var notice = ""
    @LocalState private var recoveryPending = false

    private func refresh() {
        let current = DiagnosticsSnapshot.capture(island)
        if snapshot != current {snapshot = current}
    }
    private func recover() {
        guard island.options[.music] else{return}
        let music = island.music
        if !music.playerRunning() {
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier:yandexID) != nil {launchMusic()}
            else {notice = L10n.t("Яндекс Музыка не установлена.");return}
        }
        music.start()
        music.recover()
        music.refreshLike()
        recoveryPending = true
        notice = L10n.t("Запрошено переподключение. Проверяем состояние…")
        DispatchQueue.main.asyncAfter(deadline:.now()+2.5) {
            if island.options[.music] && music.playerRunning() {music.refreshLike()}
            refresh()
            recoveryPending = false
            if !island.options[.music] {notice = L10n.t("Модуль музыки выключен.");return}
            let status = snapshot.modules[.player] ?? .notChecked
            notice = L10n.format("Плеер: %@.",status.title.lowercased())
        }
    }
    private func export() {
        refresh()
        let report = snapshot.report(version:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String,system:ProcessInfo.processInfo.operatingSystemVersion)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "NotchIsland-diagnostics.txt"
        panel.message = L10n.t("Только версия приложения и macOS, статусы модулей и разрешений.")
        if panel.runModal() == .OK,let url = panel.url {
            do {
                try report.write(to:url,atomically:true,encoding:.utf8)
                notice = L10n.t("Обезличенный отчёт сохранён.")
            } catch {
                notice = L10n.t("Не удалось сохранить отчёт. Выберите доступную папку.")
            }
        }
    }
    private func card<V:View>(_ title: String,@ViewBuilder content: () -> V) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(title).font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary)
            VStack(alignment:.leading,spacing:10) {content()}
                .frame(maxWidth:.infinity,alignment:.leading).padding(14)
                .background(.white.opacity(0.052),in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.06),lineWidth:0.7))
        }
    }
    private func row(_ title: String,_ status: DiagnosticsSnapshot.Status) -> some View {
        HStack(spacing:8) {
            Image(systemName:status.icon).foregroundStyle(status.color).frame(width:17).accessibilityHidden(true)
            Text(title)
            Spacer(minLength:12)
            Text(status.title).foregroundStyle(status.color).font(.caption).multilineTextAlignment(.trailing)
        }.accessibilityElement(children:.combine)
    }
    private func hint(_ text:String) -> some View {
        Text(text).font(.system(size:11.5)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            card(L10n.t("Восстановление")) {
                HStack {
                    Button(L10n.t("Переподключить плеер"),action:recover).disabled(!island.options[.music] || recoveryPending)
                    Spacer()
                    Button(L10n.t("Обновить статусы"),action:refresh)
                }
                hint(L10n.t("Переподключение не переключает трек и не меняет настройки. Если плеер закрыт, приложение будет открыто."))
                if !notice.isEmpty {Text(notice).font(.caption)}
            }
            card(L10n.t("Состояние модулей")) {
                ForEach(DiagnosticsSnapshot.Module.allCases,id:\.self) {module in
                    row(module.title,snapshot.modules[module] ?? .notChecked)
                }
                hint(L10n.t("«Включено» означает, что модуль настроен. «Работает» подтверждается текущим состоянием. Ожидание может быть нормальным, если нет музыки или активности."))
            }
            card(L10n.t("Разрешения macOS")) {
                ForEach(DiagnosticsSnapshot.Permission.allCases,id:\.self) {permission in
                    row(permission.title,snapshot.permissions[permission] ?? .notChecked)
                }
                if snapshot.permissions[.accessibility] == .denied {
                    Button(L10n.t("Открыть универсальный доступ"),action:openAccess)
                }
                if snapshot.permissions[.systemAudio] == .needsAccess {
                    Button(L10n.t("Открыть настройки захвата звука")) {
                        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {NSWorkspace.shared.open(url)}
                    }
                }
                hint(L10n.t("Захват звука проверяется только во время активного анализа. Буфер и универсальный доступ проверяются без чтения содержимого и без запроса разрешений."))
            }
            card(L10n.t("Отчёт для поддержки")) {
                hint(L10n.t("В отчёте только версии и фиксированные статусы. Названия треков, файлы, буфер обмена, сообщения, токены и идентификаторы не сохраняются."))
                Button(L10n.t("Сохранить отчёт…"),action:export)
            }
        }.task(id:island.displaySleeping) {
            guard !island.displaySleeping else{return}
            while !Task.isCancelled {
                refresh()
                do {try await Task.sleep(for:.seconds(2))}catch{return}
            }
        }
    }
}
