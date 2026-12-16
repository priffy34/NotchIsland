import SwiftUI
struct Empty:View {
    @Environment(\.islandAccent) var accent
    let icon:String,title:String,note:String
    var body:some View {
        VStack(spacing:6){
            Image(systemName:icon).font(.system(size:26,weight:.medium)).foregroundStyle(accent).padding(.bottom,5)
            Text(title).font(.system(size:15,weight:.semibold))
            Text(note).font(.system(size:12)).foregroundStyle(muted)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
struct Shelf:View {
    @Environment(\.islandAccent) var accent
    @ObservedObject var island:Island
    @ObservedObject var store:Storage
    var body:some View {
        VStack(spacing:6){
            HStack(spacing:6){
                Text("На полке · \(store.files.count)").font(.system(size:13,weight:.medium)).foregroundStyle(muted)
                Spacer()
                if !store.files.isEmpty {
                    Label("Все",systemImage:"square.stack.3d.up").font(.system(size:12,weight:.semibold))
                        .padding(.horizontal,10).frame(height:26).background(soft,in:Capsule())
                        .overlay(DragFiles(urls:store.files,island:island){island.toast("Перетащите «Все» в нужную папку")})
                        .help("Перетащить все файлы")
                    Symbol(name:"doc.on.doc",hint:"Скопировать файлы для вставки в Finder",size:13){
                        island.toast(store.copyFiles(store.files) ? "Скопировано для вставки в Finder" : "Файлы недоступны")
                    }
                    Symbol(name:"clear",hint:"Убрать всё с полки",size:13){store.clear()}
                }
                Symbol(name:"plus",hint:"Добавить файлы",active:true){island.choose()}
            }.frame(height:30).padding(.top,1)
            if store.files.isEmpty || island.dragging {
                Button(action:island.choose){
                    Empty(icon:island.dragging ? "tray.and.arrow.down.fill":"plus.rectangle.on.folder",title:island.dragging ? "Отпустите файлы здесь":"Перетащите файлы сюда",note:"Или нажмите, чтобы выбрать в Finder")
                    .background(island.dragging ? accent.opacity(0.13):Color.white.opacity(0.03),in:RoundedRectangle(cornerRadius:16))
                    .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(island.dragging ? accent:Color(white:0.31),style:StrokeStyle(lineWidth:1,dash:[5,4])))
                }
            }else{
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:8){
                        ForEach(store.files,id:\.self){url in
                            VStack(spacing:8){
                                Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:48,height:48)
                                Text(url.lastPathComponent).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center).font(.system(size:11,weight:.medium)).frame(width:84,height:29,alignment:.top)
                            }.frame(width:98,height:106).background(soft,in:RoundedRectangle(cornerRadius:15))
                            .overlay(DragFiles(urls:[url],island:island){
                                if FileManager.default.fileExists(atPath:url.path){NSWorkspace.shared.activateFileViewerSelecting([url])}
                                else {island.toast("Файл перемещён или удалён")}
                            }).help(url.path)
                            .overlay(alignment:.topTrailing){Symbol(name:"xmark",hint:"Убрать с полки",size:10,box:22){store.remove(url)}}
                        }
                    }
                }
            }
        }.padding(.bottom,13)
    }
}
struct Clipboard:View {
    @Environment(\.islandAccent) var accent
    @ObservedObject var island:Island
    @ObservedObject var store:Storage
    var body:some View {
        VStack(spacing:4){
            HStack(spacing:4){
                Text(store.paused ? "История приостановлена":"История · \(store.history.count) из 40").font(.system(size:13,weight:.medium)).foregroundStyle(muted)
                Spacer()
                Symbol(name:store.paused ? "play.fill":"pause.fill",hint:store.paused ? "Продолжить запись":"Приостановить запись",size:12,active:store.paused){store.paused.toggle()}
                Symbol(name:"trash",hint:"Очистить историю",size:13){store.history.removeAll()}.disabled(store.history.isEmpty)
            }.frame(height:30).padding(.top,1)
            if store.history.isEmpty {
                Empty(icon:"doc.on.doc",title:store.denied ? "Нет доступа к буферу":store.paused ? "Запись выключена":"Здесь появятся ваши копии",note:store.denied ? "Разрешите вставку для «Острова» в настройках macOS":"Текст, файлы и картинки · Только в памяти Mac")
            }else{
                ScrollView(.vertical,showsIndicators:false){
                    LazyVStack(spacing:5){
                        ForEach(store.history){item in
                            HStack(spacing:4){
                                Button{store.restore(item);island.toast("Скопировано")} label:{
                                    HStack(spacing:10){
                                        if case .picture(_,let image)=item.content {Image(nsImage:image).resizable().scaledToFill().frame(width:27,height:27).clipShape(RoundedRectangle(cornerRadius:6))}
                                        else {Image(systemName:item.icon).foregroundStyle(accent).frame(width:27)}
                                        Text(item.label).lineLimit(1).font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity,alignment:.leading)
                                        Image(systemName:"doc.on.doc").font(.system(size:12)).foregroundStyle(muted)
                                    }.frame(height:37).padding(.leading,8)
                                }.help("Скопировать снова")
                                Symbol(name:"xmark",hint:"Забыть запись",size:10,box:27){store.history.removeAll{$0.id==item.id}}
                            }.padding(.trailing,3).background(soft,in:RoundedRectangle(cornerRadius:10))
                        }
                    }
                }
            }
        }.padding(.bottom,16)
    }
}
