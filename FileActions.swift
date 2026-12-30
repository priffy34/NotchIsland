import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import AVFoundation

enum DropChoice:Int,CaseIterable {
    case shelf,air,convert
    var name:String {["На полку","AirDrop","Конвертировать"][rawValue]}
    var icon:String {["tray.and.arrow.down","antenna.radiowaves.left.and.right","arrow.triangle.2.circlepath"][rawValue]}
    static func locate(_ p:CGPoint,top:CGFloat,zoom:CGFloat)->Self? {
        let x=p.x/zoom,y=(p.y-top)/zoom
        guard abs(x)<=163,y>=0,y<=181 else{return nil}
        if y<36 {return .shelf}
        return x < -326/6.0 ? .shelf : x > 326/6.0 ? .convert:.air
    }
}
private struct AirDropGlyph:View {
    var body:some View {
        Canvas { context,size in
            let c=CGPoint(x:size.width/2,y:size.height/2-1)
            for radius:CGFloat in [5,8,11] {
                var arc=Path()
                arc.addArc(center:c,radius:radius,startAngle:.degrees(126),endAngle:.degrees(414),clockwise:false)
                context.stroke(arc,with:.foreground,style:StrokeStyle(lineWidth:1.55,lineCap:.round))
            }
            var marker=Path()
            marker.move(to:CGPoint(x:c.x,y:c.y+2))
            marker.addLine(to:CGPoint(x:c.x-4,y:c.y+11))
            marker.addLine(to:CGPoint(x:c.x+4,y:c.y+11))
            marker.closeSubpath()
            context.fill(marker,with:.foreground)
        }.frame(width:26,height:26)
    }
}
struct DropTargets:View {
    @ObservedObject var island:Island
    @Environment(\.islandAccent) var ink
    var body:some View {
        VStack(spacing:0){
            Text(L10n.t("Перетащите файл на действие")).foregroundStyle(muted).font(.system(size:12,weight:.medium)).frame(height:36)
            HStack(spacing:6){
                ForEach(DropChoice.allCases,id:\.rawValue){choice in
                    let hot=island.destination==choice
                    VStack(spacing:12){
                        Group {
                            if choice == .air {AirDropGlyph()}
                            else {Image(systemName:choice.icon).font(.system(size:23,weight:.medium))}
                        }.frame(height:28)
                            .scaleEffect(hot && !island.reduced ? 1.16:1)
                        Text(L10n.t(choice == .convert ? "Формат":choice.name)).font(.system(size:11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.78)
                    }.padding(.horizontal,4).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .foregroundStyle(hot ? ink:.white.opacity(0.8))
                    .background(hot ? ink.opacity(0.18):soft,in:RoundedRectangle(cornerRadius:16))
                    .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(hot ? ink:.white.opacity(0.08),lineWidth:1))
                }
            }.padding(.bottom,10)
        }.animation(island.feedback,value:island.destination)
    }
}
enum FileConvert {
    static func choices(_ urls:[URL])->[String] {
        let types=urls.compactMap{UTType(filenameExtension:$0.pathExtension)}
        guard !urls.isEmpty,urls.allSatisfy({$0.isFileURL && !$0.hasDirectoryPath}),types.count==urls.count else{return []}
        if types.allSatisfy({$0.conforms(to:.image) && !$0.conforms(to:.gif)}) {return ["png","jpg","heic","tiff"]}
        if types.allSatisfy({$0.conforms(to:.audio)}) {return ["wav","aiff","m4a"]}
        if types.allSatisfy({$0.conforms(to:.movie)}) {return ["mp4","mov","m4a"]}
        return []
    }
    static func convert(_ url:URL,to ext:String,in folder:URL) async throws ->URL {
        let error=CocoaError(.fileWriteUnknown)
        guard choices([url]).contains(ext) else{throw error}
        let tmp=folder.appendingPathComponent(".island-"+UUID().uuidString+"."+ext)
        defer {try? FileManager.default.removeItem(at:tmp)}
        if ["wav","aiff"].contains(ext) {
            let p=Process()
            p.executableURL=URL(fileURLWithPath:"/usr/bin/afconvert")
            p.arguments=["-f",ext=="wav" ? "WAVE":"AIFF","-d",ext=="wav" ? "LEI16":"BEI16",url.path,tmp.path]
            try p.run();p.waitUntilExit();guard p.terminationStatus==0 else{throw error}
        }else if ["mp4","mov","m4a"].contains(ext) {
            let asset=AVURLAsset(url:url)
            guard let job=AVAssetExportSession(asset:asset,presetName:ext=="m4a" ? AVAssetExportPresetAppleM4A:AVAssetExportPresetHighestQuality) else{throw error}
            try await job.export(to:tmp,as:ext=="mp4" ? .mp4 : ext=="mov" ? .mov:.m4a)
        }else{
            guard let input=CGImageSourceCreateWithURL(url as CFURL,nil),CGImageSourceGetCount(input)==1,
                  let type=UTType(filenameExtension:ext),
                  let dest=CGImageDestinationCreateWithURL(tmp as CFURL,type.identifier as CFString,1,nil) else{throw error}
            CGImageDestinationAddImageFromSource(dest,input,0,[kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else{throw error}
        }
        let base=url.deletingPathExtension().lastPathComponent
        for n in 1...9999 {
            let out=folder.appendingPathComponent(base+(n==1 ? "":" (\(n))")+"."+ext)
            if FileManager.default.fileExists(atPath:out.path){continue}
            try FileManager.default.moveItem(at:tmp,to:out)
            return out
        }
        throw error
    }
}
extension Island {
    func fileAction(_ choice:DropChoice,_ urls:[URL]){
        guard !urls.isEmpty else{return}
        if choice == .shelf {withAnimation(feedback){store.add(urls)};return}
        choosing=true
        DispatchQueue.main.async { [weak self] in
            guard let self else{return}
            if choice == .air {
                if let share=NSSharingService(named:.sendViaAirDrop),share.canPerform(withItems:urls) {
                    share.perform(withItems:urls)
                }else{self.flash(Badge(id:"air",icon:"exclamationmark.triangle",title:"AirDrop",detail:L10n.t("AirDrop недоступен"),tint:.orange))}
                self.choosing=false;self.autoClose();return
            }
            let formats=FileConvert.choices(urls)
            guard !formats.isEmpty,!self.converting else {
                self.flash(Badge(id:"convert",icon:"exclamationmark.triangle",title:L10n.t("Конвертация"),detail:L10n.t(self.converting ? "Уже выполняется":"Фото, аудио или видео"),tint:.orange),seconds:3)
                self.choosing=false;self.autoClose();return
            }
            let picker=NSOpenPanel()
            picker.canChooseFiles=false;picker.canChooseDirectories=true;picker.canCreateDirectories=true
            picker.prompt=L10n.t("Конвертировать")
            picker.message=L10n.t("Куда сохранить копии? Оригиналы останутся на месте.")
            let select=NSPopUpButton(frame:NSRect(x:0,y:0,width:175,height:28))
            select.addItems(withTitles:formats.map{$0.uppercased()})
            let stack=NSStackView(views:[NSTextField(labelWithString:L10n.t("Формат")),select])
            stack.orientation = .horizontal;stack.spacing=10
            stack.frame.size=stack.fittingSize
            picker.accessoryView=stack;picker.isAccessoryViewDisclosed=true
            NSApp.activate(ignoringOtherApps:true)
            picker.begin {result in
                self.choosing=false;self.autoClose()
                guard result == .OK,let folder=picker.url,let ext=select.titleOfSelectedItem?.lowercased() else{return}
                self.converting=true
                Task { @MainActor in
                    let outputs=await Task.detached(priority:.utility){ () -> [URL] in
                        var files=[URL]()
                        for url in urls {
                            if let out=try? await FileConvert.convert(url,to:ext,in:folder){files.append(out)}
                        }
                        return files
                    }.value
                    self.converting=false;withAnimation(self.feedback){self.store.add(outputs)}
                    let complete=outputs.count==urls.count
                    self.flash(Badge(id:"convert",icon:complete ? "checkmark.circle":"exclamationmark.triangle",title:L10n.t(complete ? "Копии на полке":"Не все файлы обработаны"),detail:"\(outputs.count)/\(urls.count) · "+ext.uppercased(),tint:complete ? .mint:.orange),seconds:4)
                }
            }
        }
    }
}
