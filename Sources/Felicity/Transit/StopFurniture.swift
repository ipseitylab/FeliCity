import simd

/// The pole and roof are shared. Line plates are instanced independently,
/// so rerouting or suspending one service never duplicates a shelter.
enum StopFurniture {
    static func geometry()->[[V4]] {
        let steel=0x364549,aluminium=0x9fa9a8,paint=0xd6dbd6
        var mast=Exterior(componentSize:[0.92,0.23])
        mast.block(0,0,0.18,0.37,0.32,0.36,steel)
        mast.post(0,-0.036,0.143,3.33,0.067,aluminium,sides:10)
        mast.block(0,0,0.239,0.219,0.197,0.075,aluminium)
        for x:Float in [-0.136,0.136] {
            for z:Float in [-0.094,0.094] {mast.post(x,z,0.176,0.208,0.016,aluminium,sides:5)}
        }
        mast.block(0,0,3.35,0.94,0.16,0.46,steel)
        mast.block(0,0,3.37,0.98,0.21,0.056,paint)
        mast.block(0,0,2.91,0.87,0.113,1.91,0x29373b)
        for x:Float in [-0.44,0.44] {mast.block(x,0,2.95,0.024,0.146,1.964,aluminium)}
        mast.block(0,-0.077,2.837,0.78,0.035,1.706,0x9caaac)
        mast.block(0,-0.11,2.76,0.69,0.045,1.56,0x435056)
        mast.block(0,0.063,1.41,0.792,0.014,0.407,0xe5e1d7)
        mast.block(0,0.079,2.912,0.82,0.067,0.037,0xd0edec)
        mast.block(0,0.06,1.479,0.785,0.036,0.045,0x709592)
        for j in 0..<5 {
            let z:Float=0.074,y=1.345-Float(j)*0.062
            mast.block(-0.286,z,y,0.128,0.01,0.035,j==0 ? 0x239986:0x475d65)
            mast.block(0.075,z,y,0.49,0.01,0.023,0x697d82)
        }
        mast.quad([-0.447,2.93,0.086],[0.447,2.93,0.086],[0.447,3.306,0.086],[-0.447,3.306,0.086],-11)
        mast.quad([0.447,2.93,-0.139],[-0.447,2.93,-0.139],[-0.447,3.306,-0.139],[0.447,3.306,-0.139],-11)
        var plate=Exterior(componentSize:[0.9,0.01])
        plate.quad([-0.401,-0.166,0],[0.401,-0.166,0],[0.401,0.166,0],[-0.401,0.166,0],-12)
        var stop=Exterior(componentSize:[5.75,1.63])
        stop.block(0,-0.93,0.084,5.47,1.89,0.21,0x9a9c96,top:0xbbbcb2)
        for x:Float in [-2.4,-0.34,2.4] {
            stop.block(x,-1.595,0.21,0.245,0.24,0.18,steel)
            stop.post(x,-1.595,0.19,2.78,0.071,steel,sides:8)
            stop.tube([x,2.344,-1.59],[x,2.704,-0.469],0.047,0.032,aluminium,sides:7)
            stop.post(x,-1.595,0.189,0.435,0.082,aluminium,sides:8)
            stop.block(x,-0.833,2.726,0.109,1.645,0.064,steel)
        }
        stop.block(0,-0.84,2.84,5.62,1.924,0.121,paint,top:0xbcc8ca,soffit:true)
        stop.block(0,-1.748,2.894,5.68,0.091,0.218,steel,top:aluminium)
        for side:Float in [-2.793,2.793] {
            stop.block(side,-0.842,2.875,0.064,1.946,0.192,aluminium)
            stop.block(side,-0.845,2.83,0.073,1.842,0.037,steel)
        }
        stop.quad([-0.319,0.212,-1.616],[2.408,0.212,-1.616],[2.408,2.679,-1.616],[-0.319,2.679,-1.616],-34)
        for y:Float in [0.232,1.351,1.431,2.638] {stop.block(1.044,-1.615,y,2.667,0.044,0.034,aluminium)}
        stop.block(1.04,-1.624,2.683,0.038,0.057,2.485,steel)
        for dx:Float in [-1,1] {
            let x=dx*2.39
            stop.quad([x,0.37,-1.59],[x,0.37,-0.786],[x,2.631,-0.786],[x,2.631,-1.59],-34)
            stop.post(x,-0.781,0.286,2.71,0.024,aluminium,sides:6)
            for y:Float in [0.38,1.42,2.598] {stop.block(x,-1.198,y,0.043,0.845,0.037,dx>0 ? steel:aluminium)}
        }
        stop.block(0,0.115,2.851,5.64,0.041,0.169,steel)
        stop.block(0,0.14,2.821,5.632,0.019,0.056,0x2c9d92)
        for x:Float in [-1.35,1.35] {
            stop.block(x,-0.36,2.725,1.84,0.081,0.048,0xfff5d8,soffit:true)
            stop.block(x,-0.85,2.873,2.482,1.31,0.025,0x344450)
            for k in -4...4 {stop.block(x+Float(k)*0.258,-0.85,2.881,0.014,1.31,0.008,0x949fa4)}
        }
        stop.block(-1.37,-1.605,2.624,1.89,0.075,2.28,aluminium)
        stop.block(-1.37,-1.532,2.51,1.76,0.108,2.018,0xd5e1dd)
        for x:Float in [-1.96,-1.47,-1.01] {
            stop.block(x,-1.472,2.32,0.044,0.028,1.415,x < -1.45 ? 0x187b83:0xbc7945)
            for k in 0...5 {
                let y=1.004+Float(k)*0.25
                stop.block(x,-1.451,y,0.087,0.026,0.086,0x3c5256)
                stop.block(x+0.183,-1.455,y,0.244,0.022,0.031,0x738888)
            }
        }
        for x:Float in [0.198,1.88] {
            stop.block(x,-1.198,0.55,0.095,0.365,0.53,steel)
            stop.tube([x,0.442,-1.298],[x,0.507,-1.52],0.039,0.039,steel,sides:6)
            stop.tube([x,0.507,-1.52],[x,1.112,-1.548],0.039,0.039,steel,sides:6)
            stop.block(x,-1.218,0.119,0.163,0.495,0.048,aluminium)
        }
        for x:Float in [-0.019,1.044,2.107] {
            stop.tube([x,0.55,-1.073],[x,0.761,-1.11],0.023,0.023,steel,sides:6)
            stop.tube([x,0.761,-1.11],[x,0.832,-1.537],0.023,0.023,steel,sides:6,cap:steel)
        }
        stop.post(-2.049,-1.109,0.081,0.714,0.21,steel,sides:12,cap:aluminium)
        stop.post(-2.049,-1.109,0.706,0.794,0.226,aluminium,sides:12,cap:steel)
        stop.post(-2.049,-1.109,0.79,0.799,0.164,0x172426,sides:12)
        for j in 0..<10 {
            let a=Float(j)*Float.pi*0.2
            stop.post(-2.049+0.209*cos(a),-1.109+0.209*sin(a),0.149,0.678,0.009,aluminium,sides:5)
        }
        for i in 0...4 {
            stop.block(1.044,-1.412+Float(i)*0.11,0.56,2.211,0.097,0.054,0xb3875d)
            stop.block(1.044,-1.511,0.74+Float(i)*0.091,2.211,0.051,0.072,0x996d49)
        }
        for i in 0..<8 {
            let x:Float = -2.36+Float(i)*0.667
            stop.block(x,-0.135,0.095,0.654,0.216,0.025,0xd7ac4f)
            for k in -1...1 {stop.slab(x,-0.135+0.054*Float(k),0.098,0.527,0.022,0xf2cd6b)}
        }
        return [mast.vertices,plate.vertices,stop.vertices]
    }
}
