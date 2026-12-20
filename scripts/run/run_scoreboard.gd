class_name RunScoreboard
extends RefCounted
## The end-of-run scoreboard panel (desktop, and in VR on a panel in front of
## the player when the run ends, and in the pause menu): the result, a row per hole with each
## golfer's strokes, then totals against par and the hearts left.


static func build(run: RunState, footer: String) -> PanelContainer:
	var panel := UIStyle.frame(0.94)
	panel.name = "RunScoreboard"
	panel.custom_minimum_size = Vector2(460, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)
	col.add_child(UIStyle.label(run.result_title(), 32, UIStyle.GOLD))
	col.add_child(UIStyle.label("%s  ·  %d of %d holes played" % [
			run.title + " (" + RunState.MODE_NAMES[run.mode] + ")" if run.is_chapter() else RunState.MODE_NAMES[run.mode] + " run",
			run.results.size(), run.length], 16, UIStyle.MUTED))
	if run.length > RunState.LENGTH:
		_card(col, run)
		col.add_child(UIStyle.label(footer, 16, UIStyle.MUTED, true))
		return panel
	var grid := GridContainer.new()
	grid.name = "Grid"
	grid.columns = 2 + run.players.size()
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	col.add_child(grid)
	var cell := func(text: String, color := UIStyle.TEXT, size := 17) -> void:
		var l := UIStyle.label(text, size, color)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(l)
	cell.call("Hole", UIStyle.MUTED)
	cell.call("Par", UIStyle.MUTED)
	for p in run.players:
		cell.call(String(p.name), UIStyle.GOLD)
	for i in run.length:
		var played := i < run.results.size()
		var r: Dictionary = run.results[i] if played else {}
		var dim := UIStyle.TEXT if played else UIStyle.MUTED.darkened(0.3)
		cell.call(str(run.hole_number(i)), dim)
		cell.call(RunState.par_cell(r) if played else "-", dim)
		for p in run.players:
			cell.call(RunState._cell(r.get("scores", {}).get(p.id, {})) if played else "-", dim)
	cell.call("Total", UIStyle.GOLD, 18)
	var par_total := 0
	for r in run.results:
		par_total += int(r.par)
	cell.call(str(par_total), UIStyle.GOLD, 18)
	for p in run.players:
		var t := run.totals(p.id)
		cell.call("%d (%s)" % [t.strokes, RunState.over_par_text(t.strokes - t.par)], UIStyle.GOLD, 18)
	cell.call("Hearts", UIStyle.MUTED)
	cell.call("", UIStyle.MUTED)
	for p in run.players:
		cell.call("left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts), Color(1, 0.45, 0.4))
	col.add_child(UIStyle.label(footer, 16, UIStyle.MUTED, true))
	return panel



## An 18-hole scorecard, golf style: holes across, Out (random half) and In
## (handcrafted half) as two blocks, a row of pars and one per golfer, then
## each golfer's total and hearts. Cells: strokes, "x" when fell or left.
static func _card(col: VBoxContainer, run: RunState) -> void:
	var halves := [[0, run.random_count, "Out"], [run.random_count, run.length, "In"]]
	for half in halves:
		var n: int = half[1] - half[0]
		var grid := GridContainer.new()
		grid.name = "Card" + String(half[2])
		grid.columns = n + 2
		grid.add_theme_constant_override("h_separation", 14)
		grid.add_theme_constant_override("v_separation", 2)
		col.add_child(grid)
		var cell := func(text: String, color := UIStyle.TEXT, size := 16) -> void:
			var l := UIStyle.label(text, size, color)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.custom_minimum_size = Vector2(26, 0)
			grid.add_child(l)
		cell.call("Hole", UIStyle.MUTED)
		for i in range(half[0], half[1]):
			cell.call(str(run.hole_number(i)), UIStyle.MUTED)
		cell.call(half[2], UIStyle.GOLD)
		cell.call("Par", UIStyle.MUTED)
		var par := 0
		for i in range(half[0], half[1]):
			var played := i < run.results.size()
			if played:
				par += int(run.results[i].par)
			cell.call(RunState.par_cell(run.results[i]) if played else "-", UIStyle.TEXT if played else UIStyle.MUTED.darkened(0.3))
		cell.call(str(par), UIStyle.GOLD)
		for p in run.players:
			cell.call(String(p.name), UIStyle.GOLD)
			for i in range(half[0], half[1]):
				var played := i < run.results.size()
				cell.call(RunState._short(run.results[i].scores.get(p.id, {})) if played else "-",
						UIStyle.TEXT if played else UIStyle.MUTED.darkened(0.3))
			cell.call(str(run.totals_between(p.id, half[0], half[1]).strokes), UIStyle.GOLD)
	for p in run.players:
		var t := run.totals(p.id)
		col.add_child(UIStyle.label("%s:  %d strokes (%s)   %s" % [p.name, t.strokes, RunState.over_par_text(t.strokes - t.par),
				"left" if p.gone else CombatPlay.hearts_text(p.hearts, p.max_hearts)], 18, UIStyle.GOLD))
