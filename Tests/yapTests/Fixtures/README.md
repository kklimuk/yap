# Diarization fixture matrix

The automated tests use deterministic word/interval fixtures rather than model inference, keeping CI offline and reproducible. They cover one speaker, alternating speakers, rapid changes, overlap, short interjections, narration with background activity, sung audio, broadcast handoffs, failure fallback, output compatibility, and a 50,000-word stress input. Real model accuracy varies by model revision and belongs in a separately pinned benchmark suite.
