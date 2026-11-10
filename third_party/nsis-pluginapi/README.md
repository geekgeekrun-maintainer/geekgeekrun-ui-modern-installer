# NSIS plugin API (vendored)

Verbatim copies of the NSIS 3.13 plugin API sources, compiled into `DuiInstaller.dll` with `/MT`
(see `specs/001-modern-installer-ui/research.md` R15).

| File | Source (https://github.com/kichik/nsis, tag `v313`) |
|------|------|
| `pluginapi.c` | `Contrib/ExDLL/pluginapi.c` |
| `pluginapi.h` | `Contrib/ExDLL/pluginapi.h` |
| `nsis_tchar.h` | `Contrib/ExDLL/nsis_tchar.h` |
| `api.h` | `Source/exehead/api.h` |

`pluginapi.h` and `api.h` are byte-identical (ignoring line endings) to the headers shipped in the
NSIS 3.13 installer under `Examples/Plugin/nsis/`. The NSIS installer does not ship `pluginapi.c`,
which is why these files are vendored.

License: zlib/libpng (see the NSIS `COPYING` file).
