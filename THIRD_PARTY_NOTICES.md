# Third-party notices

Lappet has no bundled third-party libraries. It builds on the work below.

## mediaremote-adapter

The Now Playing helper in [`Helper/`](Helper) uses a technique from
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and
contributors: a small library is loaded into the system's `/usr/bin/perl` through `DynaLoader`,
because the private MediaRemote framework only answers programs signed by Apple. Lappet's helper
(`Helper/LappetMediaBridge.m` and `Helper/lappet-media.pl`) is a smaller implementation written for
this app. The loader script follows the same three `DynaLoader` calls as the original, so its
license notice is reproduced here.

```
BSD 3-Clause License

Copyright (c) 2025, Jonas van den Berg and contributors

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## Open-Meteo

The weather forecast comes from the [Open-Meteo](https://open-meteo.com) API. Their data is offered
under the [Creative Commons Attribution 4.0](https://creativecommons.org/licenses/by/4.0/) license,
and the free API is meant for non-commercial use. If you build something commercial on Lappet, read
their [terms](https://open-meteo.com/en/terms) first or switch to another provider (see
[AGENTS.md](AGENTS.md)).

## Apple system resources

The interface icons are SF Symbols and the timer sound is the "Glass" system sound. Both are loaded
from macOS at run time; neither is included in this repository. MediaRemote and DisplayServices are
private Apple frameworks that Lappet calls at run time; no Apple code is included here either.
