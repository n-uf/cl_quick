// ImageEdit: the picture viewer's work on a picture's pixels: read from the bytes that are sent, and the pen's marks flattened into them
// (ImageViewer.swift). The marks, the zoom steps and the lightbox's layout are quick_ui's (ViewerLayout.swift). Nothing here touches a
// file: a picture lives only in memory (Images.swift).

import AppKit
import ImageIO
import quick_ui

extension QCViewerLayout {
    /// The panel's size for a picture shown at `zoomed` points, by the chat's own least width (QuickChatRoot.minWidth).
    static func panelSize(zoomed: CGSize, savedWidth: CGFloat, editable: Bool, cap: CGSize, leastHeight: CGFloat = 0, userSized: Bool = false) -> CGSize {
        panelSize(zoomed: zoomed, savedWidth: savedWidth, chatLeast: QuickChatRoot.minWidth, editable: editable, cap: cap, leastHeight: leastHeight, userSized: userSized)
    }
}

enum QCImageEdit {
    /// The picture as a CGImage, decoded from its bytes (in memory).
    static func decode(_ image: QCImage) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(image.payload.data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > 0 else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// `image` with `strokes` drawn into it, encoded by the same rules as one that comes in (Images.swift: PNG, else JPEG
    /// under the byte target, at most `maxSide`), with its thumbnail. It keeps `image`'s id and its place in the order. nil
    /// when there is nothing to draw, or the picture can't be read or made small enough.
    static func flatten(_ image: QCImage, strokes: [QCStroke]) -> QCImage? {
        guard strokes.contains(where: \.isMark), let flat = render(image, strokes: strokes),
              case .success(let made) = QCImages.make(base: flat, side: max(flat.width, flat.height), id: image.id) else { return nil }
        made.order = image.order
        _ = made.card                      // the card's picture is made here, off the main thread, for the card it takes the place of
        return made
    }

    /// The picture's pixels, at its own size, with `strokes` drawn into them (the picture as it is with none): not encoded, in
    /// memory only. What Copy puts on the pasteboard, and what `flatten` encodes.
    static func render(_ image: QCImage, strokes: [QCStroke]) -> CGImage? {
        let drawn = strokes.filter(\.isMark)
        guard let cg = decode(image) else { return nil }
        guard !drawn.isEmpty else { return cg }
        let w = cg.width, h = cg.height
        // a picture with no alpha channel stays without one (as QCImages.resized keeps it)
        let alpha: Bool
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: alpha = false
        default: alpha = true
        }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // marks are from the top left; a CGContext's origin is the bottom left
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        QCStroke.draw(drawn, in: ctx, pixels: CGSize(width: w, height: h))
        return ctx.makeImage()
    }
}
