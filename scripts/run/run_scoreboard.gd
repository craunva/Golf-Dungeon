class_name RunScoreboard
extends RefCounted
## The end-of-run scoreboard panel (desktop; VR shows RunState.scoreboard_text
## over the cup and in the pause menu): the result, a row per hole with each
## golfer's strokes, then totals against par and the hearts left.


static func build(run: RunState, footer: String) -> PanelContainer:
	var panel := UIStyle.frame(0.94)
	panel.name = "RunScoreboard"
	panel.custom_minimum_size = Vector2(460, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)
	var title := "Wiped out on hole %d" % run.results.size() if run.wiped else "Run complete!"
	col.add_child(UIStyle.label(title, 32, UIStyle.GOLD))
	col.add_child(UIStyle.label("%s run  ·  %d of %d holes played" % [RunState.MODE_NAMES[run.mode],
			run.results.size(), run.length], 16, UIStyle.MUTED))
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
		cell.call(str(i + 1), dim)
		cell.call(str(r.par) if played else "-", dim)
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

