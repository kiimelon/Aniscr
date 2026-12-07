# Third-Party Components

Baseline: Batch 01–02
Date: 2026-12-07

| Component | Version | Static Archives |
|---|---|---:|
| FFmpeg | 9.1 | 6 |
| FreeType | 2.15.0 | 1 |
| FriBidi | 1.0.18 | 1 |
| HarfBuzz | 15.2.0 | 5 |
| libunibreak | 8.0.1 | 1 |
| libass | 0.17.5 | 1 |
| Little CMS 2 | 2.20 | 1 |
| libdovi | 3.4.0 | 1 |
| xxHash | 0.8.4 | 1 |
| SPIRV-Tools | MoltenVK pinned revision | 6 |
| SPIRV-Cross | MoltenVK pinned revision | 8 |
| glslang | 16.7.0 | 6 |
| MoltenVK | 1.4.2 | 1 |
| libplacebo | 7.387.0 | 1 |
| mpv | 0.42.0 | 1 |
| Total | | 41 |

## Source Provenance

Source repositories, archive URLs, versions and
available integrity hashes are recorded in
dep-versions.env.

Built archive hashes are recorded in
manifests/static-libraries.tsv.

## Licensing

All third-party components remain subject to
their respective upstream licenses.

The current mpv build enables GPL features.
Static linking does not remove third-party
license obligations.

This inventory is not a complete license audit
or redistribution compliance certification.

A full dependency license review, including
transitive dependencies, is required before
distribution.

<!-- BEGIN BATCH-03-DEPENDENCIES -->
## Batch 03 video codecs and early dependencies

| Project | Version | Batch | Archives | Purpose |
|---|---|---|---|---|
| dav1d | 1.5.5 | 03 | libdav1d.a | AV1 decoder |
| SVT-AV1 | 4.3.1 | 03 | libSvtAv1Enc.a | AV1 encoder |
| libaom | 3.15.3 | 03 | libaom.a | AV1 encoder and decoder |
| x264 | r3222 | 03 | libx264.a | H.264 encoder |
| x265 | 4.3 | 03 | libx265.a | HEVC encoder |
| OpenH264 | 2.7.0 | 03 | libopenh264.a | H.264 encoder and decoder |
| libvpx | 1.17.0 | 03 | libvpx.a | VP8/VP9 encoder and decoder |
| libogg | 1.3.6 | 05 | libogg.a | Ogg container |
| libtheora | 1.2.0 | 03 | libtheora.a, libtheoraenc.a, libtheoradec.a | Theora encoder and decoder |
| VVdeC | 3.2.1 | 03 | libvvdec.a | VVC decoder |
| VVenC | 1.14.0 | 03 | libvvenc.a | VVC encoder |

Source URLs, versions and integrity pins are recorded
in dep-versions.env.

Archive paths, sizes and SHA256 digests are recorded
in manifests/static-libraries.tsv.

Upstream licensing remains applicable. A complete
redistribution and patent compliance review is pending.
This inventory does not constitute commercial licensing
or redistribution clearance.
<!-- END BATCH-03-DEPENDENCIES -->
