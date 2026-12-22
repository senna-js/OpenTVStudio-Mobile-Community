import Foundation
import SceneKit
import UIKit
import simd

/// Deliberately bounded glTF 2 binary reader for static blocking references.
/// Supports embedded geometry/material colors; never loads sidecar files, URLs, or scripts.
/// Unsupported animated/skinned/compressed/textured data fails explicitly.
enum StaticGLB {
    static let maximumBytes=48*1024*1024
    static let maximumVertices=500_000
    static let maximumIndices=1_500_000

    static func read(_ url: URL) throws -> SCNNode {
        let size = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard size.isRegularFile == true, let bytes=size.fileSize, bytes<=maximumBytes else {
            throw StudioError.message("Select a regular GLB file smaller than 48 MB.")
        }
        return try read(Data(contentsOf:url,options:.mappedIfSafe))
    }

    static func read(_ data: Data) throws -> SCNNode { try Reader(data).build() }

    private static func invalid(_ message:String) -> StudioError { .message("GLB: \(message)") }

    private struct Reader {
        let doc:[String:Any]
        let buffer:Data

        init(_ data:Data) throws {
            guard data.count >= 20, data.count<=StaticGLB.maximumBytes,
                Self.u32(data,0)==0x46546c67,Self.u32(data,4)==2,
                Int(Self.u32(data,8))==data.count else {throw StaticGLB.invalid("Expected a valid glTF 2 binary file.")}
            var cursor=12
            var json:Data?; var binary:Data?
            while cursor<data.count {
                guard data.count-cursor>=8 else{throw StaticGLB.invalid("Truncated chunk header.")}
                let length=Int(Self.u32(data,cursor));let type=Self.u32(data,cursor+4)
                cursor+=8
                guard length%4==0,length<=data.count-cursor else{throw StaticGLB.invalid("Invalid chunk length.")}
                if type==0x4e4f534a {
                    guard json==nil,cursor==20 else{throw StaticGLB.invalid("JSON must be the first chunk.")}
                    json=data.subdata(in:cursor..<(cursor+length))
                } else if type==0x004e4942 {
                    guard json != nil,binary==nil else{throw StaticGLB.invalid("Unexpected binary chunk.")}
                    binary=data.subdata(in:cursor..<(cursor+length))
                }
                cursor += length
            }
            guard let json, json.count<=4*1024*1024,let binary,
                  let obj=try JSONSerialization.jsonObject(with:json) as? [String:Any],
                  let asset=obj["asset"] as? [String:Any], asset["version"] as? String=="2.0" else{throw StaticGLB.invalid("Missing glTF 2 metadata/buffer.")}
            let buffers=obj["buffers"] as? [[String:Any]] ?? []
            guard buffers.count==1,buffers[0]["uri"]==nil,
                  let declared=Self.integer(buffers[0]["byteLength"]),declared>=0,declared<=binary.count,binary.count-declared<=3 else {throw StaticGLB.invalid("Only one embedded buffer is supported.")}
            guard (obj["skins"] as? [Any] ?? []).isEmpty,(obj["animations"] as? [Any] ?? []).isEmpty,
                  (obj["images"] as? [Any] ?? []).isEmpty,(obj["textures"] as? [Any] ?? []).isEmpty else{
                throw StaticGLB.invalid("This version imports static untextured meshes only. Use your linked Sculta engine for animated or textured assets.")
            }
            let extensions=obj["extensionsRequired"] as? [String] ?? []
            guard extensions.allSatisfy({$0=="KHR_materials_unlit"}) else{throw StaticGLB.invalid("A required glTF extension is unsupported.")}
            doc=obj;buffer=binary.subdata(in:0..<declared)
        }

        static func u16(_ data:Data,_ i:Int)->UInt16{
            UInt16(data[i])|(UInt16(data[i+1])<<8)
        }
        static func u32(_ data:Data,_ i:Int)->UInt32{
            UInt32(data[i])|(UInt32(data[i+1])<<8)|(UInt32(data[i+2])<<16)|(UInt32(data[i+3])<<24)
        }
        static func integer(_ x:Any?)->Int?{
            guard let number=x as? NSNumber else{return nil}
            let v=number.doubleValue
            guard v.isFinite,v>=0,v<=Double(Int32.max),v.rounded(.towardZero)==v else{return nil}
            return Int(v)
        }
        func number(_ x:Any?) throws->Float {
            guard let value=(x as? NSNumber)?.floatValue,value.isFinite,abs(value)<=1e7 else{throw StaticGLB.invalid("Invalid numeric transform/material.")}
            return value
        }
        func vector(_ x:Any?,count:Int,default fallback:[Float])throws->[Float]{
            guard let x else{return fallback};guard let values=x as? [Any],values.count==count else{throw StaticGLB.invalid("Vector length mismatch.")}
            return try values.map{try number($0)}
        }
        func index(_ value:Any?,in list:[[String:Any]])throws->Int {
            guard let i=Self.integer(value),list.indices.contains(i) else{throw StaticGLB.invalid("Index out of range.")};return i
        }
        func array(_ name:String)->[[String:Any]]{doc[name] as? [[String:Any]] ?? []}
        struct Accessor {
            let offset:Int
            let stride:Int
            let count:Int
            let component:Int
            let type:String
            let normalized:Bool
        }
        func accessor(_ value:Any?,type:String,components:[Int],max:Int)throws->Accessor{
            let list=array("accessors"), views=array("bufferViews")
            let item=list[try index(value,in:list)]
            guard item["sparse"]==nil,item["type"] as? String==type,
                let component=Self.integer(item["componentType"]),components.contains(component),
                let count=Self.integer(item["count"]),count>0,count<=max else{throw StaticGLB.invalid("Unsupported or oversized accessor.")}
            let sizes=[5121:1,5123:2,5125:4,5126:4]
            guard let size=sizes[component] else{throw StaticGLB.invalid("Unsupported component type.")}
            let dimensions=["SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4]
            guard let dim=dimensions[type] else{throw StaticGLB.invalid("Unsupported accessor vector.")}
            let view=views[try index(item["bufferView"],in:views)]
            guard Self.integer(view["buffer"])==0,let length=Self.integer(view["byteLength"]) else{throw StaticGLB.invalid("Invalid buffer view.")}
            let offset=Self.integer(view["byteOffset"] ?? 0) ?? -1
            let local=Self.integer(item["byteOffset"] ?? 0) ?? -1
            let element=dim*size
            let stride=Self.integer(view["byteStride"] ?? element) ?? -1
            guard offset>=0,local>=0,length>0,stride>=element,stride<=252,stride%size==0,
                (offset+local)%size==0,offset<=buffer.count,length<=buffer.count-offset,
                local<=length,(count-1)<=length/stride,(count-1)*stride+element<=length-local else{throw StaticGLB.invalid("Accessor buffer bounds are invalid.")}
            return Accessor(offset:offset+local,stride:stride,count:count,component:component,type:type,normalized:item["normalized"] as? Bool ?? false)
        }
        func floats(_ a:Accessor,dimension:Int)throws->[Float]{
            let size=a.component==5121 ? 1 : a.component==5123 ? 2 : 4
            var output:[Float]=[];output.reserveCapacity(a.count*dimension)
            for i in 0..<a.count {
                for j in 0..<dimension {
                    let start=a.offset+i*a.stride+j*size
                    let v:Float
                    switch a.component {
                    case 5121: v=Float(buffer[start])/255
                    case 5123: v=Float(Self.u16(buffer,start))/65535
                    case 5126: v=Float(bitPattern:Self.u32(buffer,start))
                    default: throw StaticGLB.invalid("Unsupported numeric attribute.")
                    }
                    guard v.isFinite,abs(v)<=1e7 else{throw StaticGLB.invalid("Non-finite or extreme vertex value.")}
                    output.append(v)
                }
            }
            return output
        }
        func triangles(_ value:Any?,vertices:Int)throws->[UInt32]{
            guard let value else {
                guard vertices%3==0 else{throw StaticGLB.invalid("Incomplete triangle.")}
                return (0..<vertices).map{UInt32($0)}
            }
            let a=try accessor(value,type:"SCALAR",components:[5121,5123,5125],max:StaticGLB.maximumIndices)
            guard a.count%3==0,!a.normalized else{throw StaticGLB.invalid("Invalid triangle indices.")}
            var output:[UInt32]=[];output.reserveCapacity(a.count)
            for i in 0..<a.count {
                let start=a.offset+i*a.stride
                let v=a.component==5121 ? UInt32(buffer[start]) : a.component==5123 ? UInt32(Self.u16(buffer,start)) : Self.u32(buffer,start)
                guard Int(v)<vertices else{throw StaticGLB.invalid("Vertex index exceeds position count.")}
                output.append(v)
            }
            return output
        }
        func vectors(_ raw:[Float])->[SCNVector3]{
            stride(from:0,to:raw.count,by:3).map{SCNVector3(raw[$0],raw[$0+1],raw[$0+2])}
        }
        func computedNormals(positions:[SCNVector3],indices:[UInt32])->[SCNVector3]{
            var normals=Array(repeating:SIMD3<Float>.zero,count:positions.count)
            for k in stride(from:0,to:indices.count,by:3){
                let a=Int(indices[k]),b=Int(indices[k+1]),c=Int(indices[k+2])
                let p=SIMD3<Float>(positions[a].x,positions[a].y,positions[a].z)
                let q=SIMD3<Float>(positions[b].x,positions[b].y,positions[b].z)
                let r=SIMD3<Float>(positions[c].x,positions[c].y,positions[c].z)
                let n=simd_cross(q-p,r-p)
                normals[a]+=n;normals[b]+=n;normals[c]+=n
            }
            return normals.map{
                let length=simd_length($0)
                let n=length>1e-10 ? $0/length : SIMD3<Float>(0,1,0)
                return SCNVector3(n.x,n.y,n.z)
            }
        }
        func material(_ value:Any?)throws->SCNMaterial{
            let m=SCNMaterial();m.lightingModel = .physicallyBased
            guard let value else{m.diffuse.contents=UIColor(white:0.8,alpha:1);return m}
            let materials=array("materials"),spec=materials[try index(value,in:materials)]
            let pbr=spec["pbrMetallicRoughness"] as? [String:Any] ?? [:]
            let albedo=try vector(pbr["baseColorFactor"],count:4,default:[1,1,1,1])
            let emission=try vector(spec["emissiveFactor"],count:3,default:[0,0,0])
            func unit(_ x:Float)->CGFloat {CGFloat(max(0,min(1,x)))}
            let alphaMode=spec["alphaMode"] as? String ?? "OPAQUE"
            m.diffuse.contents=UIColor(red:unit(albedo[0]),green:unit(albedo[1]),blue:unit(albedo[2]),alpha:1)
            if alphaMode=="BLEND"{m.transparency=unit(albedo[3])}
            else if alphaMode=="MASK" {m.transparency=albedo[3]>=(try number(spec["alphaCutoff"] ?? 0.5)) ? 1 : 0}
            m.emission.contents=UIColor(red:unit(emission[0]),green:unit(emission[1]),blue:unit(emission[2]),alpha:1)
            m.metalness.contents=unit(try number(pbr["metallicFactor"] ?? 1))
            m.roughness.contents=unit(try number(pbr["roughnessFactor"] ?? 1))
            m.isDoubleSided=spec["doubleSided"] as? Bool ?? false
            if (spec["extensions"] as? [String:Any])?["KHR_materials_unlit"] != nil{m.lightingModel = .constant}
            return m
        }
        struct Mesh {
            let node:SCNNode
            let vertices:Int
            let indexCount:Int
        }
        func mesh(_ spec:[String:Any],remainingVertices:Int,remainingIndices:Int)throws->Mesh{
            guard let primitives=spec["primitives"] as? [[String:Any]],!primitives.isEmpty,primitives.count<=128 else{throw StaticGLB.invalid("Invalid mesh primitives.")}
            let group=SCNNode();var totalVertices=0,totalIndices=0
            for p in primitives {
                guard Self.integer(p["mode"] ?? 4)==4,p["targets"]==nil,let attrs=p["attributes"] as? [String:Any],
                    attrs["JOINTS_0"]==nil,attrs["WEIGHTS_0"]==nil else{throw StaticGLB.invalid("Only static triangle primitives are supported.")}
                let a=try accessor(attrs["POSITION"],type:"VEC3",components:[5126],max:remainingVertices-totalVertices)
                let positions=vectors(try floats(a,dimension:3))
                let indices=try triangles(p["indices"],vertices:positions.count)
                guard indices.count<=remainingIndices-totalIndices else{throw StaticGLB.invalid("Triangle budget exceeded.")}
                totalVertices += positions.count;totalIndices += indices.count
                var sources=[SCNGeometrySource(vertices:positions)]
                let normals:[SCNVector3]
                if let value=attrs["NORMAL"]{
                    let n=try accessor(value,type:"VEC3",components:[5126],max:a.count)
                    guard n.count==a.count else{throw StaticGLB.invalid("Normal count mismatch.")}
                    normals=vectors(try floats(n,dimension:3))
                } else{normals=computedNormals(positions:positions,indices:indices)}
                sources.append(SCNGeometrySource(normals:normals))
                // glTF core vertex colors, including normalized unsigned components.
                if let value=attrs["COLOR_0"]{
                    let list=array("accessors"), row=list[try index(value,in:list)]
                    let type=row["type"] as? String == "VEC3" ? "VEC3" : "VEC4",dim=type=="VEC3" ? 3 : 4
                    let c=try accessor(value,type:type,components:[5121,5123,5126],max:a.count)
                    guard c.count==a.count,(c.component==5126 || c.normalized) else{throw StaticGLB.invalid("Unsupported vertex color.")}
                    let raw=try floats(c,dimension:dim)
                    var rgba:[Float]=[]
                    if dim==3{for i in stride(from:0,to:raw.count,by:3){rgba.append(contentsOf:[raw[i],raw[i+1],raw[i+2],1])}}else{rgba=raw}
                    let data=rgba.withUnsafeBufferPointer{Data(buffer:$0)}
                    sources.append(SCNGeometrySource(data:data,semantic:.color,vectorCount:a.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16))
                }
                let element=SCNGeometryElement(data:indices.withUnsafeBufferPointer{Data(buffer:$0)},primitiveType:.triangles,primitiveCount:indices.count/3,bytesPerIndex:4)
                let g=SCNGeometry(sources:sources,elements:[element]);g.materials=[try material(p["material"])]
                group.addChildNode(SCNNode(geometry:g))
            }
            return Mesh(node:group,vertices:totalVertices,indexCount:totalIndices)
        }

        func build()throws->SCNNode{
            let meshes=array("meshes"), nodes=array("nodes"), scenes=array("scenes")
            guard !meshes.isEmpty,meshes.count<=128,nodes.count<=512,scenes.count<=32 else{throw StaticGLB.invalid("Mesh or node limit exceeded.")}
            var groups:[Mesh]=[];var vertices=0,indices=0
            for spec in meshes{
                let mesh=try mesh(spec,remainingVertices:StaticGLB.maximumVertices-vertices,remainingIndices:StaticGLB.maximumIndices-indices)
                vertices += mesh.vertices;indices += mesh.indexCount;groups.append(mesh)
            }
            // Validate hierarchy (one parent per node and no cycles).
            var parents=Set<Int>(), children=[[Int]]()
            for node in nodes {
                let ids=try (node["children"] as? [Any] ?? []).map{try index($0,in:nodes)}
                for id in ids{guard parents.insert(id).inserted else{throw StaticGLB.invalid("Repeated child reference.")}}
                children.append(ids)
            }
            var roots:[Int]
            if scenes.isEmpty{roots=nodes.indices.filter{!parents.contains($0)}}
            else{roots=try (scenes[try index(doc["scene"] ?? 0,in:scenes)]["nodes"] as? [Any] ?? []).map{try index($0,in:nodes)}}
            guard !roots.isEmpty else{throw StaticGLB.invalid("Scene has no root nodes.")}
            let root=SCNNode()
            var seen=Set<Int>(),renderedVertices=0,renderedIndices=0
            func node(_ i:Int,_ depth:Int)throws->SCNNode{
                guard depth<=64,seen.insert(i).inserted else{throw StaticGLB.invalid("Repeated or circular scene node.")}
                let spec=nodes[i],n=SCNNode()
                guard spec["skin"]==nil,spec["weights"]==nil else{throw StaticGLB.invalid("Animated/deformed meshes are unsupported.")}
                if let matrix=spec["matrix"] {
                    let m=try vector(matrix,count:16,default:[])
                    guard abs(m[3])<0.00001,abs(m[7])<0.00001,abs(m[11])<0.00001,abs(m[15]-1)<0.00001 else{throw StaticGLB.invalid("Non-affine transforms are unsupported.")}
                    n.simdTransform=simd_float4x4(columns:(SIMD4(m[0],m[1],m[2],m[3]),SIMD4(m[4],m[5],m[6],m[7]),SIMD4(m[8],m[9],m[10],m[11]),SIMD4(m[12],m[13],m[14],m[15])))
                } else{
                    let t=try vector(spec["translation"],count:3,default:[0,0,0])
                    let s=try vector(spec["scale"],count:3,default:[1,1,1])
                    let q=try vector(spec["rotation"],count:4,default:[0,0,0,1])
                    let quaternion=SIMD4<Float>(q[0],q[1],q[2],q[3]), length=simd_length(quaternion)
                    guard length>1e-6,abs(length-1)<0.01 else{throw StaticGLB.invalid("Invalid rotation quaternion.")}
                    n.position=SCNVector3(t[0],t[1],t[2]);n.scale=SCNVector3(s[0],s[1],s[2])
                    n.simdOrientation=simd_quatf(vector:quaternion/length)
                }
                if let meshIndex=spec["mesh"]{
                    let mesh=groups[try index(meshIndex,in:meshes)]
                    renderedVertices+=mesh.vertices;renderedIndices+=mesh.indexCount
                    guard renderedVertices<=StaticGLB.maximumVertices,renderedIndices<=StaticGLB.maximumIndices else{throw StaticGLB.invalid("Instanced triangle budget exceeded.")}
                    n.addChildNode(mesh.node.clone())
                }
                for child in children[i]{n.addChildNode(try node(child,depth+1))}
                return n
            }
            for i in roots{guard !parents.contains(i) else{throw StaticGLB.invalid("Root is also a child.")};root.addChildNode(try node(i,0))}
            guard renderedVertices>0 else{throw StaticGLB.invalid("Scene contains no mesh geometry.")}
            // Normalize imported model around its base, preserving proportions. Stage uses 1.8 m longest side.
            let bounds=root.boundingBox, lo=bounds.min,hi=bounds.max
            let centerX=(lo.x+hi.x)/2,centerZ=(lo.z+hi.z)/2
            let extent=max(hi.x-lo.x,max(hi.y-lo.y,hi.z-lo.z))
            guard extent.isFinite,extent>0.00001,extent<1e7,centerX.isFinite,centerZ.isFinite,lo.y.isFinite else{throw StaticGLB.invalid("Model bounding box is invalid.")}
            let scale=Float(1.8)/extent
            root.scale=SCNVector3(scale,scale,scale);root.position=SCNVector3(-centerX*scale,-lo.y*scale,-centerZ*scale)
            let normalized=SCNNode();normalized.addChildNode(root);return normalized
        }
    }
}
