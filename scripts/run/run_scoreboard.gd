class_name RunScoreboard
extends RefCounted
## The end-of-run scoreboard panel (desktop, and in VR on a panel in front of
## the player when the run ends, and in the pause menu): the result, a row per hole with each
## golfer's strokes, then totals against par and the hearts left.


static func build(run: RunState, footer: String) -> PanelContainer:
	var panel := UIStyle.paper(Vector2(26, 20))
	panel.name = "RunScoreboard"
	panel.custom_minimum_size = Vector2(440, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var title := UIStyle.title(run.result_title(), 34, UIStyle.RED if run.wiped else UIStyle.HEADER)
	title.name = "Title"
	col.add_child(title)
	col.add_child(UIStyle.label("%s  ·  %d of %d holes played" % [
			run.title + " (" + RunState.MODE_NAMES[run.mode] + ")" if run.is_chapter() else RunState.MODE_NAMES[run.mode] + " run",
			run.results.size(), run.length], 16, UIStyle.INK_MUTED))
	if run.length > RunState.LENGTH:
		_card(col, run)
		col.add_child(UIStyle.label(footer, 16, UIStyle.INK_MUTED, true))
		return panel
	var grid := _table(2 + run.players.size())
	grid.name = "Grid"
	col.add_child(grid)
	_head(grid, "Hole")
	_head(grid, "Par")
	for p in run.players:
		_head(grid, String(p.name))
	for i in run.length:
		var played := i < run.results.size()
		var r: Dictionary = run.results[i] if played else {}
		_cell(grid, str(run.hole_number(i)), UIStyle.INK if played else UIStyle.INK_MUTED, NUMBER)
		_cell(grid, RunState.par_cell(r) if played else "")
		for p in run.players:
			var score: Dictionary = r.get("scores", {}).get(p.id, {})
			_score(grid, RunState._cell(score) if played else "", r, score, 17)
	_cell(grid, "Total", UIStyle.INK, TOTAL)
	var par_total := 0
	for r in run.results:
		par_total += int(r.par)
	_cell(grid, str(par_total), UIStyle.INK, TOTAL)
	for p in run.players:
		var t := run.totals(p.id)
		_cell(grid, "%d (%s)" % [t.strokes, RunState.over_par_text(t.strokes - t.par)], UIStyle.INK, TOTAL)
	_cell(grid, "Hearts", UIStyle.INK_MUTED)
	_cell(grid, "")
	for p in run.players:
		_cell(grid, "left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts), UIStyle.RED)
	col.add_child(UIStyle.label(footer, 16, UIStyle.INK_MUTED, true))
	return panel


## Cell grounds: plain paper, the hole numbers, the totals.
const PLAIN := Color(1, 1, 1, 0.28)
const NUMBER := Color(0.55, 0.62, 0.36, 0.28)
const TOTAL := Color(0.95, 0.76, 0.3, 0.45)


static func _table(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", 0)
	return grid


static func _head(grid: GridContainer, text: String, size := 16) -> void:
	var l := UIStyle.title(text, size, UIStyle.TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_stylebox_override("normal", UIStyle.cell(UIStyle.HEADER, Vector2(7, 3)))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(l)


static func _cell(grid: GridContainer, text: String, color := UIStyle.INK, ground := PLAIN, size := 17, l: Label = null) -> void:
	if l == null:
		l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(30, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_stylebox_override("normal", UIStyle.cell(ground, Vector2(5, 2)))
	grid.add_child(l)


## A score, marked by hand the way golfers do.
static func _score(grid: GridContainer, text: String, result: Dictionary, score: Dictionary, size := 16) -> void:
	var l := Mark.new()
	if not score.is_empty() and not score.gone and not score.fallen and not result.get("no_par", false):
		l.over = int(score.strokes) - int(result.par)
	_cell(grid, text, UIStyle.INK, PLAIN, size, l)


## A score cell with its pencil mark: a ring for under par, a box for over.
class Mark extends Label:
	var over := 0

	func _draw() -> void:
		if over == 0:
			return
		var c := size / 2.0
		var pts := PackedVector2Array()
		if over < 0:
			for i in 27:
				var a := i / 24.0 * TAU - 1.9
				pts.append(c + Vector2(cos(a) * 11.5, sin(a) * 10.0) * (1.0 + i * 0.003))
		else:
			pts = PackedVector2Array([c + Vector2(-10, -9), c + Vector2(10.5, -9.5), c + Vector2(10, 9.5), c + Vector2(-10.5, 9), c + Vector2(-9.7, -10.5)])
		draw_polyline(pts, UIStyle.UNDER_PAR if over < 0 else UIStyle.RED, 1.6, true)


## An 18-hole scorecard, golf style: holes across, Out (random half) and In
## (handcrafted half) as two blocks, a row of pars and one per golfer, then
## each golfer's total and hearts. Cells: strokes, "x" when fell or left.
static func _card(col: VBoxContainer, run: RunState) -> void:
	var halves := [[0, run.random_count, "Out"], [run.random_count, run.length, "In"]]
	for half in halves:
		var n: int = half[1] - half[0]
		var grid := _table(n + 2)
		grid.name = "Card" + String(half[2])
		col.add_child(grid)
		_head(grid, "Hole")
		for i in range(half[0], half[1]):
			_head(grid, str(run.hole_number(i)))
		_head(grid, half[2])
		_cell(grid, "Par", UIStyle.INK_MUTED)
		var par := 0
		for i in range(half[0], half[1]):
			var played := i < run.results.size()
			if played:
				par += int(run.results[i].par)
			_cell(grid, RunState.par_cell(run.results[i]) if played else "", UIStyle.INK_MUTED)
		_cell(grid, str(par), UIStyle.INK, TOTAL)
		for p in run.players:
			_cell(grid, String(p.name), UIStyle.INK, NUMBER)
			for i in range(half[0], half[1]):
				var r: Dictionary = run.results[i] if i < run.results.size() else {}
				var score: Dictionary = r.get("scores", {}).get(p.id, {})
				_score(grid, RunState._short(score) if not r.is_empty() else "", r, score)
			_cell(grid, str(run.totals_between(p.id, half[0], half[1]).strokes), UIStyle.INK, TOTAL)
	for p in run.players:
		var t := run.totals(p.id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.add_child(UIStyle.label("%s:  %d strokes (%s)" % [p.name, t.strokes, RunState.over_par_text(t.strokes - t.par)], 18, UIStyle.INK))
		row.add_child(UIStyle.label("left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts), 18, UIStyle.RED))
		col.add_child(row)
