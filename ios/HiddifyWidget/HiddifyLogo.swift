import SwiftUI

/// A template so the Lock Screen and Control Center can apply their own tint.
struct LumaLogo: View {
    static let assetName = "LumaMark"

    var body: some View {
        Image(Self.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
