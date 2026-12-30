import SwiftUI
import QuickLookThumbnailing
struct Empty:View {
    @Environment(\.islandAccent) var accent
    let icon:String,title:String,note:String
    var body:some View {
        VStack(spacing:5){
            Image(systemName:icon).font(.system(size:20,weight:.medium)).foregroundStyle(accent)
                .frame(width:42,height:38).background(accent.opacity(0.11),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(accent.opacity(0.15),lineWidth:0.6)).padding(.bottom,3)
            Text(title).font(.system(size:15,weight:.semibold))
            Text(note).font(.system(size:12)).foregroundStyle(muted)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(.white.opacity(0.036),in:RoundedRectangle(cornerRadius:15))
        .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(accent.opacity(0.15),lineWidth:0.65))
    }
}
struct Shelf:View {
    @Environment(\.islandAccent) var accent
    @ObservedObject var island:Island
    @ObservedObject var store:Storage
    var body:some View {
        VStack(spacing:6){
            HStack(spacing:3){
                Text(store.selected.isEmpty ? L10n.format("Полка · %@",String(store.files.count)):L10n.format("Выбрано · %@",String(store.selected.count))).font(.system(size:13,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(muted)
                Spacer()
                if island.converting {ProgressView().controlSize(.small).help(L10n.t("Конвертация"))}
                if !store.removed.isEmpty {Symbol(name:"arrow.uturn.backward",hint:L10n.t("Вернуть на полку"),size:12){store.undo()}}
                if !store.files.isEmpty {
                    if store.selected.isEmpty {
                        Text(L10n.t("Все")).font(Finish.secondary).padding(.horizontal,10).frame(height:26).background(soft,in:Capsule())
                            .overlay(DragFiles(urls:store.files,island:island){store.selected=Set(store.files);island.panel.makeKey()})
                            .help(L10n.t("Выбрать или перетащить все файлы"))
                    }else{
                        Symbol(name:"eye",hint:L10n.t("Быстрый просмотр · Пробел"),size:13){island.preview(store.exportURLs)}
                    }
                    Symbol(name:"antenna.radiowaves.left.and.right",hint:"AirDrop"){island.fileAction(.air,store.exportURLs)}
                    Symbol(name:"arrow.triangle.2.circlepath",hint:L10n.t("Конвертировать")){island.fileAction(.convert,store.exportURLs)}
                    Symbol(name:"doc.on.doc",hint:L10n.t("Скопировать для Finder"),size:13){
                        island.toast(store.copyFiles(store.exportURLs) ? L10n.t("Скопировано для Finder"):L10n.t("Файлы недоступны"))
                    }
                    Symbol(name:"minus.circle",hint:store.selected.isEmpty ? L10n.t("Убрать всё с полки"):L10n.t("Убрать выбранные"),size:13){store.removeGroup(store.exportURLs)}
                }
                Symbol(name:"plus",hint:L10n.t("Добавить файлы"),active:true){island.choose()}
            }.frame(height:30)
            if store.files.isEmpty {
                Button(action:island.choose){
                    Empty(icon:"plus.rectangle.on.folder",title:L10n.t("Перетащите файлы сюда"),note:L10n.t("Или нажмите, чтобы выбрать в Finder"))

                }
            }else{
                ScrollView(.horizontal,showsIndicators:false){
                    LazyHStack(spacing:8){
                        ForEach(store.files,id:\.self){url in
                            let on=store.selected.contains(url)
                            FileTile(url:url)
                                .frame(width:98,height:120).background(on ? accent.opacity(0.14):soft,in:Finish.tile)
                                .overlay(Finish.tile.strokeBorder(on ? accent:.clear,lineWidth:1))
                                .overlay(DragFiles(urls:on ? store.exportURLs:[url],island:island,target:url){
                                    if NSApp.currentEvent?.clickCount==2 {
                                        if !NSWorkspace.shared.open(url) {island.toast(L10n.t("Файл недоступен"))}
                                    }else{
                                        store.select(url,extend:!NSEvent.modifierFlags.intersection([.command,.shift]).isEmpty)
                                        island.panel.makeKey()
                                    }
                                }).help(url.path+L10n.t("\n⌘ для группы · Пробел для просмотра"))
                                .overlay(alignment:island.sortAfter ? .trailing:.leading){
                                    if island.sortTarget==url {Capsule().fill(accent).frame(width:3,height:86).allowsHitTesting(false)}
                                }
                                .overlay(alignment:.topTrailing){Symbol(name:"xmark",hint:L10n.t("Убрать с полки"),size:10,box:22){store.remove(url)}}
                        }
                    }
                }
            }
        }.padding(.bottom,13)
    }
}
struct FileTile:View {
    let url:URL
    @LocalState private var size="…"
    @LocalState private var icon:NSImage?
    var body:some View {
        VStack(spacing:4) {
            Group{if let icon {Image(nsImage:icon).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:5))}else{Color.clear}}.frame(width:72,height:54)
            Text(url.lastPathComponent).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center).font(.system(size:11,weight:.medium)).frame(width:84,height:29)
            Text(size).font(.system(size:10)).foregroundStyle(muted)
        }.task(id:url){
            let result=await Task.detached(priority:.utility){() -> String in
                guard let info=try? url.resourceValues(forKeys:[.fileSizeKey,.isDirectoryKey]) else{return L10n.t("Недоступен")}
                return info.isDirectory==true ? L10n.t("Папка"):ByteCountFormatter.string(fromByteCount:Int64(info.fileSize ?? 0),countStyle:.file)
            }.value
            guard !Task.isCancelled else{return}
            size=result;icon=NSWorkspace.shared.icon(forFile:url.path)
            let request=QLThumbnailGenerator.Request(fileAt:url,size:CGSize(width:96,height:72),scale:2,representationTypes:.thumbnail)
            await withTaskCancellationHandler {
                if let preview=try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request),!Task.isCancelled {
                    icon=preview.nsImage
                }
            } onCancel:{QLThumbnailGenerator.shared.cancel(request)}
        }
    }
}

struct Clipboard:View {
    @Environment(\.islandAccent) var accent
    @ObservedObject var island:Island
    @ObservedObject var store:Storage
    @LocalState var term=""
    @LocalState var kind=ClipKind.all
    @LocalState private var selectedID:String?
    @FocusState var searching:Bool
    var body:some View {
        let results=store.filter(term,kind)
        let ids=results.map(\.id)
        let selected=ClipboardNavigation.current(selectedID,in:ids)
        VStack(spacing:6){
            HStack(spacing:3){
                TextField(L10n.t("Поиск"),text:$term,prompt:Text(L10n.t("Поиск")).foregroundColor(muted))
                    .textFieldStyle(.plain).focused($searching).padding(.horizontal,9).frame(height:25)
                    .background(soft,in:RoundedRectangle(cornerRadius:8))
                    .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(searching ? accent.opacity(0.65):.clear,lineWidth:1))
                    .onKeyPress(.upArrow){selectedID=ClipboardNavigation.move(selected,in:ids,by:-1);return .handled}
                    .onKeyPress(.downArrow){selectedID=ClipboardNavigation.move(selected,in:ids,by:1);return .handled}
                    .onSubmit{if let item=results.first(where:{$0.id==selected}) {island.paste(item)}}
                    .help(L10n.t("↑ / ↓ выбрать · Enter вставить · ⌘⇧P закрепить · Esc закрыть"))
                    .onChange(of:searching){_,active in if active {island.pinned=true}}
                Picker(L10n.t("Тип"),selection:$kind){ForEach(ClipKind.allCases,id:\.self){Text(L10n.t($0.rawValue)).tag($0)}}
                    .labelsHidden().frame(width:86)
                Symbol(name:"pin.fill",hint:kind == .pinned ? L10n.t("Показать все"):L10n.t("Только закреплённые"),size:12,active:kind == .pinned){
                    kind = kind == .pinned ? .all:.pinned
                }
                Symbol(name:store.paused ? "play.fill":"pause.fill",hint:store.paused ? L10n.t("Продолжить запись"):L10n.t("Приостановить запись"),size:12,active:store.paused){store.paused.toggle()}
                Symbol(name:"trash",hint:L10n.t("Очистить историю с закреплёнными"),size:13){store.clearHistory()}.disabled(store.history.isEmpty)
            }.frame(height:30)
            if results.isEmpty {
                Empty(icon:"doc.on.doc",title:store.denied ? L10n.t("Нет доступа к буферу"):!store.history.isEmpty ? L10n.t("Ничего не найдено"):store.paused ? L10n.t("Запись выключена"):L10n.t("Здесь появятся ваши копии"),note:store.denied ? L10n.t("Разрешите вставку в настройках macOS"):L10n.t("Текст, файлы и картинки · Только в памяти Mac"))
            }else{
                ScrollViewReader{proxy in
                ScrollView(.vertical,showsIndicators:false){
                    LazyVStack(spacing:5){
                        ForEach(results){item in
                            let pinned=store.pinned.contains(item.id)
                            HStack(spacing:1){
                                Button{
                                    selectedID=item.id
                                    island.toast(store.restore(item) ? L10n.t("Скопировано"):L10n.t("Не удалось скопировать"))
                                } label:{
                                    HStack(spacing:7){
                                        if case .picture(_,let image)=item.content {Image(nsImage:image).resizable().scaledToFill().frame(width:25,height:25).clipShape(RoundedRectangle(cornerRadius:6))}
                                        else {Image(systemName:item.icon).foregroundStyle(accent).frame(width:25)}
                                        Text(item.label).lineLimit(1).font(Finish.secondary).frame(maxWidth:.infinity,alignment:.leading)
                                    }.frame(height:37).padding(.leading,7)
                                }.help(L10n.t("Скопировать снова"))
                                Symbol(name:pinned ? "pin.fill":"pin",hint:pinned ? L10n.t("Открепить"):L10n.t("Закрепить"),size:11,box:26,active:pinned){
                                    if !pinned && store.pinned.count>=10 {island.toast(L10n.t("Можно закрепить до 10 записей"))}else{store.pin(item)}
                                }
                                Symbol(name:"eye",hint:L10n.t("Просмотр"),size:12,box:26){island.preview(item)}
                                Symbol(name:"arrow.turn.down.left",hint:L10n.t("Вставить в активное приложение"),size:12,box:26){island.paste(item)}
                                Symbol(name:"xmark",hint:L10n.t("Забыть запись"),size:10,box:26){store.forget(item.id)}
                            }.padding(.trailing,3)
                                .background(selected==item.id ? accent.opacity(0.13):soft,in:RoundedRectangle(cornerRadius:10))
                                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(selected==item.id ? accent.opacity(0.65):.clear,lineWidth:1))
                                .accessibilityAddTraits(selected==item.id ? .isSelected:[])
                                .id(item.id)
                        }
                    }
                }
                .onChange(of:selected,initial:true){_,id in if let id {proxy.scrollTo(id)}}
                .onChange(of:ids){_,_ in if let selected {proxy.scrollTo(selected)}}
                }
            }
        }.padding(.bottom,13)
            .onReceive(NotificationCenter.default.publisher(for:.clipboardNavigation,object:island)){note in
                guard searching,island.section == .clipboard else{return}
                if let step=note.userInfo?["step"] as? Int {
                    selectedID=ClipboardNavigation.move(selected,in:ids,by:step)
                }else if note.userInfo?["pin"] as? Bool == true,
                         let item=results.first(where:{$0.id==selected}){
                    if !store.pinned.contains(item.id) && store.pinned.count>=10 {island.toast(L10n.t("Можно закрепить до 10 записей"))}
                    else{store.pin(item)}
                }
            }
            .onChange(of:ids,initial:true){_,ids in selectedID=ClipboardNavigation.current(selectedID,in:ids)}
            .onChange(of:island.searchRequest,initial:true){_,_ in
            if island.focusSearch {island.focusSearch=false;island.panel.makeKey();searching=true}
        }
    }
}
