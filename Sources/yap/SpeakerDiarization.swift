import AVFoundation
import CoreMedia
import Foundation
import SpeakerKit

// MARK: - Speaker diarization

/// A small, testable boundary around SpeakerKit. Apple Speech remains the only
/// transcription engine; SpeakerKit receives PCM and returns activity windows.
enum SpeakerDiarization {
    struct Interval: Sendable, Equatable {
        let speakerID: Int
        let start: TimeInterval
        let end: TimeInterval
    }

    struct Word: Sendable {
        let text: String
        let timeRange: CMTimeRange
    }

    private struct AssignedWord {
        let word: Word
        let interval: Interval
        let overlap: TimeInterval
    }

    static let meaningfulPause: TimeInterval = 0.8

    @MainActor static func failingSoftly<Value>(
        fallback: Value,
        warning: (any Error) -> Void,
        operation: () async throws -> Value
    ) async -> Value {
        do {
            return try await operation()
        } catch {
            warning(error)
            return fallback
        }
    }

    static func intervals(
        for audioFile: AVAudioFile,
        modelDirectory: URL?
    ) async throws -> [Interval] {
        let samples = try readMono16kSamples(from: audioFile)
        let config = PyannoteConfig(
            modelFolder: modelDirectory?.path,
            download: modelDirectory == nil,
            verbose: false
        )
        let speakerKit = try await SpeakerKit(config)
        defer { Task { await speakerKit.unloadModels() } }
        let result = try await speakerKit.diarize(
            audioArray: samples,
            options: PyannoteDiarizationOptions(useExclusiveReconciliation: false)
        )
        return result.segments.compactMap { segment in
            guard let speakerID = segment.speaker.speakerId else { return nil }
            return Interval(
                speakerID: speakerID,
                start: TimeInterval(segment.startTime),
                end: TimeInterval(segment.endTime)
            )
        }
    }

    /// Assigns every recognized word to the greatest-overlap interval for each
    /// active speaker. Keeping one winner *per speaker* is important: when the
    /// diarizer reports simultaneous activity, both speaker tracks survive as
    /// overlapping cues instead of being made artificially exclusive.
    static func merge(
        words: [Word],
        intervals: [Interval],
        maxLength: Int,
        includeWordTimestamps: Bool = true
    ) -> [OutputFormat.Segment] {
        var assigned: [AssignedWord] = []
        for word in words {
            let start = word.timeRange.start.seconds
            let end = word.timeRange.end.seconds
            let overlaps = intervals.compactMap { interval -> AssignedWord? in
                let overlap = max(0, min(end, interval.end) - max(start, interval.start))
                guard overlap > 0 else { return nil }
                return AssignedWord(word: word, interval: interval, overlap: overlap)
            }
            let bySpeaker = Dictionary(grouping: overlaps, by: { $0.interval.speakerID })
            for speakerID in bySpeaker.keys.sorted() {
                guard let winner = bySpeaker[speakerID]?.max(by: {
                    if $0.overlap == $1.overlap { return $0.interval.start > $1.interval.start }
                    return $0.overlap < $1.overlap
                }) else { continue }
                assigned.append(winner)
            }
        }

        let tracks = Dictionary(grouping: assigned, by: { $0.interval.speakerID })
        var cues: [OutputFormat.Segment] = []
        for speakerID in tracks.keys.sorted() {
            let track = tracks[speakerID]!.sorted {
                $0.word.timeRange.start.seconds < $1.word.timeRange.start.seconds
            }
            var group: [AssignedWord] = []
            func flush() {
                guard let first = group.first, let last = group.last else { return }
                let text = group.map(\.word.text).joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { group.removeAll(keepingCapacity: true); return }
                let start = max(first.word.timeRange.start.seconds, first.interval.start)
                let end = min(last.word.timeRange.end.seconds, last.interval.end)
                cues.append(.init(
                    timeRange: CMTimeRange(
                        start: CMTime(seconds: start, preferredTimescale: 1_000),
                        end: CMTime(seconds: max(start, end), preferredTimescale: 1_000)
                    ),
                    text: text,
                    speaker: rawLabel(speakerID),
                    words: includeWordTimestamps
                        ? group.map { ($0.word.text.trimmingCharacters(in: .whitespacesAndNewlines), $0.word.timeRange) }
                        : nil
                ))
                group.removeAll(keepingCapacity: true)
            }

            for item in track {
                if let previous = group.last {
                    let gap = item.word.timeRange.start.seconds - previous.word.timeRange.end.seconds
                    let candidateLength = group.reduce(0) { $0 + $1.word.text.count } + item.word.text.count
                    let sentenceEnded = previous.word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        .last.map { ".!?".contains($0) } ?? false
                    if item.interval != previous.interval
                        || gap > meaningfulPause
                        || candidateLength > maxLength
                        || sentenceEnded {
                        flush()
                    }
                }
                group.append(item)
            }
            flush()
        }
        return cues.sorted {
            if $0.timeRange.start == $1.timeRange.start {
                return ($0.speaker ?? "") < ($1.speaker ?? "")
            }
            return $0.timeRange.start < $1.timeRange.start
        }
    }

    static func displayLabel(_ rawLabel: String) -> String {
        guard rawLabel.hasPrefix("SPEAKER_"),
              let id = Int(rawLabel.dropFirst("SPEAKER_".count)) else { return rawLabel }
        return "Speaker \(id + 1)"
    }

    static func rawLabel(_ speakerID: Int) -> String {
        "SPEAKER_\(String(format: "%02d", speakerID))"
    }

    private static func readMono16kSamples(from file: AVAudioFile) throws -> [Float] {
        final class ConversionState: @unchecked Sendable {
            private let lock = NSLock()
            private var storedError: (any Error)?

            func store(_ error: any Error) {
                lock.withLock { storedError = error }
            }

            func takeError() -> (any Error)? {
                lock.withLock { storedError }
            }
        }

        let sampleRate = 16_000.0
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ), let converter = AVAudioConverter(from: file.processingFormat, to: format) else {
            throw TranscriptionError.audioConversionFailed
        }

        file.framePosition = 0
        let estimated = Int(ceil(Double(file.length) * sampleRate / file.processingFormat.sampleRate))
        var samples: [Float] = []
        samples.reserveCapacity(estimated)
        let outputCapacity: AVAudioFrameCount = 16_384
        var reachedEOF = false
        let conversionState = ConversionState()
        while !reachedEOF {
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outputCapacity) else {
                throw TranscriptionError.audioConversionFailed
            }
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { requested, status in
                let remaining = max(0, file.length - file.framePosition)
                guard remaining > 0 else {
                    status.pointee = .endOfStream
                    return nil
                }
                let count = AVAudioFrameCount(min(AVAudioFramePosition(requested), remaining))
                guard let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else {
                    status.pointee = .noDataNow
                    return nil
                }
                do {
                    try file.read(into: input, frameCount: count)
                    status.pointee = .haveData
                    return input
                } catch {
                    status.pointee = .noDataNow
                    conversionState.store(error)
                    return nil
                }
            }
            if let conversionError { throw conversionError }
            if let inputError = conversionState.takeError() { throw inputError }
            guard status != .error else { throw TranscriptionError.audioConversionFailed }
            if let channel = output.floatChannelData?[0], output.frameLength > 0 {
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            }
            if status == .endOfStream { reachedEOF = true }
        }
        return samples
    }
}
