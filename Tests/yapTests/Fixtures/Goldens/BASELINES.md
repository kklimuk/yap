# Real-media review baselines

These files were captured on macOS 26.5.1 (build 25F80), using Apple Speech with the `en-US` locale and SpeakerKit from `argmax-oss-swift` 1.1.0 (`1e2a163736dfa5a198e637ae44c114e1c6d5cc2d`). SpeakerKit used YAP's bundled `argmaxinc/speakerkit-coreml` model snapshot.

They are qualitative snapshots rather than strict inference assertions. Apple Speech output, timestamps, diarization boundaries, and anonymous speaker numbering may change across OS or model revisions. JSON and text contain combined speaker turns; WebVTT and SRT retain subtitle-sized cues. The generated WebVTT is parsed in the automated suite with `swift-webvtt-parser`, including every `<v Speaker N>` voice span.

Initial observations:

- `meeting-ami-es2002a-3min`: four speakers are present. Overlapping diarizer ranges survive in JSON `speaker_activity` without duplicating Apple's recognized words.
- `music-auld-lang-syne`: one speaker is stable; recognition of sung and archaic lyrics is poor, as expected from speech recognition.
- `news-voa-nasa-underwater`: five speaker clusters are present for narration and interview handoffs. The JSON file is the canonical capture; WebVTT, SRT, and text demonstrate each output representation.
- `poetry-the-raven`: one speaker remains stable across the full reading.
- `video-nasa-parker`: SpeakerKit reports two speakers even though the source identifies a single speaker. The second label appears only near the end, making this a useful false-split regression sample.

The `created` field and WebVTT note are capture timestamps. Do not normalize those source artifacts in place; a future benchmark harness should compare structural metrics rather than entire files byte-for-byte.
