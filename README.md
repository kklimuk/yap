# 🗣️ yap

A CLI for on-device speech transcription using [Speech.framework](https://developer.apple.com/documentation/speech) on macOS 26.

![Demo](https://github.com/user-attachments/assets/326de51d-5a58-4c96-9d6c-98b07e6d9e58)

### Usage

```
USAGE: yap transcribe [<options>] <input-file>

ARGUMENTS:
  <input-file>            Path to an audio or video file to transcribe.

OPTIONS:
  -l, --locale <locale>   (default: current)
  --censor                Replaces certain words and phrases with a redacted form.
  --txt/--srt/--vtt/--json
                          Output format for the transcription. (default: --txt)
  -o, --output-file <output-file>
                          Path to save the transcription output. If not provided,
                          output will be printed to stdout.
  -m, --max-length <max-length>
                          Maximum sentence length in characters. (default: 40)
  --word-timestamps       Include word-level timestamps in JSON output.
  --speakers/--no-speakers
                          Attribute file transcripts to anonymous speakers using
                          bundled on-device models. (default: --speakers)
  --speaker-models <speaker-models>
                          Override the bundled SpeakerKit model directory.
  -h, --help              Show help information.
```

### Installation

For a single-file installation, download `yap-<version>` and its matching SHA-256 file from this fork's GitHub Releases page. The executable contains the universal YAP binary and its pinned offline speaker models. On first run it verifies and extracts them to a checksum-keyed user cache; later runs verify and reuse that cache. Set `YAP_SELF_CONTAINED_CACHE_DIR` to override the cache location.

```bash
shasum -a 256 -c yap-<version>.sha256
chmod +x yap-<version>
./yap-<version> transcribe meeting.m4a --json
```

The conventional archive remains available for installations that prefer a native executable plus resources. After extracting it, keep `yap_yap.bundle` next to `yap`.

### Examples

#### Transcribe a YouTube video using yap and [yt-dlp](https://github.com/yt-dlp/yt-dlp)

```bash
yt-dlp "https://www.youtube.com/watch?v=ydejkIvyrJA" -x --exec yap
```

#### Summarize a video using yap and [llm](https://llm.datasette.io/en/stable)

```bash
yap video.mp4 | uvx llm -m mlx-community/Llama-3.2-1B-Instruct-4bit 'Summarize this transcript:'
```

#### Create SRT captions for a video

```bash
yap video.mp4 --srt -o captions.srt
```

#### Generate WebVTT subtitles

```bash
yap video.mp4 --vtt -o subtitles.vtt
```

#### Export JSON with word-level timestamps

```bash
yap video.mp4 --json --word-timestamps -o transcript.json
```

### Speaker-attributed transcripts

File transcription runs [Argmax SpeakerKit](https://github.com/argmaxinc/argmax-oss-swift) diarization after Apple Speech transcription by default. Use `--no-speakers` for YAP's original unlabeled output:

```bash
yap transcribe meeting.mov --vtt -o meeting.vtt
yap transcribe meeting.m4a --speaker-models ./models/speakerkit-coreml --json
yap transcribe meeting.m4a --no-speakers --txt
```

Apple Speech remains the transcription engine and supplies every word and timestamp. SpeakerKit only identifies anonymous activity intervals. Labels are stable only within one input file and are never interpreted as names. Each recognized word is attributed to its single greatest-overlap speaker; words outside all activity remain present and unlabeled. JSON's additive `speaker_activity` field preserves SpeakerKit's potentially overlapping intervals without pretending that multiple people said the same recognized word.

WebVTT and SRT retain subtitle-sized cues. Plain text and JSON instead combine consecutive cues from the same speaker into turns, which is more convenient for language-model input while still preserving speaker changes, timings, and optional JSON word timestamps.

The release archive bundles pinned SpeakerKit models and performs no model download at inference time. `--speaker-models` allows an explicitly managed model directory to override that bundle. If diarization or model loading fails after transcription, YAP warns on stderr, emits the ordinary unlabeled transcript, and exits successfully. Files longer than one hour take that same fail-soft path to keep diarization memory bounded.

Output examples:

```text
# Plain text
Speaker 1: Good morning.
Speaker 2: Let’s begin.
```

```srt
1
00:00:00,400 --> 00:00:02,100
Speaker 1: Good morning.

2
00:00:02,300 --> 00:00:03,800
Speaker 2: Let’s begin.
```

```vtt
WEBVTT

00:00:00.400 --> 00:00:02.100
<v Speaker 1>Good morning.

00:00:02.300 --> 00:00:03.800
<v Speaker 2>Let’s begin.
```

```json
{
  "text": "Good morning. Let’s begin.",
  "segments": [
    { "start": 0.4, "end": 2.1, "speaker": "SPEAKER_00", "text": "Good morning." },
    { "start": 2.3, "end": 3.8, "speaker": "SPEAKER_01", "text": "Let’s begin." }
  ],
  "speaker_activity": [
    { "start": 0.3, "end": 2.2, "speaker": "SPEAKER_00" },
    { "start": 2.0, "end": 4.0, "speaker": "SPEAKER_01" }
  ]
}
```

The actual JSON also retains YAP's existing `metadata`, segment `id`, and optional word timestamp fields. See [speaker-diarization notes](Docs/speaker-diarization.md) for measurements and redistribution considerations.

### Live System Audio

`yap listen` transcribes system audio in real time — anything playing on your computer.

```
USAGE: yap listen [--locale <locale>] [--censor] [--txt] [--srt] [--vtt] [--json] [--max-length <max-length>] [--word-timestamps]

OPTIONS:
  -l, --locale <locale>   (default: current)
  --censor                Replaces certain words and phrases with a redacted form.
  --txt/--srt/--vtt/--json
                          Output format for the transcription. (default: --txt)
  -m, --max-length <max-length>
                          Maximum sentence length in characters for timed output
                          formats. (default: 40)
  --word-timestamps       Include word-level timestamps in JSON output.
  -h, --help              Show help information.
```

> Screen Recording permission is required. Grant it to your terminal app in System Settings > Privacy & Security > Screen Recording.

#### Examples

```bash
# Transcribe system audio live
yap listen

# Pipe live transcription to another tool
yap listen | uvx llm 'Translate this to French:'

# Save system audio as VTT subtitles
yap listen --vtt > captions.vtt
```

### Listen and Dictate

`yap listen-and-dictate` transcribes both system audio and microphone input simultaneously — perfect for meeting transcription.

```
USAGE: yap listen-and-dictate [--locale <locale>] [--censor] [--txt] [--srt] [--vtt] [--json] [--max-length <max-length>] [--mic-label <mic-label>] [--system-label <system-label>] [--word-timestamps]

OPTIONS:
  -l, --locale <locale>   (default: current)
  --censor                Replaces certain words and phrases with a redacted form.
  --txt/--srt/--vtt/--json
                          Output format for the transcription. (default: --txt)
  -m, --max-length <max-length>
                          Maximum sentence length in characters for timed output
                          formats. (default: 40)
  --mic-label <mic-label> Speaker label for microphone audio in timed output
                          formats. (default: Mic)
  --system-label <system-label>
                          Speaker label for system audio in timed output
                          formats. (default: System)
  --word-timestamps       Include word-level timestamps in JSON output.
  -h, --help              Show help information.
```

> Both Screen Recording and Microphone permissions are required. Grant them to your terminal app in System Settings > Privacy & Security.

#### Examples

```bash
# Transcribe a video call (both sides)
yap listen-and-dictate

# Save a meeting transcript
yap listen-and-dictate > meeting.txt

# Save a meeting transcript as VTT with speaker labels
yap listen-and-dictate --vtt > meeting.vtt

# Use custom speaker labels
yap listen-and-dictate --vtt --mic-label Alice --system-label Bob > meeting.vtt
```

### Dictation

`yap dictate` transcribes microphone input in real time.

```
USAGE: yap dictate [--locale <locale>] [--censor] [--txt] [--srt] [--vtt] [--json] [--max-length <max-length>] [--word-timestamps]

OPTIONS:
  -l, --locale <locale>   (default: current)
  --censor                Replaces certain words and phrases with a redacted form.
  --txt/--srt/--vtt/--json
                          Output format for the transcription. (default: --txt)
  -m, --max-length <max-length>
                          Maximum sentence length in characters for timed output
                          formats. (default: 40)
  --word-timestamps       Include word-level timestamps in JSON output.
  -h, --help              Show help information.
```

> Microphone permission is required. Grant it to your terminal app in System Settings > Privacy & Security > Microphone.

#### Examples

```bash
# Dictate from your microphone
yap dictate

# Dictate and save to a file
yap dictate > notes.txt
```
