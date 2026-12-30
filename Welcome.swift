import SwiftUI

struct Welcome: View {

    let finish: (Bool) -> Void
    @LocalState private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var ru: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("ru") == true }
    private func tr(_ a:String,_ b:String)->String {ru ? a:b}
    private var pages:[(String,String,String,String)] {
        [
            ("cursorarrow.motionlines", tr("Начните с выреза","Start at the notch"),
             tr("Наведите указатель на камеру встроенного экрана или нажмите на вырез. На паузе остров скрывается, но по-прежнему открывается.","Hover over the built-in camera or click the notch. The island hides when paused but still opens there."),
             tr("Булавка удерживает панель открытой. Esc сворачивает её.","Pin the panel to keep it open. Press Esc to close it.")),
            ("music.note",tr("Включите песню","Play a song"),
             tr("Запустите трек в Яндекс Музыке на Mac. Нажмите на обложку для перехода в плеер или на строку песни для полного текста, если он доступен.","Play a track in Yandex Music on your Mac. Click the cover to open the player or the lyric line to expand available lyrics."),
             tr("Наведите на полоски для громкости. Для лайков может понадобиться Универсальный доступ.","Hover over the bars for volume. Likes may require Accessibility access.")),
            ("tray.and.arrow.down",tr("Перетащите файл к камере","Drag a file to the camera"),
             tr("Удерживайте файл у выреза до раскрытия. Отпустите на нужной кнопке — полка, AirDrop или смена формата. На полке можно также нажать «+».","Hold a file over the notch until it opens. Drop on Shelf, AirDrop or Format. You can also click + on the shelf."),
             tr("Полка хранит ссылки. Конвертация создаёт копию. AirDrop ждёт выбора получателя.","The shelf stores links. Conversion makes copies. AirDrop waits for a recipient.")),
            ("switch.2",tr("Выберите нужные функции","Make it yours"),
             tr("В настройках откройте «Модули», чтобы включить буфер обмена, AirPods или Codex. История копий хранится до выхода. В «Активностях» доступны карточки, которые передаёт macOS.","Open Modules in Settings to enable clipboard history, AirPods or Codex. Copies stay in memory until quit. Activities shows cards supplied by macOS."),
             tr("Значок капсулы в строке меню открывает настройки и эту инструкцию.","Use the capsule in the menu bar for settings and this guide."))
        ]
    }
    var body: some View {
        let item=pages[page]
        VStack(spacing:0) {
            ZStack(alignment:.top) {
                LinearGradient(colors:[Color.indigo.opacity(0.45),.clear],startPoint:.topLeading,endPoint:.bottomTrailing)
                VStack(spacing:18) {
                    UnevenRoundedRectangle(bottomLeadingRadius:16,bottomTrailingRadius:16).fill(.black).frame(width:174,height:31)
                    Image(systemName:item.0).font(.system(size:36,weight:.medium)).foregroundStyle(.mint)
                        .contentTransition(.symbolEffect(.replace))
                }
            }.frame(height:115)
            VStack(spacing:13) {
                Text(item.1).font(.system(size:25,weight:.bold,design:.rounded))
                Text(item.2).font(.system(size:15)).lineSpacing(3)
                Text(item.3).foregroundStyle(.secondary).font(.system(size:13)).lineSpacing(2)
            }.id(page).multilineTextAlignment(.center).padding(.horizontal,32).frame(maxHeight:.infinity)
            HStack {
                Button(page==0 ? tr("Пропустить","Skip"):tr("Назад","Back")){
                    if page==0 {finish(false)}else{page-=1}
                }.buttonStyle(.plain)
                Spacer()
                Text("\(page+1) / \(pages.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                if page==3 {Button(tr("Настройки","Settings")){finish(true)}}
                Button(page==3 ? tr("Открыть остров","Open island"):tr("Далее","Next")){
                    if page==3 {finish(false)}else{page+=1}
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }.padding(24)
        }.frame(width:520,height:390).background(Color(white:0.085))
        .animation(reduced ? nil:.smooth(duration:0.24),value:page).preferredColorScheme(.dark)
    }
}
extension AppDelegate {
    @objc func guide(){
        if let w=welcomeWindow,w.isVisible {w.makeKeyAndOrderFront(nil);return}
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:520,height:390),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        w.title="NotchIsland";w.titleVisibility = .hidden;w.titlebarAppearsTransparent=true
        w.isReleasedWhenClosed=false;w.isMovableByWindowBackground=true
        w.contentView=NSHostingView(rootView:Welcome(){[weak self,weak w] settings in
            w?.close()
            guard let self else{return}
            if settings || self.island.screen == nil {self.preferences()}
            else {self.island.pinned=true;self.island.open(self.island.tabs.first,via:.shortcut)}
        })
        if let f=island.screen?.visibleFrame{w.setFrameOrigin(.init(x:f.midX-260,y:f.midY-195))}else{w.center()}
        welcomeWindow=w
        NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
    }
}
