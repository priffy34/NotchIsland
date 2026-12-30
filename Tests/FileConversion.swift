import AppKit
import AVFoundation
import ImageIO

@main struct FileConversionTest {
    @MainActor static func main() async throws {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:dir)}
        let png=dir.appendingPathComponent("sample.png")
        try fm.copyItem(at:URL(fileURLWithPath:"Previews/corners36.png"),to:png)
        let original=try Data(contentsOf:png)
        for ext in ["jpg","png","tiff","heic"] {
            let out=try await FileConvert.convert(png,to:ext,in:dir)
            let src=CGImageSourceCreateWithURL(out as CFURL,nil)!
            precondition(CGImageSourceCreateImageAtIndex(src,0,nil) != nil && out != png)
            print("PASS image",ext)
        }
        let untouched=try Data(contentsOf:png)
        precondition(untouched==original)
        let wav=dir.appendingPathComponent("silence.wav")
        let format=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        let buf=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:44100)!
        buf.frameLength=44100
        buf.floatChannelData![0].update(repeating:0,count:44100)
        try AVAudioFile(forWriting:wav,settings:format.settings).write(from:buf)
        for ext in ["wav","aiff","m4a"] {
            let out=try await FileConvert.convert(wav,to:ext,in:dir)
            let f=try AVAudioFile(forReading:out)
            precondition(f.length>0)
            print("PASS audio",ext)
        }
        let video=dir.appendingPathComponent("silent.mov")
        let w=try AVAssetWriter(outputURL:video,fileType:.mov)
        let input=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:128,AVVideoHeightKey:128])
        let adapter=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:128,kCVPixelBufferHeightKey as String:128])
        w.add(input);precondition(w.startWriting());w.startSession(atSourceTime:.zero)
        var pixel:CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil,adapter.pixelBufferPool!,&pixel)
        for i in 0...2 {precondition(adapter.append(pixel!,withPresentationTime:CMTime(value:Int64(i),timescale:3)))}
        input.markAsFinished();await w.finishWriting()
        for ext in ["mp4","mov"] {
            let out=try await FileConvert.convert(video,to:ext,in:dir)
            let tracks=try await AVURLAsset(url:out).loadTracks(withMediaType:.video)
            precondition(!tracks.isEmpty);print("PASS video",ext)
        }
        precondition(FileConvert.choices([png,wav]).isEmpty)
        let service=NSSharingService(named:.sendViaAirDrop)
        print("AirDrop available for file",service?.canPerform(withItems:[png]) == true)
    }
}
