"""Reads the meshes, materials and pictures out of a .glb file with numpy alone."""
import io
import json
import struct

import numpy as np
from PIL import Image

_DTYPE = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
_WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


class Glb:
	def __init__(self, path):
		data = open(path, "rb").read()
		magic, _version, _length = struct.unpack("<III", data[:12])
		assert magic == 0x46546C67, "not a .glb file"
		size, _kind = struct.unpack("<II", data[12:20])
		self.json = json.loads(data[20:20 + size])
		start = 20 + size
		bin_size, _bin_kind = struct.unpack("<II", data[start:start + 8])
		self.bin = data[start + 8:start + 8 + bin_size]
		self._images = {}

	def accessor(self, index):
		acc = self.json["accessors"][index]
		view = self.json["bufferViews"][acc["bufferView"]]
		dtype = np.dtype(_DTYPE[acc["componentType"]])
		width = _WIDTH[acc["type"]]
		offset = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
		stride = view.get("byteStride", 0)
		count = acc["count"]
		if stride and stride != dtype.itemsize * width:
			raw = np.frombuffer(self.bin, dtype=np.uint8, count=stride * (count - 1) + dtype.itemsize * width, offset=offset)
			rows = np.lib.stride_tricks.as_strided(raw, shape=(count, dtype.itemsize * width), strides=(stride, 1))
			out = np.frombuffer(rows.tobytes(), dtype=dtype).reshape(count, width)
		else:
			out = np.frombuffer(self.bin, dtype=dtype, count=count * width, offset=offset).reshape(count, width)
		if acc.get("normalized"):
			out = out.astype(np.float32) / float(np.iinfo(dtype).max)
		return out[:, 0] if width == 1 else out

	def image(self, texture_index):
		"""The picture behind a texture, as a float RGB array from 0 to 1 (sRGB values)."""
		source = self.json["textures"][texture_index]["source"]
		if source not in self._images:
			view = self.json["bufferViews"][self.json["images"][source]["bufferView"]]
			offset = view.get("byteOffset", 0)
			img = Image.open(io.BytesIO(self.bin[offset:offset + view["byteLength"]])).convert("RGB")
			self._images[source] = np.asarray(img, dtype=np.float32) / 255.0
		return self._images[source]

	def parts(self):
		"""Each mesh as a dict: name, pos, normal, uv, tri, colour factor and texture index."""
		out = []
		for node in self.json["nodes"]:
			if "mesh" not in node:
				continue
			mesh = self.json["meshes"][node["mesh"]]
			for prim in mesh["primitives"]:
				attrs = prim["attributes"]
				pos = self.accessor(attrs["POSITION"]).astype(np.float64)
				normal = self.accessor(attrs["NORMAL"]).astype(np.float64) if "NORMAL" in attrs else None
				uv = self.accessor(attrs["TEXCOORD_0"]).astype(np.float64) if "TEXCOORD_0" in attrs else None
				if "indices" in prim:
					tri = self.accessor(prim["indices"]).astype(np.int64).reshape(-1, 3)
				else:
					tri = np.arange(len(pos), dtype=np.int64).reshape(-1, 3)
				mat = self.json["materials"][prim["material"]] if "material" in prim else {}
				pbr = mat.get("pbrMetallicRoughness", {})
				tex = pbr.get("baseColorTexture", {}).get("index")
				out.append({
					"name": mesh.get("name") or node.get("name") or "mesh",
					"pos": pos, "normal": normal, "uv": uv, "tri": tri,
					"factor": np.array(pbr.get("baseColorFactor", [1, 1, 1, 1])[:3], dtype=np.float64),
					"tex": tex,
					"metal": float(pbr.get("metallicFactor", 1.0)),
				})
		return out
