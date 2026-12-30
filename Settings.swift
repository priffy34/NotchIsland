import SwiftUI
import ApplicationServices
import UniformTypeIdentifiers

final class SettingsPanel:NSWindowController,NSWindowDelegate {
    private weak var island:Island?
    private var lastTab:Int?
    private var mounted=false
    init(_ island:Island){
        self.island=island
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:690,height:548),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        w.title=L10n.t("Настройки ")+(Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "NotchIsland");w.titleVisibility = .hidden;w.titlebarAppearsTransparent=true
        w.isReleasedWhenClosed=false;w.isMovableByWindowBackground=true
        super.init(window:w)
        w.delegate=self
    }
    required init?(coder:NSCoder){fatalError()}
    private func mount() {
        guard !mounted,let w=window,let island else{return}
        w.contentView=NSHostingView(rootView:SettingsScreen(island:island,initialTab:lastTab,onTabChange:{[weak self] value in self?.lastTab=value}))
        mounted=true
    }
    private func unmount() {
        guard mounted else{return}
        window?.contentView=nil;mounted=false
    }
    func windowWillClose(_ notification:Notification){unmount()}
    func windowDidMiniaturize(_ notification:Notification){unmount()}
    func windowDidDeminiaturize(_ notification:Notification){mount()}
    func present(_ screen:NSScreen?){
        guard let w=window else{return}
        mount()
        if !w.isVisible,let r=screen?.visibleFrame{w.setFrameOrigin(.init(x:r.midX-w.frame.width/2,y:r.midY-w.frame.height/2))}
        NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
    }
}
struct SettingsScreen:View {
    @ObservedObject var island:Island
    @ObservedObject var updates=Updates.shared
    @LocalState var tab=0
    private let onTabChange:(Int)->Void
    init(island:Island,initialTab:Int?=nil,onTabChange:@escaping(Int)->Void={_ in}){
        self.island=island;self.onTabChange=onTabChange
        _tab=LocalState(initialValue:initialTab ?? (island.options[.keys] && !island.services.keys.active ? 5:0))
    }
    @LocalState var sample=true
    @LocalState var trusted=AXIsProcessTrusted()
    @LocalState var controlsReady=false
    @LocalState var meterState=Spectrum.shared.status
    let pages=[L10n.t("Оформление"),L10n.t("Движение"),L10n.t("Модули"),L10n.t("Активности"),L10n.t("Обновления"),L10n.t("Клавиши"),L10n.t("Диагностика")]
    let icons=["paintpalette.fill","waveform.path","square.grid.2x2.fill","bolt.horizontal.circle.fill","arrow.down.circle.fill","keyboard.fill","stethoscope"]
    var opt:Options {island.options}
    var accent:Color {opt.palette(island.music.song.image==nil ? Palette(hue:0.46,saturation:0.5):island.music.song.palette).ink}
    func openAccess(){
        _=AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary)
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func feature(_ f:Feature)->some View {
        Toggle(isOn:Binding(get:{island.options[f]},set:{val in
            island.options[f]=val
            controlsReady=island.services.keys.active
            if val && (f == .keys || f == .phone) && !AXIsProcessTrusted() {
                let prompt=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
                _=AXIsProcessTrustedWithOptions(prompt as CFDictionary)
            }
        })){HStack{Text(f.name);Spacer()}}.disabled(island.tabs.count==1 && island.tabs.first?.feature==f)
    }
    func slider(_ label:String,_ binding:Binding<Double>,_ bounds:ClosedRange<Double>,_ suffix:String=L10n.t(" с"))->some View {
        HStack {
            Text(label).frame(width:145,alignment:.leading)
            Slider(value:binding,in:bounds,step:0.01)
            Text(String(format:"%.2f",binding.wrappedValue)+suffix).monospacedDigit().foregroundStyle(.secondary).frame(width:62,alignment:.trailing)
        }
    }
    func group<V:View>(_ title:String,@ViewBuilder _ content:()->V)->some View {
        VStack(alignment:.leading,spacing:11){
            Text(title).font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary)
            VStack(alignment:.leading,spacing:12){content()}.frame(maxWidth:.infinity,alignment:.leading).padding(14)
            .background(.white.opacity(0.052),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.06),lineWidth:0.7))
        }
    }
    func hint(_ text:String)->some View {Text(text).font(.system(size:11.5)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
    var preview:some View {
        let factor=island.zoom
        return ZStack(alignment:.top){
            LinearGradient(colors:[accent.opacity(0.36),.indigo.opacity(0.46),.purple.opacity(0.29)],startPoint:.topLeading,endPoint:.bottomTrailing)
            ZStack(alignment:.top){
                if opt.style==Style.glass.rawValue {Rectangle().fill(.ultraThinMaterial)}else{Color.black}
                Group {
                    VStack(alignment:.leading,spacing:7){
                        HStack(spacing:10){
                            Artwork(song:island.music.song,size:35)
                            VStack(alignment:.leading,spacing:2) {
                                Text(island.music.song.title.isEmpty ? L10n.t("Яндекс Музыка"):island.music.song.title).fontWeight(.semibold).lineLimit(1)
                                Text(L10n.t("Предпросмотр")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer();Image(systemName:"play.fill").foregroundStyle(accent)
                        }
                        ProgressView(value:0.42).tint(accent)
                    }.padding(.horizontal,22).padding(.top,17).frame(width:224*factor)
                    .background(LinearGradient(colors:[.clear,accent.opacity([Style.black.rawValue,Style.oled.rawValue,Style.minimal.rawValue].contains(opt.style) ? 0:0.21)],startPoint:.top,endPoint:.bottom))
                    .modifier(Reveal(phase:sample ? 1:0,layer:.page,reduced:island.reduced))
                    .accessibilityHidden(!sample)
                }
            }.frame(width:sample ? 224*factor:148,height:sample ? 84:21).clipShape(Contour(radius:sample ? 17:9))
            Text(L10n.t("Нажмите для проверки")).font(.caption2).foregroundStyle(.white.opacity(0.8)).frame(maxHeight:.infinity,alignment:.bottom).padding(.bottom,8)
        }.frame(height:116).clipShape(RoundedRectangle(cornerRadius:16)).contentShape(Rectangle()).onTapGesture{
            withAnimation(sample ? island.closingMotion:island.motion){sample.toggle()}
        }.animation(.smooth(duration:0.3),value:island.zoom)
    }
    @ViewBuilder var content:some View {
        switch tab {
        case 0:
            preview
            group(L10n.t("Быстрый старт")){
                Label(L10n.t("Наведите на вырез камеры или нажмите на него"),systemImage:"cursorarrow")
                Label(L10n.t("Воспроизводите музыку в настольной Яндекс Музыке"),systemImage:"music.note")
                Label(L10n.t("Перетащите файл на вырез, чтобы добавить на полку"),systemImage:"tray.and.arrow.down")
                HStack {
                    Button(L10n.t("Открыть музыку"),action:launchMusic)
                    Spacer()
                    Button(L10n.t("Выбрать модули")){tab=2}
                }
                hint(L10n.t("История буфера, анализ звука, AirPods и активность Codex включаются в модулях. Доступы macOS нужны только для соответствующих функций."))
            }
            group(L10n.t("Внешний вид")){
                Picker(L10n.t("Размер"),selection:Binding(get:{island.preferredSize},set:{island.chooseSize($0)})){
                    ForEach(IslandSize.allCases,id:\.self){s in Text(s.name).tag(s)}
                }
                Picker(L10n.t("Тема"),selection:$island.options.style){
                    ForEach(Style.allCases,id:\.rawValue){s in Text(L10n.t(s.rawValue)).tag(s.rawValue)}
                }
                if opt.style==Style.custom.rawValue {slider(L10n.t("Оттенок"),$island.options.hue,0...1,"")}
                feature(.inlineActivity)
                hint(L10n.t("Во время музыки статус занимает место эквалайзера у камеры. Раскройте остров для подробностей."))
                feature(.fullscreen)
            }
            group(L10n.t("Открытие")){
                Toggle(isOn:Binding(get:{island.hover},set:{v in island.hover=v;UserDefaults.standard.set(!v,forKey:"clickOnly")})){HStack{Text(L10n.t("При наведении на вырез"));Spacer()}}
                hint(L10n.t("В полноэкранном режиме скрытая панель по-прежнему открывается у камеры."))
            }
        case 1:
            preview
            group(L10n.t("Характер движения")){
                HStack{
                    ForEach(Preset.allCases,id:\.self){preset in
                        let selected=preset.apply(opt)==opt
                        Button{island.options=preset.apply(opt);withAnimation(island.motion){sample.toggle()}}label:{
                            Text(L10n.t(preset.rawValue)).frame(maxWidth:.infinity).padding(.vertical,8)
                                .background(selected ? accent.opacity(0.18):soft,in:RoundedRectangle(cornerRadius:9))
                                .foregroundStyle(selected ? accent:.white)
                        }.buttonStyle(.plain)
                    }
                }
                hint(L10n.t("Наведение мягкое, нажатие быстрее. Для перетаскивания остров раскрывается сразу."))
                DisclosureGroup(L10n.t("Точная настройка")){

                slider(L10n.t("Длительность"),$island.options.duration,0.22...0.8)
                slider(L10n.t("Упругость"),$island.options.bounce,0...0.26,"")
                slider(L10n.t("До открытия"),$island.options.hoverDelay,0...0.7)
                slider(L10n.t("До сворачивания"),$island.options.closeDelay,0.08...1.2)
                Button(L10n.t("По умолчанию")){var v=opt;v.duration=0.4;v.bounce=0.1;v.hoverDelay=0;v.closeDelay=0.23;island.options=v}
                }
            }
            hint(L10n.t("Системная настройка «Уменьшение движения» имеет приоритет."))
        case 2:
            group(L10n.t("Разделы острова")){feature(.music);feature(.shelf);feature(.clipboard)}
            if opt[.shelf] {
                group(L10n.t("Полка")){
                    Toggle(L10n.t("Убирать после успешного перетаскивания"),isOn:Binding(get:{island.store.cleanOnDrop},set:{island.store.cleanOnDrop=$0;island.objectWillChange.send()}))
                    hint(L10n.t("Снимаются только ссылки. ⌘ + щелчок выбирает несколько файлов, пробел открывает просмотр, двойной щелчок открывает файл."))
                }
            }
            if opt[.clipboard] {
                group(L10n.t("История буфера")){Exclusions(store:island.store)}
            }
            if opt[.music] {
                group(L10n.t("Фоновое управление Яндекс Музыкой")){
                    hint(L10n.t("Если медиаклавиши заняты другим приложением, остров использует кнопки открытого плеера в фоне. Оставьте Яндекс Музыку запущенной."))
                    PlayerStatus(music:island.music)
                    if trusted {Label(L10n.t("Универсальный доступ разрешён"),systemImage:"checkmark.circle.fill").foregroundStyle(accent)}
                    else {Button(L10n.t("Открыть универсальный доступ")){openAccess()}}
                }
            }
            group(L10n.t("Наушники и питание")){
                feature(.airpods)
                feature(.power)
                hint(L10n.t("При подключении AirPods остров показывает одну тихую карточку с доступным зарядом."))
            }
            group(L10n.t("Полоски у обложки")){
                feature(.spectrum)
                if opt[.spectrum] {
                    feature(.quietBluetooth)
                    hint(L10n.t(meterState))
                    if opt[.quietBluetooth] {hint(L10n.t("В Bluetooth-наушниках полоски двигаются без анализа звука. На динамиках эквалайзер реагирует на музыку."))}
                }else{hint(L10n.t("Сейчас полоски декоративные. Для анализа музыки потребуется разрешение macOS на захват звука."))}
            }
        case 5:
            group(L10n.t("Сочетания клавиш")){
                ShortcutSettings(shortcuts:island.shortcuts)
                hint(L10n.t("Esc сворачивает остров. Быстрая вставка использует последнюю запись истории. В поиске Return вставляет выбранный результат. Если команда вставки недоступна, используйте ⌘V."))
            }
            group(L10n.t("Перемотка музыки")){
                SeekStepPicker()
                hint(L10n.t("Выберите ползунок и используйте ← / →. Shift увеличивает шаг втрое; Home и End — начало и конец трека."))
            }
            group(L10n.t("Где показывать громкость и яркость")){
                Picker(L10n.t("Индикатор"),selection:Binding(get:{opt[.keys]},set:{v in
                    var updated=opt
                    updated[.keys]=v
                    if v && !updated[.volume] && !updated[.brightness] {updated[.volume]=true;updated[.brightness]=true}
                    island.options=updated
                    controlsReady=island.services.keys.active
                })){
                    Text("macOS").tag(false);Text(L10n.t("Остров")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().controlSize(.regular)
                HStack(spacing:8) {
                    Circle().fill(opt[.keys] && !controlsReady ? Color.orange:Color.green).frame(width:7,height:7)
                    Text(opt[.keys] && controlsReady ? L10n.t("Клавиши обрабатывает остров"):L10n.t("Работают индикаторы macOS")).fontWeight(.medium)
                }
                if opt[.keys] && !controlsReady {
                    hint(trusted ? L10n.t("Проверьте доступ и повторите подключение. Пока клавиши обрабатывает macOS."):L10n.t("Разрешите «Острову» универсальный доступ. До этого появится только системная шкала."))
                    Button(trusted ? L10n.t("Подключить клавиши"):L10n.t("Открыть универсальный доступ")){
                        if trusted {island.services.keys.configure(island);controlsReady=island.services.keys.active}
                        else {openAccess()}
                    }
                }else if !opt[.keys]{hint(L10n.t("Остров не вмешивается в работу клавиш. Громкость и яркость показывает только система."))}
            }.onAppear{controlsReady=island.services.keys.active}
            if opt[.keys] {
                group(L10n.t("Какие клавиши передать острову")){
                    feature(.volume).disabled(!opt[.brightness])
                    feature(.brightness).disabled(!opt[.volume])
                    hint(L10n.t("Выключенный регулятор остаётся у macOS. Для точной настройки удерживайте ⇧ и ⌥. В полноэкранном режиме со скрытым островом работают шкалы macOS."))
                }
            }
            group(L10n.t("Предпросмотр без изменения настроек Mac")){
                HStack(spacing:10){
                    Button(L10n.t("Громкость")){island.flash(Badge(id:"level",icon:"speaker.wave.2.fill",title:"Громкость",detail:"50%",tint:.white,level:0.5),seconds:1.6)}
                    Button(L10n.t("Яркость")){island.flash(Badge(id:"level",icon:"sun.max.fill",title:"Яркость",detail:"75%",tint:.yellow,level:0.75),seconds:1.6)}
                }
            }
        case 3:
            group(L10n.t("Эфир активности")){
                feature(.phone)
                if opt[.phone] {
                    let info=island.liveSnapshot
                    HStack(spacing:7){
                        Circle().fill(!trusted || !info.connected ? .orange:.green).frame(width:7,height:7)
                        Text(info.summary).fontWeight(.medium)
                    }
                    if !trusted {Button(L10n.t("Открыть универсальный доступ")){openAccess()}}
                    hint(L10n.t("Карточки поступают по беспроводной связи через macOS. После настройки видеоповтора его окно можно закрыть. Если карточка есть только на iPhone, остров её не получит."))
                    if !info.rows.isEmpty {
                        ForEach(Array(info.rows.enumerated()),id:\.offset){_,row in
                            if !row.service || opt[.systemLive] {
                                VStack(alignment:.leading,spacing:3){
                                    Text(row.title).fontWeight(.semibold).lineLimit(1)
                                    if !row.fields.isEmpty {hint(row.fields.joined(separator:" · "))}
                                }
                            }
                        }
                    }
                    feature(.systemLive)
                    hint(L10n.t("Служебные статусы включают индикатор универсального доступа. Системные значки Mac остаются на месте."))
                }
            }
            if opt[.phone] {
                group(L10n.t("Заказы и поездки")){
                    feature(.taxi);feature(.lavka);feature(.samokat)
                    hint(L10n.t("Другие приложения с карточкой в строке меню поддерживаются автоматически. Нажмите нижнюю строку для подробностей. Смахните её или нажмите счётчик справа для переключения."))
                }
            }
            DisclosureGroup(L10n.t("Экспериментально · файлы из «Команд»")){
                hint(L10n.t("Выберите общую папку iCloud Drive. В «Командах» на iPhone сохраняйте текст «В пути 12 мин» с заменой в taxi.txt, lavka.txt, food.txt или samokat.txt. Время считается от изменения файла. Очистите файл для завершения."))
                HStack{
                    Button(opt.folder?.lastPathComponent ?? L10n.t("Выбрать папку…")){
                        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.canCreateDirectories=true
                        if p.runModal() == .OK {island.options.folder=p.url}
                    }
                    if opt.folder != nil {Button(L10n.t("Отключить")){island.options.folder=nil}}
                }
            }
            group(L10n.t("Задачи")){
                feature(.codex)
                hint(L10n.t("Статус определяется по локальным журналам ~/.codex/sessions. Текст сообщений не отображается и никуда не отправляется."))
            }
            if !island.cards.isEmpty {group(L10n.t("Сейчас")){ForEach(island.cards){b in Text(b.displayTitle+" · "+b.displayDetail+" · "+b.displaySource)}}}
        case 6:
            DiagnosticsScreen(island:island,openAccess:openAccess)
        default:
            group(L10n.t("Обновления · канал NotchIsland ")+updates.local){
                feature(.updates)
                Text(updates.note).foregroundStyle(.secondary)
                HStack {
                    Button(L10n.t("Проверить сейчас")){updates.check()}.disabled(updates.busy)
                    if updates.available != nil {Button(L10n.t("Обновить…")){updates.install()}.disabled(updates.busy)}
                }
                Link(L10n.t("Релизы на GitHub"),destination:URL(string:Updates.home+"/releases")!)
                if Updates.isLocal {hint(L10n.t("Для сохранения разрешений подходит обновление с тем же идентификатором и подписью. Публичная сборка устанавливается отдельно."))}
                hint(L10n.t("Проверка обращается к GitHub. Установка только после подтверждения, с проверкой SHA-256 и резервной копией."))
            }
        }
    }
    var body:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:6){
                HStack {Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:36,height:36);Text(Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "NotchIsland").font(.headline)}.padding(.bottom,15)
                ForEach([0,1,5,2,3,6,4],id:\.self){n in
                    Button{withAnimation(island.feedback){tab=n}}label:{
                        HStack(spacing:9){Image(systemName:icons[n]).frame(width:20).foregroundStyle(tab==n ? accent:.secondary);Text(pages[n]);Spacer()}
                            .padding(9).background(tab==n ? accent.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button(L10n.t("Закрыть настройки")){AppDelegate.current?.settings?.close()}.keyboardShortcut("w").buttonStyle(.plain).foregroundStyle(.secondary).padding(.leading,8)
                Text("Apple Silicon   ·   "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? updates.local)).foregroundStyle(.secondary).font(.caption).padding(8)
            }.padding(.horizontal,13).padding(.top,47).padding(.bottom,14).frame(width:186).background(.white.opacity(0.035))
            Divider()
            VStack(alignment:.leading,spacing:12) {
                Text(pages[tab]).font(.system(size:23,weight:.bold)).padding(.horizontal,24)
                ScrollView {VStack(alignment:.leading,spacing:17){content}.padding(.horizontal,24).padding(.bottom,24)}.id(tab)
            }.padding(.top,34)
        }.frame(width:690,height:548).ignoresSafeArea().background(RadialGradient(colors:[accent.opacity(0.115),.clear],center:.topLeading,startRadius:5,endRadius:510).background(Color(white:0.072))).foregroundStyle(.white).preferredColorScheme(.dark).tint(accent).toggleStyle(.switch).controlSize(.small)
        .onChange(of:tab,initial:true){_,value in onTabChange(value)}
        .task(id:island.displaySleeping) {
            guard !island.displaySleeping else{return}
            while !Task.isCancelled {
                refreshStatus()
                do {try await Task.sleep(for:.seconds(2))}catch{return}
            }
        }
    }
    private func refreshStatus(){
            let current=AXIsProcessTrusted()
            if trusted != current {trusted=current;island.services.keys.configure(island)}
            if controlsReady != island.services.keys.active {controlsReady=island.services.keys.active}
            if meterState != Spectrum.shared.status {meterState=Spectrum.shared.status}
    }
}

struct Exclusions:View {
    @ObservedObject var store:Storage
    var body:some View {
        Text(L10n.t("Копии и закрепления хранятся до выхода из приложения. Пропускать копии из приложений ниже.")).font(.caption).foregroundStyle(.secondary)
        ForEach(store.excluded,id:\.self){id in
            HStack{
                Text(NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? id).lineLimit(1)
                Spacer()
                Button(L10n.t("Убрать")){store.excluded.removeAll{$0==id}}
            }
        }
        Button(L10n.t("Исключить приложение…")){
            let picker=NSOpenPanel();picker.allowedContentTypes=[.application];picker.directoryURL=URL(fileURLWithPath:"/Applications")
            if picker.runModal() == .OK,let url=picker.url,let id=Bundle(url:url)?.bundleIdentifier,!store.excluded.contains(id){store.excluded.append(id)}
        }
    }
}

struct PlayerStatus:View {
    @ObservedObject var music:Music
    var body:some View {
        Text(L10n.t(music.playerStatus)).font(.caption).foregroundStyle(.secondary)
            .task(id:music.song.id){if !music.wanted {music.refreshLike()}}
    }
}

struct SeekStepPicker:View {
    @AppStorage("seekKeyboardStep") private var seconds=5
    var body:some View {
        Picker(L10n.t("Шаг перемотки"),selection:$seconds){
            ForEach(SeekPreferences.steps,id:\.self){value in Text(String(value)+L10n.t(" с")).tag(value)}
        }
    }
}
