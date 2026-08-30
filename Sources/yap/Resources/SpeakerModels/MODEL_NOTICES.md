# Bundled SpeakerKit model notices

These Core ML artifacts were obtained from `argmaxinc/speakerkit-coreml` at revision `86ec9c929b52208b6656eb6a6361ed0d822a1f78` and are redistributed with YAP for offline speaker diarization.

- `speaker_segmenter`: converted from `pyannote/segmentation-3.0`, MIT licensed. Copyright © 2023 CNRS.
- `speaker_embedder`: converted from a WeSpeaker model trained on VoxCeleb. WeSpeaker states that VoxCeleb-trained weights follow the Creative Commons Attribution 4.0 International license.
- `speaker_clusterer`: converted from BUT Speech@FIT's VBx project, Apache License 2.0.

The README next to each model points to its upstream license. Conversion and quantization do not replace the upstream terms. Preserve this notice and those README files when redistributing the model bundle.

Sources:

- <https://huggingface.co/argmaxinc/speakerkit-coreml/tree/86ec9c929b52208b6656eb6a6361ed0d822a1f78>
- <https://huggingface.co/pyannote/segmentation-3.0/blob/main/LICENSE>
- <https://github.com/wenet-e2e/wespeaker/blob/master/docs/pretrained.md#model-license>
- <https://github.com/BUTSpeechFIT/VBx#license>
