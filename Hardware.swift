import SwiftUI
import CoreAudio
import IOKit.ps
import IOBluetooth

enum Hardware {
    static let display=dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",RTLD_LAZY)
    typealias Get = @convention(c)(UInt32,UnsafeMutablePointer<Float>)->Int32
    typealias SetValue = @convention(c)(UInt32,Float)->Int32
    static var builtin:UInt32 {
        guard let screen=NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}),let n=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else{return 0}
        return n.uint32Value
    }
    static func brightness()->Double? {
        guard let display,let f=dlsym(display,"DisplayServicesGetBrightness"),builtin != 0 else{return nil}
        var x:Float=0
        guard unsafeBitCast(f,to:Get.self)(builtin,&x)==0,x.isFinite else{return nil}
        return Double(x)
    }
    // A successful write owns the key. A failed one leaves the event and HUD to macOS.
    static func change(_ key:MediaControl, fine:Bool)->Double? {
        let step:Float=fine ? 1/64:1/16
        if key.isDisplay {
            guard let b=brightness(),let display,let set=dlsym(display,"DisplayServicesSetBrightness") else{return nil}
            let x=key.next(Float(b),step)
            guard unsafeBitCast(set,to:SetValue.self)(builtin,x)==0 else{return nil}
            return Double(x)
        }
        let d=SoundDevice.device
        guard d != 0,let v=SoundDevice.read(d,SoundDevice.volumeKey(d),Float(0),true),v.isFinite else{return nil}
        let muted=SoundDevice.read(d,SoundDevice.mute,UInt32(0),true)
        if key == .mute {
            guard let muted,SoundDevice.write(d,SoundDevice.mute,UInt32(muted==1 ? 0:1)) else{return nil}
            return muted==1 ? Double(v):0
        }
        let next=key.next(v,step)
        guard SoundDevice.write(d,SoundDevice.volumeKey(d),next) else{return nil}
        if muted==1 && next>0 && !SoundDevice.write(d,SoundDevice.mute,UInt32(0)) {return 0}
        return Double(next)
    }
    static func battery()->(Bool,Int,Int)? {
        guard let ref=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),let list=IOPSCopyPowerSourcesList(ref)?.takeRetainedValue() as? [CFTypeRef] else{return nil}
        for item in list {
            guard let data=IOPSGetPowerSourceDescription(ref,item)?.takeUnretainedValue() as? [String:Any],data["Type"] as? String=="InternalBattery",let current=data["Current Capacity"] as? Int else{continue}
            let adapter=IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String:Any]
            return (data["Power Source State"] as? String=="AC Power",current*100/max(1,data["Max Capacity"] as? Int ?? 100),adapter?["Watts"] as? Int ?? 0)
        }
        return nil
    }
    static func pods(_ raw:Data,name expected:String?=nil)->String {
        guard let json=try? JSONSerialization.jsonObject(with:raw) as? [String:Any],let root=(json["SPBluetoothDataType"] as? [[String:Any]])?.first,let devices=root["device_connected"] as? [[String:Any]] else{return ""}
        for row in devices {
            for (name,value) in row {
                guard let props=value as? [String:Any],name.lowercased().contains("airpods") || String(describing:props["device_minorType"]).lowercased().contains("airpods") else{continue}
                if let expected, name.caseInsensitiveCompare(expected) != .orderedSame {continue}
                let keys=[("left","Л"),("right","П"),("case","Кейс"),("main","")]
                let parts=keys.compactMap{key,label->String? in
                    guard let raw=props["device_batteryLevel"+key.capitalized],
                          let n=Int(String(describing:raw).filter{!$0.isWhitespace && $0 != "%"}),(0...100).contains(n) else{return nil}
                    return (label.isEmpty ? "":L10n.t(label)+" ")+String(n)+"%"
                }
                return (parts.count>1 && parts.last?.first?.isNumber==true ? Array(parts.dropLast()):parts).joined(separator:"  ")
            }
        }
        return ""
    }
    static func fullscreen(_ display:CGDirectDisplayID)->Bool {
        guard let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else{return false}
        let frame=CGDisplayBounds(display)
        for w in windows where w[kCGWindowLayer as String] as? Int==0 {
            guard let fields=w[kCGWindowBounds as String] as? [String:Any],let rect=CGRect(dictionaryRepresentation:fields as CFDictionary),rect.intersects(frame),rect.width>160,rect.height>100 else{continue}
            if rect.insetBy(dx:-1,dy:-1).contains(frame){return true}
        }
        return false
    }
}
enum MediaControl:Int {
    case louder=0, quieter=1, brighter=2, dimmer=3, mute=7
    var isDisplay:Bool {self == .brighter || self == .dimmer}
    func next(_ value:Float,_ step:Float)->Float {
        min(1,max(0,value+((self == .louder || self == .brighter) ? step:-step)))
    }
    static func resolve(_ raw:Int,flags:NSEvent.ModifierFlags,options:Options,hidden:Bool,
                        write:(MediaControl,Bool)->Double?)->Badge? {
        guard options[.keys],!hidden,let key=Self(rawValue:raw),options[key.isDisplay ? .brightness:.volume] else{return nil}
        let mods=flags.intersection([.option,.control,.shift,.command])
        let fine=mods == [.option,.shift]
        guard mods.isEmpty || fine, let value=write(key,fine),value.isFinite else{return nil}
        let level=max(0,min(1,value))
        let speaker=level==0 ? "speaker.slash.fill":(level<0.34 ? "speaker.wave.1.fill":level<0.68 ? "speaker.wave.2.fill":"speaker.wave.3.fill")
        return Badge(id:"level",icon:key.isDisplay ? "sun.max.fill":speaker,
                     title:key.isDisplay ? "Яркость":"Громкость",detail:"\(Int((level*100).rounded()))%",
                     tint:key.isDisplay ? .yellow:.white,level:level)
    }
}
final class KeyControl {
    private(set) var tap:CFMachPort?
    private var source:CFRunLoopSource?
    weak var owner:Island?
    var consumed=Set<Int>()
    var active:Bool {guard let tap else{return false};return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap:tap)}
    func configure(_ i:Island){
        owner=i
        let enabled=i.options[.keys] && (i.options[.volume] || i.options[.brightness]) && AXIsProcessTrusted()
        if enabled && active {return}
        if i.hud?.id=="level" {i.fadeHUD?.cancel();i.hud=nil}
        if let source {CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes);self.source=nil}
        if let tap {CFMachPortInvalidate(tap);self.tap=nil}
        consumed.removeAll()
        guard enabled else{return}
        tap=CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,eventsOfInterest:1<<14,callback:{_,type,event,ctx in
            guard let ctx else{return Unmanaged.passUnretained(event)}
            let obj=Unmanaged<KeyControl>.fromOpaque(ctx).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                obj.consumed.removeAll()
                if let tap=obj.tap {CGEvent.tapEnable(tap:tap,enable:true)}
            }else if type.rawValue==14,let e=NSEvent(cgEvent:event),e.subtype.rawValue==8,let owner=obj.owner {
                let key=(e.data1>>16)&65535
                if (e.data1>>8)&255==10 {
                    let repeating=(e.data1&1)==1
                    // A held key belongs to one HUD until key-up. If macOS
                    // handled the initial press, don't take over mid-repeat.
                    if repeating && !obj.consumed.contains(key) {return Unmanaged.passUnretained(event)}
                    if key==7 && repeating {return nil}
                    if let badge=MediaControl.resolve(key,flags:e.modifierFlags,options:owner.options,
                        hidden:owner.displaySleeping || owner.screen==nil || (owner.concealed && !owner.expanded),write:Hardware.change) {
                        obj.consumed.insert(key)
                        owner.flash(badge,seconds:0.94)
                        return nil
                    }
                    if repeating && obj.consumed.contains(key) {return nil}
                    obj.consumed.remove(key)
                    if owner.hud?.id=="level" {owner.fadeHUD?.cancel();owner.hud=nil}
                }else if obj.consumed.remove(key) != nil {return nil}
            }
            return Unmanaged.passUnretained(event)
        },userInfo:Unmanaged.passUnretained(self).toOpaque())
        if let tap {
            source=CFMachPortCreateRunLoopSource(nil,tap,0)
            if let source {CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)}
            CGEvent.tapEnable(tap:tap,enable:true)
        }
    }
}
