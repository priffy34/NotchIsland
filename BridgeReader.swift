import Foundation
import Darwin
import ImageIO

// A pipe with a DispatchSourceRead needs no permanently blocked worker
// thread. Each packet is decoded off-main and the temporary autorelease
// pool is drained before the next packet.
final class BridgeReader {
    private let source:DispatchSourceRead
    private let descriptor:Int32
    private let limit:Int
    private let packet:([String:Any],CGImage?,Palette?)->Void
    private let ended:()->Void
    private var scratch=[UInt8](repeating:0,count:65536)
    private var buffer=Data(),scanned=0,dropping=false

    init?(_ handle:FileHandle,maxPacketBytes:Int=20*1024*1024,
          packet:@escaping([String:Any],CGImage?,Palette?)->Void,ended:@escaping()->Void) {
        let fd=handle.fileDescriptor,flags=fcntl(fd,F_GETFL)
        guard flags>=0,fcntl(fd,F_SETFL,flags|O_NONBLOCK)>=0 else{return nil}
        descriptor=fd;limit=max(32,maxPacketBytes);self.packet=packet;self.ended=ended
        source=DispatchSource.makeReadSource(fileDescriptor:fd,queue:DispatchQueue(label:"island.bridge.wire",qos:.utility,autoreleaseFrequency:.workItem))
        source.setEventHandler{[weak self] in self?.drain()}
        source.setCancelHandler{try? handle.close()}
        source.activate()
    }
    func stop(){source.cancel()}
    deinit{source.cancel()}
    private func drain(){
        // Bound each callback so a burst can't monopolize the serial queue.
        for _ in 0..<16 {
            guard !source.isCancelled else{return}
            let count=scratch.withUnsafeMutableBytes{raw in Darwin.read(descriptor,raw.baseAddress,raw.count)}
            if count>0 {
                autoreleasepool{consume(Data(scratch.prefix(count)))}
            }else if count==0 {
                source.cancel();ended();return
            }else{
                let error=errno
                if error==EINTR {continue}
                if error==EAGAIN || error==EWOULDBLOCK {return}
                source.cancel();ended();return
            }
        }
    }
    private func consume(_ data:Data){
        if dropping {
            guard let newline=data.firstIndex(of:10) else{return}
            dropping=false;buffer.append(data.suffix(from:data.index(after:newline)))
        }else{buffer.append(data)}
        while scanned<buffer.count {
            let from=buffer.index(buffer.startIndex,offsetBy:scanned)
            guard let newline=buffer[from...].firstIndex(of:10) else{scanned=buffer.count;break}
            let line=buffer[..<newline]
            if line.count<=limit {
                autoreleasepool{decode(line)}
            }
            buffer.removeSubrange(...newline);scanned=0
        }
        if buffer.count>limit {buffer=Data();scanned=0;dropping=true}
        else if buffer.isEmpty {buffer=Data();scanned=0}
    }
    private func decode(_ line:Data){
        guard var metadata=try? JSONSerialization.jsonObject(with:line) as? [String:Any] else{return}
        let encoded=metadata.removeValue(forKey:"artworkData") as? String
        var art:CGImage?
        if let encoded,encoded.utf8.count<=16*1024*1024,let bytes=Data(base64Encoded:encoded),
           let src=CGImageSourceCreateWithData(bytes as CFData,nil) {
            art=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:320,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
        }
        packet(metadata,art,art.map(Palette.sample))
    }
}
