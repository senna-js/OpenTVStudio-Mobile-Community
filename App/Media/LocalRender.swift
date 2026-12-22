import AVFoundation
import UIKit
import CoreVideo
import QuartzCore
import CoreGraphics

@MainActor enum LocalRender {
    static func size(_ t:Timeline)->CGSize {
        let s:CGFloat=t.resolution=="720p" ? 720:1080
        switch t.aspectRatio {case "16:9":return CGSize(width:s*16/9,height:s);case "1:1":return CGSize(width:s,height:s);case "4:3":return CGSize(width:s*4/3,height:s);default:return CGSize(width:s,height:s*16/9)}
    }
    static func time(_ seconds:Double)->CMTime { CMTime(seconds:seconds,preferredTimescale:600) }
    static func transform(natural:CGSize, preferred:CGAffineTransform, target:CGSize)->CGAffineTransform {
        let rect=CGRect(origin:.zero,size:natural).applying(preferred)
        let scale=min(target.width/abs(rect.width),target.height/abs(rect.height))
        return preferred.concatenating(CGAffineTransform(translationX:-rect.minX,y:-rect.minY))
            .concatenating(CGAffineTransform(scaleX:scale,y:scale))
            .concatenating(CGAffineTransform(translationX:(target.width-abs(rect.width)*scale)/2,y:(target.height-abs(rect.height)*scale)/2))
    }
    static func imageMovie(_ url:URL, duration:Double, size:CGSize,fps:Int) async throws -> URL {
        guard let image=UIImage(contentsOfFile:url.path),image.size.width>0,image.size.height>0 else {throw StudioError.message("Invalid image")}
        let out=try Disk.temporary("still.mp4")
        let writer=try AVAssetWriter(outputURL:out,fileType:.mp4)
        let input=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height)])
        let attrs:[String:Any]=[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:Int(size.width),kCVPixelBufferHeightKey as String:Int(size.height),kCVPixelBufferCGImageCompatibilityKey as String:true,kCVPixelBufferCGBitmapContextCompatibilityKey as String:true]
        let adaptor=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:attrs)
        guard writer.canAdd(input) else {throw StudioError.message("Video writer unavailable")}
        writer.add(input); guard writer.startWriting() else {throw writer.error ?? StudioError.message("Writer failed")};writer.startSession(atSourceTime:.zero)
        do {
            guard let pool=adaptor.pixelBufferPool else {throw StudioError.message("No pixel pool")}
            var optional:CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&optional)==kCVReturnSuccess,let buffer=optional else {throw StudioError.message("No pixel buffer")}
            CVPixelBufferLockBaseAddress(buffer,[])
            guard let ctx=CGContext(data:CVPixelBufferGetBaseAddress(buffer),width:Int(size.width),height:Int(size.height),bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(buffer),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
                CVPixelBufferUnlockBaseAddress(buffer,[]);throw StudioError.message("Image conversion failed")
            }
            ctx.setFillColor(UIColor.black.cgColor);ctx.fill(CGRect(origin:.zero,size:size))
            let scale=min(size.width/image.size.width,size.height/image.size.height)
            let rect=CGRect(x:(size.width-image.size.width*scale)/2,y:(size.height-image.size.height*scale)/2,width:image.size.width*scale,height:image.size.height*scale)
            ctx.translateBy(x:0,y:size.height);ctx.scaleBy(x:1,y:-1)
            UIGraphicsPushContext(ctx);image.draw(in:rect);UIGraphicsPopContext()
            CVPixelBufferUnlockBaseAddress(buffer,[])
            let frames=max(1,Int(ceil(duration*Double(fps))))
            for i in 0..<frames {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else {throw writer.error ?? StudioError.message("Image writer stopped")}
                    try await Task.sleep(nanoseconds:10_000_000)
                }
                guard adaptor.append(buffer,withPresentationTime:CMTime(value:Int64(i),timescale:CMTimeScale(fps))) else {throw writer.error ?? StudioError.message("Frame append failed")}
            }
            input.markAsFinished()
            writer.endSession(atSourceTime:time(duration))
            await writer.finishWriting()
            guard writer.status == .completed else {throw writer.error ?? StudioError.message("Still render failed")}
            return out
        } catch {writer.cancelWriting();try? Disk.fm.removeItem(at:out);throw error}
    }
    static func validate(_ timeline:Timeline) throws {
        guard [24,25,30,60].contains(timeline.fps),["720p","1080p"].contains(timeline.resolution),["9:16","16:9","1:1","4:3"].contains(timeline.aspectRatio),timeline.end.isFinite,timeline.end<=600,timeline.clips.count<=100 else {throw StudioError.message("Render supports up to 10 minutes, 100 clips, 720p/1080p")}
        let visual=timeline.clips.filter{$0.track == .video}.sorted{$0.startSec<$1.startSec}
        guard !visual.isEmpty else {throw StudioError.message("Add at least one visual clip")}
        var last=0.0
        for c in visual {
            guard abs(c.startSec-last)<0.002 else {throw StudioError.message("Visual clips must be contiguous. Reflow the video track.")}
            last=c.startSec+c.durationSec
        }
        for c in timeline.clips {
            let speed=c.speed ?? 1
            guard speed.isFinite,(0.5...2).contains(speed),c.track == .video || speed==1 else{throw StudioError.message("Speed must be 0.5–2× for video clips")}
            guard ["none","cinema","noir","warm","cool","vivid"].contains(c.filterPreset ?? "none"),[c.brightness ?? 0,c.contrast ?? 1,c.saturation ?? 1].allSatisfy({$0.isFinite}) else{throw StudioError.message("Unsupported filter parameters")}
            if c.track != .video && (GradeEffects.has(c) || (c.transitionIn ?? "none") != "none"){throw StudioError.message("Visual effects apply to video tracks only")}
            guard c.durationSec.isFinite,c.durationSec>0,c.startSec.isFinite,c.startSec>=0,(c.trimStartSec ?? 0).isFinite,(c.trimStartSec ?? 0)>=0,
                (c.track == .video ? ["video","image"].contains(c.kind) : c.kind=="audio"),
                c.startSec+c.durationSec <= last+0.002 else {throw StudioError.message("Invalid clip or audio exceeds visual duration")}
        }
        _ = try VisualSchedule(timeline.clips)
        for s in timeline.subtitles {guard s.startSec>=0,s.endSec>s.startSec,s.endSec<=last else {throw StudioError.message("Subtitle outside timeline")}}
    }
    static func render(_ t:Timeline, projectID:String, progress:@escaping (Double)->Void) async throws -> URL {
        try validate(t)
        let composition=AVMutableComposition(), canvas=size(t)
        var instructions:[AVMutableVideoCompositionInstruction]=[]
        var mixes:[AVMutableAudioMixInputParameters]=[]
        var stills:[URL]=[]
        defer { for url in stills {try? Disk.fm.removeItem(at:url.deletingLastPathComponent())} }
        let schedule=try VisualSchedule(t.clips)
        let visuals=schedule.segments
        var layers:[(segment:VisualSegment,track:AVMutableCompositionTrack,transform:CGAffineTransform)]=[]
        func addAudio(_ asset:AVURLAsset,_ range:CMTimeRange,_ start:CMTime,_ volume:Float,_ speed:Double=1,_ fadeIn:Double=0,_ fadeOut:Double=0) async throws {
            guard let source=try await asset.loadTracks(withMediaType:.audio).first else{return}
            guard let track=composition.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid) else {throw StudioError.message("Cannot add audio track")}
            let sourceRange=try await source.load(.timeRange)
            let clipped=range.intersection(sourceRange)
            guard clipped.duration.seconds>0 else {throw StudioError.message("Audio trim exceeds source")}
            let audioStart=start+time((clipped.start-range.start).seconds/speed)
            try track.insertTimeRange(clipped,of:source,at:audioStart)
            if speed != 1 {track.scaleTimeRange(CMTimeRange(start:audioStart,duration:clipped.duration),toDuration:time(clipped.duration.seconds/speed))}
            let p=AVMutableAudioMixInputParameters(track:track)
            p.setVolume(volume,at:audioStart)
            if fadeIn>0{p.setVolumeRamp(fromStartVolume:0,toEndVolume:volume,timeRange:CMTimeRange(start:audioStart,duration:time(fadeIn)))}
            let end=audioStart+time(clipped.duration.seconds/speed)
            if fadeOut>0,end.seconds-fadeOut>=audioStart.seconds{p.setVolumeRamp(fromStartVolume:volume,toEndVolume:0,timeRange:CMTimeRange(start:end-time(fadeOut),duration:time(fadeOut)))}
            mixes.append(p)
        }
        for (i,segment) in visuals.enumerated() {
            let c=segment.clip
            try Task.checkCancellation()
            var url=try Disk.asset(c.assetPath,projectId:projectID)
            var trim=c.kind=="image" ? 0:(c.trimStartSec ?? 0)
            if c.kind == "image" {url=try await imageMovie(url,duration:c.durationSec,size:canvas,fps:t.fps);stills.append(url)}
            var asset=AVURLAsset(url:url)
            let speed=c.kind=="image" ? 1:(c.speed ?? 1)
            if GradeEffects.has(c){
                let graded=try await GradeEffects.render(asset,range:CMTimeRange(start:time(trim),duration:time(c.durationSec*speed)),clip:c)
                stills.append(graded);asset=AVURLAsset(url:graded);trim=0
            }
            guard let source=try await asset.loadTracks(withMediaType:.video).first else {throw StudioError.message("No video stream in \(c.label)")}
            let sourceRange=try await source.load(.timeRange)
            let start=time(segment.start)
            let range=CMTimeRange(start:time(trim),duration:time(c.durationSec*speed))
            if let end=c.trimEndSec, c.kind != "image",abs(end-((c.trimStartSec ?? 0)+c.durationSec*speed))>0.05{throw StudioError.message("Trim end must match duration × speed: "+c.label)}
            guard range.start>=sourceRange.start,range.end<=sourceRange.end+time(0.05),
                  let track=composition.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid) else {throw StudioError.message("Clip trim exceeds source: \(c.label)")}
            try track.insertTimeRange(range,of:source,at:start)
            let outputDuration=time(c.durationSec)
            if speed != 1{track.scaleTimeRange(CMTimeRange(start:start,duration:range.duration),toDuration:outputDuration)}
            let natural=try await source.load(.naturalSize),preferred=try await source.load(.preferredTransform)
            layers.append((segment,track,transform(natural:natural,preferred:preferred,target:canvas)))
            if c.kind=="video",t.keepClipAudio != false,c.muted != true {
                try await addAudio(asset,range,start,Float(max(0,min(c.volume ?? 1,1))),speed,segment.incoming,i+1<visuals.count ? visuals[i+1].incoming:0)
            }
            progress(0.25*Double(i+1)/Double(visuals.count))
        }
        for i in layers.indices {
            let item=layers[i],clip=item.segment
            let transitionEnd=clip.start+clip.incoming
            let soloEnd=i+1<layers.count ? layers[i+1].segment.start:clip.end
            if i>0,clip.incoming>0{
                let previous=layers[i-1];let begin=time(clip.start);let span=CMTimeRange(start:begin,duration:time(clip.incoming))
                let incoming=AVMutableVideoCompositionLayerInstruction(assetTrack:item.track)
                let outgoing=AVMutableVideoCompositionLayerInstruction(assetTrack:previous.track)
                incoming.setTransform(item.transform,at:begin);outgoing.setTransform(previous.transform,at:begin)
                if clip.clip.transitionIn=="slideleft"{
                    let shiftedIn=item.transform.concatenating(CGAffineTransform(translationX:canvas.width,y:0))
                    let shiftedOut=previous.transform.concatenating(CGAffineTransform(translationX:-canvas.width,y:0))
                    incoming.setTransformRamp(fromStart:shiftedIn,toEnd:item.transform,timeRange:span)
                    outgoing.setTransformRamp(fromStart:previous.transform,toEnd:shiftedOut,timeRange:span)
                }else if ["wipeleft","wiperight"].contains(clip.clip.transitionIn ?? ""){
                    let full=CGRect(origin:.zero,size:canvas)
                    let thin=CGRect(x:clip.clip.transitionIn=="wipeleft" ? canvas.width-1:0,y:0,width:1,height:canvas.height)
                    let inverse=item.transform.inverted()
                    incoming.setCropRectangleRamp(fromStartCropRectangle:thin.applying(inverse),toEndCropRectangle:full.applying(inverse),timeRange:span)
                }else{incoming.setOpacityRamp(fromStartOpacity:0,toEndOpacity:1,timeRange:span)}
                let instruction=AVMutableVideoCompositionInstruction();instruction.timeRange=span;instruction.layerInstructions=[incoming,outgoing];instruction.backgroundColor=UIColor.black.cgColor;instructions.append(instruction)
            }
            if soloEnd>transitionEnd{
                let begin=time(transitionEnd);let layer=AVMutableVideoCompositionLayerInstruction(assetTrack:item.track);layer.setTransform(item.transform,at:begin)
                let instruction=AVMutableVideoCompositionInstruction();instruction.timeRange=CMTimeRange(start:begin,end:time(soloEnd));instruction.layerInstructions=[layer];instruction.backgroundColor=UIColor.black.cgColor;instructions.append(instruction)
            }
        }
        for c in t.clips where c.track != .video && c.muted != true {
            try Task.checkCancellation()
            let a=AVURLAsset(url:try Disk.asset(c.assetPath,projectId:projectID))
            let start=schedule.remap(c.startSec);let duration=min(c.durationSec,schedule.end-start);if duration>0{try await addAudio(a,CMTimeRange(start:time(c.trimStartSec ?? 0),duration:time(duration)),time(start),Float(max(0,min(c.volume ?? 1,1))))}
        }
        let comps=AVMutableVideoComposition()
        comps.instructions=instructions;comps.frameDuration=CMTime(value:1,timescale:CMTimeScale(t.fps));comps.renderSize=canvas
        if t.burnSubtitles != false,!t.subtitles.isEmpty {
            let parent=CALayer(),video=CALayer();parent.frame=CGRect(origin:.zero,size:canvas);video.frame=parent.bounds;parent.addSublayer(video)
            for s in t.subtitles {
                let l=CATextLayer();l.string=s.text;l.fontSize=canvas.width*0.055;l.alignmentMode = .center;l.foregroundColor=UIColor.white.cgColor;l.backgroundColor=UIColor.black.withAlphaComponent(s.style=="cinema" ? 0.25:0.66).cgColor;if s.style=="vivid"{l.foregroundColor=UIColor.systemYellow.cgColor};l.isWrapped=true;l.contentsScale=2;l.cornerRadius=8
                l.frame=CGRect(x:canvas.width*0.08,y:canvas.height*0.075,width:canvas.width*0.84,height:canvas.width*0.15)
                l.opacity=0
                let a=CAKeyframeAnimation(keyPath:"opacity");a.values=[0,1,1,0];a.keyTimes=[0,0,1,1];a.beginTime=AVCoreAnimationBeginTimeAtZero+schedule.remap(s.startSec);a.duration=max(0.01,schedule.remap(s.endSec)-schedule.remap(s.startSec));a.isRemovedOnCompletion=false;a.fillMode = .both
                l.add(a,forKey:"caption");parent.addSublayer(l)
            }
            comps.animationTool=AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer:video,in:parent)
        }
        let mix=AVMutableAudioMix();mix.inputParameters=mixes
        let output=try Disk.temporary("OpenTV-\(UID().prefix(8)).mp4")
        guard let exp=AVAssetExportSession(asset:composition,presetName:AVAssetExportPresetHighestQuality) else {throw StudioError.message("No compatible video encoder")}
        exp.outputURL=output;exp.outputFileType = .mp4;exp.videoComposition=comps;exp.audioMix=mix;exp.shouldOptimizeForNetworkUse=true
        let observer=Task { @MainActor in
            while !Task.isCancelled {progress(0.25+Double(exp.progress)*0.75);try? await Task.sleep(nanoseconds:250_000_000)}
        }
        defer {observer.cancel()}
        await withTaskCancellationHandler(operation:{
            await withCheckedContinuation { (continuation:CheckedContinuation<Void,Never>) in exp.exportAsynchronously {continuation.resume()} }
        },onCancel:{exp.cancelExport()})
        guard exp.status == .completed else {try? Disk.fm.removeItem(at:output);throw exp.error ?? StudioError.message(exp.status == .cancelled ? "Export cancelled":"Export failed")}
        progress(1);return output
    }
}
