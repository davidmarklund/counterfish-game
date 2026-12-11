// Bygger models/soldier.glb av Quaternius Universal Base Characters och
// Universal Animation Library (båda CC0, gratisversionerna [Standard]).
//
//   node tools/build_soldier.js <mapp med Superhero_Male_FullBody.gltf> <UAL1_Standard.glb> <mapp med nedskalade texturer> <ut.glb>
//
// Det som görs:
// - bara kroppen och ögonen tas med (inte ögonbryn och hår)
// - COLOR_0 får klädzoner, en kanal per plagg: r = byxor, g = tröja,
//   b = handskar och kängor (fötterna och smalbenet upp till 21 cm), a = luva. Det som blir över (0 i alla) är hud.
//   Zonen väljs efter vilket ben som styr punkten mest.
// - TEXCOORD_1 (UV2 i Godot) får x = västens yta på bålen och
//   y = remmar över bröstet (1) eller ärmarna (-1)
// - hår, skägg och ögonbryn (Hairstyles/Origin at 0) läggs till som egna,
//   oskinnade noder: Hair_Buzzed, Hair_Beard och Eyebrows_Regular
// - de animationer som spelet använder kopieras in. Bara rotationer tas med,
//   utom höftens läge, så att figurens egna proportioner behålls.

const fs = require('fs')
const path = require('path')

const [charDir, animPath, texDir, outPath] = process.argv.slice(2)

const ANIMS = [
	'Idle_Loop', 'Walk_Loop', 'Jog_Fwd_Loop', 'Crouch_Idle_Loop', 'Crouch_Fwd_Loop',
	'Pistol_Aim_Up', 'Pistol_Aim_Neutral', 'Pistol_Aim_Down', 'Pistol_Idle_Loop',
	'Pistol_Shoot', 'Pistol_Reload', 'Death01', 'Hit_Chest', 'Jump_Loop',
]

function readGlb(p) {
	const b = fs.readFileSync(p)
	const jl = b.readUInt32LE(12)
	const json = JSON.parse(b.slice(20, 20 + jl).toString())
	const bl = b.readUInt32LE(20 + jl)
	return { json, bin: b.slice(28 + jl, 28 + jl + bl) }
}

const charJson = JSON.parse(fs.readFileSync(path.join(charDir, 'Superhero_Male_FullBody.gltf')))
const charBin = fs.readFileSync(path.join(charDir, charJson.buffers[0].uri))
const anim = readGlb(animPath)

// ---- ny buffert: byggs upp bit för bit -------------------------------------
const chunks = []
let binLen = 0
const out = JSON.parse(JSON.stringify(charJson))
out.bufferViews = []
out.accessors = []
function addView(buf, target) {
	while (binLen % 4) { chunks.push(Buffer.alloc(1)); binLen++ }
	const v = { buffer: 0, byteOffset: binLen, byteLength: buf.length }
	if (target) v.target = target
	chunks.push(buf); binLen += buf.length
	out.bufferViews.push(v)
	return out.bufferViews.length - 1
}
function accessorBytes(json, bin, i) {
	const a = json.accessors[i]
	const v = json.bufferViews[a.bufferView]
	const comp = { 5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4 }[a.componentType]
	const n = { SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4, MAT4: 16 }[a.type]
	const elem = comp * n
	const stride = v.byteStride || elem
	const start = (v.byteOffset || 0) + (a.byteOffset || 0)
	const res = Buffer.alloc(a.count * elem)
	for (let k = 0; k < a.count; k++) bin.copy(res, k * elem, start + k * stride, start + k * stride + elem)
	return res
}
function copyAccessor(json, bin, i, target) {
	const a = JSON.parse(JSON.stringify(json.accessors[i]))
	a.bufferView = addView(accessorBytes(json, bin, i), target)
	delete a.byteOffset
	out.accessors.push(a)
	return out.accessors.length - 1
}
function floatsOf(json, bin, i) {
	const b = accessorBytes(json, bin, i)
	return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.length))
}

// ---- kroppen och ögonen ----------------------------------------------------
const jointNames = charJson.skins[0].joints.map(i => charJson.nodes[i].name)
function zoneOf(bone) {
	if (bone === 'Head' || bone === 'neck_01') return 3                       // luva
	if (/^(hand|index|middle|pinky|ring|thumb)_/.test(bone)) return 2         // handskar
	if (/^(foot|ball)_/.test(bone)) return 2                                  // kängor
	if (/^(spine|clavicle|upperarm|lowerarm)/.test(bone)) return 1            // tröja
	return 0                                                                  // byxor (höft, lår, vad)
}
const meshMap = {}
out.meshes = []
for (const node of out.nodes) {
	if (node.mesh == null) continue
	const name = node.name
	if (name === 'Eyebrows') { delete node.mesh; delete node.skin; continue }
	const src = charJson.meshes[node.mesh]
	if (meshMap[node.mesh] == null) {
		const m = { name: src.name, primitives: [] }
		for (const p of src.primitives) {
			const q = { attributes: {}, material: p.material, mode: p.mode }
			for (const key of ['POSITION', 'NORMAL', 'TEXCOORD_0', 'JOINTS_0', 'WEIGHTS_0'])
				q.attributes[key] = copyAccessor(charJson, charBin, p.attributes[key], 34962)
			q.indices = copyAccessor(charJson, charBin, p.indices, 34963)
			if (name === 'SuperHero_Male') {
				const pos = floatsOf(charJson, charBin, p.attributes.POSITION)
				const wts = floatsOf(charJson, charBin, p.attributes.WEIGHTS_0)
				const jb = accessorBytes(charJson, charBin, p.attributes.JOINTS_0)
				const ja = charJson.accessors[p.attributes.JOINTS_0]
				const count = pos.length / 3
				const col = Buffer.alloc(count * 4)
				const uv2 = new Float32Array(count * 2)
				for (let k = 0; k < count; k++) {
					const sum = [0, 0, 0, 0]
					let arm = 0
					for (let w = 0; w < 4; w++) {
						const j = ja.componentType === 5121 ? jb[k * 4 + w] : jb.readUInt16LE((k * 4 + w) * 2)
						sum[zoneOf(jointNames[j])] += wts[k * 4 + w]
						if (/^(upperarm|lowerarm)/.test(jointNames[j])) arm += wts[k * 4 + w]
					}
					let z = sum.indexOf(Math.max(...sum))
					const x = pos[k * 3], y = pos[k * 3 + 1], zz = pos[k * 3 + 2]
					// kängornas skaft går en bit upp på smalbenet
					if (y < 0.21 && z === 0) z = 2
					// springa för ögonen i luvan
					if (z === 3 && y > 1.662 && y < 1.728 && zz > 0.02 && Math.abs(x) < 0.078) z = -1
					if (z >= 0) col[k * 4 + z] = 255
					// UV2: x = väst (bålen), y = remmar över bröstet
					const torso = z === 1 && Math.abs(x) < 0.2
					if (torso && y > 1.03 && y < 1.47) uv2[k * 2] = 1
					if (torso && y > 1.12 && y < 1.52 && Math.abs(Math.abs(x) - 0.09) < 0.032) uv2[k * 2 + 1] = 1
					// armarna (tröjans ärmar) får -1, så att de kan visas som bar hud
					if (z === 1 && arm > 0.5) uv2[k * 2 + 1] = -1
				}
				out.accessors.push({ bufferView: addView(Buffer.from(uv2.buffer), 34962), componentType: 5126, count, type: "VEC2" })
				q.attributes.TEXCOORD_1 = out.accessors.length - 1
				const ci = addView(col, 34962)
				out.accessors.push({ bufferView: ci, componentType: 5121, normalized: true, count, type: 'VEC4' })
				q.attributes.COLOR_0 = out.accessors.length - 1
			}
			m.primitives.push(q)
		}
		out.meshes.push(m)
		meshMap[node.mesh] = out.meshes.length - 1
	}
	node.mesh = meshMap[node.mesh]
}
// skinets bindningsmatriser
out.skins = charJson.skins.map(s => ({ ...s, inverseBindMatrices: copyAccessor(charJson, charBin, s.inverseBindMatrices) }))

// ---- hår och skägg: egna noder, utan skelett --------------------------------
const hairDir = path.join(charDir, "..", "..", "Hairstyles", "Origin at 0", "glTF (Godot)")
const HAIR_MAT = 3
for (const hn of ["Hair_Buzzed", "Hair_Beard", "Eyebrows_Regular"]) {
	const hj = JSON.parse(fs.readFileSync(path.join(hairDir, hn + ".gltf")))
	const hb = fs.readFileSync(path.join(hairDir, hj.buffers[0].uri))
	const m = { name: hn, primitives: [] }
	for (const p of hj.meshes[0].primitives) {
		m.primitives.push({ attributes: {
			POSITION: copyAccessor(hj, hb, p.attributes.POSITION, 34962),
			NORMAL: copyAccessor(hj, hb, p.attributes.NORMAL, 34962),
		}, indices: copyAccessor(hj, hb, p.indices, 34963), material: HAIR_MAT })
	}
	out.meshes.push(m)
	out.nodes.push({ name: hn, mesh: out.meshes.length - 1 })
	out.scenes[out.scene || 0].nodes.push(out.nodes.length - 1)
}

// ---- texturer: nedskalade, inbakade ----------------------------------------
const texFiles = { body: 'T_Superhero_Male_Dark.png', normal: 'T_Superhero_Male_Normal.png', eye: 'T_Eye_Brown.png' }
out.images = []
const texIndex = {}
for (const [k, f] of Object.entries(texFiles)) {
	out.images.push({ name: k, mimeType: 'image/png', bufferView: addView(fs.readFileSync(path.join(texDir, f))) })
	texIndex[k] = out.images.length - 1
}
out.textures = out.images.map((_, i) => ({ source: i, sampler: 0 }))
out.samplers = [{ magFilter: 9729, minFilter: 9987 }]
out.materials = [
	{ name: 'M_Unused' },
	{ name: 'M_Eyes', pbrMetallicRoughness: { baseColorTexture: { index: texIndex.eye }, metallicFactor: 0, roughnessFactor: 0.35 } },
	{ name: 'M_Body', normalTexture: { index: texIndex.normal }, pbrMetallicRoughness: { baseColorTexture: { index: texIndex.body }, metallicFactor: 0, roughnessFactor: 0.8 } },
	{ name: 'M_Hair', pbrMetallicRoughness: { baseColorFactor: [0.03, 0.02, 0.015, 1], metallicFactor: 0, roughnessFactor: 0.9 } },
]

// ---- animationer -----------------------------------------------------------
const nodeByName = {}
out.nodes.forEach((n, i) => { nodeByName[n.name] = i })
const pelvisScale = 0.949 / 0.917       // höftens höjd: figuren / animationsriggen
out.animations = []
for (const name of ANIMS) {
	const a = anim.json.animations.find(x => x.name === name)
	if (!a) throw new Error('saknar animation ' + name)
	const na = { name, channels: [], samplers: [] }
	for (const ch of a.channels) {
		const bone = anim.json.nodes[ch.target.node].name
		const path_ = ch.target.path
		if (path_ === 'scale') continue
		if (path_ === 'translation' && bone !== 'pelvis') continue
		if (nodeByName[bone] == null) continue
		const s = a.samplers[ch.sampler]
		const input = copyAccessor(anim.json, anim.bin, s.input)
		let output
		if (path_ === 'translation') {
			const f = floatsOf(anim.json, anim.bin, s.output).map(v => v * pelvisScale)
			const src = anim.json.accessors[s.output]
			out.accessors.push({ ...src, bufferView: addView(Buffer.from(f.buffer)), byteOffset: undefined,
				min: src.min && src.min.map(v => v * pelvisScale), max: src.max && src.max.map(v => v * pelvisScale) })
			output = out.accessors.length - 1
		} else {
			output = copyAccessor(anim.json, anim.bin, s.output)
		}
		na.samplers.push({ input, output, interpolation: s.interpolation })
		na.channels.push({ sampler: na.samplers.length - 1, target: { node: nodeByName[bone], path: path_ } })
	}
	out.animations.push(na)
}

// ---- skriv GLB ---------------------------------------------------------------
while (binLen % 4) { chunks.push(Buffer.alloc(1)); binLen++ }
const bin = Buffer.concat(chunks)
out.buffers = [{ byteLength: bin.length }]
out.asset = { version: '2.0', generator: 'counterfish build_soldier.js' }
let js = Buffer.from(JSON.stringify(out))
const pad = (4 - (js.length % 4)) % 4
js = Buffer.concat([js, Buffer.alloc(pad, 0x20)])
const header = Buffer.alloc(12)
header.writeUInt32LE(0x46546c67, 0); header.writeUInt32LE(2, 4)
header.writeUInt32LE(12 + 8 + js.length + 8 + bin.length, 8)
const jh = Buffer.alloc(8); jh.writeUInt32LE(js.length, 0); jh.writeUInt32LE(0x4e4f534a, 4)
const bh = Buffer.alloc(8); bh.writeUInt32LE(bin.length, 0); bh.writeUInt32LE(0x004e4942, 4)
fs.mkdirSync(path.dirname(outPath), { recursive: true })
fs.writeFileSync(outPath, Buffer.concat([header, jh, js, bh, bin]))
console.log('skrev', outPath, (fs.statSync(outPath).size / 1e6).toFixed(2), 'MB,', out.animations.length, 'animationer')
