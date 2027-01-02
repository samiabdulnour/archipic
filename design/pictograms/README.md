# Tag pictograms, filled set

A proposal from January 2027. Nothing here ships in the app yet.

Solid pictograms drawn to sit beside Apple's filled symbols, for the tags whose current
symbol is shared with another tag, says something else, or is only a plain shape. Tags
whose symbol already works keep it. `tags.json` lists every tag with its current symbol
(`now`) and its proposed one (`new`; `-` means unchanged, `@chair` means Apple's `chair`).

- `icons.py`: the drawings, as short recipes on a 24-unit grid.
- `build.py`: merges each recipe into one filled outline, and writes `svg/` and `tags.json`.
- `preview.py`: a contact sheet in `/tmp/sheet.png`.

Needs `pip install skia-pathops fonttools`, plus `cairosvg pillow` for the preview.

Drawing rules: solid shapes, 1.5-unit gaps between parts, softly rounded corners, about
20 units of live area. Show them at 29 pt where the app uses a 21 pt symbol.

The earlier outline study is in `../icon-study`. Renders of Apple's own symbols are not
kept here, because they are Apple's artwork.
