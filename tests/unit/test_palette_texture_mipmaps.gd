extends TestCase
## Every palette texture imports with mipmaps (#2338). The palette shaders sample them with filter_linear_mipmap; without
## mipmaps the full-size texture is read at every distance and fine detail turns to grain and shimmer at range (the
## terrain did this until #2328, the creature textures until #2338).

const DIR: String = "res://assets/palette/textures/"


func _imports() -> Array[String]:
	var out: Array[String] = []
	for surface: String in DirAccess.get_directories_at(DIR):
		for f: String in DirAccess.get_files_at(DIR + surface):
			if f.ends_with(".png.import") or f.ends_with(".webp.import"):
				out.append(DIR + surface + "/" + f)
	return out


func test_every_palette_texture_imports_with_mipmaps() -> void:
	var files: Array[String] = _imports()
	expect(files.size() > 40, "found the palette textures' imports (%d)" % files.size())
	for path: String in files:
		var text: String = FileAccess.get_file_as_string(path)
		expect(text.contains("mipmaps/generate=true"), "%s generates mipmaps" % path)


func test_an_imported_organic_texture_has_mipmaps() -> void:
	var tex: Texture2D = load(DIR + "scales/scales_detail.png") as Texture2D
	expect(tex != null, "scales detail loads")
	if tex != null:
		var img: Image = tex.get_image()
		expect(img != null and img.has_mipmaps(), "scales detail has mipmaps once imported")
