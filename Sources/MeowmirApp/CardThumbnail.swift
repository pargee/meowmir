#if canImport(SwiftUI)
import SwiftUI
import CoreGraphics

/// A small card-art thumbnail for Search/History rows (DESIGN.md §3/§16). Loads the cached `art_crop` once;
/// shows a neutral placeholder while loading or when offline/art-unavailable.
@available(iOS 17, macOS 14, *)
struct CardThumbnail: View {
    let model: AppModel
    let oracleID: String
    var width: CGFloat = 52
    var height: CGFloat = 38

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                    .overlay(Image(systemName: "photo").font(.caption2).foregroundStyle(.tertiary))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: oracleID) { image = (await model.thumbnail(oracleID: oracleID))?.image }
    }
}
#endif
