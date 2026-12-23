import Foundation
import simd

/// The shape of a yard scan: triangles with photo textures, in meters with +Y up.
struct ScanMesh {
    struct Part {
        var positions: [SIMD3<Float>]
        var uvs: [SIMD2<Float>]      // empty when the part has no photo texture coordinates
        var indices: [UInt32]        // three per triangle
        var image: Data?             // JPEG or PNG
        var color: SIMD4<Float>
    }
    var parts: [Part]
    var min: SIMD3<Float>
    var max: SIMD3<Float>

    var triangleCount: Int { parts.reduce(0) { $0 + $1.indices.count / 3 } }
    var size: SIMD3<Float> { max - min }
}

enum ScanError: LocalizedError {
    case notAScan, compressed(String), empty, placeholder

    var errorDescription: String? {
        switch self {
        case .notAScan: "This file isn't a 3D scan Garden OS can read. Export the scan as GLB from the scanning app."
        case .compressed(let how): "This scan is compressed (\(how)), which Garden OS can't read. Export it again as a plain GLB."
        case .empty: "This scan has no surfaces in it."
        case .placeholder: "This scan file is only a placeholder. Run “git lfs pull” in the Garden OS folder to download the real file."
        }
    }
}

/// Reads binary glTF 2.0 (.glb), the format iPhone scanning apps export. Handles what those apps write:
/// triangle meshes with float positions, optional texture coordinates and embedded images.
enum GLBReader {
    static func read(_ url: URL) throws -> ScanMesh {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try read(data)
    }

    static func read(_ data: Data) throws -> ScanMesh {
        if data.count < 1024, String(data: data.prefix(40), encoding: .utf8)?.hasPrefix("version https://git-lfs") == true { throw ScanError.placeholder }
        guard data.count > 28, u32(data, 0) == 0x4654_6C67, u32(data, 4) == 2 else { throw ScanError.notAScan }
        let jsonLength = Int(u32(data, 12))
        guard u32(data, 16) == 0x4E4F_534A, 20 + jsonLength <= data.count,
              let root = try JSONSerialization.jsonObject(with: data.subdata(in: 20..<20 + jsonLength)) as? [String: Any]
        else { throw ScanError.notAScan }
        if let required = root["extensionsRequired"] as? [String], let c = required.first(where: { $0.contains("draco") || $0.contains("meshopt") }) {
            throw ScanError.compressed(c)
        }
        // Binary chunk, if any, follows the JSON chunk.
        var bin = Data()
        let binHeader = 20 + jsonLength
        if binHeader + 8 <= data.count, u32(data, binHeader + 4) == 0x004E_4942 {
            let n = Int(u32(data, binHeader))
            guard binHeader + 8 + n <= data.count else { throw ScanError.notAScan }
            bin = data.subdata(in: binHeader + 8..<binHeader + 8 + n)
        }
        return try Parser(root: root, bin: bin).mesh()
    }

    private static func u32(_ d: Data, _ at: Int) -> UInt32 {
        d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) }
    }

    private struct Parser {
        let root: [String: Any]
        let bin: Data
        var accessors: [[String: Any]] { root["accessors"] as? [[String: Any]] ?? [] }
        var views: [[String: Any]] { root["bufferViews"] as? [[String: Any]] ?? [] }

        func mesh() throws -> ScanMesh {
            let nodes = root["nodes"] as? [[String: Any]] ?? []
            let meshes = root["meshes"] as? [[String: Any]] ?? []
            let scenes = root["scenes"] as? [[String: Any]] ?? []
            let scene = scenes.indices.contains(root["scene"] as? Int ?? 0) ? scenes[root["scene"] as? Int ?? 0] : scenes.first
            var parts: [ScanMesh.Part] = []
            var visited = Set<Int>()

            func walk(_ i: Int, _ parent: simd_float4x4) throws {
                guard nodes.indices.contains(i), visited.insert(i).inserted else { return }
                let node = nodes[i]
                let world = parent * transform(node)
                if let m = node["mesh"] as? Int, meshes.indices.contains(m) {
                    for prim in meshes[m]["primitives"] as? [[String: Any]] ?? [] {
                        if let p = try part(prim, world) { parts.append(p) }
                    }
                }
                for child in node["children"] as? [Int] ?? [] { try walk(child, world) }
            }
            let roots = scene?["nodes"] as? [Int] ?? Array(nodes.indices)
            for r in roots { try walk(r, matrix_identity_float4x4) }

            var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
            for p in parts { for v in p.positions { lo = simd_min(lo, v); hi = simd_max(hi, v) } }
            guard !parts.isEmpty, lo.x.isFinite else { throw ScanError.empty }
            return ScanMesh(parts: parts, min: lo, max: hi)
        }

        private func transform(_ node: [String: Any]) -> simd_float4x4 {
            if let m = node["matrix"] as? [NSNumber], m.count == 16 {
                let f = m.map(\.floatValue)
                return simd_float4x4(columns: (SIMD4(f[0], f[1], f[2], f[3]), SIMD4(f[4], f[5], f[6], f[7]),
                                               SIMD4(f[8], f[9], f[10], f[11]), SIMD4(f[12], f[13], f[14], f[15])))
            }
            var out = matrix_identity_float4x4
            if let t = (node["translation"] as? [NSNumber])?.map(\.floatValue), t.count == 3 {
                out.columns.3 = SIMD4(t[0], t[1], t[2], 1)
            }
            if let r = (node["rotation"] as? [NSNumber])?.map(\.floatValue), r.count == 4 {
                out = out * simd_float4x4(simd_quatf(ix: r[0], iy: r[1], iz: r[2], r: r[3]))
            }
            if let s = (node["scale"] as? [NSNumber])?.map(\.floatValue), s.count == 3 {
                out = out * simd_float4x4(diagonal: SIMD4(s[0], s[1], s[2], 1))
            }
            return out
        }

        private func part(_ prim: [String: Any], _ world: simd_float4x4) throws -> ScanMesh.Part? {
            if let ext = prim["extensions"] as? [String: Any], let c = ext.keys.first(where: { $0.contains("draco") }) { throw ScanError.compressed(c) }
            guard (prim["mode"] as? Int ?? 4) == 4, let attrs = prim["attributes"] as? [String: Int], let posIndex = attrs["POSITION"] else { return nil }
            let raw = floats(posIndex, width: 3)
            guard !raw.isEmpty else { return nil }
            let count = raw.count / 3
            var positions = [SIMD3<Float>](repeating: .zero, count: count)
            for i in 0..<count {
                let p = world * SIMD4(raw[i * 3], raw[i * 3 + 1], raw[i * 3 + 2], 1)
                positions[i] = SIMD3(p.x, p.y, p.z)
            }
            var uvs: [SIMD2<Float>] = []
            if let t = attrs["TEXCOORD_0"] {
                let f = floats(t, width: 2)
                if f.count == count * 2 { uvs = (0..<count).map { SIMD2(f[$0 * 2], f[$0 * 2 + 1]) } }
            }
            var indices: [UInt32]
            if let i = prim["indices"] as? Int { indices = ints(i) } else { indices = (0..<UInt32(count)).map { $0 } }
            indices.removeLast(indices.count % 3)
            guard !indices.isEmpty, indices.allSatisfy({ $0 < count }) else { return nil }

            var color = SIMD4<Float>(0.8, 0.8, 0.8, 1), image: Data?
            let materials = root["materials"] as? [[String: Any]] ?? []
            if let m = prim["material"] as? Int, materials.indices.contains(m), let pbr = materials[m]["pbrMetallicRoughness"] as? [String: Any] {
                if let c = (pbr["baseColorFactor"] as? [NSNumber])?.map(\.floatValue), c.count == 4 { color = SIMD4(c[0], c[1], c[2], c[3]) }
                if let tex = (pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int { image = imageData(texture: tex) }
            }
            return .init(positions: positions, uvs: uvs, indices: indices, image: image, color: color)
        }

        private func imageData(texture: Int) -> Data? {
            let textures = root["textures"] as? [[String: Any]] ?? [], images = root["images"] as? [[String: Any]] ?? []
            guard textures.indices.contains(texture), let source = textures[texture]["source"] as? Int, images.indices.contains(source),
                  let view = images[source]["bufferView"] as? Int, let range = viewRange(view) else { return nil }
            return bin.subdata(in: range)
        }

        private func viewRange(_ i: Int) -> Range<Int>? {
            guard views.indices.contains(i) else { return nil }
            let start = views[i]["byteOffset"] as? Int ?? 0, length = views[i]["byteLength"] as? Int ?? 0
            guard start >= 0, length > 0, start + length <= bin.count else { return nil }
            return start..<start + length
        }

        /// Where an accessor's values sit in the binary chunk: (first byte, bytes between values, how many).
        private func layout(_ i: Int, valueBytes: Int) -> (start: Int, stride: Int, count: Int)? {
            guard accessors.indices.contains(i), let view = accessors[i]["bufferView"] as? Int, let range = viewRange(view) else { return nil }
            let count = accessors[i]["count"] as? Int ?? 0
            let start = range.lowerBound + (accessors[i]["byteOffset"] as? Int ?? 0)
            let stride = Swift.max(views[view]["byteStride"] as? Int ?? 0, valueBytes)
            guard count > 0, start + (count - 1) * stride + valueBytes <= range.upperBound else { return nil }
            return (start, stride, count)
        }

        private func floats(_ i: Int, width: Int) -> [Float] {
            guard accessors.indices.contains(i), accessors[i]["componentType"] as? Int == 5126,
                  let l = layout(i, valueBytes: width * 4) else { return [] }
            var out = [Float](repeating: 0, count: l.count * width)
            bin.withUnsafeBytes { raw in
                for n in 0..<l.count {
                    for k in 0..<width { out[n * width + k] = raw.loadUnaligned(fromByteOffset: l.start + n * l.stride + k * 4, as: Float.self) }
                }
            }
            return out
        }

        private func ints(_ i: Int) -> [UInt32] {
            guard accessors.indices.contains(i), let type = accessors[i]["componentType"] as? Int else { return [] }
            let bytes = [5121: 1, 5123: 2, 5125: 4][type] ?? 0
            guard bytes > 0, let l = layout(i, valueBytes: bytes) else { return [] }
            var out = [UInt32](repeating: 0, count: l.count)
            bin.withUnsafeBytes { raw in
                for n in 0..<l.count {
                    let at = l.start + n * l.stride
                    switch bytes {
                    case 1: out[n] = UInt32(raw.load(fromByteOffset: at, as: UInt8.self))
                    case 2: out[n] = UInt32(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self))
                    default: out[n] = raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)
                    }
                }
            }
            return out
        }
    }
}
