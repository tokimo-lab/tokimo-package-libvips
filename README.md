> # ⚠️ DEPRECATED — superseded by [`tokimo-lab/tokimo-lib`](https://github.com/tokimo-lab/tokimo-lib)
>
> This repository is no longer maintained. As of `tokimo-lib` **v1.0.2**,
> libvips is built together with FFmpeg in a single bundle so that both link
> against **one** copy of glib (mixing this repo's libvips bundle with the old
> `tokimo-package-ffmpeg` bundle could cause `glib`/`gobject` mismatches and
> SIGSEGV when both were loaded into the same Rust process).
>
> - **Consumers**: switch your `deps.toml` to `[deps.tokimo-lib]` (see
>   [tokimo-lib README](https://github.com/tokimo-lab/tokimo-lib#readme)).
> - **Existing releases** below are kept (now flagged *pre-release*) so older
>   commits / branches that still reference them keep resolving.
> - **No new releases will be published from this repo.**

# tokimo-package-libvips

Prebuilt, self-contained [libvips](https://github.com/libvips/libvips) artifacts
for the Tokimo monorepo (`tokimo-lab/tokimo`). Consumed via `deps.toml`
rolling tags so Rust crates can link against libvips without requiring
end-users to install system packages.

## Assets (each GitHub Release)

Filenames are **stable** (no version suffix) so `deps.toml` can pin the tag
and just download the same name across rebuilds:

| File | Host |
| --- | --- |
| `install-linux.tar.zst` | linux x86_64 (built on manylinux_2_28) |
| `install-macos-arm64.tar.zst` | macOS arm64 (built on macos-14) |
| `install-windows.tar.zst` | windows x86_64 (repackaged from libvips/build-win64-mxe) |

Each archive extracts to the following top-level layout (`tar --zstd -xf …`):

```
lib/        # libvips.{so,dylib} / libvips-42.dll + bundled deps (glib, gobject, …)
include/    # vips/*.h headers
bin/        # vips / vipsthumbnail (and DLLs on Windows)
share/      # data files (locale, etc.) — when produced by the build
META.txt    # libvips version, host, build timestamp, commit
```

All shared libraries are self-contained:

* Linux: `RPATH=$ORIGIN`, dependencies copied next to `libvips.so`.
* macOS: `LC_RPATH=@loader_path`, `install_name_tool` rewrites every dep to
  `@rpath/<name>`.
* Windows: stock build from upstream MXE artifact — DLLs sit alongside in `bin/`.

## Versioning

* `VERSION` pins the upstream libvips tag (currently `8.18.2`).
* Release tags follow `v<upstream>-tokimo.<n>` (e.g. `v8.18.2-tokimo.1`).
  Rebuilding without bumping libvips just bumps `tokimo.<n>`.

## License

Build scripts and CI in this repo are MIT (see `LICENSE`). Distributed
binaries retain their upstream licenses — primarily LGPL-2.1+ for libvips
itself, plus the licenses of bundled dependencies.
