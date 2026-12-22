import AVFoundation
import CoreImage
import Foundation
struct VisualSegment {
    let clip:Clip
    let start:Double
    let end:Double
    let incoming:Double
}
struct VisualSchedule {
    let segments:[VisualSegment]
    var end:Double{segments.last?.end ?? 0}
    init(_ clips:[Clip])throws{
        let sorted=clips.filter{$0.track == .video}.sorted{$0.startSec<$1.startSec}
        var result:[VisualSegment]=[]
        for (i,c) in sorted.enumerated(){
            let kind=c.transitionIn ?? "none"
            guard ["none","fade","dissolve","slideleft","wipeleft","wiperight"].contains(kind) else{throw StudioError.message("Unsupported transition type.")}
            let requested=kind=="none" || i==0 ? 0 : c.transitionDurationSec ?? 0.3
            guard requested.isFinite,requested>=0 else{throw StudioError.message("Invalid transition duration")}
            let previous=i>0 ? sorted[i-1].durationSec:0
            let overlap=min(requested,min(previous,c.durationSec)*0.45)
            let start=(result.last?.end ?? 0)-overlap;result.append(VisualSegment(clip:c,start:start,end:start+c.durationSec,incoming:overlap))
        }
        segments=result
    }
    func remap(_ original:Double)->Double{
        var removed=0.0
        for s in segments where s.clip.startSec>0 && s.clip.startSec<=original{removed += s.incoming}
        return max(0,min(end,original-removed))
    }
}
enum GradeEffects {
    static func has(_ clip:Clip)->Bool{(clip.filterPreset ?? "none") != "none" || abs(clip.brightness ?? 0)>0.001 || abs((clip.contrast ?? 1)-1)>0.001 || abs((clip.saturation ?? 1)-1)>0.001}
    static func image(_ source:CIImage,preset:String,brightness:Double,contrast:Double,saturation:Double)->CIImage{
        var output=source
        switch preset{
        case "cinema":output=output.applyingFilter("CIPhotoEffectProcess")
        case "noir":output=output.applyingFilter("CIPhotoEffectNoir")
        case "warm":output=output.applyingFilter("CITemperatureAndTint",parameters:["inputNeutral":CIVector(x:6500,y:0),"inputTargetNeutral":CIVector(x:4800,y:0)])
        case "cool":output=output.applyingFilter("CITemperatureAndTint",parameters:["inputNeutral":CIVector(x:6500,y:0),"inputTargetNeutral":CIVector(x:8200,y:0)])
        case "vivid":output=output.applyingFilter("CIPhotoEffectInstant")
        default:break
        }
        return output.applyingFilter("CIColorControls",parameters:[kCIInputBrightnessKey:max(-1,min(1,brightness)),kCIInputContrastKey:max(0,min(3,contrast)),kCIInputSaturationKey:max(0,min(3,saturation))]).cropped(to:source.extent)
    }
    static func render(_ asset:AVURLAsset,range:CMTimeRange,clip:Clip)async throws->URL{
        let preset=clip.filterPreset ?? "none",brightness=clip.brightness ?? 0,contrast=clip.contrast ?? 1,saturation=clip.saturation ?? 1
        let composition=AVVideoComposition(asset:asset,applyingCIFiltersWithHandler:{request in
            let image=GradeEffects.image(request.sourceImage,preset:preset,brightness:brightness,contrast:contrast,saturation:saturation)
            request.finish(with:image,context:nil)
        })
        let url=try Disk.temporary("graded.mp4")
        guard let exp=AVAssetExportSession(asset:asset,presetName:AVAssetExportPresetHighestQuality)else{throw StudioError.message("Grading encoder unavailable")}
        exp.outputURL=url;exp.outputFileType = .mp4;exp.timeRange=range;exp.videoComposition=composition
        await withTaskCancellationHandler(operation:{await withCheckedContinuation{(c:CheckedContinuation<Void,Never>) in exp.exportAsynchronously{c.resume()}}},onCancel:{exp.cancelExport()})
        guard exp.status == .completed else{try? Disk.fm.removeItem(at:url);throw exp.error ?? StudioError.message("Color grading failed")}
        return url
    }
}
