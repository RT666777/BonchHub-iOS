import Accelerate
import CoreGraphics

nonisolated enum ProfileCardFinishMaskBaking {
    static let bevelSigma: CGFloat = 0.65
    static let shadowSigma: CGFloat = 1.8

    struct Baked {
        var width: Int
        var height: Int
        var color: [UInt8]
        var relief: [Float16]
        var elementHeight: [Float]
    }

    static func rgba8(_ image: CGImage) -> [UInt8]? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    static func bake(color: CGImage, classes: CGImage, scale: CGFloat) -> Baked? {
        guard color.width == classes.width, color.height == classes.height,
              let colorPixels = rgba8(color), let classPixels = rgba8(classes) else { return nil }
        let width = color.width, height = color.height, count = width * height

        var foil = [Float](repeating: 0, count: count)
        var bump = foil, blue = foil, coverage = foil
        classPixels.withUnsafeBytes { source in
            foil.withUnsafeMutableBytes { r in
                bump.withUnsafeMutableBytes { g in
                    blue.withUnsafeMutableBytes { b in
                        coverage.withUnsafeMutableBytes { a in
                            var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source.baseAddress),
                                                    height: vImagePixelCount(height),
                                                    width: vImagePixelCount(width), rowBytes: width * 4)
                            var dr = planar(r, width, height), dg = planar(g, width, height)
                            var db = planar(b, width, height), da = planar(a, width, height)
                            _ = vImageConvert_ARGB8888toPlanarF(
                                &src, &dr, &dg, &db, &da,
                                [1, 1, 1, 1], [0, 0, 0, 0], vImage_Flags(kvImageNoFlags)
                            )
                        }
                    }
                }
            }
        }
        let bevel = blur(bump, width: width, height: height, sigma: Float(bevelSigma * scale))
        let shadow = blur(bump, width: width, height: height, sigma: Float(shadowSigma * scale))

        let relief = halfRGBA(foil, bevel, shadow, coverage, width: width, height: height)
        return Baked(width: width, height: height, color: colorPixels, relief: relief, elementHeight: bump)
    }

    static let paperEdgeSigma: CGFloat = 0.35
    static let paperShadowSigma: CGFloat = 0.9
    static let drapeTension: CGFloat = 0.22
    static let drapeSigma: CGFloat = 0.9

    struct BakedStickers {
        var width: Int
        var height: Int
        var color: [UInt8]
        var relief: [Float16]
        var material: [UInt8]? = nil
    }

    static func bakeStickers(
        _ image: CGImage, height elements: [Float]? = nil, material: CGImage? = nil, scale: CGFloat
    ) -> BakedStickers? {
        guard let pixels = rgba8(image) else { return nil }
        let width = image.width, height = image.height, count = width * height

        var coverage = [Float](repeating: 0, count: count)
        var alpha = [UInt8](repeating: 0, count: count)
        pixels.withUnsafeBytes { source in
            alpha.withUnsafeMutableBytes { alphaBytes in
                coverage.withUnsafeMutableBytes { coverageBytes in
                    var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source.baseAddress!),
                                            height: vImagePixelCount(height), width: vImagePixelCount(width),
                                            rowBytes: width * 4)
                    var plane = vImage_Buffer(data: alphaBytes.baseAddress, height: vImagePixelCount(height),
                                              width: vImagePixelCount(width), rowBytes: width)
                    var dst = planar(coverageBytes, width, height)
                    _ = vImageExtractChannel_ARGB8888(&src, &plane, 3, vImage_Flags(kvImageNoFlags))
                    _ = vImageConvert_Planar8toPlanarF(&plane, &dst, 1, 0, vImage_Flags(kvImageNoFlags))
                }
            }
        }
        guard let box = coverageBox(coverage, width: width, height: height) else { return nil }

        let edge = blur(coverage, width: width, height: height, sigma: Float(paperEdgeSigma * scale))
        let shadow = blur(coverage, width: width, height: height, sigma: Float(paperShadowSigma * scale))
        let drapeHeight = elements.flatMap { elements in
            elements.count == count ? drape(elements, width: width, height: height, scale: scale, box: box) : nil
        } ?? [Float](repeating: 0, count: count)
        let relief = halfRGBA(drapeHeight, edge, shadow, coverage, width: width, height: height)
        var baked = BakedStickers(width: width, height: height, color: pixels, relief: relief)
        if let material, material.width == width, material.height == height {
            baked.material = rgba8(material)
        }
        return baked
    }

    private static func coverageBox(_ coverage: [Float], width: Int, height: Int)
        -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var rows = [Float](repeating: 0, count: height)
        var columns = [Float](repeating: 0, count: width)
        coverage.withUnsafeBufferPointer { plane in
            let base = plane.baseAddress!
            for y in 0..<height {
                vDSP_maxv(base + y * width, 1, &rows[y], vDSP_Length(width))
            }
            for x in 0..<width {
                vDSP_maxv(base + x, vDSP_Stride(width), &columns[x], vDSP_Length(height))
            }
        }
        guard let minY = rows.firstIndex(where: { $0 > 0 }), let maxY = rows.lastIndex(where: { $0 > 0 }),
              let minX = columns.firstIndex(where: { $0 > 0 }), let maxX = columns.lastIndex(where: { $0 > 0 })
        else { return nil }
        return (minX, minY, maxX, maxY)
    }

    private static func drape(
        _ elements: [Float], width: Int, height: Int, scale: CGFloat,
        box: (minX: Int, minY: Int, maxX: Int, maxY: Int)
    ) -> [Float] {
        let slope = Float(drapeTension / scale)
        let reach = Int((1 / slope).rounded(.up))
        let sigma = Float(drapeSigma * scale)
        let margin = Int((3 * scale).rounded(.up)) + reach + Int((sigma * 3).rounded(.up))
        let x0 = max(0, box.minX - margin), y0 = max(0, box.minY - margin)
        let x1 = min(width - 1, box.maxX + margin), y1 = min(height - 1, box.maxY + margin)
        let w = x1 - x0 + 1, h = y1 - y0 + 1
        let cone = (-reach...reach).map { Float(abs($0)) * slope }

        var rows = [Float](repeating: 0, count: w * h)
        var tent = rows
        elements.withUnsafeBytes { all in
            rows.withUnsafeMutableBytes { rowsBytes in
                tent.withUnsafeMutableBytes { tentBytes in
                    var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: all.baseAddress!) + (y0 * width + x0) * 4,
                                            height: vImagePixelCount(h), width: vImagePixelCount(w),
                                            rowBytes: width * 4)
                    var mid = planar(rowsBytes, w, h)
                    var dst = planar(tentBytes, w, h)
                    let length = vImagePixelCount(cone.count)
                    _ = vImageDilate_PlanarF(&src, &mid, 0, 0, cone, 1, length, vImage_Flags(kvImageNoFlags))
                    _ = vImageDilate_PlanarF(&mid, &dst, 0, 0, cone, length, 1, vImage_Flags(kvImageNoFlags))
                }
            }
        }
        let soft = blur(tent, width: w, height: h, sigma: sigma)
        var full = [Float](repeating: 0, count: width * height)
        full.withUnsafeMutableBufferPointer { out in
            soft.withUnsafeBufferPointer { window in
                for y in 0..<h {
                    (out.baseAddress! + (y + y0) * width + x0)
                        .update(from: window.baseAddress! + y * w, count: w)
                }
            }
        }
        return full
    }

    private static func halfRGBA(_ r: [Float], _ g: [Float], _ b: [Float], _ a: [Float],
                                 width: Int, height: Int) -> [Float16] {
        let count = width * height
        let halves = [r, g, b, a].map { plane -> [Float16] in
            var half = [Float16](repeating: 0, count: count)
            plane.withUnsafeBytes { source in
                half.withUnsafeMutableBytes { out in
                    var src = planar(source, width, height)
                    var dst = vImage_Buffer(data: out.baseAddress, height: vImagePixelCount(height),
                                            width: vImagePixelCount(width), rowBytes: width * 2)
                    _ = vImageConvert_PlanarFtoPlanar16F(&src, &dst, vImage_Flags(kvImageNoFlags))
                }
            }
            return half
        }
        var relief = [Float16](repeating: 0, count: count * 4)
        halves[0].withUnsafeBytes { rb in
            halves[1].withUnsafeBytes { gb in
                halves[2].withUnsafeBytes { bb in
                    halves[3].withUnsafeBytes { ab in
                        relief.withUnsafeMutableBytes { out in
                            func plane(_ bytes: UnsafeRawBufferPointer) -> vImage_Buffer {
                                vImage_Buffer(data: UnsafeMutableRawPointer(mutating: bytes.baseAddress),
                                              height: vImagePixelCount(height), width: vImagePixelCount(width),
                                              rowBytes: width * 2)
                            }
                            var pr = plane(rb), pg = plane(gb), pb = plane(bb), pa = plane(ab)
                            var dst = vImage_Buffer(data: out.baseAddress, height: vImagePixelCount(height),
                                                    width: vImagePixelCount(width), rowBytes: width * 8)
                            _ = vImageConvert_Planar16UtoARGB16U(&pr, &pg, &pb, &pa, &dst, vImage_Flags(kvImageNoFlags))
                        }
                    }
                }
            }
        }
        return relief
    }

    private static func planar(_ bytes: UnsafeMutableRawBufferPointer, _ width: Int, _ height: Int) -> vImage_Buffer {
        vImage_Buffer(data: bytes.baseAddress, height: vImagePixelCount(height),
                      width: vImagePixelCount(width), rowBytes: width * 4)
    }

    private static func planar(_ bytes: UnsafeRawBufferPointer, _ width: Int, _ height: Int) -> vImage_Buffer {
        vImage_Buffer(data: UnsafeMutableRawPointer(mutating: bytes.baseAddress), height: vImagePixelCount(height),
                      width: vImagePixelCount(width), rowBytes: width * 4)
    }

    static func blur(_ source: [Float], width: Int, height: Int, sigma: Float) -> [Float] {
        guard sigma > 0.01 else { return source }
        let radius = max(1, Int((sigma * 3).rounded(.up)))
        var kernel = (-radius...radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
        let sum = kernel.reduce(0, +)
        kernel = kernel.map { $0 / sum }

        var output = [Float](repeating: 0, count: source.count)
        source.withUnsafeBytes { inBytes in
            output.withUnsafeMutableBytes { outBytes in
                var src = planar(inBytes, width, height)
                var dst = vImage_Buffer(data: outBytes.baseAddress, height: vImagePixelCount(height),
                                        width: vImagePixelCount(width), rowBytes: width * 4)
                _ = vImageSepConvolve_PlanarF(
                    &src, &dst, nil, 0, 0,
                    kernel, UInt32(kernel.count), kernel, UInt32(kernel.count),
                    0, 0, vImage_Flags(kvImageBackgroundColorFill)
                )
            }
        }
        return output
    }
}
