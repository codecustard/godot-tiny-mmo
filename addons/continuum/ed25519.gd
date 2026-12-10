class_name ContinuumEd25519
extends RefCounted
## Ed25519 (RFC 8032) sign and verify, and SHA-512, in pure GDScript (no native crypto needed).
## Ported from TweetNaCl (public domain): field elements are 16 limbs of 16 bits, which fit
## comfortably in GDScript's 64-bit ints. Signing is for game servers (server mode, docs/mmo.md):
## keep the 32-byte seed on the server only, never in a client build. Speed: see docs/godot.md.

const _M32 := 0xffffffff

const _K := [
	0x428a2f98, 0xd728ae22, 0x71374491, 0x23ef65cd, 0xb5c0fbcf, 0xec4d3b2f, 0xe9b5dba5, 0x8189dbbc,
	0x3956c25b, 0xf348b538, 0x59f111f1, 0xb605d019, 0x923f82a4, 0xaf194f9b, 0xab1c5ed5, 0xda6d8118,
	0xd807aa98, 0xa3030242, 0x12835b01, 0x45706fbe, 0x243185be, 0x4ee4b28c, 0x550c7dc3, 0xd5ffb4e2,
	0x72be5d74, 0xf27b896f, 0x80deb1fe, 0x3b1696b1, 0x9bdc06a7, 0x25c71235, 0xc19bf174, 0xcf692694,
	0xe49b69c1, 0x9ef14ad2, 0xefbe4786, 0x384f25e3, 0x0fc19dc6, 0x8b8cd5b5, 0x240ca1cc, 0x77ac9c65,
	0x2de92c6f, 0x592b0275, 0x4a7484aa, 0x6ea6e483, 0x5cb0a9dc, 0xbd41fbd4, 0x76f988da, 0x831153b5,
	0x983e5152, 0xee66dfab, 0xa831c66d, 0x2db43210, 0xb00327c8, 0x98fb213f, 0xbf597fc7, 0xbeef0ee4,
	0xc6e00bf3, 0x3da88fc2, 0xd5a79147, 0x930aa725, 0x06ca6351, 0xe003826f, 0x14292967, 0x0a0e6e70,
	0x27b70a85, 0x46d22ffc, 0x2e1b2138, 0x5c26c926, 0x4d2c6dfc, 0x5ac42aed, 0x53380d13, 0x9d95b3df,
	0x650a7354, 0x8baf63de, 0x766a0abb, 0x3c77b2a8, 0x81c2c92e, 0x47edaee6, 0x92722c85, 0x1482353b,
	0xa2bfe8a1, 0x4cf10364, 0xa81a664b, 0xbc423001, 0xc24b8b70, 0xd0f89791, 0xc76c51a3, 0x0654be30,
	0xd192e819, 0xd6ef5218, 0xd6990624, 0x5565a910, 0xf40e3585, 0x5771202a, 0x106aa070, 0x32bbd1b8,
	0x19a4c116, 0xb8d2d0c8, 0x1e376c08, 0x5141ab53, 0x2748774c, 0xdf8eeb99, 0x34b0bcb5, 0xe19b48a8,
	0x391c0cb3, 0xc5c95a63, 0x4ed8aa4a, 0xe3418acb, 0x5b9cca4f, 0x7763e373, 0x682e6ff3, 0xd6b2b8a3,
	0x748f82ee, 0x5defb2fc, 0x78a5636f, 0x43172f60, 0x84c87814, 0xa1f0ab72, 0x8cc70208, 0x1a6439ec,
	0x90befffa, 0x23631e28, 0xa4506ceb, 0xde82bde9, 0xbef9a3f7, 0xb2c67915, 0xc67178f2, 0xe372532b,
	0xca273ece, 0xea26619c, 0xd186b8c7, 0x21c0c207, 0xeada7dd6, 0xcde0eb1e, 0xf57d4f7f, 0xee6ed178,
	0x06f067aa, 0x72176fba, 0x0a637dc5, 0xa2c898a6, 0x113f9804, 0xbef90dae, 0x1b710b35, 0x131c471b,
	0x28db77f5, 0x23047d84, 0x32caab7b, 0x40c72493, 0x3c9ebe0a, 0x15c9bebc, 0x431d67c4, 0x9c100d4c,
	0x4cc5d4be, 0xcb3e42b6, 0x597f299c, 0xfc657e2a, 0x5fcb6fab, 0x3ad6faec, 0x6c44198c, 0x4a475817,
]

const _D := [0x78a3, 0x1359, 0x4dca, 0x75eb, 0xd8ab, 0x4141, 0x0a4d, 0x0070, 0xe898, 0x7779, 0x4079, 0x8cc7, 0xfe73, 0x2b6f, 0x6cee, 0x5203]
const _D2 := [0xf159, 0x26b2, 0x9b94, 0xebd6, 0xb156, 0x8283, 0x149a, 0x00e0, 0xd130, 0xeef3, 0x80f2, 0x198e, 0xfce7, 0x56df, 0xd9dc, 0x2406]
const _X := [0xd51a, 0x8f25, 0x2d60, 0xc956, 0xa7b2, 0x9525, 0xc760, 0x692c, 0xdc5c, 0xfdd6, 0xe231, 0xc0a4, 0x53fe, 0xcd6e, 0x36d3, 0x2169]
const _Y := [0x6658, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666]
const _I := [0xa0b0, 0x4a0e, 0x1b27, 0xc4ee, 0xe478, 0xad2f, 0x1806, 0x2f43, 0xd7a7, 0x3dfb, 0x0099, 0x2b4d, 0xdf0b, 0x4fc1, 0x2480, 0x2b83]
const _L := [0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10]


## True if `sig` (64 bytes) is a valid Ed25519 signature of `msg` by public key `pub` (32 bytes).
static func verify(msg: PackedByteArray, sig: PackedByteArray, pub: PackedByteArray) -> bool:
	if sig.size() != 64 or pub.size() != 32:
		return false
	if not _s_below_l(sig):
		return false  # RFC 8032: S must be below the group order
	var q := [_gf(), _gf(), _gf(), _gf()]
	if not _unpackneg(q, pub):
		return false
	var hin := PackedByteArray()
	hin.append_array(sig.slice(0, 32))
	hin.append_array(pub)
	hin.append_array(msg)
	var h := _to_ints(sha512(hin))
	_reduce(h)
	var p := [_gf(), _gf(), _gf(), _gf()]
	_scalarmult(p, q, h)
	var s := _to_ints(sig.slice(32, 64))
	_scalarbase(q, s)
	_add(p, q)
	var t := _pack(p)
	for i in 32:
		if t[i] != sig[i]:
			return false
	return true


## The 32-byte public key for a 32-byte secret seed. Empty if the seed isn't 32 bytes.
static func public_key(seed: PackedByteArray) -> PackedByteArray:
	if seed.size() != 32:
		return PackedByteArray()
	var p := [_gf(), _gf(), _gf(), _gf()]
	_scalarbase(p, _clamped(seed))
	return _pack(p)


## Sign `msg` with a 32-byte seed: a 64-byte signature. Empty if the seed isn't 32 bytes.
## Pass the seed's public key (from public_key, computed once) to save half the work.
static func sign(msg: PackedByteArray, seed: PackedByteArray, pub: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	if seed.size() != 32:
		return PackedByteArray()
	if pub.size() != 32:
		pub = public_key(seed)
	var d := _clamped(seed)
	var full := sha512(seed)
	var rin := full.slice(32, 64)
	rin.append_array(msg)
	var r := _to_ints(sha512(rin))
	_reduce(r)
	var p := [_gf(), _gf(), _gf(), _gf()]
	_scalarbase(p, r)
	var big_r := _pack(p)
	var hin := big_r.duplicate()
	hin.append_array(pub)
	hin.append_array(msg)
	var h := _to_ints(sha512(hin))
	_reduce(h)
	var x := []
	x.resize(64)
	x.fill(0)
	for i in 32:
		x[i] = r[i]
	for i in 32:
		for j in 32:
			x[i + j] += h[i] * d[j]
	var s := []
	s.resize(32)
	_modL(s, x)
	var sig := big_r
	for i in 32:
		sig.append(s[i])
	return sig


static func _clamped(seed: PackedByteArray) -> Array:
	var d := _to_ints(sha512(seed))
	d[0] &= 248
	d[31] &= 127
	d[31] |= 64
	return d


static func _s_below_l(sig: PackedByteArray) -> bool:
	for i in range(31, -1, -1):
		if sig[32 + i] < _L[i]:
			return true
		if sig[32 + i] > _L[i]:
			return false
	return false


## SHA-512 digest (64 bytes). 64-bit words are kept as 32-bit halves, so nothing overflows.
static func sha512(data: PackedByteArray) -> PackedByteArray:
	var hh := [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
	var hl := [0xf3bcc908, 0x84caa73b, 0xfe94f82b, 0x5f1d36f1, 0xade682d1, 0x2b3e6c1f, 0xfb41bd6b, 0x137e2179]
	var m := data.duplicate()
	var bitlen := data.size() * 8
	m.append(0x80)
	while m.size() % 128 != 112:
		m.append(0)
	for i in 8:
		m.append(0)
	for i in range(7, -1, -1):
		m.append((bitlen >> (i * 8)) & 0xff)
	var wh := []
	var wl := []
	wh.resize(80)
	wl.resize(80)
	for block in range(0, m.size(), 128):
		for t in 16:
			var o := block + t * 8
			wh[t] = (m[o] << 24) | (m[o + 1] << 16) | (m[o + 2] << 8) | m[o + 3]
			wl[t] = (m[o + 4] << 24) | (m[o + 5] << 16) | (m[o + 6] << 8) | m[o + 7]
		for t in range(16, 80):
			# s0 = rotr1 ^ rotr8 ^ shr7 of w[t-15]; s1 = rotr19 ^ rotr61 ^ shr6 of w[t-2]
			var ah: int = wh[t - 15]
			var al: int = wl[t - 15]
			var s0h := _rh(ah, al, 1) ^ _rh(ah, al, 8) ^ (ah >> 7)
			var s0l := _rl(ah, al, 1) ^ _rl(ah, al, 8) ^ (((al >> 7) | (ah << 25)) & _M32)
			var bh: int = wh[t - 2]
			var bl: int = wl[t - 2]
			var s1h := _rh(bh, bl, 19) ^ _rh(bh, bl, 61) ^ (bh >> 6)
			var s1l := _rl(bh, bl, 19) ^ _rl(bh, bl, 61) ^ (((bl >> 6) | (bh << 26)) & _M32)
			var lo: int = s1l + wl[t - 7] + s0l + wl[t - 16]
			wh[t] = (s1h + wh[t - 7] + s0h + wh[t - 16] + (lo >> 32)) & _M32
			wl[t] = lo & _M32
		var a := hh.duplicate()
		var b := hl.duplicate()
		for t in 80:
			var eh: int = a[4]
			var el: int = b[4]
			var S1h := _rh(eh, el, 14) ^ _rh(eh, el, 18) ^ _rh(eh, el, 41)
			var S1l := _rl(eh, el, 14) ^ _rl(eh, el, 18) ^ _rl(eh, el, 41)
			var chh: int = (eh & a[5]) ^ ((~eh & _M32) & a[6])
			var chl: int = (el & b[5]) ^ ((~el & _M32) & b[6])
			var t1l: int = b[7] + S1l + chl + _K[t * 2 + 1] + wl[t]
			var t1h: int = a[7] + S1h + chh + _K[t * 2] + wh[t] + (t1l >> 32)
			t1l &= _M32
			t1h &= _M32
			var ah2: int = a[0]
			var al2: int = b[0]
			var S0h := _rh(ah2, al2, 28) ^ _rh(ah2, al2, 34) ^ _rh(ah2, al2, 39)
			var S0l := _rl(ah2, al2, 28) ^ _rl(ah2, al2, 34) ^ _rl(ah2, al2, 39)
			var mjh: int = (ah2 & a[1]) ^ (ah2 & a[2]) ^ (a[1] & a[2])
			var mjl: int = (al2 & b[1]) ^ (al2 & b[2]) ^ (b[1] & b[2])
			var t2l: int = S0l + mjl
			var t2h: int = (S0h + mjh + (t2l >> 32)) & _M32
			t2l &= _M32
			for k in range(7, 0, -1):
				a[k] = a[k - 1]
				b[k] = b[k - 1]
			var el2: int = b[4] + t1l
			a[4] = (a[4] + t1h + (el2 >> 32)) & _M32
			b[4] = el2 & _M32
			var nl: int = t1l + t2l
			a[0] = (t1h + t2h + (nl >> 32)) & _M32
			b[0] = nl & _M32
		for k in 8:
			var sl: int = hl[k] + b[k]
			hh[k] = (hh[k] + a[k] + (sl >> 32)) & _M32
			hl[k] = sl & _M32
	var out := PackedByteArray()
	for k in 8:
		for v in [hh[k], hl[k]]:
			out.append((v >> 24) & 0xff)
			out.append((v >> 16) & 0xff)
			out.append((v >> 8) & 0xff)
			out.append(v & 0xff)
	return out


# 64-bit rotate right of (h, l) by n: high and low halves of the result.
static func _rh(h: int, l: int, n: int) -> int:
	if n >= 32:
		var tmp := h
		h = l
		l = tmp
		n -= 32
	if n == 0:
		return h
	return ((h >> n) | (l << (32 - n))) & _M32


static func _rl(h: int, l: int, n: int) -> int:
	if n >= 32:
		var tmp := h
		h = l
		l = tmp
		n -= 32
	if n == 0:
		return l
	return ((l >> n) | (h << (32 - n))) & _M32


# ---- field arithmetic mod 2^255 - 19 (TweetNaCl) ----

static func _gf(init: Array = []) -> Array:
	var r := []
	r.resize(16)
	r.fill(0)
	for i in init.size():
		r[i] = init[i]
	return r


static func _to_ints(b: PackedByteArray) -> Array:
	var r := []
	r.resize(b.size())
	for i in b.size():
		r[i] = b[i]
	return r


static func _fset(r: Array, a: Array) -> void:
	for i in 16:
		r[i] = a[i]


static func _car(o: Array) -> void:
	for i in 16:
		o[i] += 65536
		var c: int = o[i] >> 16
		if i < 15:
			o[i + 1] += c - 1
		else:
			o[0] += 38 * (c - 1)
		o[i] -= c * 65536


static func _sel(p: Array, q: Array, b: int) -> void:
	var c := ~(b - 1)
	for i in 16:
		var t: int = c & (p[i] ^ q[i])
		p[i] ^= t
		q[i] ^= t


static func _pack25519(n: Array) -> PackedByteArray:
	var m := _gf()
	var t := _gf(n)
	_car(t)
	_car(t)
	_car(t)
	for j in 2:
		m[0] = t[0] - 0xffed
		for i in range(1, 15):
			m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1)
			m[i - 1] &= 0xffff
		m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1)
		var b: int = (m[15] >> 16) & 1
		m[14] &= 0xffff
		_sel(t, m, 1 - b)
	var o := PackedByteArray()
	o.resize(32)
	for i in 16:
		o[2 * i] = t[i] & 0xff
		o[2 * i + 1] = (t[i] >> 8) & 0xff
	return o


static func _neq(a: Array, b: Array) -> bool:
	return _pack25519(a) != _pack25519(b)


static func _par(a: Array) -> int:
	return _pack25519(a)[0] & 1


static func _unpack25519(o: Array, n: PackedByteArray) -> void:
	for i in 16:
		o[i] = n[2 * i] + (n[2 * i + 1] << 8)
	o[15] &= 0x7fff


static func _A(o: Array, a: Array, b: Array) -> void:
	for i in 16:
		o[i] = a[i] + b[i]


static func _Z(o: Array, a: Array, b: Array) -> void:
	for i in 16:
		o[i] = a[i] - b[i]


static func _M(o: Array, a: Array, b: Array) -> void:
	# Unrolled (generated): about 3x faster than the loops in GDScript.
	var a0: int = a[0]; var a1: int = a[1]; var a2: int = a[2]; var a3: int = a[3]; var a4: int = a[4]; var a5: int = a[5]; var a6: int = a[6]; var a7: int = a[7]
	var a8: int = a[8]; var a9: int = a[9]; var a10: int = a[10]; var a11: int = a[11]; var a12: int = a[12]; var a13: int = a[13]; var a14: int = a[14]; var a15: int = a[15]
	var b0: int = b[0]; var b1: int = b[1]; var b2: int = b[2]; var b3: int = b[3]; var b4: int = b[4]; var b5: int = b[5]; var b6: int = b[6]; var b7: int = b[7]
	var b8: int = b[8]; var b9: int = b[9]; var b10: int = b[10]; var b11: int = b[11]; var b12: int = b[12]; var b13: int = b[13]; var b14: int = b[14]; var b15: int = b[15]
	var t0: int = a0*b0
	var t1: int = a0*b1 + a1*b0
	var t2: int = a0*b2 + a1*b1 + a2*b0
	var t3: int = a0*b3 + a1*b2 + a2*b1 + a3*b0
	var t4: int = a0*b4 + a1*b3 + a2*b2 + a3*b1 + a4*b0
	var t5: int = a0*b5 + a1*b4 + a2*b3 + a3*b2 + a4*b1 + a5*b0
	var t6: int = a0*b6 + a1*b5 + a2*b4 + a3*b3 + a4*b2 + a5*b1 + a6*b0
	var t7: int = a0*b7 + a1*b6 + a2*b5 + a3*b4 + a4*b3 + a5*b2 + a6*b1 + a7*b0
	var t8: int = a0*b8 + a1*b7 + a2*b6 + a3*b5 + a4*b4 + a5*b3 + a6*b2 + a7*b1 + a8*b0
	var t9: int = a0*b9 + a1*b8 + a2*b7 + a3*b6 + a4*b5 + a5*b4 + a6*b3 + a7*b2 + a8*b1 + a9*b0
	var t10: int = a0*b10 + a1*b9 + a2*b8 + a3*b7 + a4*b6 + a5*b5 + a6*b4 + a7*b3 + a8*b2 + a9*b1 + a10*b0
	var t11: int = a0*b11 + a1*b10 + a2*b9 + a3*b8 + a4*b7 + a5*b6 + a6*b5 + a7*b4 + a8*b3 + a9*b2 + a10*b1 + a11*b0
	var t12: int = a0*b12 + a1*b11 + a2*b10 + a3*b9 + a4*b8 + a5*b7 + a6*b6 + a7*b5 + a8*b4 + a9*b3 + a10*b2 + a11*b1 + a12*b0
	var t13: int = a0*b13 + a1*b12 + a2*b11 + a3*b10 + a4*b9 + a5*b8 + a6*b7 + a7*b6 + a8*b5 + a9*b4 + a10*b3 + a11*b2 + a12*b1 + a13*b0
	var t14: int = a0*b14 + a1*b13 + a2*b12 + a3*b11 + a4*b10 + a5*b9 + a6*b8 + a7*b7 + a8*b6 + a9*b5 + a10*b4 + a11*b3 + a12*b2 + a13*b1 + a14*b0
	var t15: int = a0*b15 + a1*b14 + a2*b13 + a3*b12 + a4*b11 + a5*b10 + a6*b9 + a7*b8 + a8*b7 + a9*b6 + a10*b5 + a11*b4 + a12*b3 + a13*b2 + a14*b1 + a15*b0
	var t16: int = a1*b15 + a2*b14 + a3*b13 + a4*b12 + a5*b11 + a6*b10 + a7*b9 + a8*b8 + a9*b7 + a10*b6 + a11*b5 + a12*b4 + a13*b3 + a14*b2 + a15*b1
	var t17: int = a2*b15 + a3*b14 + a4*b13 + a5*b12 + a6*b11 + a7*b10 + a8*b9 + a9*b8 + a10*b7 + a11*b6 + a12*b5 + a13*b4 + a14*b3 + a15*b2
	var t18: int = a3*b15 + a4*b14 + a5*b13 + a6*b12 + a7*b11 + a8*b10 + a9*b9 + a10*b8 + a11*b7 + a12*b6 + a13*b5 + a14*b4 + a15*b3
	var t19: int = a4*b15 + a5*b14 + a6*b13 + a7*b12 + a8*b11 + a9*b10 + a10*b9 + a11*b8 + a12*b7 + a13*b6 + a14*b5 + a15*b4
	var t20: int = a5*b15 + a6*b14 + a7*b13 + a8*b12 + a9*b11 + a10*b10 + a11*b9 + a12*b8 + a13*b7 + a14*b6 + a15*b5
	var t21: int = a6*b15 + a7*b14 + a8*b13 + a9*b12 + a10*b11 + a11*b10 + a12*b9 + a13*b8 + a14*b7 + a15*b6
	var t22: int = a7*b15 + a8*b14 + a9*b13 + a10*b12 + a11*b11 + a12*b10 + a13*b9 + a14*b8 + a15*b7
	var t23: int = a8*b15 + a9*b14 + a10*b13 + a11*b12 + a12*b11 + a13*b10 + a14*b9 + a15*b8
	var t24: int = a9*b15 + a10*b14 + a11*b13 + a12*b12 + a13*b11 + a14*b10 + a15*b9
	var t25: int = a10*b15 + a11*b14 + a12*b13 + a13*b12 + a14*b11 + a15*b10
	var t26: int = a11*b15 + a12*b14 + a13*b13 + a14*b12 + a15*b11
	var t27: int = a12*b15 + a13*b14 + a14*b13 + a15*b12
	var t28: int = a13*b15 + a14*b14 + a15*b13
	var t29: int = a14*b15 + a15*b14
	var t30: int = a15*b15
	t0 += 38 * t16
	t1 += 38 * t17
	t2 += 38 * t18
	t3 += 38 * t19
	t4 += 38 * t20
	t5 += 38 * t21
	t6 += 38 * t22
	t7 += 38 * t23
	t8 += 38 * t24
	t9 += 38 * t25
	t10 += 38 * t26
	t11 += 38 * t27
	t12 += 38 * t28
	t13 += 38 * t29
	t14 += 38 * t30
	t0 += 65536
	var c0_0: int = t0 >> 16
	t1 += c0_0 - 1
	t0 -= c0_0 * 65536
	t1 += 65536
	var c0_1: int = t1 >> 16
	t2 += c0_1 - 1
	t1 -= c0_1 * 65536
	t2 += 65536
	var c0_2: int = t2 >> 16
	t3 += c0_2 - 1
	t2 -= c0_2 * 65536
	t3 += 65536
	var c0_3: int = t3 >> 16
	t4 += c0_3 - 1
	t3 -= c0_3 * 65536
	t4 += 65536
	var c0_4: int = t4 >> 16
	t5 += c0_4 - 1
	t4 -= c0_4 * 65536
	t5 += 65536
	var c0_5: int = t5 >> 16
	t6 += c0_5 - 1
	t5 -= c0_5 * 65536
	t6 += 65536
	var c0_6: int = t6 >> 16
	t7 += c0_6 - 1
	t6 -= c0_6 * 65536
	t7 += 65536
	var c0_7: int = t7 >> 16
	t8 += c0_7 - 1
	t7 -= c0_7 * 65536
	t8 += 65536
	var c0_8: int = t8 >> 16
	t9 += c0_8 - 1
	t8 -= c0_8 * 65536
	t9 += 65536
	var c0_9: int = t9 >> 16
	t10 += c0_9 - 1
	t9 -= c0_9 * 65536
	t10 += 65536
	var c0_10: int = t10 >> 16
	t11 += c0_10 - 1
	t10 -= c0_10 * 65536
	t11 += 65536
	var c0_11: int = t11 >> 16
	t12 += c0_11 - 1
	t11 -= c0_11 * 65536
	t12 += 65536
	var c0_12: int = t12 >> 16
	t13 += c0_12 - 1
	t12 -= c0_12 * 65536
	t13 += 65536
	var c0_13: int = t13 >> 16
	t14 += c0_13 - 1
	t13 -= c0_13 * 65536
	t14 += 65536
	var c0_14: int = t14 >> 16
	t15 += c0_14 - 1
	t14 -= c0_14 * 65536
	t15 += 65536
	var c0_15: int = t15 >> 16
	t0 += 38 * (c0_15 - 1)
	t15 -= c0_15 * 65536
	t0 += 65536
	var c1_0: int = t0 >> 16
	t1 += c1_0 - 1
	t0 -= c1_0 * 65536
	t1 += 65536
	var c1_1: int = t1 >> 16
	t2 += c1_1 - 1
	t1 -= c1_1 * 65536
	t2 += 65536
	var c1_2: int = t2 >> 16
	t3 += c1_2 - 1
	t2 -= c1_2 * 65536
	t3 += 65536
	var c1_3: int = t3 >> 16
	t4 += c1_3 - 1
	t3 -= c1_3 * 65536
	t4 += 65536
	var c1_4: int = t4 >> 16
	t5 += c1_4 - 1
	t4 -= c1_4 * 65536
	t5 += 65536
	var c1_5: int = t5 >> 16
	t6 += c1_5 - 1
	t5 -= c1_5 * 65536
	t6 += 65536
	var c1_6: int = t6 >> 16
	t7 += c1_6 - 1
	t6 -= c1_6 * 65536
	t7 += 65536
	var c1_7: int = t7 >> 16
	t8 += c1_7 - 1
	t7 -= c1_7 * 65536
	t8 += 65536
	var c1_8: int = t8 >> 16
	t9 += c1_8 - 1
	t8 -= c1_8 * 65536
	t9 += 65536
	var c1_9: int = t9 >> 16
	t10 += c1_9 - 1
	t9 -= c1_9 * 65536
	t10 += 65536
	var c1_10: int = t10 >> 16
	t11 += c1_10 - 1
	t10 -= c1_10 * 65536
	t11 += 65536
	var c1_11: int = t11 >> 16
	t12 += c1_11 - 1
	t11 -= c1_11 * 65536
	t12 += 65536
	var c1_12: int = t12 >> 16
	t13 += c1_12 - 1
	t12 -= c1_12 * 65536
	t13 += 65536
	var c1_13: int = t13 >> 16
	t14 += c1_13 - 1
	t13 -= c1_13 * 65536
	t14 += 65536
	var c1_14: int = t14 >> 16
	t15 += c1_14 - 1
	t14 -= c1_14 * 65536
	t15 += 65536
	var c1_15: int = t15 >> 16
	t0 += 38 * (c1_15 - 1)
	t15 -= c1_15 * 65536
	o[0] = t0
	o[1] = t1
	o[2] = t2
	o[3] = t3
	o[4] = t4
	o[5] = t5
	o[6] = t6
	o[7] = t7
	o[8] = t8
	o[9] = t9
	o[10] = t10
	o[11] = t11
	o[12] = t12
	o[13] = t13
	o[14] = t14
	o[15] = t15


static func _S(o: Array, a: Array) -> void:
	_M(o, a, a)


static func _inv(o: Array, i: Array) -> void:
	var c := _gf(i)
	for a in range(253, -1, -1):
		_S(c, c)
		if a != 2 and a != 4:
			_M(c, c, i)
	_fset(o, c)


static func _pow2523(o: Array, i: Array) -> void:
	var c := _gf(i)
	for a in range(250, -1, -1):
		_S(c, c)
		if a != 1:
			_M(c, c, i)
	_fset(o, c)


# ---- points (extended coordinates) ----

static func _add(p: Array, q: Array) -> void:
	var a := _gf()
	var b := _gf()
	var c := _gf()
	var d := _gf()
	var e := _gf()
	var f := _gf()
	var g := _gf()
	var h := _gf()
	var t := _gf()
	_Z(a, p[1], p[0])
	_Z(t, q[1], q[0])
	_M(a, a, t)
	_A(b, p[0], p[1])
	_A(t, q[0], q[1])
	_M(b, b, t)
	_M(c, p[3], q[3])
	_M(c, c, _D2)
	_M(d, p[2], q[2])
	_A(d, d, d)
	_Z(e, b, a)
	_Z(f, d, c)
	_A(g, d, c)
	_A(h, b, a)
	_M(p[0], e, f)
	_M(p[1], h, g)
	_M(p[2], g, f)
	_M(p[3], e, h)


static func _cswap(p: Array, q: Array, b: int) -> void:
	for i in 4:
		_sel(p[i], q[i], b)


static func _pack(p: Array) -> PackedByteArray:
	var tx := _gf()
	var ty := _gf()
	var zi := _gf()
	_inv(zi, p[2])
	_M(tx, p[0], zi)
	_M(ty, p[1], zi)
	var r := _pack25519(ty)
	r[31] = r[31] ^ (_par(tx) << 7)
	return r


static func _scalarmult(p: Array, q: Array, s: Array) -> void:
	_fset(p[0], _gf())
	_fset(p[1], _gf([1]))
	_fset(p[2], _gf([1]))
	_fset(p[3], _gf())
	for i in range(255, -1, -1):
		var b: int = (s[i >> 3] >> (i & 7)) & 1
		_cswap(p, q, b)
		_add(q, p)
		_add(p, p)
		_cswap(p, q, b)


static func _scalarbase(p: Array, s: Array) -> void:
	# s*B from a table of k * 16^w * B (64 windows of 4 bits): 64 additions instead of a 256-step ladder.
	# Each window's entry is picked by scanning all 16 with _sel, so the work doesn't depend on the secret.
	var table := _base_table()
	_fset(p[0], _gf())
	_fset(p[1], _gf([1]))
	_fset(p[2], _gf([1]))
	_fset(p[3], _gf())
	var q := [_gf(), _gf(), _gf(), _gf()]
	for w in 64:
		var nib: int = (s[w >> 1] >> (4 * (w & 1))) & 15
		var row: Array = table[w]
		for c in 4:
			_fset(q[c], row[0][c])
		for k in range(1, 16):
			var mask := -1 if k == nib else 0
			var src: Array = row[k]
			for c in 4:
				var a: Array = q[c]
				var b: Array = src[c]
				for i in 16:
					a[i] ^= mask & (a[i] ^ b[i])
		_add(p, q)


static var _table: Array = []

## Built once (a few hundred ms on first use), then reused by every sign and public_key.
static func _base_table() -> Array:
	if not _table.is_empty():
		return _table
	var base := [_gf(), _gf(), _gf(), _gf()]
	_fset(base[0], _X)
	_fset(base[1], _Y)
	_fset(base[2], _gf([1]))
	_M(base[3], _X, _Y)
	for w in 64:
		var row := []
		row.append([_gf(), _gf([1]), _gf([1]), _gf()])
		for k in range(1, 16):
			var e := [(row[k - 1][0] as Array).duplicate(), (row[k - 1][1] as Array).duplicate(), (row[k - 1][2] as Array).duplicate(), (row[k - 1][3] as Array).duplicate()]
			_add(e, base)
			row.append(e)
		_table.append(row)
		var nb := [(row[15][0] as Array).duplicate(), (row[15][1] as Array).duplicate(), (row[15][2] as Array).duplicate(), (row[15][3] as Array).duplicate()]
		_add(nb, base)
		base = nb
	return _table


static func _modL(r: Array, x: Array) -> void:
	for i in range(63, 31, -1):
		var carry := 0
		var j := i - 32
		var k := i - 12
		while j < k:
			x[j] += carry - 16 * x[i] * _L[j - (i - 32)]
			carry = (x[j] + 128) >> 8
			x[j] -= carry * 256
			j += 1
		x[j] += carry
		x[i] = 0
	var carry2 := 0
	for j in 32:
		x[j] += carry2 - (x[31] >> 4) * _L[j]
		carry2 = x[j] >> 8
		x[j] &= 255
	for j in 32:
		x[j] -= carry2 * _L[j]
	for i in 32:
		x[i + 1] += x[i] >> 8
		r[i] = x[i] & 255


static func _reduce(r: Array) -> void:
	var x := r.duplicate()
	for i in 64:
		r[i] = 0
	_modL(r, x)
	r.resize(32)


static func _unpackneg(r: Array, p: PackedByteArray) -> bool:
	var t := _gf()
	var chk := _gf()
	var num := _gf()
	var den := _gf()
	var den2 := _gf()
	var den4 := _gf()
	var den6 := _gf()
	_fset(r[2], _gf([1]))
	_unpack25519(r[1], p)
	_S(num, r[1])
	_M(den, num, _D)
	_Z(num, num, r[2])
	_A(den, r[2], den)
	_S(den2, den)
	_S(den4, den2)
	_M(den6, den4, den2)
	_M(t, den6, num)
	_M(t, t, den)
	_pow2523(t, t)
	_M(t, t, num)
	_M(t, t, den)
	_M(t, t, den)
	_M(r[0], t, den)
	_S(chk, r[0])
	_M(chk, chk, den)
	if _neq(chk, num):
		_M(r[0], r[0], _I)
	_S(chk, r[0])
	_M(chk, chk, den)
	if _neq(chk, num):
		return false
	if _par(r[0]) == (p[31] >> 7):
		_Z(r[0], _gf(), r[0])
	_M(r[3], r[0], r[1])
	return true
