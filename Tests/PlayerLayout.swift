import SwiftUI
import AppKit
@main struct PlayerLayoutCheck {
 static func main() {
    let app=NSApplication.shared;app.setActivationPolicy(.accessory)
    let i=Island();i.options=Options();i.music.stopped=true;i.chooseSize(.regular)
    guard let d=NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}),let l=d.auxiliaryTopLeftArea,let r=d.auxiliaryTopRightArea else{print("SKIP built-in camera display unavailable");return}
    i.screen=d;i.notch=r.minX-l.maxX;i.top=d.safeAreaInsets.top
    print("notch",i.notch,i.top,"idle",i.width,i.height)
    let shell=ShellBoundary(width:i.notch+0.2,height:i.top+0.2,radius:12,camera:CGSize(width:i.notch,height:i.top))
    let last=shell.path(in:CGRect(x:0,y:0,width:536,height:500))
    precondition(last.isEmpty)
    let visible=ShellBoundary(width:i.notch+1,height:i.top+1,radius:12,camera:CGSize(width:i.notch,height:i.top)).path(in:CGRect(x:0,y:0,width:536,height:500))
    let edge=268+i.notch/2
    precondition(visible.contains(CGPoint(x:edge,y:i.top/2)))
    precondition(visible.boundingRect.height-i.top<0.5)
    precondition(visible.contains(CGPoint(x:edge-20,y:i.top-0.1)))
    precondition(!visible.contains(CGPoint(x:edge-1,y:i.top-0.1)))
    precondition(visible.contains(CGPoint(x:edge-8,y:i.top/2)))
    precondition(i.width==i.notch && i.height==i.top)
    i.panel.isOpaque=false;i.panel.backgroundColor = .clear;i.panel.hasShadow=false
    i.surface.wantsLayer=true;i.surface.layer?.masksToBounds=true
    i.host=IslandHost(rootView:Root(island:i,music:i.music));i.host.sizingOptions=[]
    i.host.frame=NSRect(x:0,y:0,width:536,height:500)
    i.surface.addSubview(i.host);i.panel.contentView=i.surface
    i.positionPanel()
    i.music.lookup={_,_,_ in .message("Test")};i.music.song=Song(title:"Example",artist:"Example",duration:120,elapsed:30,revision:1)
    i.panel.ignoresMouseEvents=true;i.panel.orderBack(nil);i.pinned=true;i.open(.music)
    func wait(_ t:Double){RunLoop.main.run(until:Date().addingTimeInterval(t))}
    wait(0.65)
    // Only the synthetic view is drawn here. No screen or window capture.
    @discardableResult func shot(_ name:String)->NSBitmapImageRep {
        let v=i.surface,rect=NSRect(x:18,y:0,width:500,height:name.hasPrefix("drop") ? 235:185)
        let rep=v.bitmapImageRepForCachingDisplay(in:rect)!
        v.cacheDisplay(in:rect,to:rep)
        if let out=ProcessInfo.processInfo.environment["ISLAND_PREVIEW_DIR"] {
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:out).appendingPathComponent(name+".png"))
        }
        return rep
    }
    func seek(_ v:NSView)->ScrubSurface? {if let s=v as? ScrubSurface{return s};for child in v.subviews{if let s=seek(child){return s}};return nil}
    guard let bar=seek(i.host) else{fatalError()}
    func mouse(_ fraction:Double){
        let e=NSEvent.mouseEvent(with:.mouseMoved,location:bar.convert(.init(x:bar.bounds.width*fraction,y:10),to:nil),modifierFlags:[],timestamp:0,windowNumber:i.panel.windowNumber,context:nil,eventNumber:1,clickCount:0,pressure:0)!
        bar.mouseEntered(with:e);bar.mouseMoved(with:e);wait(0.12)
    }
    func pixels(_ rep:NSBitmapImageRep, _ rect:CGRect)->[Int] {
        let scale=CGFloat(rep.pixelsWide)/500
        let box=rect.applying(.init(scaleX:scale,y:scale)).integral
        var result=[Int]()
        for y in Int(box.minY)..<Int(box.maxY) {
            for x in Int(box.minX)..<Int(box.maxX) {
                let rgb=rep.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)!
                result.append(Int(rgb.greenComponent*255))
            }
        }
        return result
    }
    let initial=shot("player")
    mouse(0.3);let left=shot("hoverA")
    mouse(0.8);let right=shot("hoverB")
    let above=CGRect(x:132,y:i.top+66,width:232,height:16)
    let diff=zip(pixels(left,above),pixels(right,above)).filter{abs($0-$1)>16}.count
    print("Changed pixels above bar:",diff)
    precondition(diff<10,"Unexpected preview above seek bar")
    i.adjustingVolume=true;wait(0.28);let volume=shot("volume")
    let heartBox=CGRect(x:356,y:i.top+52,width:19,height:20)
    let a=pixels(initial,heartBox),b=pixels(volume,heartBox)
    precondition(a.filter{$0>120}.count>30 && zip(a,b).filter{abs($0-$1)>16}.count<10,"Favorite moved")
    i.adjustingVolume=false
    i.music.song=Song(title:"Second",artist:"B",duration:182,elapsed:20,revision:2)
    wait(0.35)
    let c=pixels(shot("skip"),heartBox)
    precondition(zip(a,c).filter{abs($0-$1)>16}.count<10,"Favorite changed position on skip")
    i.open(.shelf);i.dragging=true
    for choice in DropChoice.allCases {
        i.destination=choice;wait(0.5);shot("drop"+String(choice.rawValue))
    }
    i.dragging=false
    // Finder publishes absolute file URLs; relative NSURLs silently produce an empty pasteboard on macOS.
    let previewFiles=["corners36.png","player35.png","volume35.png"].map{URL(fileURLWithPath:"Previews/"+$0).absoluteURL}
    i.store.files=previewFiles
    wait(0.9);shot("dropShelf")
    i.exporting=true;wait(0.15)
    func targets(_ view:NSView)->[DragSource] {
        if let source=view as? DragSource,source.target != nil {return [source]}
        return view.subviews.flatMap{targets($0)}
    }
    precondition(targets(i.host).count==3)
    i.exporting=false;wait(0.18)
    precondition(targets(i.host).isEmpty)
    print("PASS: reorder targets active only for local drags")
    let drag=LocalDrag()
    drag.draggingDestinationWindow=i.panel
    defer {drag.draggingPasteboard.releaseGlobally()}
    let png=ProcessInfo.processInfo.environment["ISLAND_TEST_PNG"].map{URL(fileURLWithPath:$0).absoluteURL} ?? previewFiles[0]
    precondition(FileManager.default.isReadableFile(atPath:png.path),"Missing drag test fixture")
    precondition(drag.draggingPasteboard.writeObjects([png as NSURL]))
    precondition(drag.draggingPasteboard.availableType(from:[.fileURL]) != nil,"Test pasteboard must contain a Finder-style file URL")
    i.surface.owner=i
    i.store.files=[]
    i.music.song=Song()
    i.close();wait(0.65)
    let mid=i.surface.bounds.midX
    func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {i.surface.convert(CGPoint(x:mid+x,y:y),to:nil)}
    drag.draggingLocation=point(0,12)
    precondition(i.surface.draggingEntered(drag) == .copy)
    for (choice,x) in [(DropChoice.air,0.0),(.convert,109.0),(.shelf,-109.0)] {
        drag.draggingLocation=point(x,i.top+94)
        precondition(i.surface.draggingUpdated(drag) == .copy && i.destination==choice)
        wait(0.35)
    }
    precondition(i.surface.prepareForDragOperation(drag))
    precondition(i.surface.performDragOperation(drag) && i.store.files==[png] && !i.dragging)
    i.store.remove(png)
    drag.draggingLocation=point(0,12)
    precondition(i.surface.draggingEntered(drag) == .copy)
    i.surface.draggingEnded(drag)
    precondition(!i.dragging)
    print("PASS: NSDraggingInfo at camera, three targets, actual pasteboard file, commit and cancellation")
    i.close();wait(0.6)
    for (n,item) in [Badge(id:"level",icon:"sun.max.fill",title:"Яркость",detail:"65%",tint:.yellow,level:0.65), Badge(id:"buds",icon:"airpodspro",title:"AirPods",detail:"Л 80% П 70%",tint:.mint)].enumerated() {
        i.flash(item,seconds:0.65);wait(0.46);shot("hud"+String(n));wait(0.68)
    }
    i.panel.orderOut(nil)
    print("PASS: fixed heart, volume and track switching, no floating time on pointer movement")
 }
}
import AppKit
final class LocalDrag:NSObject,NSDraggingInfo {
    var draggingDestinationWindow:NSWindow?
    var draggingSourceOperationMask:NSDragOperation = .copy
    var draggingLocation=NSPoint.zero
    var draggedImageLocation=NSPoint.zero
    var draggedImage:NSImage?
    let draggingPasteboard=NSPasteboard.withUniqueName()
    var draggingSource:Any?
    var draggingSequenceNumber=1
    func slideDraggedImage(to screenPoint:NSPoint){}
    override func namesOfPromisedFilesDropped(atDestination dropDestination:URL)->[String]? {nil}
    var draggingFormation:NSDraggingFormation = .default
    var animatesToDestination=false
    var numberOfValidItemsForDrop=1
    func enumerateDraggingItems(options enumOpts:NSDraggingItemEnumerationOptions = [], for view:NSView?, classes classArray:[AnyClass], searchOptions:[NSPasteboard.ReadingOptionKey:Any] = [:], using block:@escaping (NSDraggingItem,Int,UnsafeMutablePointer<ObjCBool>)->Void){}
    var springLoadingHighlight:NSSpringLoadingHighlight = .none
    func resetSpringLoading(){}
}
