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
        var text: String
        let timeRange: CMTimeRange
    }

    private struct AssignedWord {
        let word: Word
        let speakerID: Int?
    }

    static let meaningfulPause: TimeInterval = 0.8
    static let maximumDuration: TimeInterval = 60 * 60

    enum DiarizationError: LocalizedError {
        case bundledModelsMissing
        case durationLimitExceeded(TimeInterval)
        case noUsableIntervals

        var errorDescription: String? {
            switch self {
            case .bundledModelsMissing:
                "Bundled SpeakerKit models are missing."
            case let .durationLimitExceeded(duration):
                "Audio duration \(duration.isFinite ? "\(Int(duration.rounded())) seconds" : "is invalid"); speaker diarization is limited to \(Int(SpeakerDiarization.maximumDuration)) seconds."
            case .noUsableIntervals:
                "SpeakerKit returned no usable speaker intervals."
            }
        }
    }

    @MainActor static func failingSoftly<Value>(
        fallback: Value,
        warning: (any Error) -> Void,
        operation: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await operation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            warning(error)
            return fallback
        }
    }

    static func intervals(
        for audioFile: AVAudioFile,
        modelDirectory: URL?
    ) async throws -> [Interval] {
        let duration = Double(audioFile.length) / audioFile.processingFormat.sampleRate
        try validate(duration: duration)
        let bundledModels = Bundle.module.url(
            forResource: "SpeakerModels",
            withExtension: nil
        )
        guard let resolvedModels = modelDirectory ?? bundledModels else {
            throw DiarizationError.bundledModelsMissing
        }
        let samples = try readMono16kSamples(from: audioFile)
        let config = PyannoteConfig(
            modelFolder: resolvedModels.path,
            download: false,
            verbose: false
        )
        let speakerKit = try await SpeakerKit(config)
        let result: DiarizationResult
        do {
            result = try await speakerKit.diarize(
                audioArray: samples,
                options: PyannoteDiarizationOptions(useExclusiveReconciliation: false)
            )
            await speakerKit.unloadModels()
        } catch {
            await speakerKit.unloadModels()
            throw error
        }
        let rawIntervals = result.segments.compactMap { segment -> Interval? in
            guard let speakerID = segment.speaker.speakerId else { return nil }
            let start = max(0, TimeInterval(segment.startTime))
            let end = min(duration, TimeInterval(segment.endTime))
            guard end > start else { return nil }
            return Interval(
                speakerID: speakerID,
                start: start,
                end: end
            )
        }
        return normalizeSpeakerIDs(rawIntervals)
    }

    static func validate(duration: TimeInterval) throws {
        guard duration.isFinite, duration >= 0, duration <= maximumDuration else {
            throw DiarizationError.durationLimitExceeded(duration)
        }
    }

    static func normalizeSpeakerIDs(_ intervals: [Interval]) -> [Interval] {
        let sorted = intervals.sorted {
            if $0.start == $1.start { return $0.speakerID < $1.speakerID }
            return $0.start < $1.start
        }
        var normalizedIDs: [Int: Int] = [:]
        return sorted.map { interval in
            let normalizedID = normalizedIDs[interval.speakerID] ?? normalizedIDs.count
            normalizedIDs[interval.speakerID] = normalizedID
            return Interval(
                speakerID: normalizedID,
                start: interval.start,
                end: interval.end
            )
        }
    }

    /// Assign each recognized word to one greatest-overlap speaker interval.
    /// Raw overlapping activity is preserved separately in JSON; duplicating
    /// Apple's single recognized word stream would fabricate repeated speech.
    static func merge(
        words: [Word],
        intervals: [Interval],
        maxLength: Int,
        includeWordTimestamps: Bool = true
    ) -> [OutputFormat.Segment] {
        let sortedWords = words.sorted { $0.timeRange.start < $1.timeRange.start }
        let sortedIntervals = intervals.sorted {
            if $0.start == $1.start { return $0.speakerID < $1.speakerID }
            return $0.start < $1.start
        }
        var active: [Interval] = []
        var intervalIndex = 0
        let assigned = sortedWords.map { word -> AssignedWord in
            let start = word.timeRange.start.seconds
            let end = word.timeRange.end.seconds
            active.removeAll { $0.end <= start }
            while intervalIndex < sortedIntervals.count, sortedIntervals[intervalIndex].start < end {
                let interval = sortedIntervals[intervalIndex]
                if interval.end > start { active.append(interval) }
                intervalIndex += 1
            }
            let winner = active.max { lhs, rhs in
                let lhsOverlap = min(end, lhs.end) - max(start, lhs.start)
                let rhsOverlap = min(end, rhs.end) - max(start, rhs.start)
                if lhsOverlap == rhsOverlap {
                    if lhs.start == rhs.start { return lhs.speakerID > rhs.speakerID }
                    return lhs.start > rhs.start
                }
                return lhsOverlap < rhsOverlap
            }
            return AssignedWord(word: word, speakerID: winner?.speakerID)
        }

        var cues: [OutputFormat.Segment] = []
        var group: [AssignedWord] = []
        var groupLength = 0
        func flush() {
            guard let first = group.first, let last = group.last else { return }
            defer {
                group.removeAll(keepingCapacity: true)
                groupLength = 0
            }
            let text = group.map(\.word.text).joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            cues.append(
                .init(
                    timeRange: CMTimeRange(
                        start: first.word.timeRange.start,
                        end: max(first.word.timeRange.start, last.word.timeRange.end)
                    ),
                    text: text,
                    speaker: first.speakerID.map(rawLabel),
                    words: includeWordTimestamps
                        ? group.map {
                            (
                                $0.word.text.trimmingCharacters(in: .whitespacesAndNewlines),
                                $0.word.timeRange
                            )
                        }
                        : nil
                ))
        }

        for item in assigned {
            if let previous = group.last {
                let gap = item.word.timeRange.start.seconds - previous.word.timeRange.end.seconds
                let sentenceEnded = previous.word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    .last.map { ".!?".contains($0) } ?? false
                if item.speakerID != previous.speakerID
                    || gap > meaningfulPause
                    || groupLength + item.word.text.count > maxLength
                    || sentenceEnded
                {
                    flush()
                }
            }
            group.append(item)
            groupLength += item.word.text.count
        }
        flush()
        return cues
    }

    static func displayLabel(_ rawLabel: String) -> String {
        guard rawLabel.hasPrefix("SPEAKER_"),
            let id = Int(rawLabel.dropFirst("SPEAKER_".count))
        else { return rawLabel }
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
        guard
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            ), let converter = AVAudioConverter(from: file.processingFormat, to: format)
        else {
            throw TranscriptionError.audioConversionFailed
        }

        file.framePosition = 0
        let estimated = Int(
            ceil(Double(file.length) * sampleRate / file.processingFormat.sampleRate))
        var samples: [Float] = []
        samples.reserveCapacity(estimated)
        let outputCapacity: AVAudioFrameCount = 16_384
        var reachedEOF = false
        let conversionState = ConversionState()
        while !reachedEOF {
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outputCapacity)
            else {
                throw TranscriptionError.audioConversionFailed
            }
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) {
                requested, status in
                let remaining = max(0, file.length - file.framePosition)
                guard remaining > 0 else {
                    status.pointee = .endOfStream
                    return nil
                }
                let count = AVAudioFrameCount(min(AVAudioFramePosition(requested), remaining))
                guard
                    let input = AVAudioPCMBuffer(
                        pcmFormat: file.processingFormat, frameCapacity: count)
                else {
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
                samples.append(
                    contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            }
            if status == .endOfStream { reachedEOF = true }
        }
        return samples
    }
}
