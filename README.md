# FFmpeg full-codec rebuild for Milk-V Titan (Fedora 45, riscv64)

Source-built FFmpeg plus codec dependencies on a `riscv64` host whose distro
package (`ffmpeg-free-9.0.2-4.fc45`) deliberately disables the native H.264,
HEVC, VC-1 and VVC decoders.

Everything installs into private prefixes. Nothing writes to `/usr`.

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
- `tests/decoder-availability.c` — calls `avcodec_find_decoder()`, the boundary Chromium uses
- `tests/decoder-open-test.c` — `avcodec_open2()` on each decoder
- `tests/dts-shim-test.c` — differential shim test, distro vs ours
- `data/chromium-ffmpeg-needed.txt` — the 45 versioned symbols, extracted from the binary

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
