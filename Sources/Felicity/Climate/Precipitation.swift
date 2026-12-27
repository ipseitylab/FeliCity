import Metal
import simd
import FelicityContracts

extension FrameData {
    mutating func applySeason(_ climate:Environment) {
        let zone=climate.regionClimate,group=zone.group
        let time=season.y
        let wind=climate.wind*climate.velocity
        let winter=clamp((-climate.temperature-1.3)/11,0,1)*climate.snow
        let moisture=climate.damp
        weather=[climate.actualRain,climate.newSnow,climate.overcast ?? climate.wet,moisture]
        windSnow=[wind.x,wind.y,climate.roofSnow ?? climate.snow,winter]
        let shape=climate.climatology
        let leafOut=smooth((time-0.17)/0.164)
        let leafFall=smooth((time-0.71)/0.163)
        let broadleaf=group == .E ? Float(0.82):smooth((15-(shape.mean-shape.amplitude))/13.5)
        let cycles=group == .A ? 0:broadleaf
        let green=1-cycles*(1-leafOut*(1-leafFall))
        let autumn=smooth((time-0.615)/0.127)*(1-smooth((time-0.767)/0.11))*cycles
        let desert:Float=zone == .BW ? 0.85:zone == .BS ? 0.61:group == .E ? 0.49:0
        let dry=clamp(desert+(1-smooth(moisture/0.4))*0.65,0,1)
        foliage=[green,autumn,dry,0]
    }
}

struct Precipitation {
    let fall:MTLRenderPipelineState
    let depth:MTLDepthStencilState
    init(_ device:MTLDevice,_ program:MetalProgram)throws {
        let z=MTLDepthStencilDescriptor()
        z.depthCompareFunction = .greater
        z.isDepthWriteEnabled=false
        guard let depth=device.makeDepthStencilState(descriptor:z) else{throw Violation("gpu")}
        self.depth=depth
        fall=try program.render("weatherDrop",fragment:"dropLight",output:.particles)
    }
    func draw(_ enc:DrawPass,_ frame:FrameData) {
        let strength=max(frame.weather.x,frame.weather.y)
        guard strength>0.016,frame.focalPoint.w<6200 else{return}
        let instances=Int((1-smooth((frame.focalPoint.w-800)/5400))*sqrt(strength)*49800)
        guard instances>4 else{return}
        enc.gpu.setDepthStencilState(depth)
        enc.gpu.setRenderPipelineState(fall)
        enc.uniform(frame,0,.vertex)
        enc.gpu.drawPrimitives(primitiveType:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:instances)
    }
}
