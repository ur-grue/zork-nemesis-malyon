# Shader licenses

All shaders come from <https://github.com/libretro/glsl-shaders>, at commit
`69d34290a8bb300764b7fcf4171c820874c6e09a`. The repository has no overall
license; the header of each shader file is what counts.

| File | Preset | Author | License | Evidence |
|---|---|---|---|---|
| `shaders/sharp-bilinear.glsl` | `sharp-bilinear.glslp` | Themaister | Public Domain | File header: "License: Public domain". |
| `shaders/crt-lottes.glsl` | `crt.glslp` | Timothy Lottes | Public Domain | First line of the file: "PUBLIC DOMAIN CRT STYLED SCAN-LINE SHADER". |
| `shaders/sharp-bilinear-simple.glsl` | `sharp-simple.glslp` | rsn8887, based on Themaister | Public Domain | File header: "License: Public domain". |
| `shaders/catmull-rom.glsl` | `catmull-rom.glslp` | Hyllian (port), MJP (original code) | MIT | File header: "licensed under the MIT license", with a link to the original gist. Text below. |

## MIT license (Catmull-Rom)

The license text of the original code,
<https://gist.github.com/TheRealMJP/bc503b0b87b643d3505d41eab8b332ae>:

```
MIT License

Copyright (c) 2019 MJP

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Deliberately not chosen

- `pixel_aa` (needs `#version 130`, which ScummVM does not compile on macOS),
  `crt-easymode` and `crt-geom` (GPL), so the presets can ship without
  copyleft obligations.
- `cubic/bicubic.glsl` (Team XBMC, GPL version 2 or later): copyleft.
- `windowed/lanczos3.glsl`: the file has no license header, so its terms are
  unknown.
- xBRZ, ScaleFX, xBR: pixel-art scalers, wrong for pre-rendered photo-like
  art, and their licenses were not cleared.
