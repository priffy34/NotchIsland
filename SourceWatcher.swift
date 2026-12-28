import Foundation
import CoreServices

// Watch only the explicitly selected folder. FSEvents coalesces burst writes;
// callers keep a periodic fallback for dropped events or unavailable roots.
final class SourceWatcher {
    private final class Callback {
        let handle:([String],Bool)->Void
        init(_ handle:@escaping([String],Bool)->Void){self.handle=handle}
    }
    private var stream:FSEventStreamRef?
    init?(root:URL,queue:DispatchQueue,handle:@escaping([String],Bool)->Void) {
        var directory:ObjCBool=false
        guard FileManager.default.fileExists(atPath:root.path,isDirectory:&directory),directory.boolValue else{return nil}
        let callback=Callback(handle)
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(callback).toOpaque(),
            retain:{ptr in
                guard let ptr else{return nil}
                _=Unmanaged<Callback>.fromOpaque(ptr).retain();return ptr
            },
            release:{ptr in if let ptr {Unmanaged<Callback>.fromOpaque(ptr).release()}},
            copyDescription:nil)
        let flags=FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes|kFSEventStreamCreateFlagFileEvents|kFSEventStreamCreateFlagWatchRoot)
        guard let value=FSEventStreamCreate(kCFAllocatorDefault,{_,info,count,paths,eventFlags,_ in
            guard let info else{return}
            let callback=Unmanaged<Callback>.fromOpaque(info).takeUnretainedValue()
            let names=Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            let dirty=FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs|kFSEventStreamEventFlagUserDropped|kFSEventStreamEventFlagKernelDropped|kFSEventStreamEventFlagRootChanged)
            let rescan=(0..<count).contains{eventFlags[$0] & dirty != 0}
            callback.handle(names,rescan)
        },&context,[root.path] as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.65,flags) else{return nil}
        FSEventStreamSetDispatchQueue(value,queue)
        if !FSEventStreamStart(value) {FSEventStreamInvalidate(value);FSEventStreamRelease(value);return nil}
        stream=value
    }
    func stop(){
        guard let value=stream else{return}
        stream=nil;FSEventStreamStop(value);FSEventStreamInvalidate(value);FSEventStreamRelease(value)
    }
    deinit{stop()}
}
