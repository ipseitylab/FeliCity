import Synchronization

extension BuildingForm {
    // A spire, floodlight or memorial wall can be much taller than the
    // occupied storeys. Share the actual mesh bounds across views and the
    // clearance planner. The cache retains no vertex data.
    private static let heights=Mutex<[BuildingForm:Float]>([:])
    var modelHeight:Float {
        var key=self
        key.phase=0
        key.clearFront=nil
        if let hit=Self.heights.withLock({$0[key]}) {return hit}
        let height=Exterior(key).height
        Self.heights.withLock {
            if $0.count>=512 {$0.removeAll(keepingCapacity:true)}
            $0[key]=height
        }
        return height
    }
}
