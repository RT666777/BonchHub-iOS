import os

enum ChatSignposts {
    static let signposter = OSSignposter(
        subsystem: "spbgut.chat",
        category: .pointsOfInterest
    )
}
