# Formats

Related: [guarantees](guarantees.md) · [roadmap](roadmap.md) · [size budget](size-budget.md)

Tzim supports a format only when all of the following are true: a contract exists, a verification routine
exists, a fixture corpus exists, and CI proves the contract holds on that corpus. Until then it stays out of
the matrix; candidates are listed in §5.2.

---

## 1. Detection

Formats are detected by **content**, never by file name:

| Format | Signature / check |
| --- | --- |
| PNG | `89 50 4E 47 0D 0A 1A 0A` |
| APNG | PNG signature plus a valid `acTL` chunk before the first IDAT |
| gzip | `1F 8B` and `CM = 08` |
| ZIP | `50 4B 03 04` (local header) or `50 4B 05 06` (empty archive) |
| ICO / CUR | `00 00 01 00` / `00 00 02 00` plus a valid directory |
| JPEG | `FF D8 FF` followed by a valid marker; the handler validates the frame structure |
| TIFF | `49 49 2A 00` / `4D 4D 00 2A` (classic) or the BigTIFF variant (`43`); BigTIFF is recognised and refused |
| zlib | `CM = 8`, `CINFO ≤ 7`, `FDICT = 0`, and the two bytes big-endian divisible by 31 (RFC 1950 §2.2) |
| FITS | `SIMPLE  =` in the first nine bytes, the value `T`, and a file that is a whole number of 2880-byte records |
| FLAC | `fLaC` at byte zero |
| PDF | `%PDF-` within the first 1024 bytes; the handler validates the version, xref and object structure |

The extension is used only for two things: the `--include` / `--exclude` filters, and human-readable
messages. A `.png` that is not a PNG is reported as unsupported and is never modified. A PNG named
`.dat` is still optimized. This prevents an entire class of "the tool destroyed my file because the
extension lied" incidents.

Detection is defensive: every signature check is followed by a structural sanity check with strict limits
on sizes and counts, so a few magic bytes in a random file cannot cause a large allocation or a long loop.

---

## 2. Format matrix

| Format | Version | Status | Transformation | Expected gain | Risk | Contract |
| --- | --- | --- | --- | --- | --- | --- |
| PNG | v0.1 | implemented | IDAT recompression; scanline filter re-selection; optional Zopfli | 5–45 % on unoptimized files; ~0–3 % on already-optimized ones | medium | [§4.1](guarantees.md#41-png--v01) |
| gzip (`.gz`, `.tgz`, `.svgz`) | v0.1 | implemented | DEFLATE body recompression, header verbatim | 0–15 % | low | [§4.2](guarantees.md#42-gzip--v01) |
| ZIP family | v0.2 | implemented | DEFLATE entry recompression, everything else preserved | 0–20 %, depends on the level used by the original archiver | high | [§4.3](guarantees.md#43-zip--v02) |
| ICO / CUR | v0.3 | implemented | Optimize embedded PNGs | equals the embedded PNG gain | medium | [§4.4](guarantees.md#44-ico--cur--v03) |
| APNG | v0.3 | implemented | Recompress all frames | as PNG, proportional to frame data | medium | [§4.5](guarantees.md#45-apng--v03) |
| Nested (`--nested`) | v0.3 | implemented, opt-in | Optimize supported files inside archives | additive | medium | [§4.6](guarantees.md#46-nested-containers-v03-opt-in) |
| JPEG (baseline, default) | v0.4 / #82 | implemented | Entropy re-encoding with optimal Huffman tables; exact DCT-coefficient comparison plus independent V1 pixel check; markers preserved | typically 1–3 %, sometimes 0 | high | [§4.7](guarantees.md#47-jpeg--v04-baseline-default) |
| TIFF | v0.7 | implemented | Deflate strip recompression, or Deflate for uncompressed strips; tags, entry order and byte order untouched | 5–30 % on uncompressed scans; 0–5 % on already-Deflate ones; nothing for LZW or `FillOrder 2` | high | [§4.8](guarantees.md#48-tiff-classic-baseline-strips--v07) |
| zlib (`.zlib`, `.zz`) | v0.9 | implemented | Recompress the DEFLATE stream; header and Adler-32 preserved byte for byte | 0–10 %, depends on the level that wrote the file | medium | [§4.10](guarantees.md#410-zlib-rfc-1950--v09) |
| FITS (opt-in) | v0.14 / #59 | implemented, opt-in (`fits` + `--fits-tile`) | Uncompressed image HDU → tile-compressed `BINTABLE` (`GZIP_1`/`GZIP_2`, one tile per row); other HDUs copied verbatim | 14/14 reference `funpack -C` round trips and 20/20 exact HDU checks at `c69d25e`; full admission remains open ([report](https://github.com/RUdolf1517/tzim/pull/91#issuecomment-6545587417) · [status](measurement-status.md)) | high for the measured subset | [§4.12](guarantees.md#412-fits--tile-compressed-image-hdus-v014-opt-in) |
| FLAC (opt-in) | v0.15 / #79 | implemented, opt-in (`flac`); not full admission | Re-encode supported audio with flacenc; verify exact PCM, STREAMINFO and remapped seekpoints with independent Claxon; metadata retained unless stripped | 23/30 valid rows optimized, 744,570 B saved at `5967e318`; sample only ([status](measurement-status.md)) | high for the measured subset | [§4.9](guarantees.md#49-flac--frame-re-encoding-79-non-default-opt-in) |
| PDF (default) | v0.15 / v1.0 / #80 | implemented, default since v1.0.0 | Recompress only eligible FlateDecode streams; preserve object IDs/order, xref, object streams and non-target bytes; no repacking | Median 0.08 % of the file on the broad audit; >1 % for ~30 % of accepted files; tens of percent on weakly compressed streams; 0 % on scans ([audit §9](pdf-audit.md#9-the-measurement-method-corpus-and-the-rule-that-is-fixed-in-advance)). The #57 fixed sample remains a refusal under its pre-registered rule | high for the narrow subset | [§4.11](guarantees.md#411-pdf--flatedecode-recompression-80-default) |

### Implemented, not in the default build

The default binary carries the default feature set. These handlers exist in the repository and are candidates
for the main build:

| Handler | Feature | Measured cost | Evidence | Blocker |
| --- | --- | --- | --- | --- |
| FITS | `fits` + `--fits-tile` | +36 KiB | 14/14 `funpack -C` round trips, 20/20 exact HDUs at `c69d25e` | size; per-run consent; full admission open |
| FLAC | `flac` | 836,384 B feature-only | 23/30 fixed rows, 744,570 B saved at `5967e318` | narrow corpus; three extra crates |

A build includes a handler only when its feature is named; FITS also needs `--fits-tile` at run time. PDF is in
the default set from v1.0.0 and is dropped only by `--no-default-features` or a narrower feature list. Commands,
feature-only builds and the `--list-formats` / `--capabilities` check are in [building.md](building.md). A binary
without the feature reports `skipped` with `this build has no <format> handler`.

### ZIP-based formats covered by the ZIP handler

`.zip`, `.jar`, `.war`, `.ear`, `.apk`, `.aab`, `.docx`, `.xlsx`, `.pptx`, `.odt`, `.ods`, `.odp`, `.epub`,
`.cbz`, `.whl`, `.nupkg`, `.xpi`, `.ipa`, `.love`, `.vsix`, and anything else that is structurally a ZIP
file. Structurally safe to rewrite does not mean accepted: `.apk`, `.aab`, `.ipa`, `.vsix` and OOXML/ODF
documents usually carry signatures or signing metadata, and the signed ones are refused by the checks
below.

A refused archive is reported as `skipped`, left untouched, and does not fail the run; corrupt archives are
reported as `failed`. Two categories are deliberately refused, because a byte-level rewrite would silently
invalidate them:

- **Signed archives** — JAR/APK signatures (`META-INF/*.SF`, `*.RSA`, `*.DSA`, `*.EC`, APK signing block).
  The bytes would be preserved according to the contract while the artifact stopped being verifiable. That
  is exactly the kind of technically-true-but-practically-false claim this project exists to avoid.
- **APK alignment** — zipalign stores absolute offsets in extra fields; rewriting the archive invalidates
  them. Unsigned APKs are the only safe subset, and the signature check already catches most real APKs.

---

## 3. Expected gains, honestly

Two independent data points, both from the stage-1 analysis:

- **Already-optimized files.** On 17 real PNG icons shipped by a Linux distribution, recompression with the
  best of {same filters, re-selected filters} at `zlib -9` gave a **median gain of 1.2 %**; 10 of 17 files
  shrank at all, and 7 were larger than the original with every candidate, so the correct outcome was "leave
  it alone".
- **Unoptimized files.** Public benchmarks of comparable tools report 15–45 % reductions on PNGs exported
  from editors, and Zopfli adds roughly 1–5 % on top of `zlib -9` at 10–100× the CPU cost.

Consequences for the design, all of which are implemented rather than advertised:

1. Tzim always computes several candidates and keeps the smallest — never "apply level N and hope".
2. Tzim never writes a candidate that is not strictly smaller — or, with `--strip-metadata` and nothing to
   remove but a timestamp, one that is the same size. Never a larger one.
3. Zopfli is opt-in (`--zopfli`), because on already-compressed files it costs minutes and buys little.
4. Documentation must not promise large savings. **Tzim's value is breadth, trust and a small binary, not
   the best possible ratio for PNG** — for that, `oxipng -o max` is a better tool and is named as such.

---

## 4. Admission criteria for a new format

A format may be added only when the pull request contains all of the following:

1. **A contract** in [guarantees.md](guarantees.md): what is preserved byte-exactly, what may change, and
   the guarantee class.
2. **A verification routine** that is independent of the writer, using either a third-party decoder or a
   separately written reader.
3. **Detection** by content with strict structural validation and explicit size limits.
4. **A refusal list**: every construct the handler does not fully understand causes a refusal, not a
   best-effort rewrite.
5. **A fixture corpus** covering valid, edge-case, and corrupted samples, committed with provenance and
   licence information.
6. **Tests** proving the contract, including at least one case where the candidate must be discarded.
7. **A measured size cost**: the binary-size delta of the new format, recorded in
   [size-budget.md](size-budget.md).
8. **A dependency review** if new crates are required, following
   [dependencies.md](dependencies.md).
9. **Documentation**: README table, this matrix, and the known limitations.
10. **An honest note about expected gains**, including when the answer is "usually nothing".

If any item is missing, the format stays out. There is no "experimental support" tier.

---

## 5. Refused formats and candidates

Refusal is policy until the owner authorizes a follow-up. FLAC is implemented as a non-default feature; PDF is
in the default build from v1.0.0, and both remain narrower than full admission (see the matrix in §2). A
candidate stays out until it meets §4.

### 5.1 Refused

| Format | Why |
| --- | --- |
| **PDF constructs outside the accepted subset** | The default handler recompresses only eligible FlateDecode streams; encrypted, signed, linearized, incrementally updated and unsupported-xref files are refused, and repacking is forbidden. #57's fixed sample remains a refusal under its pre-registered rule. See [PDF audit §11](pdf-audit.md#11-pr-84-follow-up--57-fixed-21-output-sample). |
| **AVIF / HEIC / JPEG XL** | Encoders exist (`ravif`, `gamut-jxl`), but shrinking them means re-encoding pixels, which is a format change (G2) or a lossy path. HEIC also carries patent constraints; `jxl-encoder` is AGPL/commercial. |
| **MP4 / MOV / MKV / WebM / AVI** | Savings require metadata removal or re-muxing, which changes data; re-encoding is lossy. |
| **MP3 / AAC / Opus / Vorbis** | Nothing to gain without lossy re-encoding; moving ID3 tags changes bytes and risks data. |
| **HTML / CSS / JS / SVG / XML / JSON** | "Optimization" means minification: removing comments, whitespace and redundant constructs is information removal. SVGZ is supported through the gzip layer. |
| **BMP / WAV / TXT / raw data** | No internal compression; shrinking them means changing format. |
| **7z / RAR** | 7z needs a container/header rewrite, not just a better codec; RAR is proprietary. |
| **Raw DEFLATE** | No header, trailer or signature; recognising it would mean decompressing every input and accepting whatever parses. |
| **Brotli** | No signature; recognition would be a guess. |
| **WOFF2** | No pure-Rust encoder; the format is Brotli plus a glyph transform, and the gain is small. |
| **Office binary formats (.doc, .xls, .ppt)** | Compound File Binary containers with in-place structures; OOXML successors are ZIP files and are covered by the ZIP handler. |
| **SQLite databases, mailbox files, disk images** | In-place page structures; any rewrite is a different operation with its own semantics and failure modes. |

A "no" here is not a judgement about other tools. Several are optimized well by specialized tools that accept
metadata loss or format changes. Tzim does not.

### 5.2 Candidates under evaluation

These are not supported. They are listed so the reason is explicit and the queue is visible.

| Format | Evidence | Blocker / next step |
| --- | --- | --- |
| **Zstandard (`.zst`)** | Best structural fit: magic `28 B5 2F FD`, optional XXH64, flat frames/blocks; 10–30 % between levels 3 and 19 (estimate). | Pure-Rust `mzstd` and `ruzstd` exist, but `mzstd` needs Rust 1.89 (project floor is 1.88); size and corpus gain are unmeasured. Opt-in feature and spike first. |
| **ICO / CUR: DIB → PNG** | Large gain on uncompressed icons; reuses the existing PNG engine. | Needs a pixel/alpha/AND-mask/hotspot contract and fixtures at 1/4/8/24/32 bpp. |
| **TIFF: LZW / PackBits → Deflate** | 5–20 % on older scans (estimate). | `weezl` covers LZW; PackBits is small. Predictor and `FillOrder` rules must stay strict. |
| **DICOM** | Audited; contract in [guarantees §4.13](guarantees.md#413-dicom--contract-written-not-implemented). Tier 1 is 1–5 %; Tier 2a is 20–40 % but changes the transfer syntax. | Measurement not run; Tier 2a would need `--dicom-deflate`. |
| **xz** | `lzma-rust2` supports XZ encode/decode. | Gain is small because files are usually near their ceiling; filters and check types add surface. |
| **bzip2** | `crabz2` is a pure-Rust encoder/decoder. | Gain is near zero on `-9`; the `bzip2-1.0.6` licence is not in the allow-list. |
| **LZ4 frame** | `lz4_flex` has no high-compression mode; `oxiarc-lz4` does but is young. | No mature pure-Rust HC encoder; without HC, recompression gains little. |
| **WebP lossless** | `image-webp` encodes and decodes lossless. | The encoder is weaker than libwebp; measure before claiming a gain, and preserve ICC/EXIF/XMP/ANIM. |
| **WOFF1** | zlib-compressed tables; niche. | Small gain; WOFF2 is the format that matters. |
| **GIF** | `gif` and `weezl` are pure Rust. | Gain is a few percent at most; extensions, disposal and transparency add risk. |

`zstd` is the first candidate to measure. ICO and TIFF are extensions of existing handlers, not new formats, and
can ship without a new dependency.

---

## 6. Nested processing policy

`--nested` is opt-in and off by default, because it changes what a file contains inside, which is a larger
promise than most users expect.

When enabled:

- only formats with a contract are optimized inside an archive;
- the parent contract is checked as usual, and each child must pass its own verification independently;
- a child that fails is kept unmodified;
- `--max-depth` (default 3) and `--max-uncompressed` bound the work and protect against decompression bombs;
- a signed archive is never opened for nested processing (it is refused as a whole).

---

## 7. Priority rationale

Why the order in the roadmap is PNG → gzip → ZIP → ICO/APNG → JPEG:

1. **PNG** is the format with the largest realistic average saving and the most mature verification story.
2. **gzip** is nearly free once DEFLATE support exists and covers `.gz`, `.tgz` and `.svgz`.
3. **ZIP** is the highest-value container after PNG, and one parser covers a dozen popular formats — but its
   contract is the hardest to get right, so it ships after the replacement pipeline is proven.
4. **ICO and APNG** reuse the PNG engine and add coverage cheaply.
5. **JPEG** is the most common image format, but the gain is small and the codec risk is the highest. It
   shipped last with pixel-level verification; #82 later admitted that verified baseline subset to the
   release default within the unchanged binary-size ceiling.

PDF is one of the most common document formats, and the handler has a measured gain, so it joined the default
build in v1.0.0. It stays bounded to byte-preserving FlateDecode recompression; the forbidden repack is where
the large percentages would come from, and it remains out of scope. See
[guarantees §4.11](guarantees.md#411-pdf--flatedecode-recompression-80-default).
