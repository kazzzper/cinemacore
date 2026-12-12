import Foundation
import Testing
@testable import CinemacoreCore

@Suite("Related titles")
struct RelatedTitlesTests {
    /// The live route mixes wrapped (`{"subject":{…}}`) and flat subjects, and
    /// one entry may have no id. The decoder must accept the first two shapes
    /// and drop the third, exactly as the Go `tabSubject` does.
    @Test("wrapped, flat and id-less entries decode as the Go decoder reads them")
    func mixedShapes() throws {
        let json = """
        {"code":0,"data":{"items":[
          {"subject":{"subjectId":"1","subjectType":2,"title":"Wrapped"}},
          {"subjectId":"2","subjectType":1,"title":"Flat"},
          {"title":"No id"}
        ]}}
        """
        let envelope = try JSONDecoder().decode(
            Envelope<RelatedPage>.self,
            from: Data(json.utf8)
        )
        // `cards` is the same guard the repository uses: an entry without an
        // id is dropped rather than rendered as a blank poster.
        let subjects = HomeSubject.cards(envelope.data?.items)

        #expect(subjects.map(\.id) == ["1", "2"])
        #expect(subjects.map(\.title) == ["Wrapped", "Flat"])
        #expect(subjects.map(\.isSeries) == [true, false])
    }

    @Test("an empty list is a valid answer, not a decoding failure")
    func emptyList() throws {
        let json = """
        {"code":0,"data":{"items":[]}}
        """
        let envelope = try JSONDecoder().decode(
            Envelope<RelatedPage>.self,
            from: Data(json.utf8)
        )
        #expect(envelope.data?.items?.isEmpty == true)
    }
}
