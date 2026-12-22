import Foundation

struct GeneratedMedia {
    let data:Data;let ext:String;let kind:String
}
enum DirectGeneration {
    static func endpoint(_ base:String,_ path:String)throws->URL{
        guard var c=URLComponents(string:base),c.scheme=="https",c.host != nil,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil else{throw StudioError.message("Trusted HTTPS provider base required")}
        c.path=(c.path.hasSuffix("/") ? String(c.path.dropLast()):c.path)+path
        guard let u=c.url else{throw StudioError.message("Invalid provider endpoint")};return u
    }
    static func response(_ config:ChatConfig,_ path:String,_ body:[String:Any]) async throws->(Data,HTTPURLResponse){
        var request=URLRequest(url:try endpoint(config.base,path));request.httpMethod="POST";request.timeoutInterval=180
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !config.key.isEmpty{request.setValue("Bearer "+config.key,forHTTPHeaderField:"Authorization")}
        request.httpBody=try JSONSerialization.data(withJSONObject:body)
        let (bytes,response)=try await EngineClient.session.data(for:request)
        guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode)else{throw StudioError.message("Generation provider HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")}
        guard bytes.count<=50*1024*1024 else{throw StudioError.message("Provider output is too large")};return(bytes,http)
    }
    static func image(_ config:ChatConfig,prompt:String,ratio:String) async throws->GeneratedMedia{
        // Standard OpenAI-compatible endpoint. Unknown provider-specific modes stay on the engine.
        let size=ratio=="9:16" ? "1024x1536":ratio=="16:9" ? "1536x1024":"1024x1024"
        let (bytes,_)=try await response(config,"/images/generations",["model":config.model,"prompt":prompt,"n":1,"size":size])
        return try await parseImage(bytes)
    }
    static func parseImage(_ bytes:Data)async throws->GeneratedMedia{
        struct ImageResponse:Decodable{struct Item:Decodable{let b64_json:String?;let url:String?};let data:[Item]}
        guard let item=try JSONDecoder().decode(ImageResponse.self,from:bytes).data.first else{throw StudioError.message("Provider returned no image")}
        let data:Data
        if let b64=item.b64_json,let decoded=Data(base64Encoded:b64){data=decoded}
        else if let s=item.url,let u=URLComponents(string:s),u.scheme=="https",u.host != nil,u.user==nil,u.password==nil,let url=u.url {
            // Never attach provider credentials to a generated media URL.
            let (file,response)=try await EngineClient.session.download(from:url)
            guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode),
                  (try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)<=40*1024*1024 else{throw StudioError.message("Image download rejected")}
            data=try Data(contentsOf:file)
        }else{throw StudioError.message("Unexpected image result")}
        guard data.count<=40*1024*1024 else{throw StudioError.message("Image is too large")}
        let magic=Array(data.prefix(8))
        if magic==[137,80,78,71,13,10,26,10]{return GeneratedMedia(data:data,ext:"png",kind:"image")}
        if Array(magic.prefix(3))==[255,216,255]{return GeneratedMedia(data:data,ext:"jpg",kind:"image")}
        throw StudioError.message("Only PNG and JPEG results are supported")
    }
    static func speech(_ config:ChatConfig,prompt:String,voice:String) async throws->GeneratedMedia{
        let(bytes,http)=try await response(config,"/audio/speech",["model":config.model,"input":prompt,"voice":voice,"response_format":"mp3"])
        let mime=http.value(forHTTPHeaderField:"Content-Type") ?? ""
        guard !bytes.isEmpty,(mime.contains("audio") || mime.contains("octet-stream")) else{throw StudioError.message("Provider returned non-audio data")}
        return GeneratedMedia(data:bytes,ext:"mp3",kind:"audio")
    }
    static func edit(_ config:ChatConfig,prompt:String,image:Data,mask:Data)async throws->GeneratedMedia {
        guard image.count<=30*1024*1024,mask.count<=30*1024*1024 else{throw StudioError.message("Image or mask too large")}
        let boundary="OpenTV-"+UID()
        var body=Data()
        func field(_ name:String,_ value:String){body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))}
        func file(_ name:String,_ data:Data){body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(name).png\"\r\nContent-Type: image/png\r\n\r\n".utf8));body.append(data);body.append(Data("\r\n".utf8))}
        field("model",config.model);field("prompt",prompt);file("image",image);file("mask",mask);body.append(Data("--\(boundary)--\r\n".utf8))
        var request=URLRequest(url:try endpoint(config.base,"/images/edits"));request.httpMethod="POST";request.timeoutInterval=300
        request.setValue("multipart/form-data; boundary="+boundary,forHTTPHeaderField:"Content-Type")
        if !config.key.isEmpty{request.setValue("Bearer "+config.key,forHTTPHeaderField:"Authorization")};request.httpBody=body
        let(bytes,response)=try await EngineClient.session.data(for:request)
        guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode),bytes.count<=50*1024*1024 else{throw StudioError.message("Image edit failed (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))")}
        return try await parseImage(bytes)
    }

}
