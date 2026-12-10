class_name ContinuumEd25519
extends RefCounted
## Ed25519 signature verification and SHA-512 in pure GDScript (no native crypto needed).
## Ported from TweetNaCl (public domain): field elements are 16 limbs of 16 bits, which fit
## comfortably in GDScript's 64-bit ints. Verify only: this addon never holds private keys.
## Slow-ish (tens of milliseconds per signature), fine for checking take-outs.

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
	var t := []
	t.resize(31)
	t.fill(0)
	for i in 16:
		var ai: int = a[i]
		for j in 16:
			t[i + j] += ai * b[j]
	for i in 15:
		t[i] += 38 * t[i + 16]
	for i in 16:
		o[i] = t[i]
	_car(o)
	_car(o)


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
	var q := [_gf(), _gf(), _gf(), _gf()]
	_fset(q[0], _X)
	_fset(q[1], _Y)
	_fset(q[2], _gf([1]))
	_M(q[3], _X, _Y)
	_scalarmult(p, q, s)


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
