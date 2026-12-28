import AppKit
import CoreAudio
import AudioToolbox
import Combine

enum SoundDevice {
    static func address(_ key:AudioObjectPropertySelector,_ output:Bool=false)->AudioObjectPropertyAddress {
        .init(mSelector:key,mScope:output ? kAudioDevicePropertyScopeOutput:kAudioObjectPropertyScopeGlobal,mElement:0)
    }
    static func read<T>(_ id:AudioObjectID,_ key:AudioObjectPropertySelector,_ initial:T,_ output:Bool=false)->T? {
        var addr=address(key,output),v=initial,n=UInt32(MemoryLayout<T>.size)
        let result=withUnsafeMutableBytes(of:&v){AudioObjectGetPropertyData(id,&addr,0,nil,&n,$0.baseAddress!)}
        return result==0 ? v:nil
    }
    static func write<T>(_ id:AudioObjectID,_ key:AudioObjectPropertySelector,_ x:T)->Bool {
        var addr=address(key,true),v=x
        return withUnsafeBytes(of:&v){AudioObjectSetPropertyData(id,&addr,0,nil,UInt32($0.count),$0.baseAddress!)==0}
    }
    static var device:UInt32 {read(1,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0)) ?? 0}
    static let mute=kAudioDevicePropertyMute
    static func volumeKey(_ id:UInt32)->AudioObjectPropertySelector {
        var addr=address(kAudioDevicePropertyVolumeScalar,true)
        return AudioObjectHasProperty(id,&addr) ? kAudioDevicePropertyVolumeScalar:kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    }
    static func level()->Double? {
        let d=device
        if read(d,mute,UInt32(0),true)==1{return 0}
        guard let x=read(d,volumeKey(d),Float(0),true) else{return nil}
        return Double(x)
    }
    static func targets()->[AudioObjectID] {
        var addr=address(kAudioHardwarePropertyProcessObjectList),n:UInt32=0
        guard AudioObjectGetPropertyDataSize(1,&addr,0,nil,&n)==0,n>0 else{return []}
        var ids=[UInt32](repeating:0,count:Int(n)/4)
        guard AudioObjectGetPropertyData(1,&addr,0,nil,&n,&ids)==0 else{return []}
        return ids.filter{id in
            var key=address(kAudioProcessPropertyBundleID),name:Unmanaged<CFString>?,size=UInt32(MemoryLayout<CFString>.size)
            guard AudioObjectGetPropertyData(id,&key,0,nil,&size,&name)==0,let bundle=name?.takeRetainedValue() as String? else{return false}
            return bundle==yandexID || bundle.hasPrefix(yandexID+".")
        }
    }
}

// Five logarithmic bands from a mono process tap. Raw audio never leaves this callback.
final class Bands {
    private var low=[Float](repeating:0,count:4)
    private var peaks=[Float](repeating:0,count:5)
    private var count=0
    private var lastEmission:[Float]?,quietFrames=0
    private let k:[Float],limit:Int
    init(_ rate:Double) {
        k=[145.0,480,1550,4800].map{Float(1-exp(-2*Double.pi*$0/rate))}
        limit=Int(rate/25)
    }
    func consume(_ samples:UnsafeBufferPointer<Float>)->[Float]? {
        for sample in samples {
            var last:Float=0
            for i in 0..<4 {
                low[i]+=k[i]*(sample-low[i])
                peaks[i]=max(peaks[i],abs(low[i]-last));last=low[i]
            }
            peaks[4]=max(peaks[4],abs(sample-last))
        }
        count+=samples.count
        guard count>=limit else{return nil}
        count=0
        let result=peaks.enumerated().map{max(0.13,min(1,sqrt($0.element*Float($0.offset+2))))}
        for i in 0..<5 {peaks[i]*=0.56}
        quietFrames+=1
        // At this bar height a 0.02 change is below one screen point.
        // Suppress redundant UI wake-ups during nearly static audio while
        // retaining a short heartbeat for a newly mounted meter.
        let changed=lastEmission.map{zip($0,result).contains{abs($0.0-$0.1)>=0.02}} ?? true
        guard changed || quietFrames>=6 else{return nil}
        lastEmission=result;quietFrames=0
        return result
    }
}
final class Spectrum {
    static let shared=Spectrum()
    let values=PassthroughSubject<[Float]?,Never>()
    private let queue=DispatchQueue(label:"island.audio.configuration",qos:.userInitiated)
    private let engine=SpectrumEngine()
    private(set) var status="Ожидание музыки"
    // Only the serial audio queue owns the tap, aggregate and their teardown.
    // UI delivery is ordered with invalidations using a main-thread epoch.
    private var epoch=0
    private var enabled=false
    private var requestedDevice:UInt32=0
    private var requestedQuiet=true
    private var lowPower=false,lastDelivery=0.0
    func sync(_ wanted:Bool,device:UInt32=0,quietBluetooth:Bool=true,force:Bool=false){
        lowPower=ProcessInfo.processInfo.isLowPowerModeEnabled
        guard enabled || wanted else{return}
        guard force || enabled != wanted || requestedDevice != device || requestedQuiet != quietBluetooth else{return}
        enabled=wanted;requestedDevice=device;requestedQuiet=quietBluetooth
        if !wanted {values.send(nil)}
        queue.async { [self] in
            var permitted=wanted,bluetooth=false
            if permitted {
                let active=SoundDevice.device
                let transport=SoundDevice.read(active,kAudioDevicePropertyTransportType,UInt32(0)) ?? 0
                bluetooth=quietBluetooth && (transport==kAudioDeviceTransportTypeBluetooth || transport==kAudioDeviceTransportTypeBluetoothLE)
                permitted=device != 0 && active==device && !bluetooth
            }
            engine.sync(permitted)
            let message=bluetooth ? "Bluetooth · декоративные полоски":engine.status
            DispatchQueue.main.async{self.status=message}
        }
    }
    fileprivate func invalidate(_ generation:Int){
        epoch=generation;lastDelivery=0
        values.send(nil)
    }
    fileprivate func deliver(_ levels:[Float],_ generation:Int){
        guard enabled,generation==epoch else{return}
        let now=ProcessInfo.processInfo.systemUptime
        // Preserve the normal 25Hz meter; reduce compositor updates only
        // when macOS has explicitly selected Low Power Mode.
        if lowPower && now-lastDelivery<0.064 {return}
        lastDelivery=now;values.send(levels)
    }
    func stop(){
        enabled=false
        queue.sync{engine.stop()}
    }
}
private final class SpectrumEngine {
    var tap:UInt32=0,aggregate:UInt32=0,io:AudioDeviceIOProcID?
    var processes=[UInt32](),generation=0
    var status="Ожидание музыки"
    var lastTry=Date.distantPast
    func stop() {
        generation+=1
        if let io {AudioDeviceStop(aggregate,io);AudioDeviceDestroyIOProcID(aggregate,io)}
        if aggregate != 0 {AudioHardwareDestroyAggregateDevice(aggregate)}
        if tap != 0 {AudioHardwareDestroyProcessTap(tap)}
        io=nil;tap=0;aggregate=0;processes=[]
        let epoch=generation
        DispatchQueue.main.async{Spectrum.shared.invalidate(epoch)}
    }
    func sync(_ enabled:Bool) {
        guard enabled else{if tap != 0 {stop()};status="Ожидание музыки";return}
        let ids=SoundDevice.targets()
        if ids==processes && tap != 0 {return}
        if tap != 0 {stop()}
        guard !ids.isEmpty else{status="Ожидание аудиопроцесса Яндекс Музыки";return}
        guard Date().timeIntervalSince(lastTry)>3 else{return}
        lastTry=Date()
        let desc=CATapDescription(monoMixdownOfProcesses:ids)
        desc.name="NotchIsland · Яндекс Музыка";desc.isPrivate=true
        guard AudioHardwareCreateProcessTap(desc,&tap)==0 else{status="Проверьте доступ к системному аудио";return}
        let config:[String:Any]=[kAudioAggregateDeviceNameKey:"NotchIsland Meter",kAudioAggregateDeviceUIDKey:UUID().uuidString,kAudioAggregateDeviceIsPrivateKey:true,kAudioAggregateDeviceTapAutoStartKey:true,kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:desc.uuid.uuidString,kAudioSubTapDriftCompensationKey:true]]]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary,&aggregate)==0,
              let format=SoundDevice.read(tap,kAudioTapPropertyFormat,AudioStreamBasicDescription()),format.mSampleRate.isFinite,format.mSampleRate>=8000,format.mSampleRate<=384000,format.mBitsPerChannel==32,format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else{stop();status="Источник звука недоступен";return}
        let bands=Bands(format.mSampleRate),token=generation
        let error=AudioDeviceCreateIOProcIDWithBlock(&io,aggregate,DispatchQueue(label:"NotchIsland.audio")){_,input,_,_,_ in
            let b=input.pointee.mBuffers
            guard let p=b.mData,let levels=bands.consume(UnsafeBufferPointer(start:p.assumingMemoryBound(to:Float.self),count:Int(b.mDataByteSize)/4)) else{return}
            DispatchQueue.main.async {Spectrum.shared.deliver(levels,token)}
        }
        guard error==0,AudioDeviceStart(aggregate,io)==0 else{stop();status="Проверьте разрешение на захват звука";return}
        processes=ids;status="Анализ звука Яндекс Музыки"
    }
}
