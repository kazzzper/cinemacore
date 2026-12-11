import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CinemacoreCore

/// ``HEVCPatchStream`` slices a patched index out of the origin on demand, so
/// the whole file never has to fit in memory. These tests serve a synthetic
/// MP4 through a stub protocol and compare every span against a locally
/// patched copy.
@Suite("HEVC patch stream", .serialized)
struct HEVCPatchStreamTests {

    final class Stub: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var body = Data()
        nonisolated(unsafe) static var ignoreRanges = false
        nonisolated(unsafe) static var requestedRanges: [String] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            let range = request.value(forHTTPHeaderField: "Range")
            Self.requestedRanges.append(range ?? "none")
            let total = Self.body.count
            if Self.ignoreRanges || range == nil {
                respond(status: 200, headers: [:], body: Self.body)
                return
            }
            guard let parsed = Self.parse(range!), total > 0 else {
                respond(status: 416, headers: [:], body: Data())
                return
            }
            let start = max(0, min(parsed.lowerBound, total - 1))
            let end = max(start, min(parsed.upperBound, total - 1))
            respond(
                status: 206,
                headers: ["Content-Range": "bytes \(start)-\(end)/\(total)"],
                body: Self.body.subdata(in: start..<(end + 1))
            )
        }

        override func stopLoading() {}

        private func respond(status: Int, headers: [String: String], body: Data) {
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }

        static func parse(_ raw: String) -> ClosedRange<Int>? {
            guard raw.hasPrefix("bytes=") else { return nil }
            let spec = raw.dropFirst("bytes=".count)
            let parts = spec.split(separator: "-")
            guard parts.count == 2, let start = Int(parts[0]), let end = Int(parts[1]) else { return nil }
            return start...end
        }
    }

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return URLSession(configuration: config)
    }

    private func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
        var out = [UInt8]()
        let size = UInt32(8 + payload.count)
        out += [UInt8(size >> 24 & 0xFF), UInt8(size >> 16 & 0xFF), UInt8(size >> 8 & 0xFF), UInt8(size & 0xFF)]
        out += Array(type.utf8)
        out += payload
        return out
    }

    /// A whole MP4 whose video sample entry is `hev1` with in-description
    /// parameter sets, so the four-byte rename is the only valid repair.
    private func file() -> Data {
        var entry = [UInt8](repeating: 0, count: 78)
        var hvcc = [UInt8](repeating: 0, count: 22)
        hvcc += [4]
        for _ in 0..<4 { hvcc += [32] + [0, 1] + [0, 2] + [0x42, 0x01] }
        entry += box("hvcC", hvcc)
        let stsd = box("stsd", [0, 0, 0, 0] + [0, 0, 0, 1] + box("hev1", entry))
        let mdia = box("mdia", box("hdlr", [0, 0, 0, 0] + [0, 0, 0, 0] + Array("vide".utf8) + [0, 0, 0, 0])
            + box("minf", box("stbl", stsd)))
        var out = box("ftyp", Array("isom".utf8) + [0, 0, 0, 0])
        out += box("moov", box("trak", mdia))
        out += box("mdat", [UInt8](repeating: 0x5A, count: 8192))
        return Data(out)
    }

    private func url() -> URL { URL(string: "https://cdn.test/grownish.mp4")! }

    private func makeStream() throws -> (stream: HEVCPatchStream, expected: Data, moov: ByteRange) {
        let original = file()
        Stub.body = original
        Stub.ignoreRanges = false
        let moov = try #require(HEVCRewrite.moovRange(in: original, totalBytes: Int64(original.count)))
        let moovBytes = original.subdata(in: Int(moov.start)..<Int(moov.end + 1))
        let patched = try #require(HEVCSampleEntry.rewrite(moov: moovBytes))
        var expected = original
        expected.replaceSubrange(Int(moov.start)..<Int(moov.end + 1), with: patched)
        let stream = HEVCPatchStream(
            source: .init(url: url(), headers: [:], totalBytes: Int64(original.count)),
            moovRange: moov,
            patchedMoov: patched,
            session: session()
        )
        return (stream, expected, moov)
    }

    @Test("every span is the patched bytes, stitched across the index")
    func slicesMatchThePatchedFile() async throws {
        let (stream, expected, moov) = try makeStream()
        let total = Int64(expected.count)
        let spans: [(Int64, Int64)] = [
            (0, moov.start),                       // before only
            (moov.start, moov.length),              // exactly the index
            (moov.start - 10, moov.length + 10),    // straddles the start
            (moov.start + 10, moov.length),         // starts inside, runs past
            (moov.end - 2, 16),                     // straddles the end
            (0, total),                            // whole file
            (moov.end + 1, -1),                     // to the end
            (0, 3),                                // tiny
        ]
        for (offset, length) in spans {
            let got = try #require(await stream.data(offset: offset, length: length))
            let end = length > 0 ? min(offset + length, total) : total
            #expect(got == expected.subdata(in: Int(offset)..<Int(end)), "span \(offset)+\(length)")
        }
    }

    @Test("a server that ignores Range is sliced locally")
    func ignoresRanges() async throws {
        let (stream, expected, _) = try makeStream()
        Stub.ignoreRanges = true
        let got = try #require(await stream.data(offset: 20, length: 64))
        #expect(got == expected.subdata(in: 20..<84))
    }

    @Test("a short origin body is refused rather than served")
    func shortBodyRefused() async throws {
        let (stream, _, moov) = try makeStream()
        // Past the index, so the whole span comes from the origin.
        Stub.body = Stub.body.prefix(Int(moov.end) + 6)
        #expect(await stream.data(offset: moov.end + 1, length: 64) == nil)
    }

    @Test("an offset past the end has no bytes")
    func pastTheEnd() async throws {
        let (stream, expected, _) = try makeStream()
        #expect(await stream.data(offset: Int64(expected.count), length: 10) == nil)
    }
}
