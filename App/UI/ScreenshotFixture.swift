#if DEBUG
import SwiftUI
import UIKit

@MainActor enum ScreenshotFixture {
    static func requested(_ name:String)->Bool {
        let args=ProcessInfo.processInfo.arguments
        guard let i=args.firstIndex(of:"--demo-screen"),i+1<args.count else{return false}
        return args[i+1]==name
    }
    static var enabled:Bool{ProcessInfo.processInfo.arguments.contains("--demo-screen")}
    static var page:SectionTab?{
        if requested("storyboard"){return .story};if requested("assets"){return .assets};if requested("timeline"){return .edit};if requested("director") || requested("comfy") || requested("settings"){return .director};if requested("canvas"){return .canvas};return nil
    }
    static func install(_ store:StudioStore){
        guard enabled else{return}
        if let existing=store.projects.first(where:{$0.meta.name=="Demo · Neon Rain"}){store.selectedID=page==nil ? nil:existing.id;return}
        store.create(name:"Demo · Neon Rain",ratio:"9:16")
        guard let pid=store.selectedID else{return}
        var assets:[MediaAsset]=[]
        for i in 0..<3{
            let name=["01 Rooftop keyframe","02 Alley keyframe","03 Signal keyframe"][i]
            let rel="assets/image/demo-"+String(i)+".png"
            let url=try? Disk.asset(rel,projectId:pid)
            if let url,let data=sample(index:i).pngData(),(try? Disk.fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)) != nil,(try? data.write(to:url,options:.atomic)) != nil {
                assets.append(MediaAsset(relativePath:rel,kind:"image",name:name+".png",sizeBytes:data.count))
            }
        }
        store.mutate{p in
            p.assets=assets
            var script=Node.make(.script,x:30,y:30);script.data.label="Script · Neon Rain";script.data.prompt="A lone detective follows a mysterious signal through a rain-soaked city."
            var image=Node.make(.image,x:270,y:30);image.data.label="Keyframe · rooftop";image.data.prompt="Cinematic neon noir, rain and teal reflections"
            if let first=assets.first{image.data.outputAssets=[first];image.data.status="completed"}
            var video=Node.make(.video,x:270,y:180);video.data.label="Motion · tracking shot";video.data.prompt="Slow camera push, visible rain, atmospheric lighting";video.data.durationSec=4
            var editor=Node.make(.editor,x:30,y:180);editor.data.label="Final master";var t=Timeline(aspectRatio:"9:16",fps:24,resolution:"1080p")
            t.clips=assets.enumerated().map{i,a in Clip(label:a.name,track:.video,assetPath:a.relativePath,kind:"image",startSec:Double(i)*4,durationSec:4)}
            t.subtitles=[Subtitle(text:"The city never sleeps.",startSec:1,endSec:3)];editor.data.editorTimeline=t
            script.data.scriptShots=[Shot(index:1,title:"Rooftop signal",scene:"Rainy skyline",camera:"Slow push in",lighting:"Teal / amber",visualPrompt:"An investigator sees a distant signal.",motionPrompt:"Slow and steady handheld",dialogue:"The city never sleeps.",durationSec:4,imageNodeId:image.id),Shot(index:2,title:"Follow the light",scene:"Old alley",camera:"Low tracking shot",visualPrompt:"Follow flickering lights in a narrow street.",durationSec:4),Shot(index:3,title:"The transmission",scene:"Control room",camera:"Close-up",visualPrompt:"A terminal flashes with a new message.",durationSec:4)]
            p.canvases[0].nodes=[script,image,video,editor]
            p.canvases[0].edges=[Edge(source:script.id,target:image.id),Edge(source:image.id,target:video.id),Edge(source:video.id,target:editor.id)]
        }
        if page==nil{store.selectedID=nil}
    }
    static func sample(index:Int)->UIImage{
        let size=CGSize(width:540,height:850)
        let opts=UIGraphicsImageRendererFormat();opts.scale=1;opts.opaque=true
        return UIGraphicsImageRenderer(size:size,format:opts).image{context in
            let c=context.cgContext
            let upper=UIColor(red:0.035,green:0.10,blue:0.15,alpha:1).cgColor,lower=UIColor(red:0.10,green:0.27,blue:0.29,alpha:1).cgColor
            if let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[upper,lower] as CFArray,locations:[0,1]){
                c.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:540,y:850),options:[])
            }
            for i in 0..<11{
                let h=CGFloat(100+(i*43+index*31)%360),x=CGFloat(i)*53
                c.setFillColor(UIColor(red:0.025,green:0.045,blue:0.075,alpha:1).cgColor);c.fill(CGRect(x:x,y:570-h,width:43,height:h))
                for w in 0..<5{c.setFillColor(UIColor(red:0.2,green:0.75,blue:0.69,alpha:0.55).cgColor);c.fill(CGRect(x:x+9,y:570-h+CGFloat(15+w*20),width:10,height:4))}
            }
            c.setStrokeColor(UIColor.white.withAlphaComponent(0.18).cgColor);c.setLineWidth(1)
            for i in 0..<100{let x=CGFloat((i*719+index*11)%560),y=CGFloat((i*143)%850);c.move(to:CGPoint(x:x,y:y));c.addLine(to:CGPoint(x:x-8,y:y+26))};c.strokePath()
            c.setFillColor(UIColor(red:0.03,green:0.07,blue:0.09,alpha:1).cgColor);c.fillEllipse(in:CGRect(x:245,y:450,width:53,height:53));c.fill(CGRect(x:230,y:500,width:83,height:200))
            let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:22,weight:.semibold),.foregroundColor:UIColor.white.withAlphaComponent(0.7)]
            "DEMO KEYFRAME 0\(index+1)".draw(at:CGPoint(x:28,y:800),withAttributes:attrs)
        }
    }
}
#endif
