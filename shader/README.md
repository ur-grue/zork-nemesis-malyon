# Shader presets for ScummVM

Select one with `--shader NAME` (`-Shader NAME` on Windows). `NAME` is the file
name without `.glslp`. A wrong name prints the available names.
DOSBox Staging does not use these files; `--crt` selects its own `crt-auto`.

| Preset | Effect | Passes |
|---|---|---|
| `catmull-rom` | Bicubic Catmull-Rom: sharper than bilinear, keeps detail of photo-like art. The picture "Smooth", the default. | 1 |
| `sharp-bilinear` | Sharp Bilinear: integer prescale, then smooth the edges. | 1 |
| `sharp-simple` | Sharp Bilinear, simpler variant (rsn8887). | 1 |
| `crt` | Lottes CRT: scanlines and mask (also `--crt`). | 1 |

ScummVM 2026.3.0 does not apply `filter_linear0` to the game picture: the first pass takes the ini key
`filtering` instead. The launcher therefore sets `filtering=true` for every preset with
`filter_linear0 = true`. Without it `catmull-rom` shows blocks.

Licenses: [`LICENSE-shaders.md`](LICENSE-shaders.md). Source: libretro/glsl-shaders.

## Loading in ScummVM

Command line (ScummVM 2026.3.0): `--shader=<path>.glslp`, OpenGL only
(`--renderer` / graphics mode OpenGL). Equivalent as the ini key `shader` in
the game entry, with an absolute path to the `.glslp`. The presets refer to
`shaders/` by relative path, so keep the folder structure intact.

Verified on the development machine (Radeon Pro 5700 XT, macOS, ScummVM
2026.3.0): ScummVM finds and parses the presets, and its log shows no shader
error. How they look has to be judged by eye.
