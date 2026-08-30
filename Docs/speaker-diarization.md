# Speaker diarization notes

## Architecture

`yap transcribe` still runs Apple `SpeechTranscriber` first. When `--speakers` is present, YAP converts the already-prepared audio/video audio track to 16 kHz mono PCM and gives only those samples to SpeakerKit. No WhisperKit transcription object or Whisper model is initialized or downloaded. Video remains transcript-only; there is no frame extraction or ffmpeg path.

Each Apple Speech word is matched to the greatest-overlap SpeakerKit interval for each active speaker. The per-speaker choice keeps simultaneous activity from being made artificially exclusive. Cues split on speaker interval changes, pauses over 0.8 seconds, sentence boundaries, and the existing `--max-length` setting. There is no per-line character truncation.

## Measurements

Measurements below are from an Apple Silicon development build on 2026-08-29. Re-run them for a release artifact and representative target hardware before publishing product claims.

| Item | Measurement | Method |
|---|---:|---|
| Default W8A16 model download payload | 10,566,106 bytes (10.1 MB) | sum of Git LFS object sizes for the selected segmenter, embedder, and PLDA directories |
| 50,000-word merge runtime | 0.173 s test body (6.37 s including SwiftPM startup) | `swift test --skip-build --filter longRecording` |
| 50,000-word merge peak RSS | 126,386,176 bytes (120.5 MiB, includes SwiftPM test runner) | `/usr/bin/time -l`, see command below |
| release executable size | 10,908,016 bytes (10.4 MiB) | `stat -f %z .build/release/yap` |

```bash
swift build -c release
stat -f %z .build/release/yap
/usr/bin/time -l swift test --skip-build --filter longRecording
```

End-to-end runtime and peak memory depend strongly on input duration, speaker count, hardware, Core ML compute-unit selection, and whether models are already cached. The repository does not claim synthetic merge measurements as end-to-end SpeakerKit inference results.

## Redistribution and licenses

The Argmax open-source Swift SDK is MIT licensed; preserve its copyright and license notice when redistributing covered source or substantial portions. SpeakerKit's model repository points to separate upstream terms for each converted model component:

- Pyannote segmentation weights: the license shipped with `pyannote/segmentation-3.0`.
- WeSpeaker embedder weights: the corresponding training dataset license; the repository specifically notes CC BY 4.0 for VoxCeleb-trained weights.
- VBx/PLDA clusterer: Apache License 2.0.

Model weights are intentionally downloaded separately and are not bundled into YAP. Anyone redistributing a pinned model catalog or binary model bundle must retain the applicable notices, attribution, and Apache 2.0/CC BY obligations and should review the exact upstream model revision. This note is operational guidance, not legal advice.
