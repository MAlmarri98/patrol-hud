// VehicleShapes.swift. Our own simple drawing of a generic boxy 4x4: no badge, no grille, not traced.
import SwiftUI

/// From behind, in a 1.0 x 0.95 box standing on its bottom edge.
struct VehicleRearShape: Shape {
    enum Part: CaseIterable { case wheels, cabin, body, window, spare }
    static let aspect: CGFloat = 1.0 / 0.95

    var part: Part

    func path(in rect: CGRect) -> Path {
        let box = UnitBox(rect)
        switch part {
        case .wheels:
            var path = Path()
            for x in [0.09, 0.73] {
                path.addRoundedRect(in: box.rect(x, 0.72, 0.18, 0.28), cornerSize: box.corner(0.05))
            }
            return path
        case .cabin:
            return box.polygon([(0.13, 0.46), (0.19, 0.07), (0.24, 0.02), (0.76, 0.02), (0.81, 0.07), (0.87, 0.46)])
        case .body:
            return Path(roundedRect: box.rect(0.05, 0.42, 0.90, 0.42), cornerSize: box.corner(0.07))
        case .window:
            return Path(roundedRect: box.rect(0.26, 0.10, 0.48, 0.25), cornerSize: box.corner(0.04))
        case .spare:
            return box.circle(0.62, 0.60, radius: 0.17)
        }
    }
}

/// From the side with the nose to the right, in a 1.6 x 0.8 box standing on its bottom edge.
struct VehicleSideShape: Shape {
    enum Part: CaseIterable { case spare, body, windows, wheels }
    static let aspect: CGFloat = 1.6 / 0.8

    var part: Part

    func path(in rect: CGRect) -> Path {
        let box = UnitBox(rect)
        switch part {
        case .spare:
            return Path(roundedRect: box.rect(0.0, 0.34, 0.075, 0.38), cornerSize: box.corner(0.05))
        case .body:
            return box.polygon([
                (0.07, 0.82), (0.07, 0.40), (0.085, 0.07), (0.11, 0.03), (0.60, 0.03), (0.635, 0.07),
                (0.715, 0.40), (0.94, 0.44), (0.97, 0.52), (0.97, 0.82)
            ])
        case .windows:
            var path = box.polygon([(0.13, 0.38), (0.135, 0.12), (0.275, 0.12), (0.275, 0.38)])
            path.addPath(box.polygon([(0.305, 0.38), (0.305, 0.12), (0.445, 0.12), (0.445, 0.38)]))
            path.addPath(box.polygon([(0.475, 0.38), (0.475, 0.12), (0.60, 0.12), (0.655, 0.38)]))
            return path
        case .wheels:
            var path = box.circle(0.24, 0.79, radius: 0.21)
            path.addPath(box.circle(0.79, 0.79, radius: 0.21))
            return path
        }
    }
}

/// Maps 0...1 coordinates to a rectangle. Radii are fractions of the height.
private struct UnitBox {
    let frame: CGRect

    init(_ frame: CGRect) { self.frame = frame }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: frame.minX + x * frame.width, y: frame.minY + y * frame.height)
    }

    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(origin: point(x, y), size: CGSize(width: width * frame.width, height: height * frame.height))
    }

    func corner(_ radius: CGFloat) -> CGSize {
        CGSize(width: radius * frame.height, height: radius * frame.height)
    }

    func circle(_ x: CGFloat, _ y: CGFloat, radius: CGFloat) -> Path {
        let r = radius * frame.height
        let c = point(x, y)
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { point($0.0, $0.1) })
        path.closeSubpath()
        return path
    }
}
