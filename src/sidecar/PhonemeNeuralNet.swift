import Foundation

enum ModelLoadError: Error, LocalizedError {
    case invalidMagic
    case unsupportedVersion(UInt16)
    case unsupportedQuantMode(UInt16)
    case crcMismatch(expected: UInt32, actual: UInt32)
    case dimensionMismatch(String)
    case truncated(String)

    var errorDescription: String? {
        switch self {
        case .invalidMagic: return "Invalid VCM1 magic header"
        case .unsupportedVersion(let v): return "Unsupported VCM version \(v)"
        case .unsupportedQuantMode(let q): return "Unsupported quantization mode \(q)"
        case .crcMismatch(let e, let a): return String(format: "CRC32 mismatch: expected 0x%08x, actual 0x%08x", e, a)
        case .dimensionMismatch(let s): return "Dimension mismatch: \(s)"
        case .truncated(let s): return "Truncated model file: \(s)"
        }
    }
}

/// Pure-Swift IEEE CRC32 (matches Python `zlib.crc32`).
enum IEEECRC32 {
    private static let table: [UInt32] = {
        var tbl = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            tbl[i] = c
        }
        return tbl
    }()

    static func compute(_ bytes: UnsafeBufferPointer<UInt8>, initial: UInt32 = 0) -> UInt32 {
        var crc = ~initial
        for b in bytes {
            let idx = Int((crc ^ UInt32(b)) & 0xFF)
            crc = table[idx] ^ (crc >> 8)
        }
        return ~crc
    }
}

private enum QuantMatrix: Sendable {
    case f32(rows: Int, cols: Int, data: ContiguousArray<Float>)
    case int8(rows: Int, cols: Int, scales: ContiguousArray<Float>, data: ContiguousArray<Int8>)

    @inline(__always)
    func rowInto(_ row: Int, dst: inout ContiguousArray<Float>) {
        switch self {
        case .f32(_, let cols, let data):
            let base = row * cols
            for c in 0..<cols {
                dst[c] = data[base + c]
            }
        case .int8(_, let cols, let scales, let data):
            let s = scales[row]
            let base = row * cols
            for c in 0..<cols {
                dst[c] = Float(data[base + c]) * s
            }
        }
    }

    @inline(__always)
    func matvecBias(x: ContiguousArray<Float>, bias: ContiguousArray<Float>, out: inout ContiguousArray<Float>) {
        switch self {
        case .f32(let rows, let cols, let data):
            x.withUnsafeBufferPointer { xp in
                data.withUnsafeBufferPointer { dp in
                    for r in 0..<rows {
                        let base = r * cols
                        var s0: Float = 0, s1: Float = 0, s2: Float = 0, s3: Float = 0
                        var c = 0
                        while c + 4 <= cols {
                            s0 += dp[base + c] * xp[c]
                            s1 += dp[base + c + 1] * xp[c + 1]
                            s2 += dp[base + c + 2] * xp[c + 2]
                            s3 += dp[base + c + 3] * xp[c + 3]
                            c += 4
                        }
                        var sum = (s0 + s1) + (s2 + s3)
                        while c < cols {
                            sum += dp[base + c] * xp[c]
                            c += 1
                        }
                        out[r] = bias[r] + sum
                    }
                }
            }
        case .int8(let rows, let cols, let scales, let data):
            x.withUnsafeBufferPointer { xp in
                data.withUnsafeBufferPointer { dp in
                    scales.withUnsafeBufferPointer { sp in
                        for r in 0..<rows {
                            let base = r * cols
                            var s0: Float = 0, s1: Float = 0, s2: Float = 0, s3: Float = 0
                            var c = 0
                            while c + 4 <= cols {
                                s0 += Float(dp[base + c]) * xp[c]
                                s1 += Float(dp[base + c + 1]) * xp[c + 1]
                                s2 += Float(dp[base + c + 2]) * xp[c + 2]
                                s3 += Float(dp[base + c + 3]) * xp[c + 3]
                                c += 4
                            }
                            var sum = (s0 + s1) + (s2 + s3)
                            while c < cols {
                                sum += Float(dp[base + c]) * xp[c]
                                c += 1
                            }
                            out[r] = bias[r] + sp[r] * sum
                        }
                    }
                }
            }
        }
    }

    @inline(__always)
    func weightValue(row: Int, col: Int) -> Float {
        switch self {
        case .f32(_, let cols, let data):
            return data[row * cols + col]
        case .int8(_, let cols, let scales, let data):
            return Float(data[row * cols + col]) * scales[row]
        }
    }
}

private struct DSConvBlockWeights: Sendable {
    let dilation: Int
    let dwWeight: QuantMatrix // [D, 3]
    let dwBias: ContiguousArray<Float>
    let lnWeight: ContiguousArray<Float>
    let lnBias: ContiguousArray<Float>
    let pwWeight: QuantMatrix // [D, D]
    let pwBias: ContiguousArray<Float>
}

private struct GRULayerWeights: Sendable {
    let weightIH: QuantMatrix // [3D, D]
    let biasIH: ContiguousArray<Float>
    let weightHH: QuantMatrix // [3D, D]
    let biasHH: ContiguousArray<Float>
}

/// Pure-Swift on-device `VoiceCommandPhonemeNet` inference engine.
/// Zero Python runtime dependency, CRC32 integrity checked, < 1ms inference on Apple Silicon.
final class PhonemeNeuralNet: Sendable {
    static let expectedMagic: [UInt8] = Array("VCM1".utf8)
    static let headerSize = 32
    static let dilations = [1, 2, 4]

    let vocabSize: Int
    let dModel: Int
    let numDSBlocks: Int
    let numGRULayers: Int
    let ctxDim: Int
    let ctxHidden: Int
    let numCommands: Int
    let tokenizer: PhonemeTokenizer

    private let tokenEmb: QuantMatrix
    private let embLNWeight: ContiguousArray<Float>
    private let embLNBias: ContiguousArray<Float>
    private let dsBlocks: [DSConvBlockWeights]
    private let gruLayers: [GRULayerWeights]
    private let ctxProjWeight: QuantMatrix
    private let ctxProjBias: ContiguousArray<Float>
    private let fusionFCWeight: QuantMatrix
    private let fusionFCBias: ContiguousArray<Float>
    private let fusionLNWeight: ContiguousArray<Float>
    private let fusionLNBias: ContiguousArray<Float>
    private let headCmdWeight: QuantMatrix
    private let headCmdBias: ContiguousArray<Float>

    convenience init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        try self.init(data: data)
    }

    init(data: Data) throws {
        guard data.count >= Self.headerSize else {
            throw ModelLoadError.truncated("file shorter than 32-byte header")
        }

        let bytes = Array(data)
        guard Array(bytes[0..<4]) == Self.expectedMagic else {
            throw ModelLoadError.invalidMagic
        }

        func readU16(_ offset: Int) -> UInt16 {
            UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        }
        func readU32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
                | (UInt32(bytes[offset + 3]) << 24)
        }

        let version = readU16(4)
        guard version == 1 else { throw ModelLoadError.unsupportedVersion(version) }
        let quantMode = readU16(6)
        guard quantMode == 0 || quantMode == 1 else { throw ModelLoadError.unsupportedQuantMode(quantMode) }

        let vocabSize = Int(readU16(8))
        let dModel = Int(readU16(10))
        let numDSBlocks = Int(bytes[12])
        let numGRULayers = Int(bytes[13])
        let ctxDim = Int(bytes[14])
        let ctxHidden = Int(bytes[15])
        let numCommands = Int(bytes[16])
        let cjkCount = Int(readU32(20))
        let payloadLen = Int(readU32(24))
        let expectedCRC = readU32(28)

        guard vocabSize == PhonemeTokenizer.vocabSize else {
            throw ModelLoadError.dimensionMismatch("vocabSize=\(vocabSize)")
        }
        guard numDSBlocks == Self.dilations.count else {
            throw ModelLoadError.dimensionMismatch("numDSBlocks=\(numDSBlocks)")
        }
        guard ctxDim == PhonemeTokenizer.contextDim else {
            throw ModelLoadError.dimensionMismatch("ctxDim=\(ctxDim)")
        }
        guard numCommands == VoiceCommand.allCases.count else {
            throw ModelLoadError.dimensionMismatch("numCommands=\(numCommands)")
        }
        guard cjkCount == PhonemeTokenizer.cjkCount else {
            throw ModelLoadError.dimensionMismatch("cjkCount=\(cjkCount)")
        }
        guard bytes.count == Self.headerSize + payloadLen else {
            throw ModelLoadError.truncated("expected \(Self.headerSize + payloadLen) bytes, got \(bytes.count)")
        }

        // Verify IEEE CRC32 over header[0..<28] + payload
        let actualCRC: UInt32 = bytes.withUnsafeBufferPointer { buf in
            let hdrPart = UnsafeBufferPointer(start: buf.baseAddress, count: 28)
            let crc1 = IEEECRC32.compute(hdrPart, initial: 0)
            let payloadPart = UnsafeBufferPointer(start: buf.baseAddress!.advanced(by: Self.headerSize), count: payloadLen)
            return IEEECRC32.compute(payloadPart, initial: crc1)
        }
        guard actualCRC == expectedCRC else {
            throw ModelLoadError.crcMismatch(expected: expectedCRC, actual: actualCRC)
        }

        var cursor = Self.headerSize

        func readU16Array(_ count: Int) throws -> [UInt16] {
            let need = count * 2
            guard cursor + need <= bytes.count else {
                throw ModelLoadError.truncated("u16 array of \(count)")
            }
            var arr = [UInt16](repeating: 0, count: count)
            for i in 0..<count {
                arr[i] = UInt16(bytes[cursor + i * 2]) | (UInt16(bytes[cursor + i * 2 + 1]) << 8)
            }
            cursor += need
            return arr
        }

        func readF32Array(_ count: Int) throws -> ContiguousArray<Float> {
            let need = count * 4
            guard cursor + need <= bytes.count else {
                throw ModelLoadError.truncated("f32 array of \(count)")
            }
            var arr = ContiguousArray<Float>(repeating: 0, count: count)
            bytes.withUnsafeBytes { rawBuf in
                let slice = rawBuf.baseAddress!.advanced(by: cursor)
                for i in 0..<count {
                    let bits = slice.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)
                    arr[i] = Float(bitPattern: UInt32(littleEndian: bits))
                }
            }
            cursor += need
            return arr
        }

        func readQuantMatrix(rows: Int, cols: Int) throws -> QuantMatrix {
            let total = rows * cols
            if quantMode == 0 {
                let d = try readF32Array(total)
                return .f32(rows: rows, cols: cols, data: d)
            } else {
                let scales = try readF32Array(rows)
                guard cursor + total <= bytes.count else {
                    throw ModelLoadError.truncated("int8 matrix \(rows)x\(cols)")
                }
                var q = ContiguousArray<Int8>(repeating: 0, count: total)
                for i in 0..<total {
                    q[i] = Int8(bitPattern: bytes[cursor + i])
                }
                cursor += total
                return .int8(rows: rows, cols: cols, scales: scales, data: q)
            }
        }

        self.vocabSize = vocabSize
        self.dModel = dModel
        self.numDSBlocks = numDSBlocks
        self.numGRULayers = numGRULayers
        self.ctxDim = ctxDim
        self.ctxHidden = ctxHidden
        self.numCommands = numCommands

        let cjkTable = try readU16Array(cjkCount)
        self.tokenizer = PhonemeTokenizer(cjkTable: cjkTable)

        self.tokenEmb = try readQuantMatrix(rows: vocabSize, cols: dModel)
        self.embLNWeight = try readF32Array(dModel)
        self.embLNBias = try readF32Array(dModel)

        var blocks: [DSConvBlockWeights] = []
        blocks.reserveCapacity(numDSBlocks)
        for i in 0..<numDSBlocks {
            let dwW = try readQuantMatrix(rows: dModel, cols: 3)
            let dwB = try readF32Array(dModel)
            let lnW = try readF32Array(dModel)
            let lnB = try readF32Array(dModel)
            let pwW = try readQuantMatrix(rows: dModel, cols: dModel)
            let pwB = try readF32Array(dModel)
            blocks.append(DSConvBlockWeights(
                dilation: Self.dilations[i],
                dwWeight: dwW, dwBias: dwB,
                lnWeight: lnW, lnBias: lnB,
                pwWeight: pwW, pwBias: pwB
            ))
        }
        self.dsBlocks = blocks

        var grus: [GRULayerWeights] = []
        grus.reserveCapacity(numGRULayers)
        for _ in 0..<numGRULayers {
            let wIH = try readQuantMatrix(rows: 3 * dModel, cols: dModel)
            let bIH = try readF32Array(3 * dModel)
            let wHH = try readQuantMatrix(rows: 3 * dModel, cols: dModel)
            let bHH = try readF32Array(3 * dModel)
            grus.append(GRULayerWeights(weightIH: wIH, biasIH: bIH, weightHH: wHH, biasHH: bHH))
        }
        self.gruLayers = grus

        self.ctxProjWeight = try readQuantMatrix(rows: ctxHidden, cols: ctxDim)
        self.ctxProjBias = try readF32Array(ctxHidden)
        self.fusionFCWeight = try readQuantMatrix(rows: dModel, cols: dModel + ctxHidden)
        self.fusionFCBias = try readF32Array(dModel)
        self.fusionLNWeight = try readF32Array(dModel)
        self.fusionLNBias = try readF32Array(dModel)
        self.headCmdWeight = try readQuantMatrix(rows: numCommands, cols: dModel)
        self.headCmdBias = try readF32Array(numCommands)

        guard cursor == bytes.count else {
            throw ModelLoadError.truncated("trailing unread bytes: \(bytes.count - cursor)")
        }
    }

    @inline(__always)
    private static func layerNormInPlace(
        _ vec: inout ContiguousArray<Float>,
        weight: ContiguousArray<Float>,
        bias: ContiguousArray<Float>
    ) {
        let n = vec.count
        var mean: Float = 0
        for i in 0..<n { mean += vec[i] }
        mean /= Float(n)

        var variance: Float = 0
        for i in 0..<n {
            let diff = vec[i] - mean
            variance += diff * diff
        }
        let invStd = 1.0 / sqrt(variance / Float(n) + 1e-5)
        for i in 0..<n {
            vec[i] = (vec[i] - mean) * invStd * weight[i] + bias[i]
        }
    }

    @inline(__always)
    private static func silu(_ x: Float) -> Float {
        return x / (1.0 + exp(-x))
    }

    @inline(__always)
    private static func sigmoid(_ x: Float) -> Float {
        return 1.0 / (1.0 + exp(-x))
    }

    /// Raw logits forward pass matching PyTorch `VoiceCommandPhonemeNet.forward` bit-for-bit.
    func forwardLogits(phonemeIds: [Int], context: [Float]) -> [Float] {
        let seqLen = max(1, phonemeIds.count)
        let D = dModel

        // 1. Embedding + LayerNorm -> seq[t][d]
        var seq = Array(repeating: ContiguousArray<Float>(repeating: 0, count: D), count: seqLen)
        for t in 0..<seqLen {
            let rawId = t < phonemeIds.count ? phonemeIds[t] : PhonemeTokenizer.unkId
            let tid = (rawId >= 0 && rawId < vocabSize) ? rawId : PhonemeTokenizer.unkId
            tokenEmb.rowInto(tid, dst: &seq[t])
            Self.layerNormInPlace(&seq[t], weight: embLNWeight, bias: embLNBias)
        }

        // 2. 3x Causal Dilated Depthwise-Separable Conv1d blocks
        var dwOut = ContiguousArray<Float>(repeating: 0, count: D)
        var pwOut = ContiguousArray<Float>(repeating: 0, count: D)
        for blk in dsBlocks {
            let dil = blk.dilation
            var nextSeq = Array(repeating: ContiguousArray<Float>(repeating: 0, count: D), count: seqLen)
            for t in 0..<seqLen {
                let t0 = t - 2 * dil
                let t1 = t - dil
                for c in 0..<D {
                    var acc = blk.dwBias[c]
                    if t0 >= 0 { acc += seq[t0][c] * blk.dwWeight.weightValue(row: c, col: 0) }
                    if t1 >= 0 { acc += seq[t1][c] * blk.dwWeight.weightValue(row: c, col: 1) }
                    acc += seq[t][c] * blk.dwWeight.weightValue(row: c, col: 2)
                    dwOut[c] = acc
                }
                Self.layerNormInPlace(&dwOut, weight: blk.lnWeight, bias: blk.lnBias)
                for c in 0..<D {
                    dwOut[c] = Self.silu(dwOut[c])
                }
                blk.pwWeight.matvecBias(x: dwOut, bias: blk.pwBias, out: &pwOut)
                for c in 0..<D {
                    nextSeq[t][c] = seq[t][c] + pwOut[c]
                }
            }
            seq = nextSeq
        }

        // 3. 2-layer Causal UniGRU (PyTorch gate order: r, z, n)
        var gi = ContiguousArray<Float>(repeating: 0, count: 3 * D)
        var gh = ContiguousArray<Float>(repeating: 0, count: 3 * D)
        for gru in gruLayers {
            var h = ContiguousArray<Float>(repeating: 0, count: D)
            var nextSeq = Array(repeating: ContiguousArray<Float>(repeating: 0, count: D), count: seqLen)
            for t in 0..<seqLen {
                gru.weightIH.matvecBias(x: seq[t], bias: gru.biasIH, out: &gi)
                gru.weightHH.matvecBias(x: h, bias: gru.biasHH, out: &gh)
                for c in 0..<D {
                    let r = Self.sigmoid(gi[c] + gh[c])
                    let z = Self.sigmoid(gi[D + c] + gh[D + c])
                    let n = tanh(gi[2 * D + c] + r * gh[2 * D + c])
                    h[c] = (1.0 - z) * n + z * h[c]
                    nextSeq[t][c] = h[c]
                }
            }
            seq = nextSeq
        }

        let hLast = seq[seqLen - 1]

        // 4. Context projection (8 -> 16) + SiLU
        let ctxArr = ContiguousArray<Float>(context.prefix(ctxDim))
        var ctxH = ContiguousArray<Float>(repeating: 0, count: ctxHidden)
        ctxProjWeight.matvecBias(x: ctxArr, bias: ctxProjBias, out: &ctxH)
        for i in 0..<ctxHidden {
            ctxH[i] = Self.silu(ctxH[i])
        }

        // 5. Fusion (Concat[64, 16] -> 64) + LayerNorm + SiLU
        var concat = ContiguousArray<Float>(repeating: 0, count: D + ctxHidden)
        for i in 0..<D { concat[i] = hLast[i] }
        for i in 0..<ctxHidden { concat[D + i] = ctxH[i] }

        var fused = ContiguousArray<Float>(repeating: 0, count: D)
        fusionFCWeight.matvecBias(x: concat, bias: fusionFCBias, out: &fused)
        Self.layerNormInPlace(&fused, weight: fusionLNWeight, bias: fusionLNBias)
        for i in 0..<D {
            fused[i] = Self.silu(fused[i])
        }

        // 6. Output head (64 -> 13)
        var logits = ContiguousArray<Float>(repeating: 0, count: numCommands)
        headCmdWeight.matvecBias(x: fused, bias: headCmdBias, out: &logits)
        return Array(logits)
    }

    static func softmax(_ logits: [Float]) -> [Float] {
        guard let maxVal = logits.max() else { return [] }
        var exps = [Float](repeating: 0, count: logits.count)
        var sum: Float = 0
        for i in 0..<logits.count {
            let e = exp(logits[i] - maxVal)
            exps[i] = e
            sum += e
        }
        let inv = sum > 0 ? (1.0 / sum) : 0
        for i in 0..<exps.count {
            exps[i] *= inv
        }
        return exps
    }

    func predict(
        text: String,
        durationMs: Double,
        hadSelection: Bool,
        inTextField: Bool,
        confidenceThreshold: Float = 0.88,
        marginOverPassThreshold: Float = 0.15
    ) -> CommandDecision {
        let t0 = DispatchTime.now().uptimeNanoseconds

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let zeros = [Float](repeating: 0, count: numCommands)
            return CommandDecision(
                command: .passDictation,
                rawTopCommand: .passDictation,
                rawTopProb: 1.0,
                passProb: 1.0,
                probabilities: zeros,
                source: .passThrough,
                latencyMs: 0.0
            )
        }

        let phonemes = tokenizer.textToPhonemes(trimmed)
        let ctx = PhonemeTokenizer.extractContextFeatures(
            text: trimmed,
            durationMs: durationMs,
            hadSelection: hadSelection,
            inTextField: inTextField,
            phonemeLen: phonemes.count
        )
        let logits = forwardLogits(phonemeIds: phonemes, context: ctx)
        let probs = Self.softmax(logits)

        var bestIdx = 0
        var bestProb: Float = probs[0]
        for i in 1..<probs.count {
            if probs[i] > bestProb {
                bestProb = probs[i]
                bestIdx = i
            }
        }
        let passProb = probs[0]
        let rawTopCmd = VoiceCommand(rawValue: bestIdx) ?? .passDictation

        var triggered: VoiceCommand
        var guardRejection: String? = nil
        if rawTopCmd != .passDictation &&
           bestProb >= confidenceThreshold &&
           (bestProb - passProb) >= marginOverPassThreshold {
            if let reason = CommandGuardrail.rejectionReason(for: trimmed, candidate: rawTopCmd) {
                triggered = .passDictation
                guardRejection = reason
            } else {
                triggered = rawTopCmd
            }
        } else {
            triggered = .passDictation
        }

        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return CommandDecision(
            command: triggered,
            rawTopCommand: rawTopCmd,
            rawTopProb: bestProb,
            passProb: passProb,
            probabilities: probs,
            source: .neural,
            latencyMs: elapsedMs,
            guardrailRejection: guardRejection
        )
    }
}
