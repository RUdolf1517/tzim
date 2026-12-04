# Roadmap

Related: [formats](formats.md) · [guarantees](guarantees.md) · [testing](testing.md)

The roadmap is ordered by *risk*, not by popularity. A format ships only after the pipeline that protects
the original file is proven, and each release adds exactly one format family.

Estimates are person-days for one experienced Rust developer, including tests and documentation. They are
planning aids, not commitments.

---

## 1. Decisions already made

| Decision | Choice | Why |
| --- | --- | --- |
| Scope | Maximum coverage of *popular* formats, delivered in families | breadth is a product requirement, but each format multiplies the verification surface |
| Zopfli | opt-in (`--zopfli`) | on already-optimized files the gain is small and the CPU cost is 10–100× |
| ZIP implementation | own surgical rewriter | a library writer cannot guarantee byte-level preservation of extra fields, order and prefix |
| Documentation language | English only | the project is intended for external open-source use |
| Losslessness | one invariant, no opt-out | the entire value proposition |
| Verification | always independent of the writer | a bug in the writer must not be able to confirm itself |
| zlib false positives | a *weak* signature never produces `failed`; a stream that decodes nothing is `unsupported`, a stream that decodes and then breaks stays `failed` | keeps the exit code honest for a directory of unrelated files without losing the corruption signal (O1) |
| Memory | enforce a computed budget (`--jobs` × the decoded size a file can need) and `skip` above it | the current limit counts files, not bytes, so it does not bound anything (O2) |
| Binary size | drop `indicatif`/`console` and draw the progress line by hand before cutting any format or `--zopfli` | 92–96 KiB on every row, and it cancels one promise instead of several (O3) |
| Traceability | `T-FS-*` and `T-STRIP-*` rows exist only for tests that exist | a row without a test is how `testing.md` drifted in the first place (O5) |
| `verify` semantics | byte, structure and pixel comparison, stated as such; no semantic model is claimed | cheaper, honest, and it is what the code does (O7) |

---

## 2. Releases

**Read the status notes as history, not as a description of the binary you have.** Each one was written when
that release shipped, and it keeps the numbers of that release: the test counts, the sizes and the corpus
figures below are frozen at the version they belong to. Today's numbers are in CI — the `size` job prints the
real binary, `corpus` prints the real-file totals — and in [benchmarks](benchmarks.md). A note that disagrees
with the tree is a historical note, not a lie, as long as it says which release it describes.

### v0.1 — foundation, PNG, gzip

**Contents**

- CLI as specified in [cli.md](cli.md), including `--dry-run`, `--json`, exit codes and deterministic
  ordering.
- Input collection: multiple files and directories, recursion, dedup, symlink and hard-link policy,
  include/exclude filters, size limits.
- The safe replacement pipeline from [safety.md](safety.md), including metadata preservation, `fsync`, atomic
  rename, temporary-file guards and concurrent-modification detection.
- Bounded worker pool using `std::thread::scope` and a channel.
- PNG handler: IDAT recompression, filter re-selection for non-interlaced images, optional Zopfli.
- gzip handler: header-preserving DEFLATE recompression.
- Independent verification for both formats.
- Test suite, fixture corpus, failure-injection hooks, CI on three platforms, size measurement.

**Status (v0.1, kept as history):** implemented. That milestone shipped with 41 unit and 21 integration
tests, a clean clippy run with `-D warnings`, and an 832 KiB static musl binary. The numbers describe v0.1,
not the current tree: the suite now spans unit, integration and packaging tests, whose counts depend on
feature set and target ([testing](testing.md)); the current binary is measured by CI against the 1,196,032-byte
ceiling ([size budget](size-budget.md#1-budget)). The
remaining-work list of that milestone — committing `Cargo.lock`, publishing artifacts, filling the benchmark
rows — was closed before v0.2.

**Gate**

- `T-PNG-*` and `T-GZ-*` pass in CI on Linux, macOS and Windows;
- every failure mode in [safety §5](safety.md#5-failure-modes) has a test;
- the binary is measured, and the provisional budget is replaced with measured numbers;
- `docs/benchmarks.md` exists with a first honest comparison against oxipng, optipng, zopflipng and gzip.

**Estimate:** 6–9 days. **Risk:** medium — the cross-platform replacement semantics are the hard part.

### v0.2 — ZIP family

**Contents**

- ZIP reader/rewriter with the contract in [guarantees §4.3](guarantees.md#43-zip--v02).
- Safety detectors: signed archives, ZIP64, multi-disk, encryption, unknown methods, prepended stubs,
  decompression-bomb limits.
- `--max-uncompressed`, `--max-ratio`.
- Corpus covering ODF/EPUB, data descriptors, duplicate and non-UTF-8 names, and every refusal case.

**Status:** implemented. The rewriter, the refusal detectors and the verification are in place, with 13
integration tests covering deflate, stored entries, data descriptors, non-UTF-8 names, signed JAR/ODF/APK,
ZIP64, encryption, truncation, corrupt CRCs, bombs and already-optimal archives. Binary size grew by 36 KiB
with no new dependency lines.

**Gate**

- `T-ZIP-01` … `T-ZIP-12` pass;
- signed and ODF archives are provably untouched (hash comparison);
- fuzz targets run clean for the parsers;
- size delta recorded.

**Estimate:** 6–8 days. **Risk:** **high** — metadata fidelity and signatures.

### v0.3 — ICO, APNG, nested containers

**Contents**

- ICO/CUR handler reusing the PNG engine.
- APNG frame recompression.
- `--nested` (off by default), `--max-depth`, `--formats`.
- Composition rules: a failing child is stored unmodified; the parent still has to verify.

**Status:** implemented. APNG frames are recompressed without changing chunk counts or sequence numbers;
ICO/CUR reuses the PNG engine and copies bitmap entries verbatim; `--nested` optimizes supported files inside
ZIP entries with a depth limit, and a child failure can never fail the parent. 9 new integration tests.

**Gate**

- `T-ICO-*`, `T-APNG-*`, `T-NEST-*` pass;
- bomb and depth limits tested;
- signed archives rejected before any nested work.

**Estimate:** 4–6 days. **Risk:** medium.

### v0.4 — JPEG (opt-in at the time) — **implemented**

**What shipped**

- Baseline sequential (`SOF0`, 8-bit, one interleaved scan), including files with restart intervals.
- Entropy-only re-encoding: every DCT coefficient is decoded and re-encoded with optimal Huffman tables;
  every marker is copied as a raw segment, including Exif, ICC, `COM`, `DRI` and the bytes after `EOI`.
- Safe Rust, no new dependency and no `unsafe` — the entropy codec is part of this repository.
- Enabled only by `--formats jpeg`; the same flag narrows the other handlers and nested children.

**Scope changes against the original plan**

- **Progressive files are refused, not optimized.** Successive approximation and spectral selection are
  the most error-prone part of the format, so v0.4 covers baseline only and reports `skipped` with a
  precise reason. Progressive support is deferred and is not advertised.
- The same applies to arithmetic coding, lossless (SOF3), hierarchical, 12-bit and SOF1 files.
- **Verification compares DCT coefficients, not pixels.** Coefficient identity implies pixel identity, so
  the guarantee is strictly stronger, and it does not need a second decoder. The residual risk — that a
  shared encoder/decoder bug passes both — is stated in the contract.

**Gate status**

- `T-JPG-01` … `T-JPG-09` are covered by nine integration tests and eight unit tests (including a
  4 000-case property test of the table generator).
- The corpus gate is met, one release later: 572 real images from four pinned upstream archives run
  through the binary in CI, with any new failure, any verification failure and any second-pass rewrite
  treated as a build break. See [testing](testing.md#real-file-corpus) and
  [benchmarks](benchmarks.md#31-the-real-file-corpus).
- Fuzzing is in CI too: `fuzz/` holds two `cargo-fuzz` targets, one of them the entropy reader, and a
  sixty-second-per-target smoke run gates pull requests that touch the parsers.

**Risk:** **high** — this is the most bug-prone codec in the project.

### v0.5 — the interface, corrected — **implemented**

**What shipped**

- The path is the command: `tzim photo.png`, `tzim ./photos -r`, `tzim . -r --dry-run`. The `optimize` verb
  is accepted and silently stripped for 0.1–0.4 compatibility, so no script breaks, but nothing documents
  it any more.
- `-i` / `--info`, `--list-formats` and `--check-deps`: information without a path, exit `0`, no side
  effects. `--check-deps` answers "none" — the binary shells out to nothing.
- The README and `docs/cli.md` were rebuilt around that shape, with install channels, dependency
  expectations and the guarantees in one place.

**Why it is a release and not a patch**: removing a subcommand is observable, so the minor version moves.
No handler changed, no byte of output changed, and every guarantee in the tables is the same object it
was in 0.4.3.

### v0.6 — narrowing the build, and metadata on request — **implemented**

**What shipped**

- One feature per handler (`jpeg` and `ico` were the missing two), and a CI matrix that measures what each
  one costs instead of asserting it. A `png,gzip` build is the smallest useful optimizer; the published
  binary is unchanged in content.
- `--strip-metadata`, with a per-format list, its own guarantee class (G4) and a fuzz target. The flag
  exists because users otherwise reach for a tool that strips silently; here it is explicit, printed on
  every line it rewrites, and it never touches colour-defining chunks.
- The verification model was documented honestly: JPEG and ZIP verify with code from this repository, and
  the document now says so, along with what that cannot catch.

**Why the version moves**: a new flag and a changed feature set are observable, even though no default
build behaves differently.

### v0.7 — TIFF, classic and strips — **implemented**

**What shipped**

- A classic-TIFF handler that rebuilds the file deterministically — header, IFD, out-of-line values, strips —
  and then proves the rebuild: every entry is compared as a *resolved value* (so a moved value still
  compares equal), and every strip is inflated and compared byte for byte.
- Uncompressed strips become Deflate; Deflate strips are re-compressed and keep whichever result is smaller.
  `Compression` is the only tag whose value may change, and verification allows exactly the two transitions
  that are still lossless.
- The accepted subset is narrow on purpose: classic `42` only, one IFD, strips not tiles, interleaved
  samples, no predictor, `Compression` in {none, Deflate}. LZW is refused rather than re-emitted by an
  encoder this repository would have to write and could not verify. BigTIFF, tiles, separate planes,
  predictors, EXIF/GPS sub-IFDs and unknown *out-of-line* tags are refused with a reason; unknown tags that
  fit in the entry itself are copied untouched.
- `--strip-metadata` removes the textual tags only ([cli §2](cli.md#2-options)), and the acceptance
  rule stays "never larger".

**Why the version moves**: a new format is observable. The binary grows by roughly 10 KiB, measured in
[size-budget](size-budget.md) like every other handler.

### v0.8 — the terminal, and a contract for FLAC — **implemented**

Nothing here changes a byte of output:

- colour and a progress line, both off unless a terminal is attached, with `--color`, `--no-color`,
  `--no-progress`, `NO_COLOR`, `CLICOLOR` and `CLICOLOR_FORCE` honoured ([cli §10](cli.md#10-colour-and-progress));
- clustered short flags (`-rq`) and attached values (`-j4`), a usage line on usage errors, and a closed
  stdout pipe that exits quietly instead of aborting ([cli §11](cli.md#11-conformance-with-cli-conventions));
- the FLAC **contract**: [guarantees §4.9](guarantees.md#49-flac--frame-re-encoding-79-non-default-opt-in); the opt-in handler shipped in v0.15.0
  and the [audit](flac-audit.md) behind it.

### v0.9 — zlib, and the end of the format queue — **implemented**

- **zlib (RFC 1950)** joins the handlers: recompress the DEFLATE stream, keep the two header bytes and the
  Adler-32 verbatim ([guarantees §4.10](guarantees.md#410-zlib-rfc-1950--v09)). No new dependency — `flate2`
  was already there, and the Adler-32 is twelve lines of arithmetic.
- **Raw DEFLATE is refused**, not deferred: a bare DEFLATE stream has no signature, so recognising one would
  mean guessing ([formats §5](formats.md#5-refused-formats-and-candidates)).
- **FLAC is refused after measurement** ([flac-audit §7](flac-audit.md#7-decision-refused-and-the-measurement-behind-it)):
  0.4 % on musical material, 0 % on files already written at `flac -8`, for ~150–300 KiB of binary.

### v0.10 — the claims around the code — **implemented**

No handler changed and no byte written by the program is different. This release is about the sentences
around the code that had stopped being true:

- **CI is what [testing §4](testing.md#4-continuous-integration) says it is.** `msrv` (1.88.0), `fmt`, `deny`
  (with a real `deny.toml`) and `audit` exist; every build runs `--locked`, which
  [dependencies §6](dependencies.md#6-supply-chain) had been promising since the first release; the
  `lockfile` job actually pushes, and [testing §4.2](testing.md#42-the-two-jobs-that-write-to-the-branch)
  explains why two jobs write to the branch.
- **The benchmarks are re-measured**, including the TIFF and zlib rows that the v0.4-era table predated, and
  recorded with the run id ([benchmarks §3.2](benchmarks.md#32-against-the-established-tools)).
- **The progress line is `indicatif`**, at the user's request: a spinner for one file, a clock, a bar and a
  counter for a batch ([cli §10](cli.md#10-colour-and-progress)). It is the first dependency granted since
  v0.1 and the only one not behind a feature ([dependencies §2.9](dependencies.md#29-indicatif--added-in-v010-removed-in-v013)).
- **The README fits on one screen**: badges, five lines, the format table, and the pitch — contract and
  refusal — where a stranger reads it first.

### v0.11 — distribution — **implemented**

The format queue is empty, so this release is about the path from `curl` to a working tool rather than about
what the tool can read:

- **`install.sh` verifies its download** against the release's `SHA256SUMS`, runs the installed binary before
  reporting success, and aborts on a mismatch instead of falling back to a source build that would hide it.
  `TZIM_BASE_URL` points it at a mirror, with the same check.
- **A Linux ARM64 binary** and ARM64 `.deb`/`.rpm` packages: ARM servers and single-board computers stop
  needing a toolchain.
- **A manual page and three completions**, installed by the packages and the formula, with
  `tests/packaging.rs` failing when they drift from `--help`.
- **Two CI jobs that test packaging**, not just code: `cargo package` builds the crate as crates.io would
  receive it, and the `installer` job installs the published release and then proves a doctored archive is
  refused.

### v0.12 — the audit, answered — **implemented**

An independent audit of 0.10.0 and 0.11.0 produced twenty-three issues. The release answers them, and the one
behaviour it changes is a defect:

- **The equal-size candidate stops being an internal error** (#26, #44): one predicate, `formats::size_ok`,
  used by the pipeline, the verification dispatcher and both fuzz targets.
- **The verifiers are tested** (#43): `tests/verification.rs` gives every one of them a candidate that must be
  refused.
- **Documents and code agree in the same release**: [guarantees §3.1](guarantees.md#31-what-verified-actually-compares--and-what-it-does-not)
  says what "verified" compares, [safety §1](safety.md#1-algorithm) is the algorithm that runs, and
  `T-FS-*` / `T-STRIP-*` rows are in [testing §2](testing.md#2-traceability) with the test behind each one.
- **Seven traceability rows that had no test have one**; three say so in the row and give the reason (#49).

The tag was cut from `main` after those tests failed before the fix and passed after it.

### v0.12.1 — the first patch after the audit — **implemented**

- **A coincidental zlib header stops failing the run** (#52): nothing decoded is `unsupported` with exit `0`;
  a stream that decoded bytes and then broke is still `failed` with exit `1`.
- **The winget channel is gone** (#56). It never distributed anything — the package was never submitted — and
  Windows installs from the release zip now, which is the path that always worked.
- **The last three traceability rows are closed** (#49): `T-PNG-04` needed Adam7 in the fixture builder,
  `T-APNG-05` needed a frame-sequence check that did not exist, and `T-NEST-04` was deleted because the budget
  it described does not exist.
- **`T-FS-11` … `T-FS-16`** (#35): a FIFO, a device node, a full disk, a symlink cycle, a read-only directory
  and a 70-level tree. The cycle test disproved an earlier `cli.md` sentence: that release relied on the
  kernel's `ELOOP`; the current traversal also deduplicates visited directory identities (`src/detect.rs`).

### v0.13 — bytes, a line, and a second opinion — **implemented**

The six issues 0.12 opened against itself, and the first release since v0.1 that removes a dependency:

- **A memory budget** (#51, owner decision O2-D): the limit counts bytes rather than files, and a file above it
  is `skipped` with a reason instead of being read — checked before `fs::read`, with the verification buffers
  in the arithmetic ([safety §7.1](safety.md#71-memory--an-enforced-budget)).
- **`indicatif` is gone** (#53): the progress line is 250 lines of `src/progress.rs` again, 96 KiB lighter and
  *better* — a 64-position bar, a rate over the last eight completions, an ETA that waits for evidence, and
  clipping by display width ([cli §10](cli.md#10-colour-and-progress),
  [dependencies §2.9](dependencies.md#29-indicatif--added-in-v010-removed-in-v013)).
- **A JPEG decoder nobody here wrote** (#39): `jpeg-decoder` verifies both sides of an accepted candidate,
  which closes the symmetric-codec hole [guarantees §2.6](guarantees.md#26-verification-independence) had been
  describing since v0.4. At the v0.13 decision, the condition was that the binary not grow past 1 049 440
  bytes; the ordinary-profile measurement was **+118 784 bytes**, more than the 96 KiB the progress line gave
  back. The v0.13 release therefore kept the condition: `jpeg-v1` existed and CI tested it, but it was not in
  that release's default, and JPEG remained opt-in behind `--formats jpeg`.
  **This paragraph records the v0.13 decision, not the current policy.** The dependency-specific `opt-level =
  "s"` build measured 1 082 208 bytes, 32 768 over the then-current 1 049 440-byte limit; the owner later
  explicitly superseded that old size condition in #82. The v0.13 rationale and measurements remain history,
  while the #82 status below records the authorized default and its unchanged new ceiling.
- **The check that lives in CI** (#54): Pillow, stdlib `zlib` and `zipfile` compare every accepted candidate
  with its original, at the strongest level each offers, and a self-test mutates one candidate per run to
  prove the gate can fail ([testing §3](testing.md#the-third-party-decoder-job)). It found a defect on its
  first run: five Pillow TIFFs with `FillOrder 2` were being compressed into files libtiff cannot decode, and
  the writer now refuses them ([guarantees §4.8](guarantees.md#48-tiff-classic-baseline-strips--v07)).
- **The three coverage gaps** (#36): `tiff` and `zlib` in the fuzz build, seeds for `strip`, zlib in the
  corpus, and a baseline for the refused set — the assertion `testing.md` had been claiming since 0.10.
- **The 0.12.1 errata** (#62): the size job's own line confirms the binary did not move and the tarball deltas
  are packing; the zlib note stops claiming more than the decoder knows
  ([size-budget §1](size-budget.md#errata-the-v0121-same-size-claim)).

The tag is cut from `main` only after each test fails before its fix and passes after it.

### v0.14 — opt-in FITS and reproducible validation — **implemented**

- **FITS behind two switches** (#70): the `fits` feature is outside the default release build and the
  transformation requires `--fits-tile`; every non-target HDU is copied and non-smaller candidates are refused.
- **External and reproducible checks** (#71/#72): candidate-specific astropy and HEASARC gates, controlled
  refusals, full-SHA corpus identities and retained measurement reports. Their exact run and evidence limits
  are in [measurement status](measurement-status.md).
- **Scope stated without a stability shortcut**: historical FITS figures are not release/performance evidence;
  the current differences, unavailable Zopfli cells and supplemental samples remain disclosed. This release
  does not claim full FITS or PDF admission.

### v0.15 — baseline JPEG and evidence-bounded opt-in formats — **implemented**

The #84 implementation and reviewed measurements form the v0.15.0 release scope. The table records the v0.15
review snapshot at `ce31ac81`; later exact-head reruns at `5967e318` are linked from [formats §2](formats.md#2-format-matrix).

| Issue | v0.15.0 scope / disposition | Evidence and limits |
| --- | --- | --- |
| #82 — default JPEG V1 | Eligible baseline sequential JPEG is in the release default with independent pixel verification; `--formats` narrows the allowlist and is not a JPEG opt-in | The v0.15.0 stripped-musl ceiling was **1,082,208 bytes**; 1.0.0 raises it to 1,196,032 bytes for PDF. Exact-head size/performance reports are source-SHA-specific; do not carry them to another SHA. Progressive JPEG is not supported or claimed. |
| #79 — FLAC re-encoding | Implemented behind the non-default `flac` feature | At reviewed SHA `ce31ac81b968f8d9e727ea6a5d4fc43c5abb2a60`, 23 of the fixed 43 rows were optimized; all 23 passed `flac --test`, `metaflac`, exact PCM and STREAMINFO-MD5 checks; 744,570 bytes saved. This sample is not full format admission. See [FLAC audit](flac-audit.md) and [exact-head report](https://github.com/RUdolf1517/tzim/pull/84#issuecomment-6524900373). |
| #80 — narrow PDF FlateDecode | Implemented behind the non-default `pdf` feature, separately authorized from #57 | Preserves existing `/ObjStm` bytes; repacking remains forbidden. It does not change #57's refusal and is not full PDF admission. |
| #83 — FITS confirmation | A direct single-file TTY `--fits-tile` run verifies a staged candidate before default-No confirmation; only Yes installs it | Noninteractive, JSON, batch, nested and dry-run paths do not prompt; the flag remains explicit consent there. |
| #57 — PDF measurement | Original pre-registered threshold applied; **refused after measurement** | At reviewed SHA `ce31ac81b968f8d9e727ea6a5d4fc43c5abb2a60`, all 21 outputs were retained; 18 were accepted for the measured subset and three were refused as `incremental_update`. Accepted-subset `faithful_pct` median was 0.00034122090736326286% (Q1 0%, Q3 0.205778828129944%; 72.22% positive), below the 1% refusal bar. See [exact-head report](https://github.com/RUdolf1517/tzim/pull/84#issuecomment-6525030959) and [PDF audit §13](pdf-audit.md#13-pr-84-exact-head-57-rerun-at-5967e31). This is not an admission result. |
| #59 — FITS measurement | Corrected reader mode; threshold **applied only for opt-in `--fits-tile`** | The `ce31ac81b968f8d9e727ea6a5d4fc43c5abb2a60` 0/14 result is a historical padded-comparator outcome, not the current candidate-content verdict. At exact SHA `c69d25e377215031dee2f2245afc967604423ae9`, the fixed 14/14 reference candidates passed; the unchanged rule is applied for opt-in `--fits-tile` only. Full FITS admission remains open; the ROSAT permission/no-payload boundary is unchanged. See [c69 exact-head report](https://github.com/RUdolf1517/tzim/pull/91#issuecomment-6545587417) and [FITS audit §15](fits-audit.md#15-current-exact-sha-rerun-at-c69d25e). |
| #78 — full-scope HEASARC evidence | Exact final-SHA full-scope run with bundle is a release gate | Its requested and checked-out identities and raw per-file evidence must be reviewed from that release candidate's run. Passing a fixed sample or this gate does not establish full FITS admission. |

### v0.16 — capabilities, packaging and reliability — **implemented**

No format admission changed. FLAC, PDF and FITS remain non-default.

- **v0.16.0:** `--capabilities` and JSON result schema 2; Windows x64 per-user installer and local winget manifests.
- **v0.16.1:** STORE-only ZIP fast path; single-pass paired zlib verification; pinned installer fallback; exit-code
  precedence; bounded Windows replacement retry.
- **v0.16.2:** documentation, lockfile and ZIP measurement fixes.
- **v0.16.3:** progress ETA smoothing; TIFF/FITS decompression caps; TIFF geometry checks; PNG buffer reuse.

### v1.0 — PDF in the default build — **implemented**

- **PDF is a default handler from v1.0.0.** The bounded #80 FlateDecode recompression now ships in the release
  default because PDF is one of the most common document formats and the handler has a measured gain: median
  0.08 % of the file on the 2,208-file audit, more than 1 % for about 30 % of accepted files, and tens of percent
  on weakly compressed streams. Scans and already-tight files gain nothing. The #57 fixed sample remains
  **refused after measurement** under its pre-registered rule; that result and the 20.1 % forbidden-repack
  comparator are unchanged. The handler still preserves object IDs/order, xref structure and `/ObjStm` bytes,
  and it does not repack.
- **The size gate moves with the feature.** The default binary measures 1,190,088 bytes locally on
  `x86_64-unknown-linux-musl` (1,074,760 without PDF, +115,328), and the owner-authorized 1.0.0 ceiling is
  1,196,032 bytes. FITS and FLAC remain non-default. See [size budget](size-budget.md#100-default-with-pdf--local-measurement-2026-12-04).
- **No other format admission changed.** The FLAC, FITS and JPEG boundaries described below remain in force.

See [CHANGELOG](../CHANGELOG.md) and [releases](releases.md).

### Separate follow-ups, candidates and measurement limits

The v0.15.0 format implementations remain bounded subsets, not full-format admissions or universal stability claims.
FITS stays out of the default feature set and requires both `--features fits` and `--fits-tile`; FLAC stays a
non-default opt-in feature. PDF is in the default build from v1.0.0 but remains the same bounded subset. Build
commands for all three are in [building.md](building.md). Baseline JPEG is the supported sequential subset only;
progressive JPEG is not claimed.

| Candidate | State | Why / remaining boundary |
| --- | --- | --- |
| FLAC | Non-default opt-in #79 implementation; broader admission remains open | The fixed 43-row sample at reviewed SHA `ce31ac81b968f8d9e727ea6a5d4fc43c5abb2a60` optimized 23 rows and saved 744,570 bytes; all 23 passed external tools, PCM comparison and STREAMINFO-MD5. Feature-only build: 836,384 B. Sample evidence only; see [measurement status](measurement-status.md). |
| WOFF2 | Refused | No pure-Rust encoder; the format is Brotli plus a glyph transform, and the gain is small. |
| FITS full-admission follow-up | Open; outside the v0.15.0 opt-in release | The handler remains behind the non-default `fits` feature and `--fits-tile`; the feature costs +36 KiB. The corrected #59 path uses `funpack -C` and an external integer-only positive control; structured mismatches are retained. Full admission is not claimed. See [FITS audit §12](fits-audit.md#12-corrected-59-reader-mode-protocol). |
| DICOM | Audited; contract written; measurement not run | The 5,189-entry dictionary is needed by one of three tiers. The cheap tier recompresses a dataset already using raw DEFLATE (no checksum); the thresholds are fixed in advance in [DICOM audit §8](dicom-audit.md#8-the-measurement-and-the-rule-fixed-in-advance). |
| PDF | Default #80 implementation from v1.0.0; #57 fixed sample refused under its original rule | The exact 21-output #57 result is a refusal and #80 does not repack. Default increment: +115,328 B, with a 1,196,032 B gate ([guarantees §4.11](guarantees.md#411-pdf--flatedecode-recompression-80-default), [PDF audit §13](pdf-audit.md#13-pr-84-exact-head-57-rerun-at-5967e31)). |
| Zstandard | Candidate #1 | Pure-Rust `mzstd`/`ruzstd` exist, but `mzstd` needs Rust 1.89 and size/gain are unmeasured; see [formats §5.2](formats.md#52-candidates-under-evaluation). |
| WebP lossless, xz, bzip2, LZ4, WOFF1, GIF | Candidates; measure first | [formats §5.2](formats.md#52-candidates-under-evaluation). |
| AVIF, HEIC, JXL, MP4, MP3, 7z, RAR, Brotli | Refused | [formats §5.1](formats.md#51-refused). |
| Raw DEFLATE | Refused | No signature: recognition would be a guess. |

The separate `measure-repro` comparison remains a disclosed failure: published and measured corpus/PDF figures differ,
and five historical per-file Zopfli rows are unavailable. No baseline or threshold is changed to manufacture a green
result; exact current release-candidate outcomes are retained in the raw evidence bundle. The release makes no
full-format admission or universal-stability claims.

### Planned engineering passes

Two repository-wide engineering passes are planned without assigning either to a release or changing the format
queue and dispositions above:

- **Optimization.** Measure CPU time, peak memory, output bytes and stripped binary size before changing hot paths,
  allocation behaviour, concurrency or packaging. Keep only changes whose exact-SHA before/after evidence shows a
  real improvement without weakening independent verification, preservation checks, refusal behaviour or safety.
- **Global code review.** Review the whole repository rather than only the latest diff: parsers and writers,
  verification, atomic replacement, concurrency, resource limits, CLI/reporting, tests and release/packaging paths.
  A finding needs a concrete location, severity and reproducible evidence; fixes stay separately scoped, and the
  review is not a bulk rewrite or a reason to relax a contract.

---

## 3. Risks

| Risk | Impact | Likelihood | Mitigation |
| --- | --- | --- | --- |
| A bug in a custom container writer damages a file | critical | medium | independent verification, strict refusal lists, fuzzing, byte-level fixture comparisons, replacement only after verification |
| Verification passes but a consumer still rejects the file | high | low | contract-based comparison of preserved structures; real-world corpus; no structural normalisation |
| Signed archives are rewritten and become invalid | high | medium | explicit detectors + tests that assert untouched files |
| Windows rename/metadata behaviour differs | medium | medium | CI on Windows, documented limitations, no claims of crash atomicity |
| Zopfli memory use on large files | medium | medium | opt-in, lower default `--jobs`, size limits |
| Binary size creeps with each format | medium | high | per-family features, CI size gate, measured deltas |
| Gains on modern files are near zero | medium (product) | high | honest documentation, breadth and trust as the value proposition, no ratio claims |
| Scope growth delays the first release | medium | high | v0.1 is fixed at PNG + gzip; later formats are additive |
| Dependency churn breaks builds | low | medium | committed lockfile, MSRV job, `cargo-deny`, monthly review |

---

## 4. Permanent non-goals

Not scheduled, not planned, not "coming later":

- metadata, comment or chunk stripping of any kind;
- lossy or "visually lossless" optimization;
- format conversion (including PNG → WebP, JPEG → JXL, TIFF → PNG);
- minification of text formats;
- a GUI, a daemon, a local server, or a plugin system;
- repair of corrupted files;
- any flag that skips verification or replaces a file despite a failed check.

---

## 5. How this roadmap changes

A release can slip; a guarantee cannot. If a format cannot meet its contract in time, it is removed from the
release rather than shipped with a weaker promise. Changes to this document are recorded in
`CHANGELOG.md`.
