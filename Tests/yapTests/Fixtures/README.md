# Diarization fixtures

The automated tests use deterministic word/interval fixtures rather than model inference, keeping CI offline and reproducible. They cover one speaker, alternating speakers, rapid changes, overlap, short interjections, narration with background activity, sung audio, broadcast handoffs, failure fallback, output compatibility, and a 50,000-word stress input.

`Media/` contains redistributable real-world samples for manual model evaluation:

- `meeting-ami-es2002a-3min.wav`: four-person meeting with overlapping speech.
- `music-auld-lang-syne.mp3`: historic sung vocal with accompaniment.
- `news-voa-nasa-underwater.mp4`: narrated news package with interview clips.
- `poetry-the-raven.mp3`: single-reader poetry performance.
- `video-nasa-parker.mp4`: single-speaker scientific explanation in an MP4 container.

See [SOURCES.md](Media/SOURCES.md) for provenance, licensing, checksums, and exact source URLs. These files are intentionally not part of the deterministic unit-test target: Apple Speech and diarization output can change with the OS, locale, and model revision.

`Goldens/` contains captured review baselines. Treat them as qualitative snapshots, not byte-for-byte assertions. In particular, anonymous speaker numbers need not remain stable across model revisions.
