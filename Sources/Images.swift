// Images: pictures attached to a quick chat message. Pasted (⌘V with an image on the pasteboard, or image files copied in
// Finder) or dropped on the panel; they sit as cards over the field until the message is sent, go to Claude Code as
// image blocks in the same stream-json line as the text, and show in the chat as thumbnails of the message. PDFs and
// text files attach the same way (Attachments.swift); the paste and drop rules here sort a pasteboard's contents for both.
//
// Incognito: an image lives only in memory, from the pasteboard to the process's pipe and the chat's turn: no temp
// file, no cache, nothing for the app's folder. An image file that is dropped or copied is only read, never copied.
// Each is scaled down in memory to at most 1568 px on its long side (what Claude reads anyway: bigger only costs time)
// and encoded as PNG, or as JPEG at 0.85 (transparency flattened onto white) when PNG is over about 1 MB of base64. The
// pictures stay in the conversation, so a chat holds at most about 20 MB of them (the API takes 32 MB a request).

import AppKit
import ImageIO
import UniformTypeIdentifiers

/// One attached image: the bytes that are sent, and a small picture of them. In memory only.
final class QCImage: Identifiable, Equatable {
    let id: UUID
    let payload: QuickChatImageData
    /// What a small tile draws (the 44 pt tiles of a sent or queued message): 132 px at most, kept for as long as the picture.
    let thumbnail: NSImage
    private let cardLock = NSLock()
    private var cardImage: NSImage?
    /// What a card over the field draws: the sent bytes scaled to 448 px at most, made when first asked for: warmed off the
    /// main thread where a picture is made for the field (attach, a flatten), else by the row's draw, on the main thread.
    /// Kept while the picture is in the field (QuickChatModel.images lets go of it when
    /// the picture leaves: sent, queued, removed) and made again if it comes back (a queued message taken out, a chat moved).
    /// The small thumbnail when the bytes can't be read.
    var card: NSImage {
        cardLock.lock(); defer { cardLock.unlock() }
        if let c = cardImage { return c }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                                  kCGImageSourceThumbnailMaxPixelSize: QCImages.cardPixels]
        guard let src = CGImageSourceCreateWithData(payload.data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { return thumbnail }
        let c = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cardImage = c
        return c
    }
    /// Lets go of the card's picture (the picture left the field).
    func dropCard() { cardLock.lock(); cardImage = nil; cardLock.unlock() }
    /// Whether the card's picture is held now.
    var holdsCard: Bool { cardLock.lock(); defer { cardLock.unlock() }; return cardImage != nil }
    /// The size that is sent, in pixels.
    let pixels: CGSize
    /// What it adds to a request: its bytes as base64.
    var base64Size: Int { (payload.data.count + 2) / 3 * 4 }
    /// Where it came in among the attachments (images and files share one order: the message lists them in it).
    var order = 0
    /// The file it came from, or the camera's "screenshot.png"; nil for a picture pasted as data (its chip says "image.png"
    /// or "image.jpg", whichever was sent).
    var name: String?
    /// The one character that stands for this picture's chip in the typing field's text (Anchors.swift); nil until a chip
    /// asks for one. Handed back when the picture goes.
    private(set) var anchorTag: Int?

    init(payload: QuickChatImageData, thumbnail: NSImage, pixels: CGSize, id: UUID = UUID()) {
        self.id = id; self.payload = payload; self.thumbnail = thumbnail; self.pixels = pixels
    }
    deinit { QCAnchorTags.release(anchorTag) }

    /// What the chip and the chat call this picture.
    var title: String { name ?? "image." + (payload.mediaType == "image/jpeg" ? "jpg" : "png") }
    /// Its chip's size line: what is sent.
    var sizeText: String { QCFiles.bytes(payload.data.count) }

    /// The picture's chip character, taking one from the pool when it has none yet; nil when the pool is empty (more than
    /// 32 pictures are alive: this one has no chip, and goes with the pictures that have none).
    func tagForChip() -> Int? {
        if anchorTag == nil { anchorTag = QCAnchorTags.take() }
        return anchorTag
    }
    /// Hands the chip character back to the pool: the picture is in a message that was sent, whose chips are indices of its own
    /// (QCAnchorText.localized).
    func releaseTag() {
        QCAnchorTags.release(anchorTag)
        anchorTag = nil
    }
    /// A picture drawn on (QCImageEdit) takes the place of the one it was made from: its place in the text, its name and its
    /// order too.
    func takeOver(from old: QCImage) {
        QCAnchorTags.release(anchorTag)
        anchorTag = old.anchorTag
        old.anchorTag = nil
        name = old.name
        order = old.order
    }
    static func == (a: QCImage, b: QCImage) -> Bool { a.id == b.id }
}

enum QCImages {
    /// At most this many attachments (pictures and files together, Attachments.swift) go with one message.
    static let maxCount = 5
    /// The longest side sent, in pixels.
    static let maxSide = 1568
    /// An image's base64 stays under this many bytes: Claude reduces a picture to about 1.15 MP anyway, and every image
    /// stays in the conversation for the rest of the chat.
    static let maxBase64 = 1_000_000
    /// The images one chat holds (its process's conversation), in bytes of base64: the API refuses a request over 32 MB,
    /// and the whole conversation is in every request.
    static let chatCap = 20_000_000
    /// A picture file of more bytes than this is refused unread (a 100-megapixel JPEG or HEIC is well under it; an uncompressed one of that size isn't).
    static let maxFileBytes = 256_000_000
    /// A picture of more pixels than this (width × height) is refused unread.
    static let maxPixels = 100_000_000
    static let jpegQuality = 0.85
    /// The small thumbnail's long side in pixels, kept for as long as the picture is: the 44 pt tiles of a sent or queued
    /// message (132 px is 3× on a Retina screen).
    static let thumbnailPixels = 132
    /// The card's picture, made while the picture is in the field only (QCImage.card): a card over the field is 112 pt
    /// (224 px on Retina) and the picture is filled into it, cropped, so the short side of a wide picture is what must reach
    /// that: 448 gives a 16:9 screenshot 252. At most 448 × 448 × 4 bytes (0.8 MB) a picture, 4 MB for the five of a message.
    static let cardPixels = 448

    // MARK: what a pasteboard holds

    /// Where an image comes from: its bytes (a screenshot copied, a picture dragged out of a page), or a file.
    enum Source {
        case data(Data)
        case file(URL)
        /// The file's name; nil for data.
        var fileName: String? { if case .file(let u) = self { return u.lastPathComponent }; return nil }
    }

    /// What a paste or a drop holds for the chat, in the order it came: images, PDF and text files, and what can't be read
    /// (an extension, or a name when there is none: ".docx").
    struct Found {
        enum Item { case image(Source), file(URL) }
        var items: [Item] = []
        var unsupported: [String] = []
        /// The name the pictures that come as data are given (the camera key's "screenshot.png"); nil: none, their chips
        /// say "image.png".
        var dataName: String?

        init(items: [Item] = [], unsupported: [String] = []) { self.items = items; self.unsupported = unsupported }
        init(sources: [Source] = [], files: [URL] = [], unsupported: [String] = []) {
            self.init(items: sources.map { .image($0) } + files.map { .file($0) }, unsupported: unsupported)
        }
        var sources: [Source] { items.compactMap { if case .image(let s) = $0 { return s }; return nil } }
        var files: [URL] { items.compactMap { if case .file(let u) = $0 { return u }; return nil } }
    }

    /// The types an image travels as on a pasteboard, best first (a screenshot is PNG; Preview and browsers give TIFF).
    static let dataTypes: [NSPasteboard.PasteboardType] = [.png, NSPasteboard.PasteboardType("public.jpeg"), .tiff,
                                                           NSPasteboard.PasteboardType("public.heic")]

    /// What the pasteboard holds for the chat, or nil when it holds nothing the chat takes.
    ///
    /// Files come first (Finder gives the file's name as text too): image files, PDFs and text-like files are taken
    /// (QCFiles.classify), and the others named, so the drop says why they weren't. Then, for a paste (not a drop), text
    /// wins over a picture: a spreadsheet's cells and a page's selection come with a picture of themselves, and the field
    /// must paste the words. Then picture data. A paste of only files the chat can't take is the field's own (it pastes
    /// their names).
    static func found(in pb: NSPasteboard, forPaste: Bool) -> Found? {
        var f = Found()
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !urls.isEmpty {
            for u in urls {
                switch QCFiles.classify(u) {
                case .image: f.items.append(.image(.file(u)))
                case .pdf, .text: f.items.append(.file(u))
                case .unsupported(let token): f.unsupported.append(token)
                }
            }
            if f.items.isEmpty && forPaste { return nil }
            return f
        }
        if forPaste, let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        for item in pb.pasteboardItems ?? [] {
            for t in dataTypes {
                if let d = item.data(forType: t), !d.isEmpty { f.items.append(.image(.data(d))); break }
            }
        }
        return f.items.isEmpty ? nil : f
    }

    /// Whether a drag carries something for the chat: files, or picture data (cheap: only the types are looked at, as it is
    /// asked for every move of the pointer). Dropped text is the field's own.
    static func isImageDrag(_ pb: NSPasteboard) -> Bool {
        let types = pb.types ?? []
        return types.contains(.fileURL) || dataTypes.contains { types.contains($0) }
    }

    /// Whether the text field keeps a drop for itself: text with no files (the paste rule: a selection dragged out of Word,
    /// Excel, Numbers or Pages comes with a picture of itself, and the field must take the words). Files of any kind are
    /// the chat's, as are pictures: it takes the ones it can read and says why it left the others (a drop of only
    /// files it can't read used to insert their paths in the field; it names them as refused now).
    static func fieldKeepsDrop(_ pb: NSPasteboard) -> Bool {
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !urls.isEmpty { return false }
        return (pb.types ?? []).contains(.string)
    }

    // MARK: making one

    /// Why an image wasn't taken.
    enum Failure: Error, Equatable {
        case notAnImage
        case unreadable
        case tooLarge
        /// More than `maxPixels`: refused before it is decoded.
        case tooManyPixels
    }

    /// Reads, scales down and encodes one image, in memory. Off the main thread is fine.
    static func prepare(_ source: Source) -> Result<QCImage, Failure> {
        let data: Data
        switch source {
        case .data(let d): data = d
        case .file(let u):
            // only a regular file (a link to one is followed): a link to /dev/zero or a pipe would be read forever. Its size
            // is looked at before anything is read (a picture file over `maxFileBytes` is refused unread: on a network or
            // removable volume reading it would take minutes), and it is read from the descriptor that was looked at.
            guard let f = QCFiles.openRegular(u) else { return .failure(.unreadable) }
            let handle = FileHandle(fileDescriptor: f.fd, closeOnDealloc: true)
            guard f.size <= maxFileBytes else { return .failure(.tooLarge) }
            let d: Data
            do { d = try handle.read(upToCount: maxFileBytes + 1) ?? Data() } catch { return .failure(.unreadable) }
            guard d.count <= maxFileBytes else { return .failure(.tooLarge) }
            data = d
        }
        return prepare(data)
    }

    static func prepare(_ data: Data) -> Result<QCImage, Failure> {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, opts), CGImageSourceGetCount(src) > 0,
              let typeID = CGImageSourceGetType(src), let type = UTType(typeID as String), type.conforms(to: .image),
              !type.conforms(to: .pdf) else { return .failure(.notAnImage) }
        // the file's primary image: not always the first (a HEIC may lead with a thumbnail or an auxiliary picture)
        let index = CGImageSourceGetPrimaryImageIndex(src)
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, index, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
        else { return .failure(.unreadable) }
        // refused before any decoding: a picture this large would take a gigabyte or more of memory to read
        guard w * h <= maxPixels else { return .failure(.tooManyPixels) }
        // decoded once, at the size that is sent; the smaller passes and the thumbnail are drawn from that
        let side = min(maxSide, max(w, h))          // never larger than it is
        guard let base = scaled(src, index, side) else { return .failure(.unreadable) }
        return make(base: base, side: side)
    }

    /// Encodes `base` (decoded, upright) at `side` pixels on its long side at most, smaller by a quarter at a time until it
    /// fits `maxBase64` (PNG, else JPEG), with its thumbnail. One path for a picture that comes in and one drawn on in the
    /// viewer (QCImageEdit), so both keep the same size and byte rules. `id`: a picture that replaces another keeps its id.
    static func make(base: CGImage, side start: Int, id: UUID = UUID()) -> Result<QCImage, Failure> {
        var side = start
        for _ in 0..<7 {
            guard let cg = resized(base, side: side) else { return .failure(.unreadable) }
            if let e = encode(cg) {
                let pixels = CGSize(width: cg.width, height: cg.height)
                guard let thumb = resized(base, side: thumbnailPixels) else { return .failure(.unreadable) }
                let img = NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
                return .success(QCImage(payload: e, thumbnail: img, pixels: pixels, id: id))
            }
            side = Int(Double(side) * 0.75)
            if side < 128 { break }
        }
        return .failure(.tooLarge)
    }

    /// `cg` with its long side `side` pixels at most (never enlarged), drawn at high quality; `cg` itself when it is that
    /// small already. Keeps an alpha channel only when it has one.
    private static func resized(_ cg: CGImage, side: Int) -> CGImage? {
        let long = max(cg.width, cg.height)
        guard long > side, side > 0 else { return cg }
        let k = Double(side) / Double(long)
        let w = max(1, Int((Double(cg.width) * k).rounded())), h = max(1, Int((Double(cg.height) * k).rounded()))
        let alpha: Bool
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: alpha = false
        default: alpha = true
        }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// The image at `index` with its long side `side` pixels at most (never enlarged), turned upright by its orientation.
    private static func scaled(_ src: CGImageSource, _ index: Int, _ side: Int) -> CGImage? {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side]
        return CGImageSourceCreateThumbnailAtIndex(src, index, o as CFDictionary)
    }

    /// PNG when it fits the target; else JPEG at 0.85 (transparency flattened onto white) when that fits. nil: too big as
    /// either, so the caller scales it down further.
    private static func encode(_ cg: CGImage) -> QuickChatImageData? {
        func fits(_ d: Data) -> Bool { (d.count + 2) / 3 * 4 <= maxBase64 }
        if let png = encode(cg, type: .png, quality: nil), fits(png) { return QuickChatImageData(mediaType: "image/png", data: png) }
        if let jpeg = encode(cg, type: .jpeg, quality: jpegQuality), fits(jpeg) { return QuickChatImageData(mediaType: "image/jpeg", data: jpeg) }
        return nil
    }

    private static func encode(_ cg: CGImage, type: UTType, quality: Double?) -> Data? {
        var image = cg
        if type == .jpeg {
            // JPEG has no transparency: flattened on white
            guard let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            guard let flat = ctx.makeImage() else { return nil }
            image = flat
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
