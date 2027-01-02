#!/usr/bin/env python3
"""Builds svg/ (one SVG per pictogram) and tags.json (what each tag shows now and next)."""
import json, os
from preview import d_of
import icons
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(HERE, "svg"); os.makedirs(OUT, exist_ok=True)
# Order of the cells in the sheet of current symbols (see README).
SF = "archivebox,arrow.up.and.down,arrow.up.arrow.down,bag,bed.double,bolt,book,books.vertical,building,building.2,building.columns,cart,chair,chart.bar,checkerboard.rectangle,circle.grid.2x2,circle.hexagongrid,circle.lefthalf.filled,cross,cube,cube.transparent,curtains.closed,doc.richtext,door.garage.closed,door.left.hand.closed,door.left.hand.open,drop,ellipsis,figure.walk,flag,flame,fork.knife,gearshape.2,globe,house,laptopcomputer,leaf,lightbulb,line.diagonal,link,map,moon,mountain.2,paintbrush,paintbrush.pointed,paintpalette,pencil.and.outline,person.3,person.crop.rectangle,photo.artframe,rectangle,rectangle.bottomhalf.inset.filled,rectangle.grid.1x2,rectangle.grid.3x2,rectangle.portrait,rectangle.split.2x2,rectangle.split.3x1,rectangle.split.3x3,rectangle.tophalf.filled,rectangle.tophalf.inset.filled,refrigerator,road.lanes,ruler,scribble,scribble.variable,seal,shower,sofa,square,square.3.layers.3d,square.dashed,square.dashed.inset.filled,square.grid.2x2,square.grid.3x3,square.grid.3x3.square,square.split.2x2,square.split.bottomrightquarter,square.stack.3d.up,squareshape,stairs,storefront,sun.max,testtube.2,theatermasks,tram,tree,triangle,water.waves,wind,wineglass,wrench.and.screwdriver".split(",")
# label | current symbol | new icon ("-" keeps today's, "@name" switches to another Apple symbol)
T = {
"Typology": "Residential|house|-;Office|building|-;Public|building.columns|-;Commercial|storefront|-;Civic|flag|civic;Hospitality|bed.double|@suitcase.rolling;Heritage|building.columns|heritage;Industrial|gearshape.2|industrial;Landscape|tree|-;Infrastructure|road.lanes|infrastructure;Other|ellipsis|-",
"Concept": "Form|cube|-;Space|square.dashed|space;Light|sun.max|-;Materiality|square.grid.3x3|@swatchpalette;Structure|square.stack.3d.up|@table.furniture;Context|map|-;Circulation|figure.walk|-;Scale|ruler|scale;Colour|paintpalette|-;Other|ellipsis|-",
"Room": "Outdoor|building.2|@beach.umbrella;Lobby|door.left.hand.open|-;Hall|rectangle.portrait|@door.french.closed;Living|sofa|-;Bedroom|bed.double|-;Workspace|laptopcomputer|@lamp.desk;Kitchen|fork.knife|@stove;Bathroom|shower|-;Dining|fork.knife|-;Meeting|person.3|-;Auditorium|theatermasks|-;Library|books.vertical|-;Shop|cart|-;Showroom|bag|-;Bar|wineglass|-;Spa|drop|@figure.mind.and.body;Lab|testtube.2|-;Mechanical|gearshape.2|-;Chapel|cross|chapel;Storage|archivebox|-;Service|wrench.and.screwdriver|@wrench.adjustable;Stairs|stairs|stair;Atrium|building.columns|atrium;Lounge|sofa|@chair.lounge;Window|rectangle.split.2x2|shopwindow;Counter|rectangle.split.3x1|counter;Bridge|drawn|bridge;Tunnel|drawn|tunnel;Station|tram|-;Dam|water.waves|dam",
"Element": "Structure|square.stack.3d.up|@table.furniture;Vertical|stairs|@figure.stairs;Opening|door.left.hand.closed|@door.left.hand.open;Envelope|house|envelope;Finish|paintbrush|-;Detail|ruler|@pencil.and.ruler;Service|wrench.and.screwdriver|@wrench.adjustable;Product|sofa|-;Ornament|seal|@fleuron;Landscape|tree|-",
"Structure": "Wall|rectangle.portrait|wall;Column|building.columns|column;Beam|rectangle|beam;Slab|square|slab;Frame|square.split.2x2|frame",
"Vertical": "Stair|stairs|stair;Ramp|line.diagonal|@figure.roll;Railing|rectangle.split.3x1|railing;Elevator|arrow.up.arrow.down|@arrow.up.arrow.down.square;Escalator|arrow.up.and.down|escalator",
"Opening": "Door|door.left.hand.closed|-;Window|rectangle.split.2x2|@window.vertical.closed;Curtain wall|rectangle.split.3x3|-;Skylight|sun.max|@window.ceiling;Gate|door.garage.closed|@pedestrian.gate.closed",
"Envelope": "Roof|triangle|roof;Facade|rectangle.grid.3x2|facade;Ceiling|rectangle.tophalf.inset.filled|@lamp.ceiling;Floor|rectangle.bottomhalf.inset.filled|-;Soffit|rectangle.tophalf.filled|soffit",
"Finish": "Tile|square.grid.3x3|-;Cladding|square.grid.2x2|cladding;Paint|paintbrush.pointed|-;Render|cube.transparent|render;Flooring|rectangle.grid.1x2|flooring",
"Detail": "Joint|link|@puzzlepiece;Section|square.dashed.inset.filled|@square.lefthalf.filled;Profile|squareshape|profile;Pattern|circle.grid.2x2|-;Trim|ruler|trim",
"Service": "HVAC|wind|@fan;Plumbing|drop|@spigot;Electrical|bolt|-;Fire|flame|-;Drainage|drop|@pipe.and.drop",
"Product": "Furniture|sofa|@chair;Lighting|lightbulb|-;Appliance|refrigerator|-;Decor|leaf|@camera.macro;Fixture|shower|-",
"Ornament": "Cornice|scribble.variable|cornice;Moulding|scribble|moulding;Relief|square.3.layers.3d|@fossil.shell;Frieze|rectangle.split.3x1|frieze;Inlay|square.grid.3x3.square|@mosaic",
"Landscape": "Paving|square.grid.3x3|paving;Planting|leaf|-;Water|drop|@water.waves;Fence|rectangle.split.3x1|fence;Bench|chair|bench",
"Materiality": "Concrete|square.grid.3x3|concrete;Brick|rectangle.split.3x1|brick;Stone|mountain.2|stone;Timber|tree|timber;Metal|circle.hexagongrid|metal;Glass|cube.transparent|glass;Plaster|paintbrush|render;Tile|checkerboard.rectangle|-;Fabric|curtains.closed|-;Other|ellipsis|-",
"Kind": "Artwork|photo.artframe|-;Book|book|-;Drawing|pencil.and.outline|-;Plan|ruler|plan;Render|cube.transparent|-;Diagram|chart.bar|@flowchart;Web|globe|-;Model|cube|-;Contact|person.crop.rectangle|-;Other|ellipsis|-",
"Visual": "Colorful|paintpalette|-;Monochrome|circle.lefthalf.filled|-;Textured|square.grid.3x3|@aqi.medium;Minimal|square|-;Patterned|circle.grid.2x2|-;Ornate|seal|@fleuron;Geometric|triangle|geometric;Organic|leaf|-;Dark|moon|-;Light|sun.max|-",
}
paths = {n: d_of(n) for n in icons.ICONS}
for n, d in paths.items():
    open(f"{OUT}/{n}.svg", "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 28 28"><path d="{d}"/></svg>\n')
rows = {g: [dict(zip(("label", "now", "new"), e.split("|"))) for e in v.split(";")] for g, v in T.items()}
used = {e["new"] for v in rows.values() for e in v}
apple = sorted(n[1:] for n in used if n[0] == "@" and n[1:] not in SF)   # extra Apple symbols, drawn after SF in the sheet
assert {n for n in used if n[0] not in "-@"} == set(paths), (used ^ set(paths))
assert all(e["now"] in SF or e["now"] == "drawn" for v in rows.values() for e in v)
json.dump({"sf": SF + apple, "groups": rows, "paths": paths}, open(os.path.join(HERE, "tags.json"), "w"))
tot = sum(map(len, rows.values())); ch = sum(e["new"] != "-" for v in rows.values() for e in v)
print(len(paths), "drawn;", tot, "tags;", ch, "change")
from collections import Counter
cnt = Counter(e["now"] for v in rows.values() for e in v if e["now"] != "ellipsis"); print("shared now:", sum(c for c in cnt.values() if c > 1), cnt.most_common(8))
