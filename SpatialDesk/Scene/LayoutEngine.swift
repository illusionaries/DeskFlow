import Foundation
import simd

enum LayoutKind: String, CaseIterable, Identifiable {
    case curvedArc = "Curved Arc"
    case carousel = "Carousel"
    case grid = "Grid"

    var id: String { rawValue }
}

struct SpatialPose {
    var position: simd_float3
    var quaternion: simd_quatf
    var scale: Float
    var width: Float
    var height: Float
}

enum LayoutEngine {
    static func pose(at index: Int, count: Int, aspect: Float, layout: LayoutKind) -> SpatialPose {
        let height: Float = count > 8 ? 2.1 : 2.6
        let width = height * max(aspect, 0.2)
        switch layout {
        case .curvedArc:
            let spacing = max(width + 0.35, 2.7)
            let radius = max(10, spacing * Float(count) / 1.45)
            let angle = (Float(index) - Float(count - 1) * 0.5) * spacing / radius
            return SpatialPose(
                position: simd_float3(sin(angle) * radius, 0.35, (cos(angle) - 1) * radius),
                quaternion: simd_quatf(angle: -angle, axis: simd_float3(0, 1, 0)),
                scale: 1,
                width: width,
                height: height
            )
        case .carousel:
            let radius = max(5.8, Float(count) * 0.72)
            let angle = Float(index) / Float(max(count, 1)) * 2 * .pi
            return SpatialPose(
                position: simd_float3(sin(angle) * radius, 0.25, cos(angle) * radius - radius + 1),
                quaternion: simd_quatf(angle: angle, axis: simd_float3(0, 1, 0)),
                scale: 1,
                width: width,
                height: height
            )
        case .grid:
            let columns = Int(ceil(sqrt(Double(max(count, 1)))))
            let rows = Int(ceil(Double(max(count, 1)) / Double(columns)))
            let row = index / columns
            let column = index % columns
            let columnsInRow = min(columns, count - row * columns)
            let cellWidth = min(max(width, 2.5), 4.2)
            let x = (Float(column) - Float(columnsInRow - 1) * 0.5) * (cellWidth + 0.45)
            let y = (Float(rows - 1) * 0.5 - Float(row)) * (height + 0.55) + 0.35
            return SpatialPose(
                position: simd_float3(x, y, -Float(row) * 0.25),
                quaternion: simd_quatf(angle: 0, axis: simd_float3(0, 1, 0)),
                scale: min(1, 3.8 / max(width, 0.1)),
                width: width,
                height: height
            )
        }
    }
}
