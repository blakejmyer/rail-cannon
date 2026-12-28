class_name Tex
extends RefCounted
## The game's textures, loaded once and given mipmaps so they stay smooth at a
## distance. Painted by tools/make_textures.py.

static var _cache := {}


static func of(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var img := (load("res://assets/tex/%s.png" % name) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[name] = t
	return t
