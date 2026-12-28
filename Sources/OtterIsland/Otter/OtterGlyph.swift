import AppKit
import CoreText

/// La loutre de la barre des menus : l'emoji 🦦 lui-même, rendu en verre.
///
/// On part du dessin de l'emoji (sa silhouette, ses ombres) et on n'en garde
/// que la transparence : un liseré net sur le bord, un biseau qui s'estompe
/// vers l'intérieur, et un corps translucide où les zones sombres de l'emoji
/// (œil, truffe, pattes) restent plus denses. L'image est « modèle »
/// (`isTemplate`) : macOS la peint lui-même, en clair ou en sombre selon la
/// barre, comme ses propres icônes.
enum OtterGlyph {
    enum Style: Hashable {
        /// Liseré et corps translucide.
        case glass
        /// Liseré seul, l'intérieur laissé vide (sauf l'œil et la truffe).
        case outline
    }

    /// Taille de l'image, en points. Plus large que haute, comme la loutre
    /// allongée de l'emoji : elle garde ainsi la hauteur des icônes voisines.
    static let width = 22
    static let height = 16

    @MainActor private static var cache: [Style: NSImage] = [:]

    @MainActor
    static func image(_ style: Style) -> NSImage {
        if let cached = cache[style] { return cached }
        let image = NSImage(size: NSSize(width: width, height: height))
        for scale in [1, 2, 3] {
            if let rep = representation(style, scale: scale) { image.addRepresentation(rep) }
        }
        image.isTemplate = true
        image.accessibilityDescription = "OtterIsland"
        cache[style] = image
        return image
    }

    // MARK: Fabrication

    /// Suréchantillonnage : le calcul se fait sur une grille 4 fois plus fine,
    /// réduite à la fin, ce qui lisse le liseré.
    private static let oversampling = 4

    private static func representation(_ style: Style, scale: Int) -> NSBitmapImageRep? {
        let pixels = width * scale
        let size = pixels * oversampling
        guard let emoji = emojiBitmap(size: size) else { return nil }
        let unit = Float(scale * oversampling) // un point, en pixels de calcul

        // Distance de chaque pixel de la loutre au bord de sa silhouette.
        let inside = emoji.alpha.map { $0 > 0.5 }
        let distance = distanceToEdge(inside, size: size)

        var alpha = [UInt8](repeating: 0, count: size * size)
        // Liseré fin : 0,6 point, sans descendre sous un pixel d'écran presque
        // plein, sinon il s'efface sur un écran non Retina.
        let rim = max(0.6 * unit, 0.85 * Float(oversampling))
        let bevel = rim + 1.2 * unit
        let step = max(1, Int(unit * 0.3))
        for y in 0..<size {
            for x in 0..<size {
                let index = y * size + x
                guard inside[index] else { continue }
                let d = distance[index]
                let darkness = 1 - emoji.luminance[index]
                var value: Float
                switch style {
                case .glass:
                    // Zones sombres de l'emoji (œil, truffe, pattes) : un peu
                    // plus denses, pour que le visage se lise dans le verre.
                    let dark = smoothstep(0.45, 0.8, darkness)
                    // Reflet : le verre est un peu plus dense en haut à gauche.
                    let light = 1 - Float(x + y) / Float(2 * size)
                    value = 0.12 + 0.08 * light + 0.42 * dark
                    // Biseau : la tranche du verre accroche la lumière.
                    let edge = 1 - smoothstep(rim, bevel, d)
                    value += (0.42 - value) * edge * edge
                case .outline:
                    // Traits intérieurs : là où la teinte de l'emoji change
                    // (bras, ventre, museau), plus l'œil et la truffe pleins.
                    value = smoothstep(0.80, 0.92, darkness)
                    if d > rim + 0.9 * unit, x >= step, y >= step, x < size - step, y < size - step {
                        let gx = emoji.luminance[index + step] - emoji.luminance[index - step]
                        let gy = emoji.luminance[index + step * size] - emoji.luminance[index - step * size]
                        value = max(value, 0.85 * smoothstep(0.10, 0.22, (gx * gx + gy * gy).squareRoot()))
                    }
                }
                if d <= rim { value = 1 }
                alpha[index] = UInt8(max(0, min(1, value)) * 255)
            }
        }
        return downsampled(alpha, from: size, to: pixels, rows: height * scale)
    }

    private struct Emoji {
        /// Du haut vers le bas, de 0 à 1.
        let alpha: [Float]
        let luminance: [Float]
    }

    /// L'emoji 🦦, cadré au plus juste dans un carré de `size` pixels.
    private static func emojiBitmap(size: Int) -> Emoji? {
        // Premier rendu, large, pour mesurer ce que l'emoji occupe vraiment.
        let canvas = size * 2
        guard let draft = bitmapContext(canvas) else { return nil }
        let font = CTFontCreateWithName("Apple Color Emoji" as CFString, CGFloat(size), nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: "🦦", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        draft.textPosition = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        CTLineDraw(line, draft)
        guard let data = draft.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: canvas * canvas * 4)
        // L'emoji flotte sur des vaguelettes : on ne garde que l'animal, soit
        // le plus grand morceau d'un seul tenant qui ne soit pas bleu.
        var body = [Bool](repeating: false, count: canvas * canvas)
        for index in 0..<(canvas * canvas) {
            let a = Int(bytes[index * 4 + 3])
            guard a > 12 else { continue }
            // Prémultiplié : comparer rouge et bleu revient à comparer les teintes.
            body[index] = Int(bytes[index * 4]) * 100 >= Int(bytes[index * 4 + 2]) * 96
        }
        let kept = largestComponent(body, size: canvas)
        var minX = canvas, minY = canvas, maxX = -1, maxY = -1
        for y in 0..<canvas {
            for x in 0..<canvas {
                let index = y * canvas + x
                if kept[index] {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                } else {
                    for channel in 0..<4 { bytes[index * 4 + channel] = 0 }
                }
            }
        }
        guard maxX >= minX, maxY >= minY, let drawn = draft.makeImage(),
              let cropped = drawn.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)),
              let context = bitmapContext(size) else { return nil }

        // Second rendu : la loutre remplit le carré, à une marge près.
        let margin = CGFloat(size) * 0.03
        let room = CGFloat(size) - 2 * margin
        let ratio = min(room / CGFloat(cropped.width), room / CGFloat(cropped.height))
        let fitted = CGSize(width: CGFloat(cropped.width) * ratio, height: CGFloat(cropped.height) * ratio)
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: (CGFloat(size) - fitted.width) / 2, y: (CGFloat(size) - fitted.height) / 2,
                                         width: fitted.width, height: fitted.height))
        guard let result = context.data else { return nil }
        let rgba = result.bindMemory(to: UInt8.self, capacity: size * size * 4)
        var alpha = [Float](repeating: 0, count: size * size)
        var luminance = [Float](repeating: 1, count: size * size)
        for index in 0..<(size * size) {
            let a = Float(rgba[index * 4 + 3]) / 255
            alpha[index] = a
            guard a > 0.02 else { continue }
            // Couleurs prémultipliées : on divise par l'alpha.
            let r = Float(rgba[index * 4]) / 255 / a
            let g = Float(rgba[index * 4 + 1]) / 255 / a
            let b = Float(rgba[index * 4 + 2]) / 255 / a
            luminance[index] = min(1, 0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        return Emoji(alpha: alpha, luminance: luminance)
    }

    private static func bitmapContext(_ size: Int) -> CGContext? {
        CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Le plus grand ensemble de pixels voisins (remplissage de proche en proche).
    private static func largestComponent(_ mask: [Bool], size: Int) -> [Bool] {
        var label = [Int32](repeating: 0, count: mask.count)
        var best: Int32 = 0
        var bestCount = 0
        var next: Int32 = 0
        var stack: [Int] = []
        for start in mask.indices where mask[start] && label[start] == 0 {
            next += 1
            var count = 0
            label[start] = next
            stack.append(start)
            while let index = stack.popLast() {
                count += 1
                let x = index % size
                for neighbor in [index - size, index + size, x > 0 ? index - 1 : -1, x < size - 1 ? index + 1 : -1]
                where neighbor >= 0 && neighbor < mask.count && mask[neighbor] && label[neighbor] == 0 {
                    label[neighbor] = next
                    stack.append(neighbor)
                }
            }
            if count > bestCount { bestCount = count; best = next }
        }
        return label.map { $0 == best && best != 0 }
    }

    /// Distance (en pixels) au pixel extérieur le plus proche, par deux
    /// balayages (transformée de chanfrein 3-4).
    private static func distanceToEdge(_ inside: [Bool], size: Int) -> [Float] {
        let far: Float = 1e6
        var d = inside.map { $0 ? far : 0 }
        func at(_ x: Int, _ y: Int) -> Float {
            x < 0 || y < 0 || x >= size || y >= size ? 0 : d[y * size + x]
        }
        for y in 0..<size {
            for x in 0..<size where d[y * size + x] > 0 {
                d[y * size + x] = min(d[y * size + x], at(x - 1, y) + 1, at(x, y - 1) + 1,
                                      at(x - 1, y - 1) + 1.414, at(x + 1, y - 1) + 1.414)
            }
        }
        for y in stride(from: size - 1, through: 0, by: -1) {
            for x in stride(from: size - 1, through: 0, by: -1) where d[y * size + x] > 0 {
                d[y * size + x] = min(d[y * size + x], at(x + 1, y) + 1, at(x, y + 1) + 1,
                                      at(x + 1, y + 1) + 1.414, at(x - 1, y + 1) + 1.414)
            }
        }
        return d
    }

    private static func smoothstep(_ low: Float, _ high: Float, _ value: Float) -> Float {
        let t = max(0, min(1, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    /// Moyenne par blocs : `from` est un multiple de `to`. Seules les `rows`
    /// lignes du milieu sont gardées (la loutre est plus large que haute).
    private static func downsampled(_ alpha: [UInt8], from: Int, to: Int, rows: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: to, pixelsHigh: rows,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: to * 4, bitsPerPixel: 32),
              let out = rep.bitmapData else { return nil }
        let block = from / to
        let skipped = (to - rows) / 2
        for y in 0..<rows {
            for x in 0..<to {
                var sum = 0
                for by in 0..<block {
                    for bx in 0..<block {
                        // Le contexte Quartz range les lignes du haut vers le
                        // bas, comme `NSBitmapImageRep` : pas d'inversion.
                        sum += Int(alpha[((y + skipped) * block + by) * from + x * block + bx])
                    }
                }
                let offset = (y * to + x) * 4
                // Noir prémultiplié : seule la transparence compte.
                out[offset] = 0; out[offset + 1] = 0; out[offset + 2] = 0
                out[offset + 3] = UInt8(sum / (block * block))
            }
        }
        rep.size = NSSize(width: width, height: height)
        return rep
    }
}

/// L'image de la barre des menus pour une icône et un rendu donnés. Sert à la
/// barre elle-même et à la galerie des réglages, qui montrent donc la même chose.
@MainActor
enum MenuBarArt {
    /// `nil` : la loutre en couleur, qui est un emoji (du texte) et non une image.
    static func image(_ glyph: OtterAppearance.MenuBarGlyph, style: OtterAppearance.MenuBarIcon,
                      accent: NSColor) -> NSImage? {
        guard let name = glyph.symbol(filled: style != .outline) else {
            return style == .color ? nil : OtterGlyph.image(style == .glass ? .glass : .outline)
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "OtterIsland")?
            .withSymbolConfiguration(configuration) else { return nil }
        guard style == .color else { return symbol }
        // En couleur : le symbole peint dans l'accent, que macOS ne recolore plus.
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            accent.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        return tinted
    }
}
