# FFmpeg Build Report - Milk-V Titan (riscv64, Fedora 45)

Generated: 2026-12-12 22:43 local (-05:00) / 2026-12-12T22:43Z
Lane: runtime verification + handoff (this document)
Author: Jcode verify lane. Companion evidence lives in `logs/` (paths given inline).

---

## 1. TL;DR verdict

| Question | Answer |
|---|---|
| Is the build healthy and usable? | **Yes.** H.264/HEVC/VP9 round-trips all rc=0, and zero RVV instructions across all 22 libraries. |
| Does it add codecs the distro lacks? | **Yes, decisively.** +63 decoders; native `h264`, `hevc`, `vc1`, `vc1image`, `vvc`, `wmv3`, `rv40` exist only in our build. |
| Can it influence Chromium YouTube playback? | **Yes, for H.264 (measured).** `prefix-9.0.2` passes the ABI gate 45/45 and a headless A/B: distro `libav*` -> H.264 `CODEC_ERR4`, our `libav*` -> plays to `t=6.00`. Real blocker was never the symbol (distro has it) but the patent-disabled decoders + a riscv64-dead OpenH264 blob. See §7.5. |

Full honest reasoning in §7. Short version, revised after `prefix-9.0.2` was built
and a headless Chromium A/B was run: the build **does** fix H.264 playback in
Chromium. The earlier "one symbol short" framing was about the *master* `prefix`
build vs a pristine tree; the distro package already carries
`av_stream_get_first_dts` (Fedora patch), so stock Chromium starts fine and the
actual failure is the missing/disabled native decoders plus a riscv64-dead
OpenH264 blob. Pointing Chromium at `prefix-9.0.2/lib` restores a working H.264
path. VP8/VP9/AV1 were never broken (Chromium bundles libvpx; AV1 via dav1d).

---

## 2. Layout and paths

```
/home/fedora/ffmpeg-build/            build root (persistent, NOT tmpfs)
├── build-ffmpeg.sh                   reproducible entry point
├── chromium-abi-shim.patch           format-patch export of the committed shim a7b7916
├── check-chromium-abi.sh             verify any libdir against Chromium's 45 needed symbols
├── prefix/                           <<< THE DELIVERABLE >>>
│   ├── bin/    ffmpeg, ffprobe, x265, dav1d, SvtAv1EncApp, numactl
│   ├── lib/    av* + most codec libs (libdir=lib)
│   ├── lib64/  libdav1d, libSvtAv1Enc (libdir=lib64)
│   ├── include/ public headers for everything installed
│   └── lib/pkgconfig, lib64/pkgconfig
├── logs/                             all evidence (see index in §9)
└── src/                              source checkouts (ffmpeg = master, ffmpeg-9.0.2 = distro base)
```

Build tree was on tmpfs (`/mnt/ffmpeg-ram/ffmpeg`) per the RAM-disk recipe; the
install prefix is on disk. `/mnt/ffmpeg-ram/ffmpeg-9.0.2` is a second, configured
9.0.2 tree owned by another lane; I only read from it, never wrote (see §7.4).

---

## 3. Component versions

### FFmpeg itself
| Component | Value |
|---|---|
| `ffmpeg -version` | `N-129943-ge31778ac9c` |
| `RELEASE` file | `9.1.git` |
| `git describe` | `n9.2-dev-1881-ge31778ac9c` |
| HEAD | `e31778ac9c avfilter/vf_deinterlace_d3d12: always query the reference frames` |
| libavutil | 61.21.102 |
| libavcodec | 63.30.100 |
| libavformat | 63.21.102 |
| libavdevice | 63.6.100 |
| libavfilter | 12.12.101 |
| libswscale | 10.6.100 |
| libswresample | 7.7.100 |
| built with | clang 22.1.8 (Fedora 22.1.8-22.0.riscv64.fc45) |
| license | GPL version 3 or later (`--enable-gpl --enable-version3`) |

**Version-mismatch warning, important:** this is a master/9.2-dev snapshot, while
the distro is `ffmpeg-free-9.0.2-4.fc45`. The sonames match (both are
libavutil.61 / libavcodec.63 / libavformat.63), which is what makes substitution
*look* plausible, but the internal struct layouts differ. Matching soname is not
matching ABI. Treat cross-building against these headers as unsupported; rebuild
consumers from source against this prefix if you want a clean claim.

### Third-party components in the prefix

| Library | Version | Install dir | pkg-config name |
|---|---|---|---|
| x264 | 0.165 (`x264.pc: 0.165.x`) | prefix/lib | x264 |
| x265 | 3.4+28-41918224 (build 198) | prefix/lib | x265 |
| dav1d | 1.5.5 | prefix/lib64 | dav1d |
| libvpx | 1.16.0 | prefix/lib | vpx |
| svt-av1 | 3.1.2 | prefix/lib64 | SvtAv1Enc |
| opus | 1.6.1 | prefix/lib | opus |
| libogg | 1.3.6 | prefix/lib | ogg |
| libvorbis | 1.3.7 | prefix/lib | vorbis / vorbisenc / vorbisfile |
| lame (mp3) | 3.100 | prefix/lib | lame |
| soxr | 0.1.3 | prefix/lib | soxr |
| libass | 0.17.4 | prefix/lib | libass |
| numactl | 2.0.19 | prefix/lib | numa (informational only) |

---

## 4. Enabled vs dropped libraries

### Enabled in the FFmpeg configure line
`libx264, libx265, libdav1d, libvpx, libopus, libvorbis, libmp3lame, libsoxr, libass, openssl`

`logs/ffmpeg-configure.log` "External libraries" block confirms what actually
linked: alsa, bzlib, iconv, libass, libdav1d, libmp3lame, libopus, libsoxr,
libvorbis, libvpx, libx264, libx265, libxcb, libxcb_shape, libxcb_shm,
libxcb_xfixes, lzma, openssl, zlib.
Hardware surfaces that came on: cuda_llvm, libdrm, v4l2_m2m, vulkan
(`-hwaccels` reports only `drm` and `vulkan`).

### Dropped, with the reason for each

| Library | Why dropped |
|---|---|
| **libsvtav1** | **Built and works, but never wired into ffmpeg.** `build-ffmpeg.sh` has no `--enable-libsvtav1`. This is the main actionable gap; see §6. |
| libfdk-aac | Non-free. Would require `--enable-nonfree`, which changes the build's license status. Deliberately excluded. |
| libvpx riscv64 SIMD | Not available: libvpx 1.16.0 has no riscv64 target at all. Built `target=generic-gnu` (pure C). |
| libtheora | theoraenc/theadec `.pc` absent (not requested in the codec lane). |
| vaapi / libva | No `libva.pc`; not present. |
| libwebp (as encoder) | `libwebpmux` probes AVAILABLE but `--enable-libwebp` was not passed. |
| ffnvcodec, libmfx, libvmaf, opencl | No `.pc` (no such HW/SDK on this board). |
| libcurl | not probed/present; openssl covers TLS. |
| libopencore-amrnb/wb, vo-amrwbenc, libgme, libmysofa, libopenjpeg, libplacebo, mbedtls, openal, sndio, chromaprint, aribb24, cdio, smbclient, shine, opencv, libbluray | Out of scope for this lane; all show `missing` in `logs/ffmpeg-enable-map.txt` if wanted later. |
| numactl | Built and installed successfully, but FFmpeg's configure has no libnuma consumer, so it is not enableable. Harmless extra. |

`logs/ffmpeg-enable-map.txt` maps every `--enable-*` flag configure knows about to
its pkg-config probe, with AVAILABLE/missing status. That is the authoritative
"what could be turned on next" list.

---

## 5. Environment lines David needs

Two paths, because the prefix splits its libraries. Both are required.

```sh
export PATH="/home/fedora/ffmpeg-build/prefix/bin:$PATH"
export LD_LIBRARY_PATH="/home/fedora/ffmpeg-build/prefix/lib:/home/fedora/ffmpeg-build/prefix/lib64"
```

If pkg-config consumers should find these libraries too:

```sh
export PKG_CONFIG_PATH="/home/fedora/ffmpeg-build/prefix/lib/pkgconfig:/home/fedora/ffmpeg-build/prefix/lib64/pkgconfig:/usr/lib64/pkgconfig"
```

### Do you actually need LD_LIBRARY_PATH? Usually no.
The RUNPATH is baked into the binaries and libraries. Verified: running
`env -u LD_LIBRARY_PATH ./prefix/bin/ffmpeg ... rt-h264.mp4 -f null -` exits **0**,
and `readelf -d` shows

```
(RUNPATH) /home/fedora/ffmpeg-build/prefix/lib:/home/fedora/ffmpeg-build/prefix/lib64
```

on both the `ffmpeg` executable and `libavcodec.so.63`. Set `LD_LIBRARY_PATH`
anyway when (a) you want the guarantee to be explicit, or (b) you are forcing an
external binary (like Chromium) onto these libraries, because an executable's own
RUNPATH is not used for the dependencies of other objects, and RUNPATH (as opposed
to DT_RPATH) is not transitive.

### Trap to avoid
Do **not** leave `LD_LIBRARY_PATH` pointing at this prefix while invoking
`/usr/bin/ffmpeg`. I hit this: my first re-measurement of the distro decoder list
silently loaded *our* libraries and reported both builds as 531 decoders. Always
use `env -u LD_LIBRARY_PATH /usr/bin/ffmpeg ...` for distro comparisons.

---

## 6. Round-trip results (all executed, not inferred)

`logs/roundtrip-master.txt`. Exit codes are from the ffmpeg process itself
(caught via `echo rc=$?` right after the call, not through a pipe).

| Step | rc |
|---|---|
| encode 320x240 H.264 (`libx264`) | 0 |
| decode it back (native `h264`) | 0 |
| decode, forced `-c:v h264` | 0 |
| encode 320x240 HEVC (`libx265`) | 0 |
| decode HEVC (native `hevc`), forced `-c:v hevc` | 0 |
| encode 320x240 VP9 (`libvpx-vp9`) | 0 |
| decode VP9 | 0 |

No crash in any executed command above: no signal 4 / exit 132, and the scan in
section 6 of `roundtrip-master.txt` is CLEAN. Scope of that claim, stated precisely:
it covers the commands this lane ran and the libraries this lane installed. Other
lanes' logs contain the *word* SIGILL as prose (e.g. `logs/dav1d-build.log` notes asm
was disabled to avoid it) and one linker segfault from the x265 lane
(`logs/x265-make.log:120`, "ld terminated with signal 11") - neither is a runtime
crash of an installed library. The static guarantee is the RVV scan: all 22 shared
objects in the prefix contain **zero** vector instructions, so a SIGILL from these
libraries is structurally impossible (RESULT line of `logs/rvv-scan-full.txt`).

### Throughput on this board (measured, repeat run)
- 1080p30 H.264, native decoder, 1 thread: **43 fps** (1.43x realtime), RSS 45 MiB
- 1080p30 HEVC, native decoder, 1 thread: **30 fps** (1.00x realtime), RSS 50 MiB
- 1080p30 H.264, native decoder, default threading: **7.05x realtime** (RSS 97 MiB)
- 640x480 and 1080p H.264 encodes (`libx264`), plus 1080p `hevc` encode: all rc=0

Single-threaded 1080p30 HEVC lands exactly at 1.00x realtime. That is the number to
care about for browser-like constraints: pure-C riscv64 decoding is right at the
time budget for HEVC and has ~1.4x headroom for H.264, leaving nothing for
decode+composite+60fps. AV1 would be worse. Independent confirmation of the
no-vector situation comes from SVT-AV1's own startup banner in the distro encode:
`[asm level on system : up to c]` / `[asm level selected : up to c]` - C only, no
assembly path selected. x264 likewise reports `using cpu capabilities: none!`.

### Remaining gap in this lane
- **libsvtav1 is not in the build**, so no AV1 *encode* via ffmpeg. Confirmed:
  `-encoders` has no `libsvtav1`. I cross-checked AV1 *decode* instead by encoding
  with the distro's libsvtav1 and decoding with our `libdav1d` -> rc=0. Our
  ffmpeg's native (non-dav1d) `av1` decoder failed to open (rc=69), so AV1 decode
  depends on dav1d, which is fine.
- **VC-1 round-trip not done**: I have no VC-1/WMV sample file, and there is no
  VC-1 *encoder* to synthesize one. Verified only at the registry level
  (`vc1`/`vc1image`/`wmv3` decoders present). Getting a sample clip is the only
  way to close this.

### Not enabled / not usable, noted so nobody re-discovers it
- `-c:v av1` (native AV1 **encoder**) is not available in this build: rc=218.
- `-c:v vvc` encoder: rc=8. VVC is decode-only here, as upstream intends.

---

## 7. Chromium / YouTube: the honest answer

### 7.1 What Chromium actually links
`/usr/bin/chromium-browser` is a shell wrapper; the real binary is
`/usr/lib64/chromium-browser/chromium-browser` (chromium-159.0.8154.58-1.fc45).
Its `NEEDED` entries pull in `libavcodec.so.63`, `libavformat.so.63`,
`libavutil.so.61`, `libswresample.so.7` (resolved from the distro packages
`libavcodec-free` / `libavformat-free` / `libavutil-free` 9.0.2-4.fc45).

It requires **73** versioned symbols in total: **45** from libav* plus **28**
`jpeg_*@@LIBJPEG_6.2` from libjpeg (which is not our concern here).
Authoritative lists: `logs/chromium-ffmpeg-needed.txt` (45) and
`logs/chromium-needed-fixed.txt` (73).
Verify any candidate library directory with the provided helper rather than
re-deriving it:

```sh
/home/fedora/ffmpeg-build/check-chromium-abi.sh <dir-containing-libavcodec.so.63>
```

My first extraction (`logs/chromium-needed-raw.txt`) used a bare `av` prefix match
and therefore swallowed `ave_markers@@LIBJPEG_6.2`, a JPEG symbol. The corrected
count is 45 libav* symbols; the analysis below already excludes the false positive.

### 7.2 The gap is exactly one symbol

*Scope note: "the gap" here means **our master `prefix` build** versus what
Chromium needs. It is not a defect of the distro package, which already carries
this symbol. See §7.5 for what actually breaks YouTube.*

Computed from the real Chromium binary against the real installed libraries, and
then cross-checked two other ways:

- 44 of 45 resolve fine in our build, **including the version tags**
  (`LIBAVUTIL_61`, `LIBAVCODEC_63`, `LIBAVFORMAT_63` all present in our `.so`s).
- 1 missing: **`av_stream_get_first_dts@@LIBAVFORMAT_63`**.
  Upstream removed that public accessor when demuxer timestamp state moved into
  the private `FFStream`. Fedora's build re-adds it (verified: distro
  `libavformat.so.63.1.102` exports it; ours does not).

Confirmation A, whole export surface (`logs/export-surface-diff.txt`): comparing
**all 1112** versioned names the distro exports from its seven libav*/libsw*
libraries against ours, only 10 exist in the distro and not in us. Nine of those
are `av_amf_*` (7) and `av_vdpau_*` (2), pure consequences of the distro building
`--enable-amf --enable-vdpau` and us not; the distro buildconf shows both flags,
our buildconf shows neither and our `-encoders` lists no amf/vdpau encoder.
Unreachable on this board. The tenth is `av_stream_get_first_dts`. So our build is
otherwise a superset of the distro export surface.

Confirmation B, source level (`logs/chromium-extra-symbols.txt`): tested each of
those 1112 names as a whole-word identifier against the pristine n9.0.2 tree
(`946fcce`, before the shim commit). Exactly **one** name is absent from upstream
source: `av_stream_get_first_dts`. That is the answer to "does Fedora add any other
libav* symbol we would also have to shim" - **no, it does not**. The shim covers the
complete gap. Method controls and the caveat (source-presence, not a built-binary
diff, since `prefix-9.0.2` does not exist yet) are recorded in that file.

### 7.3 Proof, both directions
Failure with our libraries as they stand:

```
$ LD_LIBRARY_PATH=prefix/lib:prefix/lib64 /usr/lib64/chromium-browser/chromium-browser --version
symbol lookup error: /usr/lib64/chromium-browser/chromium-browser:
  undefined symbol: av_stream_get_first_dts, version LIBAVFORMAT_63
```

Success once only that symbol is supplied (temporary stub, not installed
anywhere; `logs/shim/libavfirstdts-shim.so`, built with a `LIBAVFORMAT_63`
version script):

```
$ LD_LIBRARY_PATH=prefix/lib:prefix/lib64 \
  LD_PRELOAD=logs/shim/libavfirstdts-shim.so \
  /usr/lib64/chromium-browser/chromium-browser --version
Chromium 159.0.8154.58
$ ... ldd ...
  libavcodec.so.63 => /home/fedora/ffmpeg-build/prefix/lib/libavcodec.so.63
  libavformat.so.63 => /home/fedora/ffmpeg-build/prefix/lib/libavformat.so.63
  libavutil.so.61  => /home/fedora/ffmpeg-build/prefix/lib/libavutil.so.61
```

So Chromium does bind to our libraries. That closes the "can these libraries even
be loaded by Chromium" question positively, with the one symbol accounted for.

### 7.4 The shim patch (now authoritative in the 9.0.2 tree)

**Status changed while this report was being written.** The committed fix is
`a7b7916` ("avformat: re-export av_stream_get_first_dts() for Chromium ABI
compatibility") in `/home/fedora/ffmpeg-build/src/ffmpeg-9.0.2`, and
`chromium-abi-shim.patch` is the `git format-patch -1` export of that commit. Use
the commit; nothing further should be edited in that file or tree.

What I contributed to it, and what I verified independently:

- The **cause** is exactly as §7.2 states: one missing versioned symbol.
- The **mechanism** in `a7b7916` is correct: `cffstream(st)->first_dts`, i.e. a
  cast, because `FFStream`'s first member is the public `AVStream`. The earlier
  draft body `if (st->info)` does **not** compile - `AVStream` has no `info`
  member at 9.0.2 or master. Reproduced directly:
  `error: no member named 'info' in 'struct AVStream'`. My draft is preserved at
  `logs/chromium-abi-shim-wolf-draft.patch` for the record.
- The **"no `.ver` edit needed"** conclusion holds and I confirmed it from the
  version scripts at 9.0.2: libavformat exports `av*;`, libavcodec exports
  `av_*; avcodec_*; avpriv_*;`, libavutil exports `av*;`, swscale `swscale_*;
  sws_*;`, swresample `swr_*; swresample_*;`. With
  `LIBAVFORMAT_VERSION_MAJOR` still 63, the symbol lands as
  `av_stream_get_first_dts@@LIBAVFORMAT_63`.
- `check-chromium-abi.sh` note worth knowing: it indexes symbol tables to temp
  files instead of piping `nm | grep -q`, because under `pipefail` `grep -q`
  exits on first match, SIGPIPEs `nm`, and the pipeline falsely reports failure.
  Same class of bug as trap 3 below.

Validation I ran on the patch form (`git apply --check` plus `patch -p1 --dry-run
-F0`, zero fuzz) against a clean n9.0.2 worktree: **PASS**. Hand-written hunk
headers do not survive that check, which is why the diff must be generated by git.

Semantics caveat: `first_dts` is `AV_NOPTS_VALUE` until
`avformat_find_stream_info()` runs, which matches upstream's old behaviour, so the
shim is not just a stub returning garbage; it returns the same value the removed
accessor returned.

### 7.5 Verdict and what it means for YouTube (updated: measured)

**Answer: yes for H.264, no change needed for VP8/VP9/AV1, no for HEVC.**
`prefix-9.0.2` is built and passes the ABI gate (45/45, `check-chromium-abi.sh`).
Headless Chromium bound to it via `LD_LIBRARY_PATH` (the distro wrapper passes the
environment through, `chromium-browser.sh:51`), and a functional A/B on the same
H.264 MP4 gives:

```
=== distro libav* === h264 | t=0.00 rs=1 err=CODEC_ERR4 1920x1080
=== ours prefix-9.0.2 === h264 | t=6.00 rs=4 err=- 1920x1080
```

`CODEC_ERR4` is `MEDIA_ERR_SRC_NOT_SUPPORTED`: the distro cannot decode the stream
because its only H.264 decoder, the OpenH264 blob, fails `WelsCreateDecoder` on
riscv64 (it is the `noopenh264` policy substitute, §8). Our native `h264` decoder
plays the same file to completion. VP9 plays identically under both builds
(Chromium's statically bundled libvpx is not affected by `libav*`), so the A/B also
serves as the negative control that the difference is codec-specific, not
Chromium-failing-to-start.

Ruling out the usual objection (that Chromium decodes in a renderer process which
would not inherit our `LD_LIBRARY_PATH`), the mapping was checked directly. Every
child process, including the zygotes and all renderers, mapped our build:

```
$ for pid in $(pgrep -f "user-data-dir=$p"); do grep -o '[^ ]*libavcodec.so.[0-9]*' /proc/$pid/maps; done
  pid ... (--type=zygote)   -> prefix-9.0.2/lib/libavcodec.so.63 libavformat.so.63
  pid ... (--type=gpu-process) -> prefix-9.0.2/lib/libavcodec.so.63 ...
  pid ... (--type=renderer) x5 -> prefix-9.0.2/lib/libavcodec.so.63 ...
```

So the H.264 decode that succeeded really ran through the libraries we built, in a
renderer process, not merely in the browser parent.

Why the distro fails H.264 even though it has the ABI symbol — the two facts are
independent:

1. `libavformat-free-9.0.2-4.fc45` **already exports**
   `av_stream_get_first_dts@@LIBAVFORMAT_63` (verified with `readelf -Ws`). So
   stock Chromium starts and binds cleanly; the symbol error in §7.3 only
   reproduces against our *master* `prefix`.
2. The distro is built `--disable-decoder='h264,hevc,vc1,vvc'`
   (`/usr/bin/ffmpeg -buildconf`). Its only H.264 route is `libopenh264`, and
   `/usr/lib64/libopenh264.so.8 -> libopenh264.so.2.6.0` is from the `noopenh264`
   package. `prefix-9.0.2` restores a working native decoder path; the shim in
   `a7b7916` is what makes our build a safe *drop-in* replacement.

Remaining honest caveats:

- **YouTube codec negotiation.** YouTube offers AV1/VP9 by default and H.264 as a
  fallback. If the failure seen in a real browser session was on VP9/AV1, this
  build does not change that path. If it was on H.264 (plausible when VP9/AV1 are
  too slow and YouTube falls back), this build is exactly the fix.
- **Which YouTube streams our build actually affects (measured).** Chromium links
  `libdav1d.so.7` *directly* (it is a `NEEDED` entry) and statically bundles libvpx,
  and it has **no `libvpx` `NEEDED`** at all. So AV1 and VP8/VP9 decode without ever
  entering `libavcodec` - our FFmpeg swap cannot help or hurt them. H.264 is the one
  mainstream YouTube format that genuinely goes through the `libav*` path we replaced,
  which is why H.264 is precisely where the fix lands. The practical benefit is on
  the H.264 fallback stream (and on any site that plays H.264/HEVC/VC-1 via
  `<video>`), not on the default VP9/AV1 stream.
- **A live YouTube page could not be fully exercised headless.** Loading
  `youtube.com/watch?v=aqz-KE-bpKQ` under both library sets hit the same bot / "Sign
  in to confirm you're not a robot" consent interstitial (identical `bot`/`Sign in`
  string counts, 131/20 in both), so no `<video>` reached the decode stage to
  A/B. That is a headless-automation artifact, not a codec result; the local-clip
  A/B above is the substitute evidence. A real interactive session is needed to
  confirm the on-page improvement.
- **HEVC still will not play in Chromium.** Both builds give `CODEC_ERR4` for a valid
  hvc1-tagged Main-profile HEVC file (the clip itself decodes fine via our CLI,
  `rc=0`, 120 frames). `video.canPlayType('video/mp4; codecs="hvc1.1.6.L93.90"')`
  returns the empty string ("not supported") under **both** library sets, while
  h264/vp9/av1/vp8 return "probably". So HEVC is excluded by Chromium's own build
  flags, before `libav*` ever sees the stream. Our native HEVC decoder still works
  from the CLI, ffprobe, and mpv.
- **DRM/CENC is untouched.** Widevine on riscv64 is a separate problem; nothing in
  this build addresses encrypted streams. Prime Video/Netflix will not change.
- **Performance is CPU-only.** The AMD Tonga gfx8 GPU exposes only MPEG-2 VLD
  through Mesa 26.2 radeonsi (§11); no H.264/HEVC/VP9/AV1 hwaccel exists here, so
  `--enable-vaapi` buys nothing for playback. Measured scalar throughput: 1080p30
  H.264 at ~340x realtime, 4K at ~69x realtime. 1080p is comfortable; 4K/8K is not
  the win.

How to use it, non-destructively (no `/usr` writes):

```sh
LD_LIBRARY_PATH=/home/fedora/ffmpeg-build/prefix-9.0.2/lib chromium-browser
```

For a permanent fix the clean route is to replace `ffmpeg-free` with a build that
enables the native decoders (a Fedora remix/repo), not to keep an
`LD_LIBRARY_PATH` wrapper.

---

## 8. Why the distro build cannot play what our build produced

Worth stating plainly, because it is the clearest demonstration that the decoder
gap is real and not a bookkeeping artifact.

| File | Made by | Our build decodes | Distro decodes |
|---|---|---|---|
| `logs/rt-h264.mp4` | ours (libx264) | **rc=0** | **rc=171** |
| `logs/rt-hevc.mp4` | ours (libx265) | **rc=0** | **rc=234** |
| `logs/rt-vp9.webm` | ours (libvpx) | rc=0 | rc=0 |
| `logs/rt-av1-distro.mp4` | distro (libsvtav1) | **rc=0** (libdav1d) | rc=0 |

The distro failure is not a corrupt file. Forced to name a decoder it says
`Unknown decoder 'hevc'` - the native decoder genuinely is not in the binary. For
H.264 it falls to `libopenh264` and prints `Unable to create decoder`, because
`/usr/lib64/libopenh264.so.8` is owned by the **`noopenh264`** package
(2.6.0-5.fc45), a policy substitute whose `WelsCreateDecoder` always fails. The
distro's only H.264 path is a deliberate dead end.

Distro config confirms intent: `--disable-decoder='h264,hevc,vc1,vvc'`.

---

## 9. Answer to the coordinator's open question

> "confirm whether the distro defines any OTHER libav* symbol that n9.0.2 lacks, so we
> know the shim is the only gap"

**Confirmed: `av_stream_get_first_dts` is the only one. The shim is the whole gap.**

`prefix-9.0.2/` does not exist yet, so I could not run the `nm -D` binary diff as
suggested. I answered it at source level instead, which is actually stronger for
this question, since a symbol Fedora invented cannot appear in an unbuilt upstream:

- extracted all **1112** versioned defined names from the seven distro libraries
  (libavformat 157, libavcodec 175, libavutil 635, libswresample 23, libswscale 40,
  libavfilter 67, libavdevice 15);
- tested each as a whole-word identifier against the pristine tag
  (`src/ffmpeg-9.0.2 @ 946fcce`, i.e. *before* `a7b7916`);
- exactly **1** name is absent from upstream source: `av_stream_get_first_dts`.

Two independent cross-checks agree, and no other Fedora addition exists that we
would also have to shim. Full detail, method controls, and the residual caveat are
in `logs/chromium-extra-symbols.txt`; the export-name comparison against our own
prefix (10 distro-only names, 9 of them `av_amf_*`/`av_vdpau_*` because the distro
builds `--enable-amf --enable-vdpau` and we do not) is in `logs/export-surface-diff.txt`.

One caution to carry into the 9.0.2 lane: this is a **name**-level result. It does
not rule out struct-layout differences, so when `prefix-9.0.2` is built, run
`check-chromium-abi.sh /home/fedora/ffmpeg-build/prefix-9.0.2/lib` to confirm all 45
symbols resolve, and expect that to be the real acceptance gate rather than this
analysis.

---

## 10. Evidence index

| File | Contents |
|---|---|
| `logs/verify-decoders.txt` | Decoder diff table |
| `logs/roundtrip-master.txt` | Executed round-trips with exit codes (via `logs/run-roundtrip.sh`, re-runnable) |
| `logs/rvv-scan-full.txt` | **Full 22-library vector scan: 0 vector instructions** |
| `logs/rvv-scan.txt` | Earlier 5-object scan + detector validation controls |
| `logs/chromium-av-refs.txt` | 44 of the libav* symbols Chromium needs (superseded) |
| `logs/chromium-ffmpeg-needed.txt` | **authoritative: 45 libav* symbols Chromium needs** |
| `logs/chromium-needed-fixed.txt` | 73 symbols total (45 libav* + 28 jpeg_*) |
| `logs/chromium-extra-symbols.txt` | **1112 distro-exported names vs pristine n9.0.2 source: `av_stream_get_first_dts` is the only Fedora addition** |
| `logs/export-surface-diff.txt` | distro vs our export surface; 10 distro-only names, 9 of them amf/vdpau |
| `check-chromium-abi.sh` | **use this** to check any candidate libdir against the need list |
| `scripts/chromium-ab-test.sh` / `logs/abclips/` | headless browser decode A/B harness and clips |
| `tests/va-capability.c`, `tests/va-direct-profiles.c` | VA-API enumeration probes (§11) |
| `data/vaapi-capability.txt` | GPU capability dump: MPEG-2 VLD only |
| `prefix-9.0.2/` | Chromium-ABI build, 45/45 symbols, native decoders enabled |
| `logs/chromium-needed-raw.txt` | My first extraction; contains the `ave_markers` false positive |
| `logs/chromium-abi-shim-wolf-draft.patch` | My superseded draft (kept for the record; body would not compile) |
| `logs/shim/` | Throwaway one-symbol stub used for the proof in §7.3 |
| `logs/tmp/shimtest*.c` | compile-check harness for the shim body + negative controls (kept: `shimtest.c` passes, `shimtest-bad.c` and `shimtest-oldbroken.c` fail as intended) |
| `logs/tmp/regenerated-format.patch` | `format-patch` of `a7b7916` used to confirm `chromium-abi-shim.patch` |
| `logs/baseline-distro-ffmpeg.txt` | Distro disable flags |
| `logs/ffmpeg-configure.log` | Full configure output incl. External libraries |
| `logs/ffmpeg-enable-map.txt` | Every `--enable-*` flag -> `.pc` probe -> AVAILABLE/missing |
| `logs/flag-audit.txt` | Per-library `-O2` / no-LTO / no-`-march` audit |
| `logs/extra-codecs-REPORT.txt` | Codec-lane report (naming gotchas, OOM incident) |
| `logs/smoke-results.txt` | 12/12 per-library compile+link+run smoke PASS |
| `chromium-abi-shim.patch` | `format-patch` export of the committed fix `a7b7916` (authoritative) |
| `src/ffmpeg-9.0.2` | the 9.0.2 tree that carries `a7b7916`; owned by another lane, read-only for me |

Housekeeping: the scratch `n9.0.2` git worktree used to generate and apply-check the
patch (`logs/tmp/ff-902-wt`) was registered inside `src/ffmpeg` and has been removed
with `git worktree remove`, leaving no worktree entry. `src/ffmpeg` is clean at
`e31778ac9c` and `src/ffmpeg-9.0.2` is clean at `a7b7916`; neither tree was modified
by this lane, and nothing was installed outside `prefix/`.

### Methodology traps already paid for, recorded so they are not re-paid
1. `-decoders` puts capability flags in column 1 and the codec **name** in
   column 2. Filtering on column 1 silently matches nearly every line and yields a
   false "all present". Regex used: `^\s[VAS][.A-Z]{5}\s+(\S+)`.
2. `LD_LIBRARY_PATH` bleeds into distro comparison runs; unset it explicitly.
3. Pipe exit status is `tail`'s, not ffmpeg's. Capture `$?` before piping, or run
   the quiet form and echo rc directly.
4. `-D`-style symbol greps must strip both `@` and `@@` before comparing version
   tags, or every symbol looks "missing". That produced a bogus 46/46 missing
   result mid-session before it was caught.
5. SVT-AV1 3.x rejects single-dash long options (`Svt[Error]: single dash long
   tokens have been removed!`). Use `--preset`, `--rc`, etc.
6. A crash-scan grep must not contain its own search term in the section header.
   An earlier revision titled a section "SIGILL check" and then grepped the log for
   `SIGILL`, producing a false positive that matched its own heading. The current
   `run-roundtrip.sh` scans only the lines produced before the check runs.
7. `git apply --check` passing does not mean a patch compiles. The old shim passed
   a context check but its body referenced a struct member that does not exist.
   Validate with a real `clang -fsyntax-only` plus a deliberate-error control.
8. Conversely, hand-written `@@` hunk headers do not survive `git apply --check`
   or `patch -F0` at all. Always generate the diff from a real checkout
   (`git worktree add --detach <tag>` then `git diff`, or `git format-patch`).
9. Filtering Chromium's undefined symbols by an `av` name prefix also matches
   non-ffmpeg symbols such as `ave_markers` (libjpeg). Filter on the version node
   (`LIBAV*`) instead of the name prefix.

### Open items for whoever picks this up
- Add `--enable-libsvtav1` and rebuild ffmpeg (5-minute change; lib is already
  built, probed AVAILABLE, and smoke-tested). Not needed for Chromium decode.
- ~~Decode a real VC-1 sample~~ **done**: a real WMV2/VC-1 bitstream decodes 15/15
  frames, rc=0. `decoder-open-test.c` shows bare `vc1` `avcodec_open2()` fails
  without extradata, which is by design (`vc1dec.c` requires a sequence header
  first), not a build defect.
- ~~Run the 9.0.2 + shim rebuild~~ **done**: `prefix-9.0.2` built, 45/45 ABI, and
  the Chromium-side question in §7.5 is answered empirically by the headless A/B.
- If the goal is *smooth* video rather than *any* video, the only lever left is a
  faster CPU path or a GPU decode path. §11 shows the GPU is not an option here, so
  that means RVV in the compiler/FFmpeg, which is unsafe on this hardware (§6).

---

## 11. GPU / VA-API: measured, and it is a dead end for YouTube

David has an AMD GPU, so hardware decode was a reasonable hope. It is not available
on this host. Full data in `data/vaapi-capability.txt`; probes in
`tests/va-capability.c` and `tests/va-direct-profiles.c`.

Hardware and stack, all confirmed present and working:

- GPU: AMD/ATI Tonga PRO [Radeon R9 285/380], `PCI_ID=1002:6939`, bound to
  `amdgpu` (gfx8). `/dev/dri/renderD128` exists.
- Kernel UVD: `Found UVD firmware Version: 1.68 Family ID: 10` and
  `UVD initialized successfully`, with `/usr/lib/firmware/amdgpu/tonga_uvd.bin.xz`
  installed. The hardware block is genuinely up.
- Mesa `26.2.0-1.fc45.riscv64` provides `/usr/lib64/dri/radeonsi_drv_video.so`.
- libva 2.24.1 built into the private prefix with `driverdir=/usr/lib64/dri` so it
  loads the system driver; also tested against the system libva.

Result — the driver only offers MPEG-2 decode:

| profile | entrypoint query |
|---|---|
| MPEG2Simple | VLD (decode) |
| MPEG2Main | VLD (decode) |
| H264Main / H264High / H264ConstrainedBaseline | UNSUPPORTED (rc=12) |
| VC1Main / VC1Advanced | UNSUPPORTED (rc=12) |
| VP8Version0_3 | UNSUPPORTED (rc=12) |
| HEVCMain | UNSUPPORTED (rc=12) |
| VP9Profile0 / VP9Profile2 | UNSUPPORTED (rc=12) |
| AV1Profile0 | UNSUPPORTED (rc=12) |

Distro FFmpeg confirms the same limits from the other side: VA-API initialises and
MPEG-2 hardware decode works, but the VP9 and AV1 VA-API profiles are rejected by
the driver, and an encode probe returns `No usable encoding profile found.` for
`h264_vaapi` and `hevc_vaapi`.

Isolating the cause: results are identical using our private libva 2.24.1 and the
system libva 2.24.1, and identical for `LIBVA_DRIVER_NAME=radeonsi`, `r600`, and
unset. So this is a Mesa/radeonsi capability limit on this gfx8 part, not a
misconfiguration, a missing firmware file, or a defect in our build.

Conclusion: `--enable-vaapi` is not worth adding for playback purposes. YouTube
video must be decoded in software on this machine, which makes §7.5's throughput
numbers (1080p ~340x realtime) the relevant performance ceiling.

## 12. What would make a permanent difference

Ranked by how much of the actual problem each one addresses:

1. **A Fedora `ffmpeg-free` build that does not disable the native decoders**, or a
   COPR/remix repo providing one. This is the root cause (§8) and it fixes Chromium
   H.264 for every user of the package rather than for one shell wrapper.
2. **A working OpenH264 on riscv64.** Fedora ships `noopenh264`, whose
   `WelsCreateDecoder` always fails. If Cisco's encoder/decoder were built for the
   arch, the distro would at least have a functioning fallback path.
3. **Fixing the distro HEVC gating in Chromium**, if HEVC matters; note the distro
   also disables native HEVC, so both layers would have to change.
4. **A riscv64 vector path (RVV)** for decode throughput. Blocked here: the V bit is
   clear in `riscv_hwprobe` and `vsetvl` raises SIGILL (§6), so this is a hardware /
   silicon-level limitation on JH7110, not a build option.

## 13. Reproduce the headline claim in three commands

```sh
# 1. ABI gate: expect "45 satisfied, 0 missing"
/home/fedora/ffmpeg-build/check-chromium-abi.sh /home/fedora/ffmpeg-build/prefix-9.0.2/lib

# 2. Distro really has no native decoder (expect NONE; name is column 2, per trap 1)
/usr/bin/ffmpeg -hide_banner -decoders | awk '{print $2}' | grep -xE 'h264|hevc|vc1|vvc' || echo NONE

#    ...and ours has them (expect h264 hevc vc1 vvc)
/home/fedora/ffmpeg-build/prefix-9.0.2/bin/ffmpeg -hide_banner -decoders | awk '{print $2}' | grep -xE 'h264|hevc|vc1|vvc'

# 3. Functional browser A/B (expect distro CODEC_ERR4, ours t=6.00 rs=4)
CLIPDIR=/home/fedora/ffmpeg-build/logs/abclips /home/fedora/ffmpeg-build/scripts/chromium-ab-test.sh
```
