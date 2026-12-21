// SpeedLimitSignView.swift. Round speed-limit sign: red ring, white fill, bold black number.
import SwiftUI

struct SpeedLimitSignView: View {
    var limitKmh: Int
    /// Outer diameter in points.
    var size: CGFloat = 44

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
            .overlay(Circle().strokeBorder(Color(red: 0.85, green: 0.1, blue: 0.1), lineWidth: ring))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Speed limit \(limitKmh) kilometres per hour")
    }
}
