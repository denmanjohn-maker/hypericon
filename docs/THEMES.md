# Making a theme

A theme is a folder containing a manifest and one PNG of **artwork** per folder type. A theme does not draw the folder and does not choose its colour: HyperIcon draws a plain folder in the colour of each folder's Finder tag and puts your artwork on top. The bundled themes draw one object from their world (a pumpkin, a gift tag, a cassette) carrying a clear symbol for what is inside.

```
my-theme/
  theme.json
  preview.png      (optional, shown in the menu; 3:2 works best)
  preview-dark.png (optional, shown in dark mode)
  folder.png       (required)
  git.png
  documents.png
  ...
  dark/            (optional: the dark-mode version, same file names)
    folder.png
    places/...
```

Put the folder in `~/Library/Application Support/HyperIcon/Themes/` (Settings → **Open My Themes Folder**), then choose **Rescan Folders** from the menu. A theme with the same `id` as a bundled one replaces it.

## theme.json

```json
{
  "id": "my-theme",
  "name": "My Theme",
  "group": "Custom",
  "description": "One line shown as a tooltip."
}
```

`id` and `name` are required. `id` should match the folder name.

## Icons

- PNG with transparency, square, 512×512 (the same canvas as the folder it is drawn on).
- Draw **only the artwork**, with everything else transparent. HyperIcon's folder fills roughly x 40–472, y 118–436; its front face, where artwork belongs, is roughly x 40–472, y 178–436. The bundled themes fill most of the face: their object spans about x 80–430, y 140–465, so the symbol stays legible at small Finder sizes. Keep the symbol large: it is what tells one folder type from another.
- Keep the outer 40 px empty. `tools/check_themes.py` rejects artwork that reaches the edge, because that usually means a background or a folder was drawn in.
- Do not pick a folder colour; the user's tag colour is drawn underneath. Make sure the artwork reads on all seven colours (blue, gray, green, purple, yellow, red, orange). A drop shadow or outline on the object helps.
- The user can make the folder see-through or hide it (Settings → Colour → Folder behind artwork), so the artwork should also stand on its own against a Finder window's background.
- Only `folder.png` is required. Any type you leave out falls back to it.

| File | Used for |
| --- | --- |
| `folder` | Anything not matched below |
| `git` | Git repositories |
| `xcode`, `node`, `python`, `rust`, `go`, `java`, `dotnet` | Projects in that language or toolchain |
| `docker`, `kubernetes`, `terraform`, `ci` | Container, Helm/Kustomize, Terraform and pipeline folders |
| `documents`, `spreadsheets`, `presentations`, `pdf` | Office files |
| `images`, `music`, `video` | Media |
| `code`, `archives`, `fonts`, `books`, `design`, `data`, `web` | Other majority types |

The full list is also in [`Themes/categories.json`](../Themes/categories.json).

## Light and dark

HyperIcon follows the Mac's light and dark mode (Settings → Appearance can pin either one). A theme's top-level
files are its light version. Put a dark version of any file at the same path inside `dark/`: `dark/git.png`,
`dark/places/home.png`, and so on.

- Every file in `dark/` is optional. A file that has no dark version uses the light one, so a theme without a
  `dark/` folder simply looks the same in both modes.
- In dark mode the plain folder underneath is HyperIcon's dark folder (`Themes/_base/dark/`), a little deeper
  in colour. Check your light artwork on it if you don't draw a dark version.
- `theme.json` may list `"appearances": ["light", "dark"]`; it is informational.
- Macintosh HD keeps the version it got when the theme was applied, so switching modes never asks for a password.

## Places: disks, Home and favorites

A theme can also draw standalone icons for special places. They go in a `places/` folder:

```
my-theme/
  places/
    boot-disk.png       Macintosh HD
    external-disk.png   external and USB drives
    network-disk.png    network shares
    home.png            the home folder
    desktop.png  documents.png  downloads.png  applications.png
    pictures.png  music.png  movies.png
```

- These are **whole icons**, not artwork for a folder. HyperIcon draws nothing underneath and does not apply a tag colour. Draw any object you like; the bundled themes use a hero object for each disk and Home (a cauldron, a snow globe, a boombox) and one carrier object for the favorites (a tombstone, a bauble, a neon sign) with the favorite's symbol on it.
- PNG with transparency, 512×512. Keep a 16 px transparent margin.
- Every place is optional, and nothing falls back to `folder.png`. A favorite without place artwork gets its normal content icon. Home or a disk without place artwork is left alone.

The full list is in [`Themes/places.json`](../Themes/places.json).

## Pickleball flair

With **Pickleball flair** turned on in Settings, Home and the disks use a theme's `flair/` folder instead of
`places/`. Each bundled theme draws the same four motifs in its own style:

```
my-theme/
  flair/
    home.png            a heart-shaped pickleball
    boot-disk.png       a court with its net
    external-disk.png   crossed paddles with a ball
    network-disk.png    a flaming ball over a low net
  dark/flair/...        optional dark versions
```

- Same rules as `places/`: whole icons, 512×512 PNG with transparency, a 16 px transparent margin.
- Every file is optional. A place without flair art uses its `places/` artwork.
- List the ones you draw in `theme.json` as `"flair": ["home", "boot-disk", "external-disk", "network-disk"]`
  so `tools/check_themes.py` checks them.
- Favorites never use flair.

## Adding a bundled theme

Bundled themes are generated, not drawn by hand. In [`tools/icongen/gen.py`](../tools/icongen/gen.py):

1. Write a function that returns the SVG for one category by calling `art(...)` with your object and how the symbol sits on it. The existing themes are short examples. The plain folders in `Themes/_base/` (and `_base/dark/`) are generated by the same script from `BASE_COLORS` and `BASE_COLORS_DARK`.
2. Add an entry to `THEMES` with a `night=Night(...)` palette for the dark version (see [`tools/icongen/night.py`](../tools/icongen/night.py)): how much to dim, the moonlight tint, colours that are light sources and stay as they are (`keep`), and hand-picked replacements (`map`), usually for the symbol. Alternatively set `native_dark=True` and have your function take `dark` and draw both versions itself, as Pickleball does.
3. In [`tools/icongen/places.py`](../tools/icongen/places.py), add a class with `boot()`, `external()`, `network()`, `home()` and `fav(place, i)`, and register it in `THEME_PLACES`. With `native_dark = True` on the class, each method also takes `dark`.
4. In [`tools/icongen/flair.py`](../tools/icongen/flair.py), add a `STYLES` entry: the colours of the ball, court, paddles and flame, plus finishing touches such as glowing outlines (`rim`, `rim_glow`), `snow`, wood `grain` or `gloss`. Colours that glow keep their colour in the night palette automatically.
5. Rebuild and check:

```bash
python3 tools/icongen/gen.py my-theme
```

```bash
python3 tools/check_themes.py
```

```bash
python3 tools/site/build.py
```

Glyphs are shared by every theme and live in [`tools/icongen/glyphs.py`](../tools/icongen/glyphs.py). Keep new artwork original: no vendor logos and no copies of another operating system's icons.
