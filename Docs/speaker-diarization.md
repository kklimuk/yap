# Speaker diarization notes

## Architecture

`yap transcribe` runs Apple `SpeechTranscriber` first, then performs speaker diarization by default. `--no-speakers` selects the original unlabeled path. For diarization, YAP converts the already-prepared audio/video audio track to 16 kHz mono PCM and gives only those samples to SpeakerKit. No WhisperKit transcription object or Whisper model is initialized or downloaded. Video remains transcript-only; there is no frame extraction or ffmpeg path.

Each Apple Speech word is matched to exactly one greatest-overlap SpeakerKit interval. Words with no overlap remain in an unlabeled cue. This avoids fabricating repeated speech from Apple's single recognized word stream. JSON separately records every normalized SpeakerKit interval in `speaker_activity`, including overlaps and activity without a recognized word. Cues split on speaker changes, pauses over 0.8 seconds, sentence boundaries, and the existing `--max-length` setting. There is no per-line character truncation.

WebVTT and SRT serialize those readable subtitle cues directly. Plain-text and JSON output fold adjacent cues with the same speaker into speaker turns. A different or unlabeled cue ends the turn, including short interjections, and JSON retains the turn's full time range and combined word timestamps.

The pinned models live in the executable's SwiftPM resource bundle. Inference never downloads models. SpeakerKit does not define a calibrated threshold for matching its centroids across independent runs, so YAP does not guess at identities across chunks. Diarization is limited to one hour (at most about 220 MiB of mono float PCM); longer files warn and return the complete normal transcript successfully.

## Measurements

Measurements below are from an Apple Silicon development build on 2026-08-29. Re-run them for a release artifact and representative target hardware before publishing product claims.

| Item | Measurement | Method |
|---|---:|---|
| Bundled W8A16 model payload | 11,243,231 bytes (10.7 MiB) | sum of the selected segmenter, embedder, and PLDA files |
| Universal release executable | 12,920,016 bytes (12.3 MiB) | `stat -f %z` after combining arm64 and x86_64 builds |
| Release archive, including models | 13,292,143 bytes (12.7 MiB) | `tar.gz` size |
| Self-contained executable, including models | 13,295,614 bytes (12.7 MiB) | shell launcher plus the verified release archive payload |
| 73.9-second NASA MP4 runtime | 6.44 s | packaged universal release; models bundled |
| 73.9-second NASA MP4 peak RSS | 457,474,048 bytes (436.3 MiB) | `/usr/bin/time -l` around packaged release |

```bash
swift build -c release --arch arm64 --scratch-path .build/release-arm64 --product yap
swift build -c release --arch x86_64 --scratch-path .build/release-x86_64 --product yap
/usr/bin/time -l ./dist/yap transcribe sample.mp4 --json -o sample.json
```

End-to-end runtime and peak memory depend strongly on input duration, speaker count, hardware, Core ML compute-unit selection, and whether models are already cached. The repository does not claim synthetic merge measurements as end-to-end SpeakerKit inference results.

## Redistribution and licenses

The Argmax open-source Swift SDK is MIT licensed; preserve its copyright and license notice when redistributing covered source or substantial portions. SpeakerKit's model repository points to separate upstream terms for each converted model component:

- Pyannote segmentation weights: the license shipped with `pyannote/segmentation-3.0`.
- WeSpeaker embedder weights: the corresponding training dataset license; the repository specifically notes CC BY 4.0 for VoxCeleb-trained weights.
- VBx/PLDA clusterer: Apache License 2.0.

Model weights are bundled in `Sources/yap/Resources/SpeakerModels`. `MODEL_NOTICES.md`, the upstream README files, and `SHA256SUMS` travel with the resource bundle. Redistributors must retain those notices and the applicable MIT, Apache 2.0, and CC BY 4.0 obligations. This note is operational guidance, not legal advice.
