# Cossacks 3 – Mac fix (CrossOver / Wine)

[![Support me on Ko-fi](https://img.shields.io/badge/Ko--fi-Support%20this%20fix-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/thomasbloder)

Fixes the two graphics bugs that make the Windows version of **Cossacks 3** hard to play on a Mac through **CrossOver** (or other Wine-based tools):

| Problem | Cause | Fix |
|---|---|---|
| Units, buildings and trees are **black** | Some GLSL shaders divide a `float` by an `int` uniform. Apple's OpenGL shader compiler rejects that, the shader fails to compile and the object is drawn black. ([WineHQ bug 44560](https://bugs.winehq.org/show_bug.cgi?id=44560)) | Adds the missing `float()` casts to 24 shader text files. |
| The **minimap** is empty / transparent | The minimap copies its rendered image into a texture through a *Pixel Buffer Object* (PBO). On macOS this texture ends up filled with unrelated buffer data instead of the map. ([WineHQ bug 45252](https://bugs.winehq.org/show_bug.cgi?id=45252)) | Changes 6 bytes in `cossacks.exe` so that **only the minimap** stops using the PBO path. |

Tested with the Steam version of Cossacks 3 in CrossOver on an Apple-Silicon Mac.

> **Why Cossacks 3 needs CrossOver at all:** Steam lists Cossacks 3 as macOS-compatible, but the macOS version was never released – the Mac download contains no game executable. You need Steam *for Windows* inside a CrossOver bottle and must install the game there.

---

## Usage

1. Install Cossacks 3 with **Windows Steam inside CrossOver** and start it once.
2. Quit the game.
3. Download [`cossacks3-mac-fix.sh`](https://github.com/haggard1979/cossacks3macfix/raw/main/cossacks3-mac-fix.sh) (or click the file above, then the download button ⤓), open **Terminal**, and run:

   ```bash
   bash ~/Downloads/cossacks3-mac-fix.sh
   ```

   The script looks for the game in your CrossOver bottles automatically. If it can't find it, pass the game folder yourself (type the command, a space, then drag the `Cossacks 3` folder into the Terminal window):

   ```bash
   bash ~/Downloads/cossacks3-mac-fix.sh "/path/to/Cossacks 3"
   ```

4. Start the game. Units are visible and the minimap works.

The game folder in CrossOver is usually:

```
~/Library/Application Support/CrossOver/Bottles/<bottle>/drive_c/Program Files (x86)/Steam/steamapps/common/Cossacks 3
```

### Undo

```bash
bash ~/Downloads/cossacks3-mac-fix.sh --restore
```

Before changing anything, the script copies every file it modifies into `_mac_fix_backup_<date>` inside the game folder. `--restore` copies them back.

### After a game update

A Steam update or *Verify integrity of game files* restores the original files and undoes the fix. Just run the script again. It is safe to run any number of times: files that are already fixed are left alone.

---

## Notes

- **No game files are distributed here.** The script only edits your own installed copy.
- If your `cossacks.exe` is a different build (e.g. after a future update, or the GOG version), the script won't find the expected code. In that case it skips the minimap fix, applies the shader fix only, and tells you so. Nothing gets broken.
- Use the patched `cossacks.exe` for **single player**. It is untested in multiplayer.
- Performance: Cossacks 3 runs through Wine + Rosetta + Apple's legacy OpenGL. If it feels slow, turn off *High Resolution Mode* in the CrossOver bottle settings and reduce shadows / post-effects (SSAO, DOF) in the game.

## Technical details

**Shaders** (`data/shaders/obj/*.frag`, `data/shaders/water/*`): GLSL 1.10 forbids implicit `int → float` conversion. NVIDIA/AMD Windows drivers accept it anyway, Apple's compiler does not.

```glsl
uniform int shadowSize;
float of = 1.0/shadowSize;          // original – fails to compile on macOS
float of = 1.0/float(shadowSize);   // fixed
```

Same for `randMax` (`fx.id30/31.frag`) and `hmapW`/`hmapH` (water shaders).

**Minimap** (`cossacks.exe`): the engine's minimap class (`TXMiniMap`) has a read-only property `PBOEnable` whose getter simply returns the global "driver supports `GL_ARB_pixel_buffer_object`" flag. It is called only from the minimap code. The patch makes this getter return `false`:

```
before:  A1 EC C3 8F 00   mov eax, [GLPBOSupport]
         8A 00            mov al, [eax]
         C3               ret
after:   31 C0            xor eax, eax
         C3               ret
         90 90 90 90      (nop)
```

Dumping the minimap texture with the game's own script function `GUIMiniMapSaveToBitmap` showed it contained 32-bit floats in the range −1…1 (vertex/normal-like data) instead of pixels. That pointed to the PBO readback path.

## Credits

- Shader analysis builds on Paul Gofman's comments in WineHQ bug 44560.

## Support

If this fix saved your game, you can buy me a coffee on Ko-fi: **[ko-fi.com/thomasbloder](https://ko-fi.com/thomasbloder)** ☕
