import simd
import Foundation

extension RapidPlatform {
    /// Locate a landing outside the lower traffic envelope. For a median
    /// busway this can span several local lanes and an existing viaduct.
    func access(at position:V3,facing:V2,on road:Int,network:Network)->Float? {
        guard raised else{return 0}
        let u=perp(facing)
        for i in 0..<16 {
            let span=max(4,reach)+2.25+Float(i)*2
            let landing=position-xyz(facing*span,0)
            var clear=true
            for x:Float in [-2,1,4,7,10,13] {
                let point=landing.plane+x*u
                network.around(point) {edge in
                    if !clear || edge.road==road || edge.covered {return}
                    let v=(edge.b-edge.a).plane
                    let t=clamp(dot(v,point-edge.a.plane)/max(0.001,length_squared(v)),0,1)
                    let q=lerp(edge.a,edge.b,t)
                    if q.y<position.y+5.4 && distance_squared(point,q.plane)<pow(edge.half+2.65,2) {clear=false}
                }
                if !clear {break}
            }
            if clear {return span}
        }
        return nil
    }
}

/// Four reusable metal-frame components. The platform follows the road's
/// longitudinal grade. Only the access flight stretches vertically.
enum RapidStation {
    static let canopy=18,stairs=19,link=20,lift=21
    static func shapes()->[[V4]] {
        let steel=0x314852,aluminium=0xb9c4c8,white=0xd8dfdf
        let blue=0x097e88,glass=0x427180,lime=0xf1bd46
        var stop=Exterior(componentSize:[28,3.18])
        stop.block(0,-1.53,0.155,29.2,3.06,0.24,0x808683,top:0xb9bcb7)
        // Boarding edge with segmented tactile strip and a set-back queue line.
        for i in -23...23 {
            let x=Float(i)*0.608
            stop.block(x,-0.229,0.17,0.581,0.284,0.023,lime)
            stop.block(x,-0.642,0.17,0.528,0.053,0.02,white)
            if i%3==0 {stop.block(x,-1.87,0.165,0.028,2.34,0.012,0x888e88)}
        }
        // Cantilever roof rises gently toward the roadway.
        for x:Float in [-12,-8,-4,0,4,8,12] {
            stop.block(x,-2.71,3.41,0.158,0.204,3.29,steel)
            stop.block(x,-2.71,0.39,0.321,0.337,0.25,aluminium)
            stop.tube([x,2.418,-2.72],[x,3.352,-0.68],0.061,0.06,steel,sides:6)
            stop.tube([x,3.27,-3.05],[x,3.45,-0.19],0.079,0.078,steel,sides:6)
        }
        for k in 0..<6 {
            let x=Float(k)*4-10
            stop.block(x,-1.57,3.534,3.96,3.23,0.138,white,top:0xb5c0c0,soffit:true)
            stop.block(x,-1.54,3.597,3.76,2.50,0.081,0x2e535e)
            for j in -3...3 {
                stop.block(x+Float(j)*0.5,-1.54,3.604,0.017,2.5,0.014,0x99a9ad)
            }
            stop.block(x,-0.58,3.35,3.63,0.127,0.072,0xfff5d2)
            stop.block(x,0.051,3.54,3.992,0.11,0.29,blue)
            stop.block(x,0.113,3.375,3.886,0.037,0.036,lime)
            // Glazed windbreak and horizontal collision stripes.
            if k>0 && k<5 {
                let l=x-1.94,r=x+1.94
                stop.quad([l,0.22,-2.806],[r,0.22,-2.806],[r,2.81,-2.806],[l,2.81,-2.806],-34)
                stop.block(x,-2.811,2.88,3.93,0.092,0.092,aluminium)
                stop.block(x,-2.81,0.291,3.936,0.109,0.089,steel)
                for y:Float in [0.42,1.325,1.435,2.813] {stop.block(x,-2.798,y,3.8,0.036,0.035,0xa8babc)}
                for dx:Float in [-0.98,0,0.98] {stop.block(x+dx,-2.802,2.88,0.045,0.089,2.71,steel)}
            }
            if k==1 || k==4 {
                for dx:Float in [-1.08,0,1.08] {
                    stop.block(x+dx,-2.34,0.69,0.068,0.48,0.57,steel)
                    stop.block(x+dx,-2.581,1.125,0.058,0.076,0.66,steel)
                    stop.tube([x+dx,0.647,-2.195],[x+dx,0.894,-2.252],0.022,0.022,steel,sides:5)
                    stop.tube([x+dx,0.894,-2.252],[x+dx,0.94,-2.586],0.022,0.022,steel,sides:5)
                }
                for j in 0..<4 {
                    stop.block(x,-2.45+Float(j)*0.112,0.69,2.775,0.099,0.054,0xb48f66)
                }
                stop.block(x,-2.555,1.17,2.775,0.062,0.275,0xa98157)
            }else if k==2 || k==3 {
                stop.block(x,-2.70,2.51,1.97,0.126,1.69,steel)
                stop.block(x,-2.628,2.412,1.81,0.043,1.464,0xe5e8df)
                for j in 0..<8 {
                    let y=2.22-Float(j)*0.14
                    stop.block(x-0.61,-2.599,y,0.31,0.029,0.077,j<2 ? blue:0xb34c3c)
                    stop.block(x+0.202,-2.599,y,1.09,0.029,0.036,0x54676d)
                }
            }
        }
        for sign:Float in [-1,1] {
            let exit=sign*13.48
            for z:Float in [-0.76,-1.63,-2.64] {
                stop.block(exit,z,1.18,0.98,0.215,1.04,aluminium,top:steel)
                stop.block(exit-0.378*sign,z,1.264,0.24,0.186,0.082,0x3dbea2)
                stop.block(exit,z-0.16,0.991,0.24,0.24,0.511,glass)
            }
        }
        var stair=Exterior(componentSize:[15,3.6])
        // Two return flights, with a landing and independent accessible lift.
        for k in 0..<2 {
            let f=Float(k),z=k==0 ? -0.88 as Float:0.88
            for j in 0..<30 {
                let t=Float(j)/30,x=k==0 ? 1.48+9.6*t:10.97-9.6*t
                let level = -(f+t)*5.25
                stair.block(x,z,level,0.338,1.685,0.38,0x788084,top:0xb6bcbc,soffit:true)
                stair.block(x,z,level+0.02,0.042,1.61,0.022,0xe5bb58)
                if j%3==0 {
                    for side:Float in [-0.797,0.797] {stair.block(x,z+side,level+1,0.046,0.058,1.09,steel)}
                }
            }
            for side:Float in [-0.797,0.797] {
                stair.tube([k==0 ? 1.38:11.12,1-f*5.25,z+side],[k==0 ? 11.12:1.38,1-(f+1)*5.25,z+side],0.05,0.05,steel,sides:6)
            }
        }
        stair.block(11.93,0,-5.2,1.85,3.55,0.38,aluminium,soffit:true)
        stair.block(0,0,0.03,2.78,3.55,0.4,aluminium,soffit:true)
        stair.block(-2.245,0,2.92,2.49,2.93,13.78,-35,top:white)
        stair.block(-2.245,0,3.061,2.72,3.1,0.17,blue,top:white,soffit:true)
        // The pad and retaining plinth meet sloped terrain at the toe.
        stair.block(0.2,0,-10.48,4.1,4.42,1.12,0x787e80,top:0xbac0be)
        stair.block(-2.245,0,-10.233,2.69,3.07,1.37,0x808786,top:steel)
        for x:Float in [0.36,0.67,0.98,1.29] {
            stair.block(x,0.88,-10.46,0.224,1.72,0.03,lime)
        }
        for level:Float in [-10.03,-8.02,-6.04,-4.05,-2.03,-0.03,2.42] {
            stair.block(-2.245,0,level,2.6,3.028,0.107,steel,top:aluminium)
        }
        for side:Float in [-1,1] {
            stair.block(-2.245,side*1.48,2.92,0.072,0.06,13.3,aluminium)
            stair.block(-3.49,side*0.54,2.92,0.053,0.065,13.3,aluminium)
            stair.block(11.94,side*1.712,-4.204,1.86,0.087,1.062,-34,top:steel)
            stair.block(11.94,side*1.712,-4.158,1.89,0.11,0.091,steel)
            stair.block(12.796,side*1.70,-4.17,0.11,0.11,1.09,steel)
            stair.block(12.371,side*1.58,-10.27,0.53,0.53,0.94,0x8a9495)
        }
        stair.block(12.82,0,-4.203,0.079,3.53,1.098,-34,top:steel)
        stair.block(12.824,0,-4.16,0.114,3.51,0.077,steel)
        for x:Float in [-3.48,-1.033] {
            for z:Float in [-1.47,1.47] {stair.block(x,z,2.98,0.126,0.128,13.66,steel)}
        }
        for y:Float in [0,-10.5] {
            stair.block(-0.984,-0.017,y+2.337,0.076,1.794,2.31,steel)
            stair.block(-0.947,1.028,y+1.35,0.081,0.159,0.39,steel)
            stair.block(-0.893,1.028,y+1.27,0.044,0.085,0.082,lime)
            stair.block(-0.94,0,y+2.602,0.096,1.091,0.215,blue)
            for side:Float in [-0.423,0.423] {stair.block(-0.929,side,y+2.248,0.044,0.815,2.19,aluminium)}
        }
        for z:Float in [-1.58,1.58] {stair.block(12.37,z,-5.26,0.254,0.254,5.53,steel)}
        var link=Exterior(componentSize:[1,3.1])
        link.block(0,0,0.016,1,2.85,0.247,0x92a1a4,top:0xc0c4bc,soffit:true)
        for side:Float in [-1.39,1.39] {
            link.quad([-0.5,0,side],[0.5,0,side],[0.5,1.15,side],[-0.5,1.15,side],-34)
            for i in -2...2 {link.block(Float(i)*0.245,side,1.17,0.013,0.124,1.17,steel)}
            link.block(0,side,0.157,1,0.096,0.167,steel)
            link.block(0,side,1.19,1,0.105,0.064,steel)
        }
        var lift=Exterior(componentSize:[2.6,2.7])
        lift.block(0,0,7.34,2.46,2.46,7.39,-35,top:white)
        for x:Float in [-1.24,1.24] {
            for z:Float in [-1.24,1.24] {lift.block(x,z,7.45,0.11,0.11,7.48,steel)}
        }
        for h:Float in [0.19,2.64,4.21,6.15,7.45] {lift.block(0,0,h,2.56,2.56,0.112,steel,top:aluminium)}
        for x:Float in [-0.395,0.395] {lift.block(x,1.252,2.31,0.756,0.049,2.27,aluminium)}
        lift.block(0,0,7.52,2.76,2.73,0.159,blue,top:white)
        return [stop.vertices,stair.vertices,link.vertices,lift.vertices]
    }
}
