import ActivityKit
import Foundation

struct WorkActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let shift: WorkShift
        var finished = false
    }

    let activatedAt: Date
}
