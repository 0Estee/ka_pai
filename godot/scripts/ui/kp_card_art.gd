## Flat, low-detail card illustration in the geometric landscape style used by the mobile UI.
extends Control

const DATA := preload("res://scripts/ui/kp_data.gd")

var card_id := ""
var faction := ""
var kind := "unit"
var name_text := ""

const COLORS := {
	"demon": [Color("b64d3b"), Color("e4a95b")], "god": [Color("d9ad57"), Color("8cb7b0")],
	"sword": [Color("b64c3d"), Color("dca55a")], "music": [Color("9a6ba5"), Color("d5a8c9")],
	"science": [Color("397b91"), Color("8dc1b3")], "divine": [Color("4c88a0"), Color("e4c96e")],
	"alchemy": [Color("638f67"), Color("d4bb69")], "inferno": [Color("bb5539"), Color("e8a34a")],
	"frost": [Color("4d83a0"), Color("a8d3d2")], "sin": [Color("805673"), Color("c98578")],
	"party": [Color("cf7860"), Color("e6c56e")], "flame": [Color("bf5c34"), Color("edb34c")],
	"heart": [Color("a64f64"), Color("e1a276")]
}

func _draw() -> void:
	if size.x <= 1 or size.y <= 1:
		return
	var art := DATA.redrawn_texture(card_id)
	if art != null:
		# Center-crop the square illustration without stretching its silhouette.
		var source_size := size / maxf(size.x, size.y) * art.get_size()
		var source := Rect2((art.get_size() - source_size) * 0.5, source_size)
		draw_texture_rect_region(art, Rect2(Vector2.ZERO, size), source)
		return
	draw_set_transform(Vector2.ZERO, 0.0, size / Vector2(320, 400))
	var pair: Array = COLORS.get(faction, [Color("9a7652"), Color("d8bd83")])
	var sky: Color = Color("e8d7ad") if faction != "frost" and faction != "science" else Color("b8d5d2")
	var ground: Color = pair[0]
	var light: Color = pair[1]
	draw_rect(Rect2(0, 0, 320, 400), sky)
	# Sun, layered angular hills, and a compact row of stylized trees.
	draw_circle(Vector2(247, 70), 38, light.lightened(0.18))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 205), Vector2(58, 118), Vector2(104, 181), Vector2(163, 104), Vector2(238, 197), Vector2(280, 144), Vector2(320, 190), Vector2(320, 278), Vector2(0, 278)]), ground.lightened(0.12))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 230), Vector2(67, 168), Vector2(120, 225), Vector2(191, 151), Vector2(263, 223), Vector2(320, 182), Vector2(320, 300), Vector2(0, 300)]), ground.darkened(0.08))
	for i in 10:
		var x := 8.0 + float(i) * 34.0
		var th := 37.0 + float((i * 29 + card_id.hash()) % 35)
		var base := 281.0 + float((i % 3) * 9)
		draw_colored_polygon(PackedVector2Array([Vector2(x, base), Vector2(x + 13, base - th), Vector2(x + 26, base)]), Color("41544a").lerp(ground.darkened(0.3), 0.28))
	# Bottom ground band uses a quiet paper tone like the reference card frame.
	draw_rect(Rect2(0, 300, 320, 100), Color("d9c69c"))
	draw_line(Vector2(0, 302), Vector2(320, 302), ground.darkened(0.2), 3.0)
	if kind == "unit":
		_draw_unit(ground, light)
	else:
		_draw_tactic(ground, light)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_unit(ground: Color, light: Color) -> void:
	# Bold, readable heraldic silhouette and simple body shapes.
	var cx := 160.0
	draw_colored_polygon(PackedVector2Array([Vector2(105, 305), Vector2(117, 238), Vector2(147, 211), Vector2(174, 211), Vector2(203, 239), Vector2(216, 305)]), Color("f0dfb8"))
	draw_colored_polygon(PackedVector2Array([Vector2(124, 242), Vector2(145, 222), Vector2(173, 222), Vector2(197, 244), Vector2(188, 298), Vector2(132, 298)]), ground)
	draw_circle(Vector2(cx, 192), 25, Color("e8bd8b"))
	# Helmet / hair cap and small side plume change with card id for variation.
	draw_colored_polygon(PackedVector2Array([Vector2(134, 190), Vector2(140, 166), Vector2(159, 156), Vector2(181, 166), Vector2(187, 191), Vector2(177, 183), Vector2(145, 184)]), light.darkened(0.12))
	if abs(card_id.hash()) % 2 == 0:
		draw_colored_polygon(PackedVector2Array([Vector2(178, 166), Vector2(194, 148), Vector2(188, 177)]), ground.lightened(0.18))
	# Small shield sigil keeps the unit readable at phone scale.
	draw_colored_polygon(PackedVector2Array([Vector2(160, 252), Vector2(180, 261), Vector2(178, 282), Vector2(160, 294), Vector2(142, 282), Vector2(140, 261)]), Color("eed89a"))
	draw_line(Vector2(160, 260), Vector2(160, 283), ground.darkened(0.35), 4.0)
	draw_line(Vector2(151, 271), Vector2(169, 271), ground.darkened(0.35), 4.0)

func _draw_tactic(ground: Color, light: Color) -> void:
	# A large, clear object glyph replaces detailed scenery for spells and materials.
	var center := Vector2(160, 245)
	if kind == "raw":
		draw_circle(center, 42, light)
		draw_circle(center, 25, Color("d9c69c"))
		draw_colored_polygon(PackedVector2Array([center + Vector2(0, -55), center + Vector2(16, -8), center + Vector2(53, 0), center + Vector2(13, 13), center + Vector2(0, 55), center + Vector2(-14, 13), center + Vector2(-52, 0), center + Vector2(-13, -12)]), ground)
	else:
		var shield := PackedVector2Array([Vector2(160, 189), Vector2(207, 207), Vector2(199, 267), Vector2(160, 298), Vector2(121, 267), Vector2(113, 207)])
		draw_colored_polygon(shield, light)
		draw_polyline(PackedVector2Array([shield[0], shield[1], shield[2], shield[3], shield[4], shield[5], shield[0]]), ground.darkened(0.28), 5.0, true)
		draw_colored_polygon(PackedVector2Array([Vector2(151, 218), Vector2(169, 218), Vector2(169, 238), Vector2(188, 238), Vector2(188, 256), Vector2(169, 256), Vector2(169, 276), Vector2(151, 276), Vector2(151, 256), Vector2(132, 256), Vector2(132, 238), Vector2(151, 238)]), ground)
