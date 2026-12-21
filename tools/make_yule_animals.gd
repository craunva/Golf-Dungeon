extends SceneTree
## Paints the forest animal cutouts of the Christmas chapter (YuleAnimals) to
## PNGs for the prop contact sheet: tools/blender/yule_renders/animals/
## <kind>@<width in metres>.png, which tools/blender/yule_build.py stands in
## the snow as boards.
##
##   godot --headless --path . -s res://tools/make_yule_animals.gd

const Animals := preload("res://scripts/scenery/yule_animals.gd")


func _init() -> void:
	var dir := ProjectSettings.globalize_path("res://tools/blender/yule_renders/animals")
	DirAccess.make_dir_recursive_absolute(dir)
	for kind in Animals.KINDS:
		var img: Image = Animals.paint(kind)
		var path := "%s/%s@%.2f.png" % [dir, kind, float(Animals.KINDS[kind][1])]
		print(path, " ", img.get_size(), " ", img.save_png(path))
	quit(0)
