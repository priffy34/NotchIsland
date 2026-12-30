import SwiftUI
import AppKit

// Reproducible, off-screen UI preview. All content is fictional and local.
// This does not read or capture the user's desktop, music, or clipboard history.
@main struct ReleasePreview {
    static func main() throws {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        guard let d=NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}),let l=d.auxiliaryTopLeftArea,let r=d.auxiliaryTopRightArea else{throw CocoaError(.featureUnsupported)}
        let out=URL(fileURLWithPath:CommandLine.arguments[1]).absoluteURL
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let data=FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-preview-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:data,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:data)}
        let i=Island(pointer:{NSPoint(x:-30000,y:-30000)});i.options=Options.initial(forPublicInstall:true);i.options[.clipboard]=true;i.music.stopped=true;i.chooseSize(.regular)
        i.screen=d;i.notch=r.minX-l.maxX;i.top=d.safeAreaInsets.top
        i.panel.isOpaque=false;i.panel.backgroundColor = .clear;i.panel.hasShadow=false
        i.surface.wantsLayer=true;i.surface.layer?.masksToBounds=true
        i.host=IslandHost(rootView:Root(island:i,music:i.music));i.host.sizingOptions=[]
        i.host.frame=NSRect(x:0,y:0,width:536,height:500);i.surface.addSubview(i.host);i.panel.contentView=i.surface;i.positionPanel()
        let cover=NSImage(size:NSSize(width:256,height:256),flipped:false){rect in
            NSGradient(colors:[NSColor(srgbRed:0.03,green:0.12,blue:0.21,alpha:1),NSColor(srgbRed:0.04,green:0.62,blue:0.65,alpha:1),NSColor(srgbRed:0.35,green:0.20,blue:0.76,alpha:1)])!.draw(in:rect,angle:42)
            for k in 0..<7 {
                let size=CGFloat(48+k*27), x=128-size/2,y=128-size/2
                NSColor.white.withAlphaComponent(0.10+Double(6-k)*0.018).setStroke();let ring=NSBezierPath(ovalIn:CGRect(x:x,y:y,width:size,height:size));ring.lineWidth=1.6;ring.stroke()
            }
            NSColor.white.withAlphaComponent(0.85).setFill();NSBezierPath(ovalIn:CGRect(x:119,y:119,width:18,height:18)).fill()
            return true
        }
        let samples=[Lyric(id:0,at:0,text:"Тихий город светится вдали"),Lyric(id:1,at:42,text:"В каждом окне просыпается свет"),Lyric(id:2,at:76,text:"Новый день начинается здесь"),Lyric(id:3,at:112,text:"И тишина растворяется в небе")]
        i.music.lookup={_,_,_ in .lines(samples,true)}
        let song=Song(title:"Полярное сияние",artist:"NotchIsland Demo",album:"Demo",duration:214,elapsed:86,image:cover,palette:Palette(hue:0.49,saturation:0.57,secondaryHue:0.68),revision:1)
        i.music.song=song;i.music.verse = .lines(samples,true)
        i.panel.ignoresMouseEvents=true;i.panel.orderBack(nil);i.pinned=true;i.open(.music)
        func wait(_ t:Double){RunLoop.main.run(until:Date().addingTimeInterval(t))}
        func shot(_ name:String,_ height:CGFloat)throws{
            wait(0.65)
            let rect=NSRect(x:18,y:0,width:500,height:height)
            guard let rep=i.surface.bitmapImageRepForCachingDisplay(in:rect) else{throw CocoaError(.fileWriteUnknown)}
            i.surface.cacheDisplay(in:rect,to:rep)
            guard let png=rep.representation(using:.png,properties:[:]) else{throw CocoaError(.fileWriteUnknown)}
            try png.write(to:out.appendingPathComponent(name+".png"))
        }
        try shot("player",185)
        i.lyrics=true;try shot("lyrics",340);i.lyrics=false
        i.open(.shelf);i.dragging=true;i.destination = .air;try shot("drop",235);i.dragging=false
        let names=["Artwork.png","Release-notes.txt","Preview.png"]
        var files=[URL]()
        for (index,name) in names.enumerated(){
            let u=data.appendingPathComponent(name)
            if index==1 {try Data("NotchIsland 2.0 — synthetic demo".utf8).write(to:u)} else {try NSBitmapImageRep(data:cover.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:u)}
            files.append(u)
        }
        i.store.files=files;try shot("shelf",235)
        i.store.history=[Clip(content:.text("NotchIsland 2.0"),id:"demo-1",bytes:15),Clip(content:.text("https://github.com/priffy34/NotchIsland"),id:"demo-2",bytes:39),Clip(content:.text("#7DE8D6 · цвет акцента"),id:"demo-3",bytes:30)];i.store.pinned=["demo-1"];i.open(.clipboard);try shot("clipboard",235)
        i.panel.orderOut(nil);print("PASS: five synthetic interface images")
    }
}
