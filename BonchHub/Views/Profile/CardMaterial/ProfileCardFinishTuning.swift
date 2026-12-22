import Foundation

struct ProfileCardFinishTuning: Equatable {
    var highlight: Float = 1
    var film: Float = 0.8
    var foil: Float = 1
    var relief: Float = 1
    var drape: Float = 1
    var gloss: Float = 1
    var hologram: Float = 1
    var brush: Float = 1
    var grain: Float = 1
    var wear: Float = 1
    var rim: Float = 0.5
    var shade: Float = 0.5
    var gyro: Float = 1

    static let standard = ProfileCardFinishTuning()

    static let current = standard
}
