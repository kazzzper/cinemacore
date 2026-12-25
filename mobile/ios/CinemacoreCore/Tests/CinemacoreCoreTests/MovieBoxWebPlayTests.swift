import Foundation
import Testing
@testable import CinemacoreCore

private final class RawHTTPRecorder: @unchecked Sendable {
    struct Call: Sendable {
        let url: String
        let headers: [(String, Data)]
    }

    private let lock = NSLock()
    private var calls: [Call] = []
    private let responder: @Sendable (String, [(String, Data)]) -> (Int, Data)

    init(responder: @escaping @Sendable (String, [(String, Data)]) -> (Int, Data)) {
        self.responder = responder
    }

    var getter: RawHTTPGetter {
        { [self] url, headers, _ in
            record(url: url, headers: headers)
            let (status, body) = responder(url, headers)
            return (status, body)
        }
    }

    private func record(url: String, headers: [(String, Data)]) {
        lock.lock()
        calls.append(Call(url: url, headers: headers))
        lock.unlock()
    }

    var recordedCalls: [Call] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }
}

@Suite("MovieBox H5 web play")
struct MovieBoxWebPlayTests {

    @Test("x-fetc-url and x-fetch-thief keep the raw 0xA0 byte instead of UTF-8 C2 A0")
    func rawFetcHeaderBytes() throws {
        let headers: [RawHTTPHeader] = [
            .text("User-Agent", "test-agent"),
            .text("Referer", "https://123moviesfree.club/detail/dune-slug"),
            RawHTTPHeader(name: "x-fetc-url", value: MovieBoxSession.fetcURLValue),
            RawHTTPHeader(name: "x-fetch-thief", value: MovieBoxSession.fetchThiefValue),
        ]
        let (target, request) = try RawHTTPRequestBuilder.build(
            url: "https://123moviesfree.club/wefeed-h5api-bff/subject/play?subjectId=1&se=0&ep=0&detailPath=dune-slug&streamSignType=1&supportCodecs%5Bhevc%5D=1&supportCodecs%5Bh264%5D=1",
            headers: headers
        )
        #expect(target.scheme == "https")
        #expect(target.host == "123moviesfree.club")
        #expect(target.port == 443)
        #expect(target.hostHeader == "123moviesfree.club")

        let bytes = Array(request)
        let prefix = Array("GET /wefeed-h5api-bff/subject/play?subjectId=1&se=0&ep=0&detailPath=dune-slug&streamSignType=1&supportCodecs%5Bhevc%5D=1&supportCodecs%5Bh264%5D=1 HTTP/1.1\r\nHost: 123moviesfree.club\r\n".utf8)
        #expect(Array(bytes.prefix(prefix.count)) == prefix)

        let marker = Array("x-fetc-url: h5sec".utf8)
        let index = try #require(firstIndex(of: marker, in: bytes))
        #expect(bytes[index + marker.count] == 0xA0)
        #expect(bytes[index + marker.count + 1] == 0x0D)
        #expect(bytes[index + marker.count + 2] == 0x0A)
        #expect(MovieBoxSession.fetcURLValue == Array("h5sec".utf8) + [0xA0])

        let thiefMarker = Array("x-fetch-thief: everyday".utf8)
        let thiefIndex = try #require(firstIndex(of: thiefMarker, in: bytes))
        #expect(bytes[thiefIndex + thiefMarker.count] == 0xA0)
        #expect(bytes[thiefIndex + thiefMarker.count + 1] == 0x0D)
        #expect(bytes[thiefIndex + thiefMarker.count + 2] == 0x0A)
        #expect(MovieBoxSession.fetchThiefValue == Array("everyday".utf8) + [0xA0])
    }

    @Test("response parser handles content-length, chunked, and partial bodies")
    func responseParser() throws {
        let contentLengthHead = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n\r\n"
        let contentLengthBody = #"{"ok":true}"#
        #expect(try RawHTTPResponseParser.parse(Data(contentLengthHead.utf8), eof: false) == nil)
        let partial = Data((contentLengthHead + contentLengthBody.prefix(4)).utf8)
        #expect(try RawHTTPResponseParser.parse(partial, eof: false) == nil)
        let parsed = try #require(
            try RawHTTPResponseParser.parse(Data((contentLengthHead + contentLengthBody).utf8), eof: false)
        )
        #expect(parsed.status == 200)
        #expect(parsed.header("Content-Type") == "application/json")
        #expect(parsed.body == Data(contentLengthBody.utf8))

        let chunkedHead = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
        let chunkedBody = "4\r\n{\"a\"\r\n3\r\n:1}\r\n0\r\n\r\n"
        #expect(try RawHTTPResponseParser.parse(Data((chunkedHead + "4\r\n{\"a\"").utf8), eof: false) == nil)
        let chunked = try #require(
            try RawHTTPResponseParser.parse(Data((chunkedHead + chunkedBody).utf8), eof: false)
        )
        #expect(chunked.body == Data(#"{"a":1}"#.utf8))
    }

    @Test("web detail lookup and play use the raw header and detail-page referer")
    func detailAndPlay() async throws {
        let recorder = RawHTTPRecorder { url, _ in
            if url.contains("/wefeed-h5api-bff/detail?") {
                return (200, Data(#"{"code":0,"data":{"subject":{"detailPath":"dune-slug"}}}"#.utf8))
            }
            if url.contains("/wefeed-h5api-bff/subject/play?") {
                return (
                    200,
                    Data(
                        #"{"code":0,"data":{"streams":[{"url":"https://cdn.test/movie-1080.mp4","resolutions":"1920x1080","duration":7200},{"url":"https://cdn.test/short.mp4","resolutions":"1280x720","duration":23},{"url":"https://cdn.test/notice.mp4","resolutions":"640","duration":7200}]}}"#.utf8
                    )
                )
            }
            return (404, Data())
        }
        let session = MovieBoxSession(
            hosts: ["http://gateway.test"],
            cacheTTL: 0,
            rawHTTP: recorder.getter
        )

        let detail = await session.webDetailPath(subjectID: "9048868765454191080")
        #expect(detail == "dune-slug")

        let streams = try #require(
            await session.webPlayStreams(
                subjectID: "9048868765454191080",
                season: nil,
                episode: nil,
                detailPath: detail ?? ""
            )
        )
        #expect(streams.count == 1)
        #expect(streams[0].url == "https://cdn.test/movie-1080.mp4")
        #expect(streams[0].quality == "1080p")
        #expect(streams[0].referer == "https://123moviesfree.club/")
        #expect(MovieBoxSession.webHeight("1920x1080") == 1080)
        #expect(MovieBoxSession.webHeight("1080") == 1080)

        let calls = recorder.recordedCalls
        #expect(calls.count == 2)
        let detailCall = calls[0]
        #expect(detailCall.url.hasPrefix("https://123moviesfree.club/wefeed-h5api-bff/detail?subjectId=9048868765454191080"))
        #expect(header("x-fetc-url", in: detailCall) == Data(Array("h5sec".utf8) + [0xA0]))
        #expect(header("x-fetch-thief", in: detailCall) == Data(Array("everyday".utf8) + [0xA0]))
        #expect(header("referer", in: detailCall) == Data("https://123moviesfree.club/".utf8))

        let playCall = calls[1]
        #expect(playCall.url.hasPrefix("https://123moviesfree.club/wefeed-h5api-bff/subject/play?subjectId=9048868765454191080&se=0&ep=0&detailPath=dune-slug"))
        #expect(header("x-fetc-url", in: playCall) == Data(Array("h5sec".utf8) + [0xA0]))
        #expect(header("x-fetch-thief", in: playCall) == Data(Array("everyday".utf8) + [0xA0]))
        #expect(header("referer", in: playCall) == Data("https://123moviesfree.club/detail/dune-slug".utf8))
    }

    private func header(_ name: String, in call: RawHTTPRecorder.Call) -> Data? {
        call.headers.first { $0.0.lowercased() == name }?.1
    }

    private func firstIndex(of needle: [UInt8], in haystack: [UInt8]) -> Int? {
        guard !needle.isEmpty, haystack.count >= needle.count else { return nil }
        for index in 0...(haystack.count - needle.count)
        where Array(haystack[index..<(index + needle.count)]) == needle {
            return index
        }
        return nil
    }
}
