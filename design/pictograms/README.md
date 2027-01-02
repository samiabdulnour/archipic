# Tag pictograms, filled set

A proposal from January 2027. Nothing here ships in the app yet.

Solid pictograms drawn to sit beside Apple's filled symbols, for the tags whose current
symbol is shared with another tag, says something else, or is only a plain shape. Tags
whose symbol already works keep it. `tags.json` lists every tag with its current symbol
(`now`) and its proposed one (`new`). `-` means unchanged, `@name` means another of Apple's
symbols, and a plain name is a drawing from this folder.

Apple comes first: a tag gets its own drawing only when no SF Symbol available on iOS 17
says the same thing. That keeps the set looking native.

- `icons.py`: the drawings, as short recipes on a 28-unit grid.
- `build.py`: merges each recipe into one filled outline, and writes `svg/` and `tags.json`.
- `preview.py`: a contact sheet in `/tmp/sheet.png`.

Needs `pip install skia-pathops fonttools`, plus `cairosvg pillow` for the preview.

Drawing rules, measured from Apple's filled symbols at 21 pt: a 28-unit grid where one unit is about
one point, 1.8 lines with round ends, 1.5 gaps, 2.8 container corners, 19.5 square containers.
Buildings and figures are 22 to 24 high. People use the proportions of Apple's standing figure.
Show them in a 29 pt frame where the app uses a 21 pt symbol.

The earlier outline study is in `../icon-study`. Renders of Apple's own symbols are not
kept here, because they are Apple's artwork.
