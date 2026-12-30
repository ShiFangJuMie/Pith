import CoreGraphics
import Foundation
import ImageIO

struct BatchCompressionEstimate: Equatable {
    let totalInputBytes: UInt64
    let analyzedFileCount: Int
    let estimatedMinBytes: UInt64
    let estimatedMaxBytes: UInt64
    let alreadyOptimizedCount: Int

    var estimatedMidBytes: UInt64 {
        (estimatedMinBytes + estimatedMaxBytes) / 2
    }

    /// Lower bound of percentage saved (corresponds to `estimatedMaxBytes` output).
    var minSavedPercent: Double {
        guard totalInputBytes > 0, estimatedMaxBytes < totalInputBytes else { return 0 }
        return Double(totalInputBytes - estimatedMaxBytes) / Double(totalInputBytes) * 100.0
    }

    /// Upper bound of percentage saved (corresponds to `estimatedMinBytes` output).
    var maxSavedPercent: Double {
        guard totalInputBytes > 0, estimatedMinBytes < totalInputBytes else { return 0 }
        return Double(totalInputBytes - estimatedMinBytes) / Double(totalInputBytes) * 100.0
    }

    var isNearlyOptimal: Bool {
        maxSavedPercent < 4.0
    }
}

/// Pre-parsed structural & signal features of dropped images so toggling quality mode / preset re-estimates in <0.05 ms.
struct BatchImageProbeProfile: Sendable {
    let totalInputBytes: UInt64
    let totalCandidateCount: Int
    let sampledInputBytes: UInt64
    fileprivate let features: [SingleImageFeature]

    static func analyze(urls: [URL], maxSampleFiles: Int = 120) -> BatchImageProbeProfile {
        let supportedExts: Set<String> = ["png", "jpg", "jpeg", "webp", "svg"]
        let fm = FileManager.default
        var discovered: [(URL, UInt64)] = []
        var totalBytes: UInt64 = 0

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isHiddenKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        let ext = fileURL.pathExtension.lowercased()
                        guard supportedExts.contains(ext) else { continue }
                        if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                           vals.isRegularFile == true,
                           let sz = vals.fileSize, sz > 0 {
                            let uSz = UInt64(sz)
                            discovered.append((fileURL, uSz))
                            totalBytes += uSz
                        }
                    }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                guard supportedExts.contains(ext) else { continue }
                if let vals = try? url.resourceValues(forKeys: [.fileSizeKey]),
                   let sz = vals.fileSize, sz > 0 {
                    let uSz = UInt64(sz)
                    discovered.append((url, uSz))
                    totalBytes += uSz
                }
            }
        }

        guard !discovered.isEmpty else {
            return BatchImageProbeProfile(
                totalInputBytes: 0,
                totalCandidateCount: 0,
                sampledInputBytes: 0,
                features: []
            )
        }

        let sampleSlice: ArraySlice<(URL, UInt64)> = discovered.prefix(maxSampleFiles)
        var parsed: [SingleImageFeature] = []
        parsed.reserveCapacity(sampleSlice.count)
        var sampledBytes: UInt64 = 0

        let parseThumbComplexity = sampleSlice.count <= 24
        for (fileURL, size) in sampleSlice {
            if let feat = SingleImageFeature.extract(from: fileURL, fileSize: size, allowThumbnailProbe: parseThumbComplexity) {
                parsed.append(feat)
                sampledBytes += size
            }
        }

        return BatchImageProbeProfile(
            totalInputBytes: totalBytes,
            totalCandidateCount: discovered.count,
            sampledInputBytes: sampledBytes,
            features: parsed
        )
    }

    func estimate(
        qualityMode: CompressionQualityMode,
        preset: CompressionPreset,
        stripMetadata: Bool
    ) -> BatchCompressionEstimate? {
        guard totalInputBytes > 0, sampledInputBytes > 0, !features.isEmpty else {
            return nil
        }

        var sampleMinOut: Double = 0
        var sampleMaxOut: Double = 0
        var alreadyOpt = 0

        for feat in features {
            let (lowOut, highOut, isOpt) = feat.predictOutputRange(
                qualityMode: qualityMode,
                preset: preset,
                stripMetadata: stripMetadata
            )
            sampleMinOut += lowOut
            sampleMaxOut += highOut
            if isOpt { alreadyOpt += 1 }
        }

        let scale = Double(totalInputBytes) / Double(sampledInputBytes)
        let rawMin = UInt64(max(1.0, (sampleMinOut * scale).rounded()))
        let rawMax = UInt64(max(Double(rawMin), (sampleMaxOut * scale).rounded()))

        let clampedMin = min(totalInputBytes, rawMin)
        let clampedMax = min(totalInputBytes, max(clampedMin, rawMax))

        return BatchCompressionEstimate(
            totalInputBytes: totalInputBytes,
            analyzedFileCount: totalCandidateCount,
            estimatedMinBytes: clampedMin,
            estimatedMaxBytes: clampedMax,
            alreadyOptimizedCount: alreadyOpt
        )
    }
}

// MARK: - Per-Format Binary Header & Signal Feature Extractor

private struct SingleImageFeature: Sendable {
    enum Kind: Sendable {
        case png(
            colorType: UInt8,
            bitDepth: UInt8,
            interlaced: Bool,
            idatBytes: UInt64,
            metaBytes: UInt64,
            complexity: Double
        )
        case jpeg(
            isProgressive: Bool,
            estimatedQuality: Double,
            metaBytes: UInt64
        )
        case webp(
            isLosslessVP8L: Bool,
            metaBytes: UInt64
        )
        case svg(
            cleanableBytes: UInt64
        )
    }

    let fileBytes: UInt64
    let pixels: Double
    let kind: Kind

    static func extract(from url: URL, fileSize: UInt64, allowThumbnailProbe: Bool) -> SingleImageFeature? {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "png":
            return extractPNG(url: url, fileSize: fileSize, allowThumbnailProbe: allowThumbnailProbe)
        case "jpg", "jpeg":
            return extractJPEG(url: url, fileSize: fileSize)
        case "webp":
            return extractWebP(url: url, fileSize: fileSize)
        case "svg":
            return extractSVG(url: url, fileSize: fileSize)
        default:
            return nil
        }
    }

    // MARK: PNG Chunk Walker + Thumbnail Spatial Complexity Probe

    private static func extractPNG(url: URL, fileSize: UInt64, allowThumbnailProbe: Bool) -> SingleImageFeature? {
        guard fileSize > 33, let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }

        guard let sig = try? fh.read(upToCount: 8),
              sig.count == 8,
              Array(sig) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] else {
            return nil
        }

        var width: UInt32 = 0
        var height: UInt32 = 0
        var bitDepth: UInt8 = 8
        var colorType: UInt8 = 6
        var interlaced = false
        var idatBytes: UInt64 = 0
        var metaBytes: UInt64 = 0

        let strippableChunks: Set<String> = [
            "tEXt", "zTXt", "iTXt", "eXIf", "tIME", "bKGD", "hIST", "sPLT"
        ]

        var offset: UInt64 = 8
        while offset + 12 <= fileSize {
            do {
                try fh.seek(toOffset: offset)
                guard let header = try fh.read(upToCount: 8), header.count == 8 else { break }
                let len = header.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                guard UInt64(len) <= fileSize else { break }
                let typeStr = String(decoding: header[4..<8], as: UTF8.self)

                if typeStr == "IHDR", len >= 13, let ihdr = try fh.read(upToCount: 13), ihdr.count == 13 {
                    let b = Array(ihdr)
                    width = (UInt32(b[0]) << 24) | (UInt32(b[1]) << 16) | (UInt32(b[2]) << 8) | UInt32(b[3])
                    height = (UInt32(b[4]) << 24) | (UInt32(b[5]) << 16) | (UInt32(b[6]) << 8) | UInt32(b[7])
                    bitDepth = b[8]
                    colorType = b[9]
                    interlaced = b[12] != 0
                } else if typeStr == "IDAT" {
                    idatBytes += UInt64(len)
                } else if strippableChunks.contains(typeStr) {
                    metaBytes += UInt64(len) + 12
                } else if typeStr == "IEND" {
                    break
                }

                offset += 12 + UInt64(len)
            } catch {
                break
            }
        }

        let px = max(1.0, Double(width) * Double(height))
        let idatBpp = Double(max(1, idatBytes)) / px

        // Fast 80x80 spatial transition & color diversity probe for truecolor PNGs
        var complexity: Double = min(1.0, max(0.08, idatBpp / 0.95))
        if allowThumbnailProbe && colorType != 3 && fileSize <= 25_000_000 {
            if let probed = probeVisualComplexity(url: url) {
                complexity = probed
            }
        }

        return SingleImageFeature(
            fileBytes: fileSize,
            pixels: px,
            kind: .png(
                colorType: colorType,
                bitDepth: bitDepth,
                interlaced: interlaced,
                idatBytes: idatBytes > 0 ? idatBytes : fileSize,
                metaBytes: metaBytes,
                complexity: complexity
            )
        )
    }

    private static func probeVisualComplexity(url: URL) -> Double? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 84,
            kCGImageSourceCreateThumbnailWithTransform: false
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let w = cg.width
        let h = cg.height
        guard w >= 4, h >= 4 else { return nil }

        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var seenRGB555 = Set<UInt16>()
        var transitions = 0
        var pairs = 0

        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let r = Int(buf[i])
                let g = Int(buf[i + 1])
                let b = Int(buf[i + 2])
                let packed = UInt16(((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3))
                seenRGB555.insert(packed)

                if x + 1 < w {
                    let j = i + 4
                    let diff = abs(r - Int(buf[j])) + abs(g - Int(buf[j + 1])) + abs(b - Int(buf[j + 2]))
                    if diff > 14 { transitions += 1 }
                    pairs += 1
                }
                if y + 1 < h {
                    let j = i + w * 4
                    let diff = abs(r - Int(buf[j])) + abs(g - Int(buf[j + 1])) + abs(b - Int(buf[j + 2]))
                    if diff > 14 { transitions += 1 }
                    pairs += 1
                }
            }
        }

        let edgeDensity = Double(transitions) / Double(max(1, pairs))
        let colorRichness = min(1.0, Double(seenRGB555.count) / 1400.0)
        return min(1.0, max(0.05, edgeDensity * 0.62 + colorRichness * 0.38))
    }

    // MARK: JPEG Marker & DQT Quantization Table Analyzer

    private static func extractJPEG(url: URL, fileSize: UInt64) -> SingleImageFeature? {
        guard fileSize > 16, let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }

        let readCap = Int(min(fileSize, 131_072))
        guard let header = try? fh.read(upToCount: readCap), header.count >= 4 else { return nil }
        let bytes = Array(header)
        guard bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }

        var isProgressive = false
        var width = 1000
        var height = 1000
        var estQuality: Double = 85.0
        var foundLumaDQT = false
        var metaBytes: UInt64 = 0

        var idx = 2
        while idx + 3 < bytes.count {
            if bytes[idx] != 0xFF {
                idx += 1
                continue
            }
            while idx < bytes.count && bytes[idx] == 0xFF {
                idx += 1
            }
            guard idx < bytes.count else { break }
            let marker = bytes[idx]
            idx += 1

            if marker == 0xDA || marker == 0xD9 {
                break // SOS or EOI
            }
            if marker == 0x00 || (marker >= 0xD0 && marker <= 0xD8) || marker == 0x01 {
                continue
            }
            guard idx + 1 < bytes.count else { break }
            let segLen = (Int(bytes[idx]) << 8) | Int(bytes[idx + 1])
            guard segLen >= 2 else { break }
            let payloadStart = idx + 2
            let payloadEnd = min(bytes.count, idx + segLen)

            if marker == 0xC0 || marker == 0xC2 {
                isProgressive = (marker == 0xC2)
                if payloadStart + 5 <= payloadEnd {
                    height = (Int(bytes[payloadStart + 1]) << 8) | Int(bytes[payloadStart + 2])
                    width = (Int(bytes[payloadStart + 3]) << 8) | Int(bytes[payloadStart + 4])
                }
            } else if marker == 0xDB && !foundLumaDQT {
                // DQT Luminance Quantization Table -> Exact IJG Quality estimation
                var p = payloadStart
                while p < payloadEnd {
                    let info = bytes[p]
                    p += 1
                    let precision = (info >> 4) & 0x0F
                    let tableID = info & 0x0F
                    let entryBytes = (precision == 0) ? 1 : 2
                    let needed = 64 * entryBytes
                    guard p + needed <= payloadEnd else { break }
                    if tableID == 0 {
                        var qSum = 0
                        for k in 0..<64 {
                            if entryBytes == 1 {
                                qSum += Int(bytes[p + k])
                            } else {
                                qSum += (Int(bytes[p + k * 2]) << 8) | Int(bytes[p + k * 2 + 1])
                            }
                        }
                        if qSum <= 64 {
                            estQuality = 100.0
                        } else {
                            let scale = (Double(qSum) / 3521.0) * 100.0
                            if scale < 100.0 {
                                estQuality = max(50.0, min(99.5, (200.0 - scale) / 2.0))
                            } else {
                                estQuality = max(12.0, min(50.0, 5000.0 / scale))
                            }
                        }
                        foundLumaDQT = true
                        break
                    }
                    p += needed
                }
            } else if marker == 0xE1 || marker == 0xED || marker == 0xFE || marker == 0xEC || marker == 0xEF {
                metaBytes += UInt64(segLen + 2)
            } else if marker == 0xE2 {
                // Preserve ICC_PROFILE APP2 segments; strip other APP2
                let iccSig: [UInt8] = Array("ICC_PROFILE".utf8)
                let hasICC = (payloadEnd - payloadStart >= iccSig.count)
                    && Array(bytes[payloadStart..<(payloadStart + iccSig.count)]) == iccSig
                if !hasICC {
                    metaBytes += UInt64(segLen + 2)
                }
            }

            idx += segLen
        }

        return SingleImageFeature(
            fileBytes: fileSize,
            pixels: max(1.0, Double(width) * Double(height)),
            kind: .jpeg(
                isProgressive: isProgressive,
                estimatedQuality: estQuality,
                metaBytes: min(fileSize / 2, metaBytes)
            )
        )
    }

    // MARK: WebP RIFF Chunk Analyzer

    private static func extractWebP(url: URL, fileSize: UInt64) -> SingleImageFeature? {
        guard fileSize > 20, let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }

        guard let riff = try? fh.read(upToCount: 12), riff.count == 12 else { return nil }
        guard String(decoding: riff[0..<4], as: UTF8.self) == "RIFF",
              String(decoding: riff[8..<12], as: UTF8.self) == "WEBP" else {
            return nil
        }

        var isLossless = false
        var metaBytes: UInt64 = 0
        var offset: UInt64 = 12

        while offset + 8 <= fileSize {
            do {
                try fh.seek(toOffset: offset)
                guard let ch = try fh.read(upToCount: 8), ch.count == 8 else { break }
                let tag = String(decoding: ch[0..<4], as: UTF8.self)
                let b = Array(ch[4..<8])
                let sz = UInt64(b[0]) | (UInt64(b[1]) << 8) | (UInt64(b[2]) << 16) | (UInt64(b[3]) << 24)
                if tag == "VP8L" {
                    isLossless = true
                } else if tag == "EXIF" || tag == "XMP " {
                    metaBytes += sz + 8
                }
                let padded = sz + (sz % 2)
                offset += 8 + padded
            } catch {
                break
            }
        }

        let meta = ImageTechnicalMetadata.inspect(url: url)
        let px = Double(max(1, (meta.pixelWidth ?? 1000) * (meta.pixelHeight ?? 1000)))
        return SingleImageFeature(
            fileBytes: fileSize,
            pixels: px,
            kind: .webp(isLosslessVP8L: isLossless, metaBytes: metaBytes)
        )
    }

    // MARK: SVG Byte Cleaner Estimator

    private static func extractSVG(url: URL, fileSize: UInt64) -> SingleImageFeature? {
        let cap = Int(min(fileSize, 524_288))
        guard let fh = try? FileHandle(forReadingFrom: url),
              let data = try? fh.read(upToCount: cap) else {
            return nil
        }
        try? fh.close()
        let text = String(decoding: data, as: UTF8.self)

        var removable = 0
        // XML comments <!-- ... -->
        var searchRange = text.startIndex..<text.endIndex
        while let start = text.range(of: "<!--", range: searchRange),
              let end = text.range(of: "-->", range: start.upperBound..<text.endIndex) {
            removable += text.utf8.distance(from: start.lowerBound, to: end.upperBound)
            searchRange = end.upperBound..<text.endIndex
        }
        // <metadata ... </metadata>
        searchRange = text.startIndex..<text.endIndex
        while let start = text.range(of: "<metadata", options: .caseInsensitive, range: searchRange),
              let end = text.range(of: "</metadata>", options: .caseInsensitive, range: start.upperBound..<text.endIndex) {
            removable += text.utf8.distance(from: start.lowerBound, to: end.upperBound)
            searchRange = end.upperBound..<text.endIndex
        }
        // Redundant consecutive whitespace/newlines
        var prevSpace = false
        for byte in data {
            let isSpace = (byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09)
            if isSpace && prevSpace {
                removable += 1
            }
            prevSpace = isSpace
        }

        let scaledRemovable = UInt64((Double(removable) * (Double(fileSize) / Double(max(1, data.count)))).rounded())
        return SingleImageFeature(
            fileBytes: fileSize,
            pixels: 1,
            kind: .svg(cleanableBytes: min(fileSize * 85 / 100, scaledRemovable))
        )
    }

    // MARK: - Output Range Predictor (LowOutputBytes, HighOutputBytes, IsAlreadyOptimized)

    func predictOutputRange(
        qualityMode: CompressionQualityMode,
        preset: CompressionPreset,
        stripMetadata: Bool
    ) -> (Double, Double, Bool) {
        let total = Double(fileBytes)

        switch kind {
        case let .png(colorType, bitDepth, interlaced, idatBytes, metaBytes, complexity):
            let removableMeta = stripMetadata ? Double(metaBytes) : 0
            let payload = max(64.0, total - removableMeta)
            let idatBpp = Double(idatBytes) / max(1.0, pixels)

            // Already 8-bit Indexed Palette PNG (e.g. TinyPNG or previous Smart compression)
            if colorType == 3 {
                let deflatePolish: Double = {
                    switch preset {
                    case .fast: return 0.008
                    case .standard: return 0.025
                    case .max: return 0.048
                    }
                }()
                let mid = payload * (1.0 - deflatePolish)
                return (max(64, mid * 0.97), min(total, mid * 1.02), deflatePolish < 0.04 && removableMeta < total * 0.03)
            }

            if qualityMode == .lossless {
                var baseRatio: Double
                if idatBpp > 0.65 {
                    baseRatio = 0.20
                } else if idatBpp >= 0.18 {
                    baseRatio = 0.12
                } else {
                    baseRatio = 0.055
                }
                if interlaced { baseRatio += 0.14 }
                if bitDepth == 16 { baseRatio += 0.05 }

                let presetMult: Double = {
                    switch preset {
                    case .fast: return 0.78
                    case .standard: return 1.00
                    case .max: return 1.14
                    }
                }()
                let saveRatio = min(0.55, baseRatio * presetMult)
                let mid = payload * (1.0 - saveRatio)
                return (max(64, mid * 0.95), min(total, mid * 1.05), saveRatio < 0.04 && removableMeta < total * 0.02)
            } else {
                // Smart Perceptual Mode (8-bit OKLab palette quantization + oxipng/zopfli)
                // Target indexed bytes-per-pixel scales smoothly with visual edge/color complexity:
                // flat poster ~0.036 B/px, dense UI/infographic ~0.062 B/px, photographic PNG ~0.24 B/px
                let targetIndexedBpp = 0.030 + 0.215 * pow(complexity, 1.35)
                let presetFactor: Double = {
                    switch preset {
                    case .fast: return 1.16
                    case .standard: return 1.00
                    case .max: return 0.89
                    }
                }()
                let signalPredicted = (pixels * targetIndexedBpp * presetFactor) + 1024.0
                // Blend structural pixel-complexity model with input stream cap (cannot exceed lossless output)
                let ratioFallback = payload * (0.21 + 0.14 * complexity) * presetFactor
                let mid = min(payload * 0.88, 0.72 * signalPredicted + 0.28 * ratioFallback)
                let low = max(128.0, mid * 0.87)
                let high = min(total, max(low, mid * 1.14))
                return (low, high, high > total * 0.96)
            }

        case let .jpeg(isProgressive, estQuality, metaBytes):
            let removableMeta = stripMetadata ? Double(metaBytes) : 0
            let scanBytes = max(128.0, total - removableMeta)
            let losslessGain = isProgressive ? 0.012 : 0.055
            let losslessOut = scanBytes * (1.0 - losslessGain)

            if qualityMode == .lossless {
                return (
                    max(128, losslessOut * 0.97),
                    min(total, losslessOut * 1.02),
                    (total - losslessOut) < total * 0.035
                )
            } else {
                let targetQ: Double = {
                    switch preset {
                    case .fast: return 86.0
                    case .standard: return 80.0
                    case .max: return 73.0
                    }
                }()
                if estQuality <= targetQ + 1.5 {
                    return (
                        max(128, losslessOut * 0.96),
                        min(total, losslessOut * 1.01),
                        (total - losslessOut) < total * 0.04
                    )
                }
                let srcScale = estQuality >= 50 ? max(1.5, 200.0 - 2.0 * estQuality) : (5000.0 / max(10.0, estQuality))
                let dstScale = 200.0 - 2.0 * targetQ
                let shrink = pow(srcScale / dstScale, 0.70)
                let mid = min(losslessOut, scanBytes * shrink)
                return (max(128, mid * 0.90), min(total, mid * 1.10), false)
            }

        case let .webp(isLosslessVP8L, metaBytes):
            let removableMeta = stripMetadata ? Double(metaBytes) : 0
            let payload = max(64.0, total - removableMeta)

            if qualityMode == .lossless {
                if isLosslessVP8L {
                    let gain: Double = (preset == .fast) ? 0.035 : ((preset == .standard) ? 0.075 : 0.115)
                    let mid = payload * (1.0 - gain)
                    return (max(64, mid * 0.95), min(total, mid * 1.03), false)
                } else {
                    return (payload, min(total, payload), removableMeta < total * 0.03)
                }
            } else {
                if isLosslessVP8L {
                    let ratio: Double = (preset == .fast) ? 0.34 : ((preset == .standard) ? 0.27 : 0.22)
                    let mid = payload * ratio
                    return (max(64, mid * 0.88), min(total, mid * 1.14), false)
                } else {
                    let bpp = (payload * 8.0) / max(1.0, pixels)
                    let targetBpp: Double = (preset == .fast) ? 1.15 : ((preset == .standard) ? 0.85 : 0.65)
                    if bpp <= targetBpp * 1.1 {
                        return (payload * 0.96, min(total, payload), removableMeta < total * 0.03)
                    }
                    let mid = payload * max(0.35, pow(targetBpp / bpp, 0.65))
                    return (max(64, mid * 0.90), min(total, mid * 1.10), false)
                }
            }

        case let .svg(cleanableBytes):
            let saved = Double(cleanableBytes)
            let mid = max(32.0, total - saved)
            return (max(32, mid * 0.96), min(total, mid * 1.03), saved < total * 0.03)
        }
    }
}
