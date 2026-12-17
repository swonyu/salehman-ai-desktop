import Testing
import Foundation
@testable import Salehman_AI

// MARK: - MediaSearch.authenticityBiased — nationality-aware query relevance

struct MediaSearchQueryTests {
    @Test func appendsNativeTermForKnownNationality() {
        let out = MediaSearch.authenticityBiased("saudi cooking")
        #expect(out.contains("سعودية"))
        #expect(out.hasPrefix("saudi cooking"))
    }

    @Test func isIdempotentWhenAlreadyLocalized() {
        let once = MediaSearch.authenticityBiased("korean street food")
        let twice = MediaSearch.authenticityBiased(once)
        #expect(once == twice)
    }

    @Test func leavesNonNationalityQueriesUntouched() {
        #expect(MediaSearch.authenticityBiased("sunset over mountains")
                == "sunset over mountains")
    }

    @Test func matchingIsCaseInsensitive() {
        #expect(MediaSearch.authenticityBiased("SAUDI desert").contains("سعودية"))
    }
}

// MARK: - MediaItem — display + playability derivations

struct MediaItemTests {
    @Test func directVideoFileDetection() {
        let mp4 = MediaItem(kind: .video, url: "https://cdn.example.com/clip.mp4")
        let page = MediaItem(kind: .video, url: "https://youtube.com/watch?v=abc")
        let image = MediaItem(kind: .image, url: "https://example.com/photo.mp4")
        #expect(mp4.isDirectVideoFile)
        #expect(!page.isDirectVideoFile)
        #expect(!image.isDirectVideoFile)
    }

    @Test func displayURLPrefersThumbnail() {
        let withThumb = MediaItem(kind: .image, url: "https://full/img.jpg",
                                  thumbnail: "https://proxy/thumb.jpg")
        let noThumb = MediaItem(kind: .image, url: "https://full/only.jpg")
        #expect(withThumb.displayURL == "https://proxy/thumb.jpg")
        #expect(noThumb.displayURL == "https://full/only.jpg")
    }

    @Test func codableRoundTripsThroughChatHistoryShape() throws {
        let item = MediaItem(kind: .video, url: "https://v/clip.mp4",
                             thumbnail: "https://v/poster.jpg", title: "Clip",
                             source: "example.com", width: 1280, height: 720, duration: "3:21")
        let data = try JSONEncoder().encode([item])
        let back = try JSONDecoder().decode([MediaItem].self, from: data)
        #expect(back == [item])
    }
}

// MARK: - MediaCapture — per-turn side-channel buffer

@MainActor
struct MediaCaptureTests {
    @Test func drainReturnsAndClears() {
        let cap = MediaCapture.shared
        cap.reset()
        cap.add([MediaItem(kind: .image, url: "a"), MediaItem(kind: .image, url: "b")])
        let drained = cap.drain()
        #expect(drained.count == 2)
        #expect(cap.drain().isEmpty)
    }

    @Test func resetDiscardsPriorTurn() {
        let cap = MediaCapture.shared
        cap.add([MediaItem(kind: .video, url: "stale")])
        cap.reset()
        #expect(cap.drain().isEmpty)
    }
}

// MARK: - Deterministic intent (the fix for weak-3B tool-calling)

struct MediaIntentTests {
    @Test func bareAdultRequestIsBothKinds() {
        let intent = MediaSearch.detectIntent("i want saudi porn")
        #expect(intent?.kind == .both)
        #expect(intent?.query == "saudi porn")
    }

    @Test func picturesRequestIsImagesOnly() {
        let intent = MediaSearch.detectIntent("show me pictures of cats")
        #expect(intent?.kind == .images)
        #expect(intent?.query == "cats")
    }

    @Test func videosRequestIsVideosOnly() {
        let intent = MediaSearch.detectIntent("find videos of springfield")
        #expect(intent?.kind == .videos)
        #expect(intent?.query == "springfield")
    }

    @Test func ordinaryRequestIsNotHijacked() {

        #expect(MediaSearch.detectIntent("fix the bug in ContentView") == nil)
        #expect(MediaSearch.detectIntent("what's the capital of France?") == nil)
    }

    @Test func stripsThePipelinePreamble() {

        let wrapped = "Prior conversation:\nUser: hi\n\nRequest: show me nude photos of x"
        let intent = MediaSearch.detectIntent(wrapped)
        #expect(intent != nil)
        #expect(intent?.query.contains("x") == true)
        #expect(intent?.query.contains("prior") == false)
    }

    @Test func cleanedQueryKeepsAdultAndNationality() {

        #expect(MediaSearch.cleanedQuery("show me egyptian porn") == "egyptian porn")
    }

    @Test func arabicAdultQueryIsDetected() {

        let intent = MediaSearch.detectIntent("سكس سعوديه بالسياره")
        #expect(intent != nil)
        #expect(intent?.kind == .both)
        #expect(intent?.query.contains("سعوديه") == true)
    }

    @Test func arabicMediaTypeWordSetsKind() {

        let intent = MediaSearch.detectIntent("صور سعودية")
        #expect(intent?.kind == .images)
        #expect(intent?.query == "سعودية")
    }
}
