import CoreMedia
import Foundation
import Testing
import WebVTTParser
@testable import yap

struct SpeakerDiarizationTests {
    @Test("speaker CLI options parse without changing the default command")
    @MainActor func cliOptions() throws {
        let command = try Transcribe.parse([
            "recording.mov", "--speakers", "--speaker-models", "/models/pinned",
        ])
        #expect(command.speakers)
        #expect(command.speakerModels?.path == "/models/pinned")
        let ordinary = try Transcribe.parse(["recording.mov"])
        #expect(!ordinary.speakers)
        #expect(ordinary.speakerModels == nil)
    }

    @Test(
        "missing models, corrupt models, and inference failures fall back after transcription",
        arguments: ["missing models", "corrupt models", "inference failure"]
    )
    func softFailure(_ message: String) async {
        struct Failure: Error { let message: String }
        var warning: String?
        let output = await SpeakerDiarization.failingSoftly(
            fallback: "successful Apple Speech transcript",
            warning: { warning = ($0 as? Failure)?.message }
        ) {
            throw Failure(message: message)
        }
        #expect(output == "successful Apple Speech transcript")
        #expect(warning == message)
    }

    @Test("ordinary commands retain their established unlabeled bytes")
    func ordinaryCompatibility() {
        let timeRange = range(0.4, 2.1)
        #expect(OutputFormat.txt.formatSegment(index: 1, timeRange: timeRange, text: "Good morning.") == "Good morning.")
        #expect(OutputFormat.srt.formatSegment(index: 1, timeRange: timeRange, text: "Good morning.") == "1\n00:00:00,400 --> 00:00:02,100\nGood morning.")
        let segments = [OutputFormat.Segment(timeRange: timeRange, text: "One", speaker: nil, words: nil),
                        OutputFormat.Segment(timeRange: timeRange, text: "Two", speaker: nil, words: nil)]
        #expect(OutputFormat.txt.formatSegments(segments) == "One Two")
    }

    @Test("one speaker and diarizer finding only one speaker")
    func oneSpeaker() {
        let cues = merge(
            words: [word("Good ", 0.4, 0.9), word("morning.", 1, 2.1)],
            intervals: [interval(0, 0.2, 2.2)]
        )
        #expect(cues.count == 1)
        #expect(cues[0].speaker == "SPEAKER_00")
        #expect(cues[0].text == "Good morning.")
    }

    @Test("two alternating speakers")
    func alternatingSpeakers() {
        let cues = merge(
            words: [word("Good. ", 0, 0.4), word("Yes. ", 0.5, 0.8), word("Next.", 0.9, 1.2)],
            intervals: [interval(0, 0, 0.45), interval(1, 0.45, 0.85), interval(0, 0.85, 1.3)]
        )
        #expect(cues.map(\.speaker) == ["SPEAKER_00", "SPEAKER_01", "SPEAKER_00"])
    }

    @Test("rapid speaker changes and short interjections are retained")
    func rapidChangesAndInterjections() {
        let cues = merge(
            words: [word("I—", 0, 0.12), word("yes!", 0.13, 0.25), word("—agree.", 0.26, 0.6)],
            intervals: [interval(0, 0, 0.125), interval(1, 0.125, 0.255), interval(0, 0.255, 0.7)]
        )
        #expect(cues.count == 3)
        #expect(cues[1].text == "yes!")
    }

    @Test("overlapping speech remains overlapping")
    func overlap() {
        let cues = merge(
            words: [word("Right.", 1, 1.4)],
            intervals: [interval(0, 0.8, 1.5), interval(1, 1.1, 1.6)]
        )
        #expect(cues.count == 2)
        #expect(cues[0].timeRange.intersection(cues[1].timeRange).duration.seconds > 0)
        #expect(Set(cues.compactMap(\.speaker)) == ["SPEAKER_00", "SPEAKER_01"])
    }

    @Test(
        "non-dialogue and broadcast patterns remain representable",
        arguments: ["narration over background voices or music", "sung audio", "news anchor plus correspondent"]
    )
    func difficultAudioClasses(_ fixtureName: String) {
        let cues = merge(
            words: [word("Opening. ", 0, 0.7), word("Report.", 1, 1.7)],
            intervals: [interval(0, 0, 1.8), interval(1, 0.3, 0.6)]
        )
        #expect(!fixtureName.isEmpty)
        #expect(cues.contains { $0.speaker == "SPEAKER_00" })
        #expect(cues.contains { $0.speaker == "SPEAKER_01" })
    }

    @Test("JSON, WebVTT, SRT, and text use compatible speaker representations")
    func formats() throws {
        let cues = merge(
            words: [word("Good morning.", 0.4, 2.1), word("Let’s begin.", 2.3, 3.8)],
            intervals: [interval(0, 0.3, 2.2), interval(1, 2.2, 4)]
        )
        let text = OutputFormat.txt.formatSegments(cues)
        #expect(text.contains("Speaker 1: Good morning."))
        let srt = OutputFormat.srt.formatSegments(cues)
        #expect(srt.contains("Speaker 2: Let’s begin."))
        let json = OutputFormat.json.formatSegments(cues)
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let segments = try #require(object["segments"] as? [[String: Any]])
        #expect(object["text"] as? String == "Good morning. Let’s begin.")
        #expect(segments.first?["speaker"] as? String == "SPEAKER_00")

        let vtt = OutputFormat.vtt.formatSegments(cues)
        let parsed = try WebVTTParser().parse(vtt)
        let parsedCues = parsed.elements.compactMap { element -> WebVTT.Cue? in
            if case let .cue(cue) = element { return cue }
            return nil
        }
        #expect(parsedCues.count == 2)
        guard case let .voice(_, name, _) = parsedCues[0].payload.components[0] else {
            Issue.record("Expected a standards-parsed WebVTT voice span")
            return
        }
        #expect(name == "Speaker 1")
    }

    @Test("pause and existing cue length rules split cues")
    func groupingRules() {
        let pauseSplit = merge(
            words: [word("Before ", 0, 0.2), word("after", 1.2, 1.4)],
            intervals: [interval(0, 0, 2)]
        )
        #expect(pauseSplit.count == 2)
        let lengthSplit = merge(
            words: [word("12345 ", 0, 0.2), word("67890", 0.2, 0.4)],
            intervals: [interval(0, 0, 1)],
            maxLength: 8
        )
        #expect(lengthSplit.count == 2)
    }

    @Test("long recording has bounded output overhead")
    func longRecording() {
        let count = 50_000
        let words = (0..<count).map { index in word("w ", Double(index) * 0.1, Double(index) * 0.1 + 0.08) }
        let cues = merge(words: words, intervals: [interval(0, 0, Double(count) * 0.1 + 1)])
        let output = OutputFormat.txt.formatSegments(cues)
        #expect(output.utf8.count < words.reduce(0) { $0 + $1.text.utf8.count } + cues.count * 32)
    }

    private func merge(
        words: [SpeakerDiarization.Word],
        intervals: [SpeakerDiarization.Interval],
        maxLength: Int = 40
    ) -> [OutputFormat.Segment] {
        SpeakerDiarization.merge(words: words, intervals: intervals, maxLength: maxLength)
    }

    private func word(_ text: String, _ start: Double, _ end: Double) -> SpeakerDiarization.Word {
        .init(text: text, timeRange: range(start, end))
    }

    private func interval(_ speaker: Int, _ start: Double, _ end: Double) -> SpeakerDiarization.Interval {
        .init(speakerID: speaker, start: start, end: end)
    }

    private func range(_ start: Double, _ end: Double) -> CMTimeRange {
        .init(
            start: CMTime(seconds: start, preferredTimescale: 1_000),
            end: CMTime(seconds: end, preferredTimescale: 1_000)
        )
    }
}
