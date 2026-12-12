# FFmpeg full-codec rebuild for Milk-V Titan (Fedora 45, riscv64)

Source-built FFmpeg plus codec dependencies on a `riscv64` host whose distro
package (`ffmpeg-free-9.0.2-4.fc45`) deliberately disables the native H.264,
HEVC, VC-1 and VVC decoders.

Everything installs into private prefixes. Nothing writes to `/usr`.

## Root cause (measured, not assumed)

Two separate facts, and only one of them actually breaks YouTube:

1. **The distro already carries the ABI symbol.** `libavformat-free-9.0.2-4.fc45`
   exports `av_stream_get_first_dts@@LIBAVFORMAT_63` (Fedora re-added it downstream).
   So the `symbol lookup error` only reproduces against a **pristine upstream**
   build (e.g. our `prefix`), never against the stock distro package. Matching the
   distro's soname micro-versions and supplying that accessor is what makes a
   *drop-in* replacement safe, but it is not the thing that stops playback.

2. **The distro has no working H.264 decoder.** It is built with

   ```
   --disable-decoder='h264,hevc,vc1,vvc'
   --enable-libopenh264
   ```

   so the only H.264 path is the OpenH264 binary blob, and **that blob cannot create
   a decoder on riscv64**: it logs `Unable to create decoder` / `Error while opening
   decoder`. The result is that Chromium (which links `libavcodec`/`libavformat` and
   routes H.264 through them) cannot play H.264 at all.

A headless A/B (see `scripts/chromium-ab-test.sh`) settles it functionally:

| clip / codec | distro `libav*` | our `prefix-9.0.2` |
|---|---|---|
| H.264 in MP4 | `err=CODEC_ERR4`, `t=0.00` | **plays**, `t=6.00`, `rs=4`, 1920x1080 |
| VP9 in WebM | plays (Chromium's own static libvpx) | plays (unchanged) |
| HEVC in MP4 | gated by Chromium build flags, not libav | gated (unchanged) |

So the FFmpeg rebuild **fixes H.264** (and adds native HEVC/VC-1/VVC/AV1-deav1
outside the browser). It does **not** change VP8/VP9/AV1, because Chromium ships
its own libvpx for VP8/VP9 and uses system `libdav1d` for AV1 — none of which were
broken. HEVC is not exposed by Chromium's player regardless of `libav*`.

## The two builds

| | `prefix` | `prefix-9.0.2` |
|---|---|---|
| source | FFmpeg master `N-129943-ge31778ac9c` | tag `n9.0.2` (`946fcce`) + shim |
| libavformat | 63.21.102 | **63.1.102** (matches distro) |
| libavcodec | 63.30.100 | **63.1.102** |
| libavutil | 61.21.102 | **61.1.102** |
| decoders listed | 531 | 525 |
| usable for Chromium | **no** (44/45 symbols) | **yes** (45/45) |

`prefix` is the better standalone transcoder. `prefix-9.0.2` exists only because
Chromium links the *system* `libav*` and needs the exact ABI.

## Why a version match is mandatory

Chromium binds 45 versioned FFmpeg symbols, including

```
av_stream_get_first_dts@LIBAVFORMAT_63
```

Upstream deleted that accessor; Fedora's `ffmpeg-free` carries a downstream
re-export. Master provides only 44 of 45, so pointing Chromium at it fails at
process start:

```
symbol lookup error: /usr/bin/chromium-browser: undefined symbol:
av_stream_get_first_dts, version LIBAVFORMAT_63
```

`patches/ffmpeg-n9.0.2-chromium-abi-shim.patch` restores the accessor as a read
of `FFStream.first_dts`. The distro implementation is a single load at offset 840
of the same struct, so the shim is semantically identical, and
`libavformat/libavformat.v` exports it automatically via its `av*;` wildcard.

## Toolchain rules

These exist because the riscv64 compilers and linkers **crash** when they
optimise too hard. A working binary beats a fast one.

- `clang` / `clang++` 22.1.8, absolute paths (`/usr/lib64/ccache` has shims)
- linker `wild`, falling back to `ld.lld`, never GNU `ld.bfd`
- `-O2` maximum, no LTO, no PGO, no `-march` / `-mcpu` / `-target-cpu`
- build tree on a tmpfs RAM disk, install prefix on persistent NVMe

If a build is `Killed` or the linker segfaults, step down to `-O1`, then `-O0`,
before declaring failure. `scripts/build-ffmpeg-9.0.2.sh` does this automatically.

## Files

- `scripts/build-ffmpeg.sh` — master build into `prefix`
- `scripts/build-ffmpeg-9.0.2.sh` — Chromium-ABI build into `prefix-9.0.2`
- `scripts/check-chromium-abi.sh` — per-symbol ABI check against a candidate lib dir
- `scripts/chromium-ab-test.sh` — headless Chromium H.264/VP9/HEVC decode A/B
- `tests/decoder-availability.c` — calls `avcodec_find_decoder()`, the boundary Chromium uses
- `tests/decoder-open-test.c` — `avcodec_open2()` on each decoder
- `tests/dts-shim-test.c` — differential shim test, distro vs ours
- `tests/va-capability.c` — enumerate VA-API profiles/entrypoints via DRM
- `tests/va-direct-profiles.c` — per-profile VLD query (H.264/HEVC/VP9/AV1)
- `data/chromium-ffmpeg-needed.txt` — the 45 versioned symbols, extracted from the binary
- `data/vaapi-capability.txt` — measured GPU decode capability (MPEG-2 only)

## Notable findings

**The native AV1 decoder is hardware-acceleration only.** `libavcodec/av1dec.c`
returns `AVERROR(ENOSYS)` without a hwaccel, and upstream's own comment says so:

```c
/* check if the HW accel is inited correctly. If not, return un-implemented.
 * Since now the av1 decoder doesn't support native decode ... */
```

Verified: forcing `-c:v av1` fails with rc=69; `-c:v libdav1d` decodes 15/15
frames. AV1 playback depends on **dav1d**, not the native decoder. This is true
in master too, so it is not a build defect.

**Symbol sets are not identical to the distro.** Our build lacks 7 AMF + 2 VDPAU
symbols because we do not enable those backends. None appear in Chromium's
required set, and the full library set is self-consistent: 621 cross-library
`libav*` references, 0 unsatisfied.

**RVV is unsafe here.** A direct `vsetvl` raises `SIGILL`, `riscv_hwprobe`
reports the V bit clear, and disassembly of all prefix libraries found 0 vector
instructions. FFmpeg gates RVV on hwprobe, so runtime dispatch stays scalar.
`--disable-rvv` is available if a SIGILL ever appears.

**No usable GPU video decode.** The AMD Tonga gfx8 GPU's UVD firmware loads and
initialises in the kernel, but Mesa 26.2's `radeonsi` VA-API driver exposes **only
MPEG-2 VLD** decode. H.264, HEVC, VC-1, VP8, VP9 and AV1 all return
`VA_STATUS_ERROR_UNSUPPORTED` (rc=12) — confirmed identically against both our
private `libva 2.24.1` and the system one, so it is a driver limitation, not a
build defect (`data/vaapi-capability.txt`). `--enable-vaapi` therefore buys nothing
for YouTube playback; software decode is the only path.

**Software decode throughput is adequate up to 1080p.** On the scalar JH7110 (no
RVV), native H.264 decodes 1080p30 at ~340x real time and 4K at ~69x real time. So
720p/1080p YouTube is comfortable; 4K/8K is the practical ceiling without GPU help.

## Upstream

Neither FFmpeg nor x265 accepts GitHub pull requests as a review path:

- FFmpeg `CONTRIBUTING.md`: GitHub PRs "are not part of our review process and
  **will be ignored**" — use `code.ffmpeg.org` (Forgejo) or `ffmpeg-devel`.
  The Chromium shim is also deliberately **not** upstreamable: it re-adds an API
  upstream intentionally removed, solely to match a downstream Fedora ABI.
- x265 lives on `code.videolan.org`, which rejects anonymous access;
  `github.com/videolan/x265` is a stale mirror (master tip dated 2020-12-16,
  repo last pushed 2023-09-11).

`patches/x265-cmake4-and-json11.patch` holds two genuinely upstream fixes: CMake 4
refuses the removed `cmake_policy(... OLD)` settings, and the vendored `json11.h`
uses `uint64_t` without including `<cstdint>`.

A third, non-patch item worth reporting upstream: x265 gates
`install(TARGETS x265-shared)` and `x265.pc` behind `if(X265_LATEST_TAG)`, so a
tagless `git clone --depth 1` builds a shared library that `make install`
silently refuses to install.
