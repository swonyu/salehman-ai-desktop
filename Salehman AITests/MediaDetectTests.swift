import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Transcriber.canHandle — extension allowlist

struct TranscriberCanHandleTests {

    @Test func audioExtensionsReturnTrue() {
        let audio = ["m4a", "mp3", "wav", "aiff", "aif", "caf", "aac", "flac"]
        for ext in audio {
            #expect(Transcriber.canHandle(ext), "\(ext) must be handled")
        }
    }

    @Test func videoExtensionsReturnTrue() {
        let video = ["mp4", "mov", "m4v", "avi", "mkv"]
        for ext in video {
            #expect(Transcriber.canHandle(ext), "\(ext) must be handled")
        }
    }

    @Test func unknownExtensionsReturnFalse() {
        let unknown = ["pdf", "txt", "jpg", "png", "swift", "zip", ""]
        for ext in unknown {
            #expect(!Transcriber.canHandle(ext), "'\(ext)' must NOT be handled")
        }
    }

    @Test func audioAndVideoSetsAreMutuallyExclusive() {

        let overlap = Transcriber.audioExts.intersection(Transcriber.videoExts)
        #expect(overlap.isEmpty,
                "audioExts and videoExts must not overlap, found: \(overlap)")
    }
}

// MARK: - MediaTranscribe.detect — source classification

struct MediaDetectTests {

    // MARK: YouTube detection

    private func isYouTube(_ raw: String) -> Bool {
        if case .youtube? = MediaTranscribe.detect(raw) { return true }
        return false
    }

    private func isRemoteMedia(_ raw: String) -> Bool {
        if case .remoteMedia? = MediaTranscribe.detect(raw) { return true }
        return false
    }

    @Test func detectsYouTubeWatchURL() {
        #expect(isYouTube("https://www.youtube.com/watch?v=dQw4w9WgXcQ"),
                "youtube.com/watch must be detected as .youtube")
    }

    @Test func detectsYouTuBeShortURL() {
        #expect(isYouTube("https://youtu.be/dQw4w9WgXcQ"),
                "youtu.be/ must be detected as .youtube")
    }

    @Test func detectsYouTubeShortsURL() {
        #expect(isYouTube("https://www.youtube.com/shorts/abc123"),
                "youtube.com/shorts must be detected as .youtube")
    }

    @Test func detectsMobileYouTubeURL() {
        #expect(isYouTube("https://m.youtube.com/watch?v=abc123"),
                "m.youtube.com/watch must be detected as .youtube")
    }

    // MARK: Remote media URL detection

    @Test func detectsDirectMP3URL() {
        #expect(isRemoteMedia("https://cdn.example.com/episode.mp3"),
                "direct .mp3 URL must be detected as .remoteMedia")
    }

    @Test func detectsDirectMP4URL() {
        #expect(isRemoteMedia("https://cdn.example.com/clip.mp4"),
                "direct .mp4 URL must be detected as .remoteMedia")
    }

    @Test func nonMediaURLReturnsNil() {

        #expect(MediaTranscribe.detect("https://example.com") == nil,
                "URL without media extension must return nil")
        #expect(MediaTranscribe.detect("https://example.com/page.html") == nil,
                ".html URL must return nil")
    }

    // MARK: Plain text / edge cases → nil

    @Test func plainTextWithSpacesReturnsNil() {

        #expect(MediaTranscribe.detect("Please transcribe this audio file") == nil)
        #expect(MediaTranscribe.detect("  ") == nil)
    }

    @Test func emptyStringReturnsNil() {
        #expect(MediaTranscribe.detect("") == nil)
    }

    @Test func veryLongStringReturnsNil() {

        let long = String(repeating: "a", count: 2049)
        #expect(MediaTranscribe.detect(long) == nil,
                "strings > 2048 chars must return nil immediately")
    }

    @Test func borderLengthStringsAreHandledCorrectly() {

        let at2048 = String(repeating: "a", count: 2048)

        #expect(MediaTranscribe.detect(at2048) == nil,
                "string of exactly 2048 chars must be rejected (strict less-than)")

        let below2048 = String(repeating: "a", count: 2047)
        #expect(MediaTranscribe.detect(below2048) == nil,
                "2047-char non-URL must still return nil (fails URL parsing)")
    }
}
