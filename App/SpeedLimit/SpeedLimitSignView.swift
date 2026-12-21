// SpeedLimitSignView.swift. Round speed-limit sign: red ring, white fill, bold black number.
import SwiftUI

struct SpeedLimitSignView: View {
    var limitKmh: Int
    /// Outer diameter in points.
    var size: CGFloat = 44
    /// Fallback from the nearest main road: dashed, slightly dimmed ring (still readable).
    var approximate = false

    var body: some View {
        let ring = size * 0.14
        Text("\(limitKmh)")
            .font(.system(size: size * (limitKmh >= 100 ? 0.34 : 0.42), weight: .heavy, design: .rounded))
            .foregroundStyle(Color.black)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .padding(ring + 2)
            .frame(width: size, height: size)
            .background(Color.white, in: Circle())
            .overlay(
                Circle()
                    .inset(by: ring / 2)
                    .stroke(Color(red: 0.85, green: 0.1, blue: 0.1).opacity(approximate ? 0.75 : 1),
                            style: StrokeStyle(lineWidth: ring, dash: approximate ? [ring * 1.1, ring * 0.7] : []))
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(approximate ? "Approximate speed limit \(limitKmh) kilometres per hour" : "Speed limit \(limitKmh) kilometres per hour")
    }
}
