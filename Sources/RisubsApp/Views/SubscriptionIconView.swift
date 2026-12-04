import AppKit
import RisubsCore
import SwiftUI

struct SubscriptionIconView: View {
    let iconDomain: String?
    let symbolName: String
    let accentHex: String
    let iconService: SiteIconService
    let iconVersion: Int
    var size: CGFloat = 36

    var body: some View {
        let _ = iconVersion
        let radius = size * 0.24
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        Group {
            if let image = iconService.cachedImage(for: iconDomain) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.primary.opacity(0.09), lineWidth: 0.75))
            } else {
                let tint = ColorHex.color(from: accentHex)
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.95), tint.opacity(0.76)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                    Image(systemName: symbolName)
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: size, height: size)
            }
        }
    }
}
