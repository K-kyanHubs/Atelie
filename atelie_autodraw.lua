print("[Ateliê] carregando...")
--  Ateliê AutoDraw  |  Delta mobile
--  Cole o link, posicione a moldura sobre a área de desenho, toque em Desenhar.

--==PURE_BEGIN==  (sem APIs do Roblox: testável fora do jogo)
local floor, abs, min, max = math.floor, math.abs, math.min, math.max
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local breathe = function() end -- no jogo, devolve a tela a cada poucos milissegundos

local function inflate(src, pos, pause)
	local out, n, tick = {}, 0, 0
	local buf, cnt = 0, 0
	local function bits(need)
		while cnt < need do
			breathe()
			local b = src:byte(pos)
			assert(b, "PNG truncado")
			pos = pos + 1
			buf = buf + b * 2 ^ cnt
			cnt = cnt + 8
		end
		local m = 2 ^ need
		local v = buf % m
		buf = floor(buf / m)
		cnt = cnt - need
		return v
	end
	local function build(lengths, total)
		local count, sym, offs = {}, {}, {}
		for i = 0, 15 do count[i] = 0 end
		for i = 0, total - 1 do local l = lengths[i] or 0; count[l] = count[l] + 1 end
		offs[1] = 0
		for i = 1, 14 do offs[i + 1] = offs[i] + count[i] end
		for i = 0, total - 1 do
			local l = lengths[i] or 0
			if l > 0 then sym[offs[l]] = i; offs[l] = offs[l] + 1 end
		end
		return { count = count, sym = sym }
	end
	local function decode(h)
		local code, first, index = 0, 0, 0
		for len = 1, 15 do
			code = code + bits(1)
			local c = h.count[len]
			if code - first < c then return h.sym[index + code - first] end
			index = index + c
			first = (first + c) * 2
			code = code * 2
		end
		error("código Huffman inválido")
	end
	local lbase = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258}
	local lext = {0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0}
	local dbase = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577}
	local dext = {0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13}
	local order = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15}
	local final
	repeat
		final = bits(1)
		local kind = bits(2)
		if kind == 0 then
			buf, cnt = 0, 0
			local a, b = src:byte(pos, pos + 1)
			local len = a + b * 256
			pos = pos + 4
			for i = 0, len - 1 do n = n + 1; out[n] = assert(src:byte(pos + i), "PNG truncado") end
			pos = pos + len
		else
			assert(kind ~= 3, "bloco deflate inválido")
			local lit, dist
			if kind == 1 then
				local l, d = {}, {}
				for i = 0, 287 do l[i] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8 end
				for i = 0, 29 do d[i] = 5 end
				lit, dist = build(l, 288), build(d, 30)
			else
				local hl, hd, hc = bits(5) + 257, bits(5) + 1, bits(4) + 4
				local cl = {}
				for i = 1, hc do cl[order[i]] = bits(3) end
				local ch = build(cl, 19)
				local all, i = {}, 0
				while i < hl + hd do
					breathe()
					local s = decode(ch)
					if s < 16 then
						all[i] = s; i = i + 1
					else
						local val, rep = 0, 0
						if s == 16 then val, rep = all[i - 1], 3 + bits(2)
						elseif s == 17 then rep = 3 + bits(3)
						else rep = 11 + bits(7) end
						for _ = 1, rep do all[i] = val; i = i + 1 end
					end
				end
				local d = {}
				for k = 0, hd - 1 do d[k] = all[hl + k] end
				lit, dist = build(all, hl), build(d, hd)
			end
			while true do
				breathe()
				local s = decode(lit)
				tick = tick + 1
				if pause and tick % 20000 == 0 then pause() end
				if s == 256 then break end
				if s < 256 then
					n = n + 1; out[n] = s
				else
					s = s - 256
					local len = lbase[s] + bits(lext[s])
					local ds = decode(dist) + 1
					local from = n - (dbase[ds] + bits(dext[ds]))
					for k = 1, len do out[n + k] = out[from + k] end
					n = n + len
				end
			end
		end
	until final == 1
	return out, n
end

local function decodePNG(data, pause)
	assert(data:sub(1, 8) == "\137PNG\r\n\26\n", "resposta não é PNG")
	local function u32(p)
		local a, b, c, d = data:byte(p, p + 3)
		assert(d, "PNG truncado")
		return a * 16777216 + b * 65536 + c * 256 + d
	end
	local p, idat, plte, trns = 9, {}, nil, nil
	local w, h, depth, ctype
	while p + 8 <= #data do
		breathe()
		local len, kind = u32(p), data:sub(p + 4, p + 7)
		local body = data:sub(p + 8, p + 7 + len)
		assert(#body == len, "PNG truncado")
		if kind == "IHDR" then
			w, h = u32(p + 8), u32(p + 12)
			depth, ctype = body:byte(9), body:byte(10)
			assert(body:byte(13) == 0, "PNG entrelaçado não suportado")
		elseif kind == "PLTE" then plte = body
		elseif kind == "tRNS" then trns = body
		elseif kind == "IDAT" then idat[#idat + 1] = body
		elseif kind == "IEND" then break end
		p = p + 12 + len
	end
	assert(w and w > 0 and h > 0 and w <= 1024 and h <= 1024, "tamanho de imagem inválido")
	local ch = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[ctype]
	assert(ch, "tipo de PNG desconhecido")
	local raw, n = inflate(table.concat(idat), 3, pause)
	local stride = math.ceil(w * ch * depth / 8)
	local bpp = max(1, floor(ch * depth / 8))
	assert(n == (stride + 1) * h, "PNG incompleto")
	local R, G, B = {}, {}, {}
	local prev, i = {}, 1
	for y = 0, h - 1 do
		breathe()
		local f, row = raw[i], {}
		i = i + 1
		for x = 1, stride do
			local a = x > bpp and row[x - bpp] or 0
			local b = prev[x] or 0
			local c = x > bpp and prev[x - bpp] or 0
			local v = raw[i]
			i = i + 1
			if f == 1 then v = v + a
			elseif f == 2 then v = v + b
			elseif f == 3 then v = v + floor((a + b) / 2)
			elseif f == 4 then
				local e = a + b - c
				local pa, pb, pc = abs(e - a), abs(e - b), abs(e - c)
				v = v + ((pa <= pb and pa <= pc) and a or (pb <= pc and b or c))
			end
			row[x] = v % 256
		end
		prev = row
		if pause and y % 40 == 39 then pause() end
		local function sample(k) -- k começa em 0
			if depth == 8 then return row[k + 1] end
			if depth == 16 then return row[k * 2 + 1] end
			local per = 8 / depth
			local byte = row[floor(k / per) + 1]
			return floor(byte / 2 ^ (8 - depth * (k % per + 1))) % 2 ^ depth
		end
		for x = 0, w - 1 do
			local r, g, b, a = 0, 0, 0, 255
			if ctype == 3 then
				local k = sample(x)
				r, g, b = plte:byte(k * 3 + 1, k * 3 + 3)
				if trns then a = trns:byte(k + 1) or 255 end
			elseif ctype == 0 or ctype == 4 then
				local v = sample(x * ch)
				if ctype == 0 and depth < 8 then v = v * 255 / (2 ^ depth - 1) end
				r, g, b = v, v, v
				if ctype == 4 then a = sample(x * ch + 1) end
			else
				r, g, b = sample(x * ch), sample(x * ch + 1), sample(x * ch + 2)
				if ctype == 6 then a = sample(x * ch + 3) end
			end
			local j, t = y * w + x + 1, a / 255
			R[j] = r * t + 255 * (1 - t)
			G[j] = g * t + 255 * (1 - t)
			B[j] = b * t + 255 * (1 - t)
		end
	end
	return { w = w, h = h, R = R, G = G, B = B }
end

local function lum(r, g, b) return 0.299 * r + 0.587 * g + 0.114 * b end
local function dist(r, g, b, c)
	local rm = (r + c[1]) / 2
	local dr, dg, db = r - c[1], g - c[2], b - c[3]
	return (2 + rm / 256) * dr * dr + 4 * dg * dg + (2 + (255 - rm) / 256) * db * db
end
local function nearest(r, g, b, pal)
	local best, bd = 1, math.huge
	for i = 1, #pal do
		local d = dist(r, g, b, pal[i])
		if d < bd then best, bd = i, d end
	end
	return best
end

local function kmeans(img, k, pause, mask)
	local list = {}
	for i = 1, img.w * img.h, max(1, floor(img.w * img.h / 40000)) do
		if min(img.R[i], img.G[i], img.B[i]) <= 238 and (not mask or mask[i]) and max(img.R[i], img.G[i], img.B[i]) >= 52 then list[#list + 1] = { img.R[i], img.G[i], img.B[i] } end
	end
	if #list == 0 then return {} end
	table.sort(list, function(a, b) return lum(a[1], a[2], a[3]) < lum(b[1], b[2], b[3]) end)
	k = min(k, #list)
	local cen = {}
	-- ponto mais distante: garante que cores raras (um coração, um olho) ganhem a própria tinta
	local far, stepS = {}, max(1, floor(#list / 3000))
	cen[1] = { list[1][1], list[1][2], list[1][3] }
	for i = 2, k do
		local best, bd = 1, -1
		for j = 1, #list, stepS do
			local d = dist(list[j][1], list[j][2], list[j][3], cen[i - 1])
			if not far[j] or d < far[j] then far[j] = d end
			if far[j] > bd then best, bd = j, far[j] end
		end
		cen[i] = { list[best][1], list[best][2], list[best][3] }
	end
	for _ = 1, 6 do
		local sum = {}
		for i = 1, k do sum[i] = { 0, 0, 0, 0 } end
		for _, p in ipairs(list) do
			breathe()
			local s = sum[nearest(p[1], p[2], p[3], cen)]
			breathe()
			s[1], s[2], s[3], s[4] = s[1] + p[1], s[2] + p[2], s[3] + p[3], s[4] + 1
		end
		for i = 1, k do
			local s = sum[i]
			if s[4] > 0 then cen[i] = { s[1] / s[4], s[2] / s[4], s[3] / s[4] } end
		end
		if pause then pause() end
	end
	return cen
end

local function integral(get, w, h)
	local I, W = {}, w + 1
	for x = 1, W do I[x] = 0 end
	for y = 0, h - 1 do
		breathe()
		local row = 0
		I[(y + 1) * W + 1] = 0
		for x = 0, w - 1 do
			row = row + get(y * w + x + 1)
			I[(y + 1) * W + x + 2] = I[y * W + x + 2] + row
		end
	end
	return function(x, y, r) -- soma e área da janela
		local x0, y0 = max(0, x - r), max(0, y - r)
		local x1, y1 = min(w, x + r + 1), min(h, y + r + 1)
		return I[y1 * W + x1 + 1] - I[y0 * W + x1 + 1] - I[y1 * W + x0 + 1] + I[y0 * W + x0 + 1], (x1 - x0) * (y1 - y0)
	end
end

local atan2, isWhite, subjectMask, buildLayers
do
-- Zhang-Suen: afina cada traço até 1 pixel, pelo centro
local function thin(m, w, h, pause)
	local list = {}
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local i = y * w + x + 1
			if x == 0 or y == 0 or x == w - 1 or y == h - 1 then m[i] = false
			elseif m[i] then list[#list + 1] = i end
		end
	end
	local changed = true
	while changed do
		breathe()
		changed = false
		for step = 1, 2 do
			local del = {}
			for _, i in ipairs(list) do
				breathe()
				if m[i] then
					local p = { m[i-w], m[i-w+1], m[i+1], m[i+w+1], m[i+w], m[i+w-1], m[i-1], m[i-w-1] }
					local b, a = 0, 0
					for k = 1, 8 do
						if p[k] then b = b + 1 elseif p[k % 8 + 1] then a = a + 1 end
					end
					if b >= 2 and b <= 6 and a == 1 then
						local ok
						if step == 1 then ok = not (p[1] and p[3] and p[5]) and not (p[3] and p[5] and p[7])
						else ok = not (p[1] and p[3] and p[7]) and not (p[1] and p[5] and p[7]) end
						if ok then del[#del + 1] = i end
					end
				end
			end
			for _, i in ipairs(del) do m[i] = false; changed = true end
		end
		if pause then pause() end
	end
	return m
end

local NB = { {1,0}, {0,1}, {-1,0}, {0,-1}, {1,1}, {-1,1}, {-1,-1}, {1,-1} }
-- segue o esqueleto; nas bifurcações continua reto, como uma mão faria
local function chains(m, w, h)
	local seen, paths = {}, {}
	local function at(x, y) return x >= 0 and y >= 0 and x < w and y < h and m[y * w + x + 1] end
	local function extend(path)
		local dx, dy = 0, 0
		if #path > 1 then
			local a, b = path[max(1, #path - 4)], path[#path]
			local l = math.sqrt((b[1]-a[1])^2 + (b[2]-a[2])^2)
			if l > 0 then dx, dy = (b[1]-a[1]) / l, (b[2]-a[2]) / l end
		end
		while true do
			breathe()
			local c, best, score = path[#path], nil, -9
			for k = 1, 8 do
				local x, y = c[1] + NB[k][1], c[2] + NB[k][2]
				if at(x, y) and not seen[y * w + x + 1] then
					local l = k > 4 and 1.4142 or 1
					local sc = (dx * NB[k][1] + dy * NB[k][2]) / l + (k <= 4 and 0.3 or 0)
					if sc > score then best, score = k, sc end
				end
			end
			if not best then return end
			local d = NB[best]
			local x, y = c[1] + d[1], c[2] + d[2]
			seen[y * w + x + 1] = true
			path[#path + 1] = { x, y }
			local l = best > 4 and 1.4142 or 1
			dx, dy = dx * 0.6 + d[1] / l * 0.4, dy * 0.6 + d[2] / l * 0.4
		end
	end
	local function touch(path) -- encosta a ponta no traço vizinho para não deixar falha
		local c = path[#path]
		for k = 1, 8 do
			local x, y = c[1] + NB[k][1], c[2] + NB[k][2]
			if at(x, y) and seen[y * w + x + 1] then
				local recent = false
				for j = max(1, #path - 4), #path do
					if path[j][1] == x and path[j][2] == y then recent = true end
				end
				if not recent then path[#path + 1] = { x, y }; return end
			end
		end
	end
	local function flip(t)
		for i = 1, floor(#t / 2) do t[i], t[#t - i + 1] = t[#t - i + 1], t[i] end
	end
	for pass = 1, 2 do
		for y = 0, h - 1 do
			breathe()
			for x = 0, w - 1 do
				local i = y * w + x + 1
				if m[i] and not seen[i] then
					local deg = 0
					for k = 1, 8 do if at(x + NB[k][1], y + NB[k][2]) then deg = deg + 1 end end
					if pass == 2 or deg == 1 then
						seen[i] = true
						local path = { { x, y } }
						extend(path); touch(path); flip(path); extend(path); touch(path)
						paths[#paths + 1] = path
					end
				end
			end
		end
	end
	return paths
end

local function length(p)
	local L = 0
	for i = 2, #p do L = L + math.sqrt((p[i][1]-p[i-1][1])^2 + (p[i][2]-p[i-1][2])^2) end
	return L
end

-- emenda pontas quase encostadas: menos levantadas, traços mais longos
local function join(paths, tol)
	local cell = max(1, math.ceil(tol))
	local buckets = {}
	local function key(x, y) return floor(x / cell) * 100000 + floor(y / cell) end
	for i, p in ipairs(paths) do
		breathe()
		for _, e in ipairs({ p[1], p[#p] }) do
			local k = key(e[1], e[2])
			buckets[k] = buckets[k] or {}
			table.insert(buckets[k], i)
		end
	end
	local used, out = {}, {}
	local function grow(path)
		while true do
			breathe()
			local e, found = path[#path], nil
			for gx = -1, 1 do
				for gy = -1, 1 do
					for _, j in ipairs(buckets[key(e[1] + gx * cell, e[2] + gy * cell)] or {}) do
						if not used[j] and not found then
							local q = paths[j]
							if (q[1][1]-e[1])^2 + (q[1][2]-e[2])^2 <= tol * tol then found = { j, 1, #q, 1 }
							elseif (q[#q][1]-e[1])^2 + (q[#q][2]-e[2])^2 <= tol * tol then found = { j, #q, 1, -1 } end
						end
					end
				end
			end
			if not found then return end
			used[found[1]] = true
			for k = found[2], found[3], found[4] do path[#path + 1] = paths[found[1]][k] end
		end
	end
	for i, p in ipairs(paths) do
		breathe()
		if not used[i] then
			used[i] = true
			local path = {}
			for k = 1, #p do path[k] = p[k] end
			grow(path)
			local rev = {}
			for k = #path, 1, -1 do rev[#rev + 1] = path[k] end
			grow(rev)
			out[#out + 1] = rev
		end
	end
	return out
end

atan2 = math.atan2 or math.atan
local function blur(a, w, h, passes)
	for _ = 1, passes do
		local t = {}
		for i = 1, w * h do
			breathe()
			local x = (i - 1) % w
			t[i] = (2 * a[i] + (x > 0 and a[i - 1] or a[i]) + (x < w - 1 and a[i + 1] or a[i])) / 4
		end
		for i = 1, w * h do
			breathe()
			a[i] = (2 * t[i] + (t[i - w] or t[i]) + (t[i + w] or t[i])) / 4
		end
	end
end

-- curva Catmull-Rom sobre os pontos reduzidos; quinas acima de ~70° continuam vivas
local function refine(p, amount, eps)
	for _ = 1, floor(amount / 34) do
		local q = { p[1] }
		for i = 2, #p - 1 do
			q[i] = { (p[i-1][1] + 2 * p[i][1] + p[i+1][1]) / 4, (p[i-1][2] + 2 * p[i][2] + p[i+1][2]) / 4 }
		end
		q[#p] = p[#p]
		p = q
	end
	if #p < 3 then return p end
	local keep, stack = { [1] = true, [#p] = true }, { { 1, #p } }
	while #stack > 0 do
		breathe()
		local s = table.remove(stack)
		local a, b = p[s[1]], p[s[2]]
		local dx, dy = b[1] - a[1], b[2] - a[2]
		local l = math.sqrt(dx * dx + dy * dy)
		local far, fd = nil, eps
		for i = s[1] + 1, s[2] - 1 do
			local d
			if l < 1e-6 then d = math.sqrt((p[i][1]-a[1])^2 + (p[i][2]-a[2])^2)
			else d = abs(dy * (p[i][1] - a[1]) - dx * (p[i][2] - a[2])) / l end
			if d > fd then far, fd = i, d end
		end
		if far then
			keep[far] = true
			stack[#stack + 1] = { s[1], far }
			stack[#stack + 1] = { far, s[2] }
		end
	end
	local q = {}
	for i = 1, #p do if keep[i] then q[#q + 1] = p[i] end end
	if amount < 25 or #q < 3 then return q end
	local function corner(i)
		if i <= 1 or i >= #q then return true end
		local ax, ay = q[i][1] - q[i-1][1], q[i][2] - q[i-1][2]
		local bx, by = q[i+1][1] - q[i][1], q[i+1][2] - q[i][2]
		local l = math.sqrt((ax * ax + ay * ay) * (bx * bx + by * by))
		return l == 0 or (ax * bx + ay * by) / l < 0.35
	end
	local out = { q[1] }
	for i = 1, #q - 1 do
		local p1, p2 = q[i], q[i+1]
		local p0 = corner(i) and p1 or q[i-1]
		local p3 = corner(i+1) and p2 or q[i+2]
		local n = max(1, floor(math.sqrt((p2[1]-p1[1])^2 + (p2[2]-p1[2])^2) / 3))
		for k = 1, n do
			local t = k / n
			local pt = {}
			for c = 1, 2 do
				pt[c] = 0.5 * (2 * p1[c] + (p2[c] - p0[c]) * t + (2 * p0[c] - 5 * p1[c] + 4 * p2[c] - p3[c]) * t * t
					+ (3 * p1[c] - p0[c] - 3 * p2[c] + p3[c]) * t * t * t)
			end
			out[#out + 1] = pt
		end
	end
	return out
end

-- tremor de mão: desvio lento e pequeno, perpendicular ao traço; pontas ficam no lugar
local function jitter(p, amp, seed)
	local out, run = { p[1] }, 0
	for i = 2, #p - 1 do
		local dx, dy = p[i+1][1] - p[i-1][1], p[i+1][2] - p[i-1][2]
		local l = math.sqrt(dx * dx + dy * dy)
		run = run + math.sqrt((p[i][1]-p[i-1][1])^2 + (p[i][2]-p[i-1][2])^2)
		local o = l > 0 and amp * (0.65 * math.sin(run * 0.11 + seed) + 0.35 * math.sin(run * 0.037 + seed * 2.3)) or 0
		out[i] = { p[i][1] - (l > 0 and dy / l or 0) * o, p[i][2] + (l > 0 and dx / l or 0) * o }
	end
	if #p > 1 then out[#p] = p[#p] end
	return out
end

-- hachura em zigue-zague; com flow, cada região é riscada no sentido da própria forma
local function hatch(inside, w, h, step, angle, flow, minLen, out)
	local label, comps = {}, {}
	if flow then
		for i = 1, w * h do label[i] = inside(i) and 0 or -1 end
		breathe()
		for i = 1, w * h do
			breathe()
			if label[i] == 0 then
				local id = #comps + 1
				local c = { n = 0, sx = 0, sy = 0, xx = 0, yy = 0, xy = 0, x0 = w, y0 = h, x1 = 0, y1 = 0 }
				local queue = { i }
				label[i] = id
				while #queue > 0 do
					breathe()
					local j = table.remove(queue)
					local x, y = (j - 1) % w, floor((j - 1) / w)
					c.n, c.sx, c.sy = c.n + 1, c.sx + x, c.sy + y
					c.xx, c.yy, c.xy = c.xx + x * x, c.yy + y * y, c.xy + x * y
					c.x0, c.y0, c.x1, c.y1 = min(c.x0, x), min(c.y0, y), max(c.x1, x), max(c.y1, y)
					if x > 0 and label[j - 1] == 0 then label[j - 1] = id; queue[#queue + 1] = j - 1 end
					if x < w - 1 and label[j + 1] == 0 then label[j + 1] = id; queue[#queue + 1] = j + 1 end
					if y > 0 and label[j - w] == 0 then label[j - w] = id; queue[#queue + 1] = j - w end
					if y < h - 1 and label[j + w] == 0 then label[j + w] = id; queue[#queue + 1] = j + w end
				end
				local mx, my = c.sx / c.n, c.sy / c.n
				local a, b, d = c.xx / c.n - mx * mx, c.xy / c.n - mx * my, c.yy / c.n - my * my
				local spread = math.sqrt((a - d) ^ 2 + 4 * b * b)
				c.angle = (spread > 0.45 * (a + d)) and 0.5 * atan2(2 * b, a - d) or angle
				comps[id] = c
			end
		end
	else
		comps[1] = { n = w * h, x0 = 0, y0 = 0, x1 = w - 1, y1 = h - 1, angle = angle }
	end
	for id, comp in ipairs(comps) do
		breathe()
		if comp.n >= 8 then
			local c, s = math.cos(comp.angle), math.sin(comp.angle)
			local u0, u1, v0, v1 = 1e9, -1e9, 1e9, -1e9
			for _, p in ipairs({ { comp.x0, comp.y0 }, { comp.x1, comp.y0 }, { comp.x0, comp.y1 }, { comp.x1, comp.y1 } }) do
				breathe()
				local u, v = p[1] * c + p[2] * s, p[2] * c - p[1] * s
				u0, u1, v0, v1 = min(u0, u), max(u1, u), min(v0, v), max(v1, v)
			end
			local v, flip = v0 + min(step, v1 - v0) / 2, false
			while v <= v1 do
				breathe()
				local segs, from, last = {}, nil, nil
				local u = u0
				while u <= u1 + 1 do
					breathe()
					local x, y = floor(u * c - v * s + 0.5), floor(u * s + v * c + 0.5)
					local j = y * w + x + 1
					local hit = x >= 0 and y >= 0 and x < w and y < h
					if hit then if flow then hit = label[j] == id else hit = inside(j) end end
					if hit then
						from = from or { x, y }; last = { x, y }
					elseif from then
						segs[#segs + 1] = { from, last }; from = nil
					end
					u = u + 0.8
				end
				if from then segs[#segs + 1] = { from, last } end
				for i = 1, #segs do
					local g = segs[flip and (#segs - i + 1) or i]
					if length(g) >= minLen then out[#out + 1] = flip and { g[2], g[1] } or g end
				end
				flip = not flip
				v = v + step
			end
		end
	end
end

-- próximo traço = ponta mais próxima (pode desenhar ao contrário)
local function order(paths, pause)
	local ex, ey = 0, 0
	for i = 1, #paths do
		breathe()
		local best, bd, rev = i, math.huge, false
		for j = i, min(#paths, i + 1500) do
			local p = paths[j]
			local a, b = p[1], p[#p]
			local d1, d2 = (a[1]-ex)^2 + (a[2]-ey)^2, (b[1]-ex)^2 + (b[2]-ey)^2
			if d1 < bd then best, bd, rev = j, d1, false end
			if d2 < bd then best, bd, rev = j, d2, true end
		end
		paths[i], paths[best] = paths[best], paths[i]
		local p = paths[i]
		if rev then
			for k = 1, floor(#p / 2) do p[k], p[#p - k + 1] = p[#p - k + 1], p[k] end
		end
		ex, ey = p[#p][1], p[#p][2]
		if pause and i % 100 == 0 then pause() end
	end
	return paths
end

local function outline(solid, w, h, lines)
	local n = integral(function(i) return solid[i] and 1 or 0 end, w, h)
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local i = y * w + x + 1
			if solid[i] then
				local s, a = n(x, y, 1)
				if s < a then lines[i] = true end
			end
		end
	end
	return n
end

-- linhas: esqueleto -> emenda -> curva -> mão; traços longos antes dos detalhes
local function finish(lines, w, h, bw, cfg, pause)
	local paths = join(chains(thin(lines, w, h, pause), w, h), clamp(bw * 0.6, 2, 3.5))
	local minLen = max(2, bw * 0.3 * cfg.detail)
	local long, short = {}, {}
	for k, p in ipairs(paths) do
		breathe()
		local L = length(p)
		if L >= minLen then
			local q = refine(p, cfg.smooth, clamp(bw * 0.2, 0.6, 1))
			if cfg.shake > 0 then q = jitter(q, cfg.shake / 100 * clamp(bw * 0.45, 0.6, 2.2), k * 1.7) end
			local list = L > max(w, h) * 0.06 and long or short
			list[#list + 1] = q
		end
		if pause and k % 200 == 0 then pause() end
	end
	order(long, pause); order(short, pause)
	for _, p in ipairs(short) do long[#long + 1] = p end
	return long
end

local function background(img, ink, w, h)
	local bg, queue = {}, {}
	local function push(i)
		if not bg[i] and not ink[i] and lum(img.R[i], img.G[i], img.B[i]) > 215 then bg[i] = true; queue[#queue + 1] = i end
	end
	for x = 1, w do push(x); push((h - 1) * w + x) end
	for y = 0, h - 1 do push(y * w + 1); push(y * w + w) end
	while #queue > 0 do
		breathe()
		local i = table.remove(queue)
		local x = (i - 1) % w
		if x > 0 then push(i - 1) end
		if x < w - 1 then push(i + 1) end
		if i > w then push(i - w) end
		if i <= (h - 1) * w then push(i + w) end
	end
	return bg
end

function isWhite(r, g, b) return min(r, g, b) > 238 end

-- separa o personagem: o fundo é o que se parece com a borda e está ligado a ela
function subjectMask(img, wall, w, h)
	local R, G, B = img.R, img.G, img.B
	-- o fundo é aprendido só no topo e na metade de cima das laterais: o personagem costuma encostar embaixo
	local m, groups, total = max(2, floor(min(w, h) * 0.02)), {}, 0
	local corner = max(4, floor(min(w, h) * 0.08))
	for y = 0, floor(h * 0.45), 2 do
		breathe()
		for x = 0, w - 1, 2 do
			if y < m or x < m or x >= w - m then
				local i, hit = y * w + x + 1, nil
				for _, g in ipairs(groups) do
					if (R[i]-g[1])^2 + (G[i]-g[2])^2 + (B[i]-g[3])^2 < 900 then hit = g; break end
				end
				if hit then
					local n = hit[4] + 1
					hit[1], hit[2], hit[3], hit[4] = hit[1] + (R[i]-hit[1])/n, hit[2] + (G[i]-hit[2])/n, hit[3] + (B[i]-hit[3])/n, n
				else hit = { R[i], G[i], B[i], 1 }; groups[#groups + 1] = hit end
				if y < corner and (x < corner or x >= w - corner) then hit.corner = true end
				total = total + 1
			end
		end
	end
	local keep = {}
	for _, g in ipairs(groups) do if g.corner and g[4] >= total * 0.15 then keep[#keep + 1] = g end end
	if #keep == 0 then return nil end
	local function near(i, t)
		for _, g in ipairs(keep) do
			if (R[i]-g[1])^2 + (G[i]-g[2])^2 + (B[i]-g[3])^2 < t * t then return true end
		end
		return false
	end
	local bg, queue = {}, {}
	local function push(i, from)
		if bg[i] or wall[i] then return end
		-- cor da borda, ou degradê suave continuando o fundo
		if near(i, 30) or (from and (R[i]-R[from])^2 + (G[i]-G[from])^2 + (B[i]-B[from])^2 < 40 and near(i, 90)) then
			bg[i] = true; queue[#queue + 1] = i
		end
	end
	for x = 1, w do push(x); push((h - 1) * w + x) end
	for y = 0, h - 1 do push(y * w + 1); push(y * w + w) end
	while #queue > 0 do
		breathe()
		local i = table.remove(queue)
		local x = (i - 1) % w
		if x > 0 then push(i - 1, i) end
		if x < w - 1 then push(i + 1, i) end
		if i > w then push(i - w, i) end
		if i <= (h - 1) * w then push(i + w, i) end
	end
	-- descarta texto, marca d'água e sujeira: pedaços minúsculos perto do tamanho do personagem
	local seen, comps, largest = {}, {}, 0
	for i = 1, w * h do
		if not bg[i] and not seen[i] then
			local list, k = { i }, 1
			seen[i] = true
			while k <= #list do
				breathe()
				local j = list[k]
				k = k + 1
				local x = (j - 1) % w
				for _, n in ipairs({ x > 0 and j - 1 or j, x < w - 1 and j + 1 or j, j - w, j + w }) do
					if n >= 1 and n <= w * h and not bg[n] and not seen[n] then seen[n] = true; list[#list + 1] = n end
				end
			end
			comps[#comps + 1] = list
			largest = max(largest, #list)
		end
	end
	local sub, count = {}, 0
	for _, list in ipairs(comps) do
		if #list >= max(12, largest * 0.0018) then
			for _, j in ipairs(list) do sub[j] = true end
			count = count + #list
		end
	end
	if count < w * h * 0.03 or count > w * h * 0.97 then return nil end
	return sub
end

-- distância até a borda da própria região de cor (uma passada serve para todas)
local function isoLines(which, w, h, inset, step, all, pause)
	local d = {}
	for i = 1, w * h do d[i] = which[i] > 0 and 1e6 or 0 end
	breathe()
	local function relax(i, n, cost)
		local v = (which[n] == which[i]) and d[n] + cost or cost
		if v < d[i] then d[i] = v end
	end
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local i = y * w + x + 1
			if which[i] > 0 then
				if x == 0 or y == 0 or x == w - 1 or y == h - 1 then d[i] = 1
				else relax(i, i - 1, 1); relax(i, i - w, 1); relax(i, i - w - 1, 1.414); relax(i, i - w + 1, 1.414) end
			end
		end
	end
	for y = h - 2, 1, -1 do
		breathe()
		for x = w - 2, 1, -1 do
			local i = y * w + x + 1
			if which[i] > 0 then relax(i, i + 1, 1); relax(i, i + w, 1); relax(i, i + w + 1, 1.414); relax(i, i + w - 1, 1.414) end
		end
	end
	local function band(i) return d[i] <= inset and -1 or floor((d[i] - inset) / step) end
	local iso = {}
	for i = 1, w * h do
		iso[i] = false
		if which[i] > 0 then
			local b = band(i)
			if b >= 0 and (all or b == 0) and (band(i - 1) < b or band(i + 1) < b or (d[i - w] and band(i - w) < b) or (d[i + w] and band(i + w) < b)) then iso[i] = true end
		end
	end
	local out = {}
	for _, p in ipairs(join(chains(thin(iso, w, h, pause), w, h), 2.5)) do
		if #p > 1 then out[#out + 1] = { label = which[floor(p[1][2]) * w + floor(p[1][1]) + 1], path = refine(p, 50, 0.8) } end
	end
	return out
end

-- pinta em "remendos" como uma pessoa: cada pedaço numa direção, com o pulso fazendo leve curva
local ANGLES = { -0.95, -0.45, 0.3, 0.75, 1.15 }
local function humanFill(inside, w, h, step, cell, margin, minLen, out)
	local patches, order_ = {}, {}
	local function seed(gx, gy)
		return (gx + 0.5 + 0.3 * math.sin(gx * 12.9 + gy * 4.1)) * cell, (gy + 0.5 + 0.3 * math.sin(gx * 7.3 + gy * 9.7)) * cell
	end
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local i = y * w + x + 1
			if inside(i) then
				local gx, gy = floor(x / cell), floor(y / cell)
				local list, best = {}, math.huge
				for dy = -1, 1 do
					for dx = -1, 1 do
						local sx, sy = seed(gx + dx, gy + dy)
						local dd = math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2)
						list[#list + 1] = { dd, gx + dx, gy + dy }
						best = min(best, dd)
					end
				end
				for _, c in ipairs(list) do
					if c[1] <= best + margin then
						local key = (c[3] + 2) * 1000 + c[2] + 2
						local p = patches[key]
						if not p then p = { set = {}, x0 = x, y0 = y, x1 = x, y1 = y, gx = c[2], gy = c[3] }; patches[key] = p; order_[#order_ + 1] = key end
						p.set[i] = true
						p.x0, p.y0, p.x1, p.y1 = min(p.x0, x), min(p.y0, y), max(p.x1, x), max(p.y1, y)
					end
				end
			end
		end
	end
	table.sort(order_)
	for _, key in ipairs(order_) do
		breathe()
		local p = patches[key]
		local ang = ANGLES[(p.gx * 2 + p.gy * 3) % #ANGLES + 1]
		local c, s = math.cos(ang), math.sin(ang)
		local u0, u1, v0, v1 = 1e9, -1e9, 1e9, -1e9
		for _, q in ipairs({ { p.x0, p.y0 }, { p.x1, p.y0 }, { p.x0, p.y1 }, { p.x1, p.y1 } }) do
			local u, v = q[1] * c + q[2] * s, q[2] * c - q[1] * s
			u0, u1, v0, v1 = min(u0, u), max(u1, u), min(v0, v), max(v1, v)
		end
		local amp, len = step * 1.3, cell * 0.3
		local v, flip = v0 - amp + step / 2, false
		local open_ = {} -- traços deste remendo que ainda podem continuar (rabisco sem levantar o dedo)
		while v <= v1 + amp do
			breathe()
			local segs, seg, lastPt, since = {}, nil, nil, 0
			local u = u0
			while u <= u1 + 1 do
				local vv = v + amp * math.sin(u / len + p.gx + p.gy * 2) -- mesma curva em todas: sem falhas
				local x, y = floor(u * c - vv * s + 0.5), floor(u * s + vv * c + 0.5)
				if x >= 0 and y >= 0 and x < w and y < h and p.set[y * w + x + 1] then
					if not seg then seg = { { x, y } }; since = 0 end
					since = since + 0.8
					lastPt = { x, y }
					if since >= 5 then seg[#seg + 1] = lastPt; since = 0 end
				elseif seg then
					if since > 0 then seg[#seg + 1] = lastPt end
					segs[#segs + 1] = seg; seg = nil
				end
				u = u + 0.8
			end
			if seg then if since > 0 then seg[#seg + 1] = lastPt end; segs[#segs + 1] = seg end
			for i = 1, #segs do
				local g = segs[flip and (#segs - i + 1) or i]
				if length(g) >= minLen then
					if flip then
						local r = {}
						for k = #g, 1, -1 do r[#r + 1] = g[k] end
						g = r
					end
					local joined = false
					for k = #open_, max(1, #open_ - 4), -1 do
						local e = open_[k][#open_[k]]
						local mx, my = floor((e[1] + g[1][1]) / 2 + 0.5), floor((e[2] + g[1][2]) / 2 + 0.5)
						if (e[1] - g[1][1]) ^ 2 + (e[2] - g[1][2]) ^ 2 <= (step * 3) ^ 2 and p.set[my * w + mx + 1] then
							for _, q in ipairs(g) do open_[k][#open_[k] + 1] = q end
							joined = true
							break
						end
					end
					if not joined then
						local own = {}
						for i2, q in ipairs(g) do own[i2] = q end
						out[#out + 1] = own; open_[#open_ + 1] = own
					end
				end
			end
			flip = not flip
			v = v + step
		end
	end
end

-- modo colorir: tons parecidos viram um só, manchas picadas são alisadas e as regiões se sobrepõem
local function colorLayers(img, pal, lines, ink, free, w, h, bw, cfg, pause)
	local N = w * h
	local which, counts, colors = {}, {}, {}
	for k = 1, #pal do counts[k] = 0; colors[k] = pal[k] end
	for i = 1, N do
		which[i] = free[i] and nearest(img.R[i], img.G[i], img.B[i], pal) or 0
		if which[i] > 0 then counts[which[i]] = counts[which[i]] + 1 end
		if i % 2048 == 0 then breathe() end
	end
	local remap = {}
	for k = 1, #pal do remap[k] = k end
	if not pal[1].entry then
		for a = 1, #pal do
			for b = a + 1, #pal do
				if remap[a] == a and remap[b] == b and dist(colors[a][1], colors[a][2], colors[a][3], colors[b]) < 1400 then
					local n = counts[a] + counts[b]
					if n > 0 then
						local c = {}
						for j = 1, 3 do c[j] = (colors[a][j] * counts[a] + colors[b][j] * counts[b]) / n end
						colors[a], counts[a], counts[b] = c, n, 0
					end
					remap[b] = a
				end
			end
		end
		for i = 1, N do if which[i] > 0 then which[i] = remap[which[i]] end end
	end
	for _ = 1, 2 do -- voto da vizinhança
		local nxt = {}
		for i = 1, N do
			local k = which[i]
			if k > 0 then
				local tally, best, bn = {}, k, 0
				for _, o in ipairs({ -w - 1, -w, -w + 1, -1, 0, 1, w - 1, w, w + 1 }) do
					local v = which[i + o]
					if v and v > 0 then
						tally[v] = (tally[v] or 0) + 1
						if tally[v] > bn then best, bn = v, tally[v] end
					end
				end
				k = bn >= 5 and best or k
			end
			nxt[i] = k
			if i % 1024 == 0 then breathe() end
		end
		which = nxt
		if pause then pause() end
	end
	local step = max(1, min(bw * cfg.fill / 100, bw * 0.7))
	local minLen = max(2, bw * 0.6)
	local edges = isoLines(which, w, h, max(0.5, bw * 0.4), step, cfg.paint == "Contorno", pause)
	local ids = {}
	for k = 1, #pal do
		local c = colors[k]
		if remap[k] == k and not isWhite(c[1], c[2], c[3]) then ids[#ids + 1] = k end
	end
	table.sort(ids, function(a, b) return lum(colors[a][1], colors[a][2], colors[a][3]) > lum(colors[b][1], colors[b][2], colors[b][3]) end)
	local out = {}
	for _, k in ipairs(ids) do
		local paths = {}
		for _, e in ipairs(edges) do if e.label == k then paths[#paths + 1] = e.path end end
		order(paths, pause)
		if cfg.paint ~= "Contorno" then
			local function inside(i) -- um pixel além da região, para não sobrar fresta entre cores
				if which[i] == k then return true end
				return (which[i] > 0 or lines[i]) and (which[i-1] == k or which[i+1] == k or which[i-w] == k or which[i+w] == k)
			end
			local fills = {}
			if cfg.paint == "Humana" then
				humanFill(inside, w, h, step, max(36, max(w, h) / 7), max(2, bw), minLen, fills)
			else
				hatch(inside, w, h, step, math.pi / 4, cfg.flow, minLen, fills)
				order(fills, pause)
			end
			for _, p in ipairs(fills) do paths[#paths + 1] = p end
		end
		if #paths > 0 then out[#out + 1] = { color = colors[k], paths = paths } end
	end
	local rs, gs, bs, n = 0, 0, 0, 0
	for i = 1, N do
		if lines[i] and ink[i] then rs, gs, bs, n = rs + img.R[i], gs + img.G[i], bs + img.B[i], n + 1 end
	end
	local lc = n > 0 and { rs / n * 0.62, gs / n * 0.6, bs / n * 0.62 } or { 45, 38, 48 }
	if pal[1].entry then lc = pal[nearest(lc[1], lc[2], lc[3], pal)] end
	local paths = finish(lines, w, h, bw, cfg, pause)
	if #paths > 0 then out[#out + 1] = { color = lc, paths = paths } end -- contorno por cima de tudo
	return out
end

-- style: "contorno" | "sombra" (arte) | "solido" | "cores"; bw = largura do pincel em pixels da imagem
function buildLayers(src, style, sens, pal, bw, pause, cfg)
	local w, h = src.w, src.h
	local N = w * h
	local img = { w = w, h = h, R = {}, G = {}, B = {} }
	for i = 1, N do img.R[i], img.G[i], img.B[i] = src.R[i], src.G[i], src.B[i] end
	breathe()
	if cfg.denoise > 0 then
		for _, a in ipairs({ img.R, img.G, img.B }) do blur(a, w, h, cfg.denoise); if pause then pause() end end
	end
	local gray = {}
	for i = 1, N do gray[i] = lum(img.R[i], img.G[i], img.B[i]) end
	breathe()
	local sum = integral(function(i) return gray[i] end, w, h)
	local radius = max(6, floor(max(w, h) / 45))
	local absT = cfg.black + (sens - 50) * 1.2
	local C = max(6, 20 - (sens - 50) * 0.25)
	local ink = {}
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local i = y * w + x + 1
			local g = gray[i]
			if style == "solido" then ink[i] = g < 128 + (sens - 50) * 2
			else
				local s, a = sum(x, y, radius)
				local value = g -- colorindo, cor viva não é linha: só conta o que é escuro em todos os canais
				if style == "cores" then value = max(img.R[i], img.G[i], img.B[i]) end
				ink[i] = value < absT or (g < 235 and s / a - g > C)
			end
		end
	end
	if pause then pause() end

	-- separa áreas cheias (preencher) de linhas (seguir pelo centro)
	local r = max(3, math.ceil(bw * 0.7))
	local inkSum = integral(function(i) return ink[i] and 1 or 0 end, w, h)
	local core = {}
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local s, a = inkSum(x, y, r)
			core[y * w + x + 1] = s == a
		end
	end
	local coreSum = integral(function(i) return core[i] and 1 or 0 end, w, h)
	local solid, lines = {}, {}
	for y = 0, h - 1 do
		breathe()
		for x = 0, w - 1 do
			local i = y * w + x + 1
			solid[i] = ink[i] and coreSum(x, y, r) > 0
			lines[i] = ink[i] and not solid[i]
		end
	end
	local bg = cfg.bg and background(img, ink, w, h) or {}
	local minLen = max(2, bw * 0.3 * cfg.detail)
	local step = max(1, bw * cfg.fill / 100)
	local diag = math.pi / 4

	if style == "cores" then
		if #pal == 0 then return {} end
		local sub = cfg.subject and subjectMask(img, ink, w, h)
		local near = sub and integral(function(i) return sub[i] and 1 or 0 end, w, h)
		local free = {}
		for i = 1, N do
			if near and lines[i] and near((i - 1) % w, floor((i - 1) / w), 2) == 0 then lines[i] = false end
			local keep
			if sub then keep = sub[i] else keep = not bg[i] end
			free[i] = not lines[i] and keep == true and not isWhite(img.R[i], img.G[i], img.B[i])
			if i % 2048 == 0 then breathe() end
		end
		local out = colorLayers(img, pal, lines, ink, free, w, h, bw, cfg, pause)
		out.noSubject = cfg.subject and not sub
		return out
	end

	-- dentro das áreas escuras, as linhas ainda mais escuras viram frestas claras
	local seams
	if cfg.seams then
		local sr = max(3, floor(max(w, h) / 160))
		local dark = {}
		for y = 0, h - 1 do
			breathe()
			for x = 0, w - 1 do
				local i = y * w + x + 1
				local s, a = sum(x, y, sr)
				dark[i] = solid[i] and s / a - gray[i] > 16
			end
		end
		local darkSum = integral(function(i) return dark[i] and 1 or 0 end, w, h)
		seams = {}
		for y = 0, h - 1 do
			breathe()
			for x = 0, w - 1 do
				local i = y * w + x + 1
				seams[i] = dark[i] and darkSum(x, y, 1) >= 4
			end
		end
	end
	local solidSum = outline(solid, w, h, lines)
	local gapSum = seams and integral(function(i) return seams[i] and 1 or 0 end, w, h)
	local inset, rg = max(1, floor(bw / 2)), floor(bw / 2) + 1
	local fills = {}
	hatch(function(i)
		if not solid[i] then return false end
		local x, y = (i - 1) % w, floor((i - 1) / w)
		if gapSum and gapSum(x, y, rg) > 0 then return false end
		local s, a = solidSum(x, y, inset)
		return s == a
	end, w, h, step, diag, cfg.flow, minLen, fills)

	if style == "sombra" and cfg.shade > 0 then -- meios-tons viram hachura cruzada
		local near = max(2, math.ceil(bw * 0.6))
		local gap = max(2.5, bw * (3 - cfg.shade * 0.024))
		local function tone(limit)
			return function(i)
				local x, y = (i - 1) % w, floor((i - 1) / w)
				if bg[i] or inkSum(x, y, near) > 0 then return false end
				local s, a = sum(x, y, 2)
				return s / a < limit
			end
		end
		hatch(tone(212), w, h, gap, -diag, cfg.flow, minLen * 2, fills)
		if pause then pause() end
		hatch(tone(160), w, h, gap, diag, false, minLen * 2, fills)
	end
	local out = finish(lines, w, h, bw, cfg, pause)
	order(fills, pause)
	for _, p in ipairs(fills) do out[#out + 1] = p end
	return { { paths = out } }
end

end

-- desenha os traços com antialias num buffer RGB (a prévia mostra o que o pincel fará)
local function rasterize(layers, w, h, size, bw, paper, pause)
	local scale = size / max(w, h)
	local W, H = max(1, floor(w * scale + 0.5)), max(1, floor(h * scale + 0.5))
	local px = {}
	for i = 0, W * H - 1 do px[i*3+1], px[i*3+2], px[i*3+3] = paper[1], paper[2], paper[3] end
	local rad = max(0.55, bw * scale / 2)
	local done = 0
	for _, L in ipairs(layers) do
		breathe()
		local col = L.color or { 24, 22, 30 }
		for _, p in ipairs(L.paths) do
			breathe()
			for k = 2, #p do
				local ax, ay = (p[k-1][1] + 0.5) * scale, (p[k-1][2] + 0.5) * scale
				local bx, by = (p[k][1] + 0.5) * scale, (p[k][2] + 0.5) * scale
				local dx, dy = bx - ax, by - ay
				local l2 = dx * dx + dy * dy
				for y = max(0, floor(min(ay, by) - rad - 1)), min(H - 1, math.ceil(max(ay, by) + rad)) do
					breathe()
					for x = max(0, floor(min(ax, bx) - rad - 1)), min(W - 1, math.ceil(max(ax, bx) + rad)) do
						local cx, cy = x + 0.5 - ax, y + 0.5 - ay
						local t = l2 > 0 and clamp((cx * dx + cy * dy) / l2, 0, 1) or 0
						local a = rad + 0.5 - math.sqrt((cx - t * dx) ^ 2 + (cy - t * dy) ^ 2)
						if a > 0 then
							if a > 1 then a = 1 end
							local j = (y * W + x) * 3
							for c = 1, 3 do px[j+c] = px[j+c] + (col[c] - px[j+c]) * a end
						end
					end
				end
			end
			done = done + 1
			if pause and done % 120 == 0 then pause() end
		end
	end
	return px, W, H
end

local bxor = bit32 and bit32.bxor or load("return function(a, b) return a ~ b end")()
local crcTable
local function crc32(s)
	if not crcTable then
		crcTable = {}
		for n = 0, 255 do
			local c = n
			for _ = 1, 8 do
				if c % 2 == 1 then c = bxor(3988292384, floor(c / 2)) else c = floor(c / 2) end
			end
			crcTable[n] = c
		end
	end
	local c = 4294967295
	for i = 1, #s do
		c = bxor(crcTable[bxor(c % 256, s:byte(i))], floor(c / 256))
		if i % 4096 == 0 then breathe() end
	end
	return 4294967295 - c
end
local function be32(v) return string.char(floor(v / 16777216) % 256, floor(v / 65536) % 256, floor(v / 256) % 256, v % 256) end

local function encodePNG(px, W, H, pause)
	local parts, a, b = {}, 1, 0
	for y = 0, H - 1 do
		breathe()
		local row = { 0 }
		for x = 1, W * 3 do row[x + 1] = floor(px[y * W * 3 + x] + 0.5) end
		for i = 1, #row do a = (a + row[i]) % 65521; b = (b + a) % 65521 end
		local chunks = {}
		for i = 1, #row, 2048 do chunks[#chunks + 1] = string.char(table.unpack(row, i, min(#row, i + 2047))) end
		parts[#parts + 1] = table.concat(chunks)
		if pause and y % 64 == 63 then pause() end
	end
	local raw = table.concat(parts)
	local z = { "\120\1" }
	for i = 1, #raw, 65535 do
		local block = raw:sub(i, i + 65534)
		local n = #block
		z[#z + 1] = string.char(i + n > #raw and 1 or 0, n % 256, floor(n / 256), (65535 - n) % 256, floor((65535 - n) / 256)) .. block
	end
	z[#z + 1] = be32(b * 65536 + a)
	local function chunk(kind, data)
		local out = be32(#data) .. kind .. data .. be32(crc32(kind .. data))
		if pause then pause() end
		return out
	end
	return "\137PNG\r\n\26\n" .. chunk("IHDR", be32(W) .. be32(H) .. "\8\2\0\0\0") .. chunk("IDAT", table.concat(z)) .. chunk("IEND", "")
end

local function parseBing(body)
	local list, seen = {}, {}
	for block in body:gmatch('m="{(.-)}"') do
		local full = block:match("&quot;murl&quot;:&quot;(.-)&quot;")
		local thumb = block:match("&quot;turl&quot;:&quot;(.-)&quot;")
		if full and thumb and not seen[full] then
			seen[full] = true
			list[#list + 1] = { full = (full:gsub("&amp;", "&")), thumb = (thumb:gsub("&amp;", "&")), title = block:match("&quot;t&quot;:&quot;(.-)&quot;") or "" }
		end
	end
	return list
end

local function rgb2hsv(r, g, b)
	local hi, lo = max(r, g, b), min(r, g, b)
	local d, hue = hi - lo, 0
	if d > 0 then
		if hi == r then hue = ((g - b) / d) % 6
		elseif hi == g then hue = (b - r) / d + 2
		else hue = (r - g) / d + 4 end
	end
	return hue / 6, hi > 0 and d / hi or 0, hi / 255
end

-- seletores do jogo. Matiz: posição = off + dir * matiz (fração de volta, ou do comprimento)
local function barPoint(b, f)
	if b.w > b.h then return { b.x + 2 + f * (b.w - 4), b.y + b.h / 2 } end
	return { b.x + b.w / 2, b.y + 2 + f * (b.h - 4) }
end
local function level(b, t, flip) -- barra de 0 a t: em pé cresce para cima, deitada para a direita
	if flip then t = 1 - t end
	return barPoint(b, b.w > b.h and t or 1 - t)
end
local function huePoint(P, hue)
	local f = (P.off + P.dir * hue) % 1
	if P.kind == "anel" or P.kind == "disco" then
		local R = P.wheel.w / 2
		local rad = R * (P.kind == "anel" and 0.91 or 0.75)
		return { P.wheel.x + R + math.sin(f * 2 * math.pi) * rad, P.wheel.y + R - math.cos(f * 2 * math.pi) * rad }
	end
	if P.kind == "quadro" then
		local b = P.box
		if P.axis == "y" then return { b.x + b.w * (P.flipS and 0.8 or 0.2), b.y + 2 + f * (b.h - 4) } end
		return { b.x + 2 + f * (b.w - 4), b.y + b.h * (P.flipS and 0.8 or 0.2) }
	end
	return barPoint(P.b1, f)
end
local function pickerTaps(color, P)
	local hue, s, v = rgb2hsv(color[1], color[2], color[3])
	local function svPoint()
		local b = P.box
		local x = P.flipS and 1 - s or s
		local y = P.flipV and v or 1 - v
		return { b.x + 2 + x * (b.w - 4), b.y + 2 + y * (b.h - 4) }
	end
	if P.kind == "rgb" then
		return { level(P.b1, color[1] / 255, P.flipV), level(P.b2, color[2] / 255, P.flipV), level(P.b3, color[3] / 255, P.flipV) }
	elseif P.kind == "hsv" then
		return { huePoint(P, hue), level(P.b2, s, P.flipS), level(P.b3, v, P.flipV) }
	elseif P.kind == "svbarra" then
		return { huePoint(P, hue), svPoint() }
	elseif P.kind == "anel" then
		return { huePoint(P, hue), svPoint() }
	elseif P.kind == "disco" then
		local R, f = P.wheel.w / 2, (P.off + P.dir * hue) % 1
		return { level(P.b1, v, P.flipV),
			{ P.wheel.x + R + math.sin(f * 2 * math.pi) * s * R * 0.96, P.wheel.y + R - math.cos(f * 2 * math.pi) * s * R * 0.96 } }
	end
	local b, f = P.box, (P.off + P.dir * hue) % 1 -- quadro: matiz num eixo, saturação no outro
	local other = P.flipS and s or 1 - s
	local x, y = f, other
	if P.axis == "y" then x, y = other, f end
	return { level(P.b1, v, P.flipV), { b.x + 2 + x * (b.w - 4), b.y + 2 + y * (b.h - 4) } }
end
-- dois toques (vermelho e verde) definem onde a matiz começa e para que lado anda
local function solveHue(P, red, green)
	if P.kind == "quadro" then P.axis = abs(green[2] - red[2]) > abs(green[1] - red[1]) and "y" or "x" end
	local function fraction(p)
		if P.kind == "anel" or P.kind == "disco" then
			local R = P.wheel.w / 2
			return (atan2(p[1] - P.wheel.x - R, P.wheel.y + R - p[2]) / (2 * math.pi)) % 1
		end
		if P.kind == "quadro" then
			local b = P.box
			return clamp(P.axis == "y" and (p[2] - b.y - 2) / (b.h - 4) or (p[1] - b.x - 2) / (b.w - 4), 0, 1)
		end
		local b = P.b1
		return clamp(b.w > b.h and (p[1] - b.x - 2) / (b.w - 4) or (p[2] - b.y - 2) / (b.h - 4), 0, 1)
	end
	P.off = fraction(red)
	P.dir = (fraction(green) - P.off) % 1 < 0.5 and 1 or -1
	return P
end

-- "mesmo estilo": compara cor, quantidade de branco/preto e densidade de linhas
local function styleSignature(img)
	local sig = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
	local n = img.w * img.h
	for i = 1, n do
		local r, g, b = img.R[i], img.G[i], img.B[i]
		local hue, s, v = rgb2hsv(r, g, b)
		sig[1] = sig[1] + s / n
		if s < 0.12 and v > 0.85 then sig[2] = sig[2] + 1 / n end
		if v < 0.35 then sig[3] = sig[3] + 1 / n end
		if i % img.w ~= 0 and abs(lum(r, g, b) - lum(img.R[i+1], img.G[i+1], img.B[i+1])) > 30 then sig[4] = sig[4] + 1 / n end
		local bin = 5 + floor(hue * 6 + 0.5) % 6
		if s > 0.15 then sig[bin] = sig[bin] + s / n end
	end
	return sig
end
local function styleDistance(a, b)
	local weight = { 2, 1.5, 1.2, 3, 2, 2, 2, 2, 2, 2 }
	local d = 0
	for i = 1, #weight do d = d + weight[i] * abs(a[i] - b[i]) end
	return d
end

local function upgradePicker(P)
	if not P.kind then return P end
	if P.off == nil then P.off, P.dir = P.kind == "disco" and 0.25 or 0, P.kind == "disco" and -1 or 1 end
	if P.mirror ~= nil then P.flipS, P.mirror = P.mirror, nil end
	if P.kind == "disco" and not P.b1 then P.b1 = P.box end
	return P
end

-- TURBO: a imagem vira uma grade do tamanho do pincel e é pintada em zigue-zague contínuo
local function turboGrid(img, gw, gh, pal, sub, style, sens, cfg)
	local R, G, B, w, h = img.R, img.G, img.B, img.w, img.h
	local near, cells, lums, dark = {}, {}, {}, {}
	local around = integral(function(i) return lum(R[i], G[i], B[i]) end, w, h)
	local reach = max(3, floor(max(w, h) / 90))
	for gy = 0, gh - 1 do
		breathe()
		local y0, y1 = floor(gy * h / gh), max(floor(gy * h / gh), floor((gy + 1) * h / gh) - 1)
		for gx = 0, gw - 1 do
			local x0, x1 = floor(gx * w / gw), max(floor(gx * w / gw), floor((gx + 1) * w / gw) - 1)
			local n, ink, inside, L, votes, best, bn = 0, 0, 0, 0, {}, 0, 0
			for y = y0, y1 do
				for x = x0, x1 do
					local i = y * w + x + 1
					n = n + 1
					local r, g, b = R[i], G[i], B[i]
					L = L + lum(r, g, b)
					if not sub or sub[i] then inside = inside + 1 end
					local line = max(r, g, b) < 52
					if not line and max(r, g, b) < 150 then -- traço fino: bem mais escuro que o entorno
						local s, a = around(x, y, reach)
						line = s / a - lum(r, g, b) > 45
					end
					if line then ink = ink + 1
					elseif #pal > 0 then
						local k = near[i]
						if not k then k = min(r, g, b) > 238 and 0 or nearest(r, g, b, pal); near[i] = k end
						votes[k] = (votes[k] or 0) + 1
						if votes[k] > bn then best, bn = k, votes[k] end
					end
				end
			end
			local c = gy * gw + gx + 1
			lums[c] = L / n
			local shown = inside * 2 >= n
			dark[c] = shown and ink >= n * 0.25 -- linha fina preta tem prioridade, senão some
			cells[c] = shown and best or 0
		end
	end
	return cells, lums, dark
end

-- cada linha vira corridas; corridas vizinhas são emendadas num traço só, sem levantar o dedo
local function serpentine(own, later, gw, gh, gap, chain)
	local rows = {}
	for y = 0, gh - 1 do
		breathe()
		local list, a, b = {}, nil, nil
		for x = 0, gw do
			local c = y * gw + x + 1
			local mine = x < gw and own[c]
			local pass = x < gw and (mine or (later and later[c])) -- será repintado depois
			if mine then
				if a and x - b > gap + 1 then list[#list + 1] = { a = a, b = b }; a = nil end
				a = a or x; b = x
			elseif not pass and a then
				list[#list + 1] = { a = a, b = b }; a = nil
			end
		end
		rows[y] = list
	end
	local paths = {}
	for y = 0, gh - 1 do
		breathe()
		for _, run in ipairs(rows[y]) do
			if not run.used then
				run.used = true
				local path = { { run.a, y } }
				local function add(x, yy)
					local last = path[#path]
					if last[1] ~= x or last[2] ~= yy then path[#path + 1] = { x, yy } end
				end
				add(run.b, y)
				local cur, cy, pos = run, y, run.b
				while chain and cy + 1 < gh do
					local nxt, hop, cost = nil, nil, math.huge
					for _, r in ipairs(rows[cy + 1]) do
						local lo, hi = max(cur.a, r.a), min(cur.b, r.b)
						if not r.used and lo <= hi then
							local x = clamp(pos, lo, hi)
							if abs(x - pos) < cost then nxt, hop, cost = r, x, abs(x - pos) end
						end
					end
					if not nxt then break end
					nxt.used = true
					add(hop, cy)
					cy = cy + 1
					add(hop, cy)
					if hop - nxt.a < nxt.b - hop then add(nxt.a, cy); add(nxt.b, cy); pos = nxt.b
					else add(nxt.b, cy); add(nxt.a, cy); pos = nxt.a end
					cur = nxt
				end
				if #path == 1 then -- ponto isolado: risquinho mínimo
					path = { { path[1][1] - 0.2, path[1][2] }, { path[1][1] + 0.2, path[1][2] } }
				end
				paths[#paths + 1] = path
			end
		end
	end
	return paths
end

-- paredes para o recorte: traço escuro ou salto de tom; o fundo não "vaza" por elas
local function inkWall(img)
	local R, G, B, w, wall = img.R, img.G, img.B, img.w, {}
	for i = 1, w * img.h do
		local v = lum(R[i], G[i], B[i])
		local right = i % w ~= 0 and abs(v - lum(R[i+1], G[i+1], B[i+1])) > 22
		local down = R[i+w] and abs(v - lum(R[i+w], G[i+w], B[i+w])) > 22
		wall[i] = max(R[i], G[i], B[i]) < 90 or right or down or false
		if i % 4096 == 0 then breathe() end
	end
	return wall
end

local function turboLayers(img, gw, gh, style, sens, pal, sub, cfg, pause)
	local cells, lums, dark = turboGrid(img, gw, gh, style == "cores" and pal or {}, sub, style, sens, cfg)
	local N = gw * gh
	if pause then pause() end
	if style ~= "cores" then
		local sum = integral(function(i) return lums[i] end, gw, gh)
		local mask, C = {}, max(8, 26 - (sens - 50) * 0.3)
		for y = 0, gh - 1 do
			breathe()
			for x = 0, gw - 1 do
				local i = y * gw + x + 1
				local v = lums[i]
				local s, a = sum(x, y, 3)
				local on = dark[i] or (v < 225 and s / a - v > C)
				if style == "solido" then on = v < 128 + (sens - 50) * 2
				elseif style == "sombra" then -- preto cheio; meio-tom em listras longas
					on = on or v < cfg.black or (v < 150 and y % 2 == 0) or (v < 205 and cfg.shade > 0 and y % 3 == 0)
				end
				mask[i] = on and (not sub or cells[i] ~= nil) or false
			end
		end
		return { { paths = serpentine(mask, nil, gw, gh, 0, not cfg.straight) } }
	end
	-- tira pontinhos soltos (menos traços, pintura mais lisa)
	for y = 1, gh - 2 do
		breathe()
		for x = 1, gw - 2 do
			local i = y * gw + x + 1
			local k = cells[i]
			if not dark[i] and cells[i-1] ~= k and cells[i+1] ~= k and cells[i-gw] ~= k and cells[i+gw] ~= k then
				local tally, best, bn = {}, k, 0
				for _, o in ipairs({ -gw - 1, -gw, -gw + 1, -1, 1, gw - 1, gw, gw + 1 }) do
					local v = cells[i + o]
					tally[v] = (tally[v] or 0) + 1
					if tally[v] > bn then best, bn = v, tally[v] end
				end
				if bn >= 4 then cells[i] = best end
			end
		end
	end
	local masks, ids = {}, {}
	for k = 1, #pal do masks[k] = { n = 0, m = {} } end
	for i = 1, N do
		local k = cells[i]
		if k > 0 and not dark[i] then masks[k].m[i] = true; masks[k].n = masks[k].n + 1 end
	end
	for k = 1, #pal do
		local c = pal[k]
		if masks[k].n > 0 and not isWhite(c[1], c[2], c[3]) then ids[#ids + 1] = k end
	end
	table.sort(ids, function(a, b) return masks[a].n > masks[b].n end) -- maior área primeiro
	local lineN = 0
	for i = 1, N do if dark[i] then lineN = lineN + 1 end end
	local later = {}
	for i = 1, N do later[i] = dark[i] or false end
	local out = {}
	for j = #ids, 1, -1 do -- monta de trás para frente para saber o que será repintado
		local k = ids[j]
		local paths = serpentine(masks[k].m, later, gw, gh, 6, not cfg.straight)
		table.insert(out, 1, { color = pal[k], paths = paths })
		for i in pairs(masks[k].m) do later[i] = true end
		if pause then pause() end
	end
	if lineN > 0 then
		local lc = { 24, 18, 24 }
		if pal[1] and pal[1].entry then lc = pal[nearest(24, 18, 24, pal)] end
		out[#out + 1] = { color = lc, paths = serpentine(dark, nil, gw, gh, 0, not cfg.straight) }
	end
	return out
end

-- um ponto por quadro: freia no começo e no fim do traço e nunca corta quina
local function resample(points, speed, easing)
	local total, lens = 0, {}
	for i = 2, #points do
		lens[i] = math.sqrt((points[i][1]-points[i-1][1])^2 + (points[i][2]-points[i-1][2])^2)
		total = total + lens[i]
	end
	local out, at = {}, 0
	local function stepAt(d)
		local edge = max(0, 1 - min(d, total - d) / 24)
		return max(0.8, min(speed, total / 3 + 0.01) * (1 - easing / 100 * 0.65 * edge))
	end
	local nextAt = stepAt(0)
	for i = 2, #points do
		local a, b, len = points[i-1], points[i], lens[i]
		while len > 0 and nextAt < at + len do
			breathe()
			local t = (nextAt - at) / len
			out[#out + 1] = { a[1] + (b[1]-a[1]) * t, a[2] + (b[2]-a[2]) * t }
			nextAt = nextAt + stepAt(nextAt)
		end
		at = at + len
		local c = points[i+1]
		local sharp = true
		if c then
			local ux, uy, vx, vy = b[1]-a[1], b[2]-a[2], c[1]-b[1], c[2]-b[2]
			local l = math.sqrt((ux*ux + uy*uy) * (vx*vx + vy*vy))
			sharp = l > 0 and (ux*vx + uy*vy) / l < 0.8 and len > 1.2
		end
		if sharp then out[#out + 1] = { b[1], b[2] }; nextAt = at + stepAt(at) end
	end
	return out
end

--==PURE_END==

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local LP = Players.LocalPlayer
local env = getgenv and getgenv() or _G
if env.AtelieUnload then pcall(env.AtelieUnload) end

local VIM
pcall(function() VIM = game:GetService("VirtualInputManager") end)
local httpRequest = request or http_request or (syn and syn.request)
do
	local last = os.clock()
	breathe = function()
		if os.clock() - last > 0.012 then task.wait(); last = os.clock() end
	end
end

local C = {
	bg = Color3.fromRGB(22, 21, 28), card = Color3.fromRGB(37, 35, 47), paper = Color3.fromRGB(246, 243, 232),
	ink = Color3.fromRGB(24, 22, 30), text = Color3.fromRGB(245, 243, 250), dim = Color3.fromRGB(160, 155, 178),
	yellow = Color3.fromRGB(255, 197, 61), pink = Color3.fromRGB(255, 77, 141), cyan = Color3.fromRGB(61, 214, 245),
}
local S = {
	url = "", style = "sombra", sens = 50, size = 55, brush = 2, speed = 4, hexCount = 14, preset = "Equilíbrio", picker = {}, bw = 3,
	palette = {}, hexBox = nil, mode = "manual", tool = nil, calib = nil,
	layers = nil, gw = 0, gh = 0, busy = false, drawing = false, paused = false, stop = false, focus = true,
}
local PRESETS = {
	["Rápido"] = { res = 420, smooth = 20, shake = 0, easing = 0, detail = 5, black = 114, fill = 90, shade = 30, denoise = 0, pause = 30, passes = 1, flow = false, seams = false, bg = true },
	["Equilíbrio"] = { res = 640, smooth = 45, shake = 0, easing = 30, detail = 3, black = 114, fill = 65, shade = 50, denoise = 0, pause = 60, passes = 1, flow = false, seams = true, bg = true },
	["Obra-prima"] = { res = 760, smooth = 75, shake = 18, easing = 70, detail = 2, black = 114, fill = 60, shade = 60, denoise = 1, pause = 70, passes = 1, flow = true, seams = true, bg = true },
}
local function copy(t) local o = {}; for k, v in pairs(t or {}) do o[k] = v end; return o end
S.cfg = copy(PRESETS[S.preset])
S.cfg.subject, S.cfg.paint = true, "Humana"
S.cfg.turbo, S.cfg.rate, S.cfg.safety, S.fps = false, 1, 1, 60
S.cfg.overlap, S.cfg.straight = 20, false
S.cfg.pickButtons, S.cfg.undoRewind, S.lang, S.filters = false, false, "pt", {}
local conns = {}
local FOLDER = "atelie_autodraw"
local canFile = writefile and readfile and isfile and makefolder and isfolder
local canAsset = canFile and getcustomasset
if canFile then pcall(function() if not isfolder(FOLDER) then makefolder(FOLDER) end end) end
local saved = {}
if canFile then pcall(function()
	if isfile(FOLDER .. "/config.json") then saved = HttpService:JSONDecode(readfile(FOLDER .. "/config.json")) end
end) end
if saved.cfgv ~= 4 then -- valores de versões anteriores podiam estragar o traço
	saved.preset, saved.custom, saved.rate, saved.safety, saved.overlap, saved.straight, saved.undoRewind = nil, nil, nil, nil, nil, nil, nil
	saved.cfgv = 4
end
if saved.custom then S.custom = saved.custom end
if saved.preset == "Personalizado" and S.custom then S.preset = saved.preset; for k, v in pairs(S.custom) do S.cfg[k] = v end
elseif PRESETS[saved.preset] then S.preset = saved.preset; S.cfg = copy(PRESETS[saved.preset]) end
if S.cfg.subject == nil then S.cfg.subject = saved.subject ~= false end
S.cfg.paint = S.cfg.paint or saved.paint or "Humana"
S.cfg.turbo, S.cfg.rate, S.cfg.safety = saved.turbo == true, 1, tonumber(saved.safety) or 1 -- 1 movimento por quadro, sempre
S.cfg.shield, S.cfg.fixTouch = saved.shield ~= false, saved.fixTouch == true
S.autoClean, S.cleanOnClose, S.cleanedAt = tonumber(saved.autoClean) or 0, saved.cleanOnClose == true, os.clock()
S.cfg.overlap, S.cfg.straight = tonumber(saved.overlap) or 20, saved.straight == true
S.cfg.pickButtons, S.cfg.undoRewind = saved.pickButtons == true, saved.undoRewind == true
S.lang, S.filters, S.undoAt = saved.lang or "pt", saved.filters or {}, saved.undoAt and saved.undoAt[tostring(game.PlaceId)]
if saved.pickers and saved.pickers[tostring(game.PlaceId)] then S.picker = upgradePicker(saved.pickers[tostring(game.PlaceId)]) end
local function save()
	if not canFile then return end
	pcall(function()
		saved.preset, saved.custom = S.preset, S.custom
		saved.subject, saved.paint = S.cfg.subject, S.cfg.paint
		saved.turbo, saved.rate, saved.safety = S.cfg.turbo, 1, S.cfg.safety
		saved.shield, saved.fixTouch, saved.autoClean, saved.cleanOnClose = S.cfg.shield, S.cfg.fixTouch, S.autoClean, S.cleanOnClose
		saved.overlap, saved.straight = S.cfg.overlap, S.cfg.straight
		saved.pickButtons, saved.undoRewind, saved.lang, saved.filters = S.cfg.pickButtons, S.cfg.undoRewind, S.lang, S.filters
		saved.undoAt = saved.undoAt or {}
		saved.undoAt[tostring(game.PlaceId)] = S.undoAt
		saved.pickers = saved.pickers or {}
		if S.picker.ready then saved.pickers[tostring(game.PlaceId)] = S.picker end
		writefile(FOLDER .. "/config.json", HttpService:JSONEncode(saved))
	end)
end
local OURS = {} -- nossas funções conectadas: o escudo de toque nunca as desliga
local function on(signal, fn) OURS[fn] = true; local c = signal:Connect(fn); conns[#conns + 1] = c; return c end
local Store = { sizes = {} }
do
	if canFile then pcall(function()
		if isfile(FOLDER .. "/indice.json") then Store.sizes = HttpService:JSONDecode(readfile(FOLDER .. "/indice.json")) end
	end) end
	local function short(path) return path:match("[^/\\]+$") or path end
	function Store.kind(name) return name:match("^previa_") and "previa" or name:match("^mini_") and "mini" or "outro" end
	function Store.note(path, n) Store.sizes[short(path)] = n end
	function Store.save() pcall(function() writefile(FOLDER .. "/indice.json", HttpService:JSONEncode(Store.sizes)) end) end
	function Store.list()
		local out = {}
		pcall(function()
			for _, f in ipairs(listfiles(FOLDER)) do
				local name = short(f)
				if name:match("^previa_") or name:match("^mini_") or name:match("^musica_") or name:match("^tmp_") then out[#out + 1] = name end
			end
		end)
		return out
	end
	function Store.drop(name)
		if delfile then pcall(delfile, FOLDER .. "/" .. name) end
		Store.sizes[name] = nil
	end
	function Store.clear(kind, progress, now)
		local files = Store.list()
		for i, name in ipairs(files) do
			if not kind or Store.kind(name) == kind then Store.drop(name) end
			if not now and i % 20 == 0 then if progress then progress(i, #files) end task.wait() end
		end
		Store.save()
	end
end

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function round(o, r) make("UICorner", { CornerRadius = UDim.new(0, r or 10) }, o) end
local function tween(o, t, goal, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), goal)
	tw:Play()
	return tw
end
local gradients = {}
local function neon(o, thick)
	local stroke = make("UIStroke", { Thickness = thick or 2, Color = Color3.new(1, 1, 1), ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
	gradients[#gradients + 1] = make("UIGradient", { Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, C.pink), ColorSequenceKeypoint.new(0.35, C.yellow),
		ColorSequenceKeypoint.new(0.7, C.cyan), ColorSequenceKeypoint.new(1, C.pink) }) }, stroke)
	return stroke
end

local parent = (gethui and gethui()) or game:GetService("CoreGui")
local gui = Instance.new("ScreenGui")
gui.Name = "AtelieAutoDraw"; gui.ResetOnSpawn = false; gui.DisplayOrder = 999999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
if not pcall(function() gui.Parent = parent end) then gui.Parent = LP:WaitForChild("PlayerGui") end
local view = workspace.CurrentCamera.ViewportSize

local function button(parentObj, text, pos, size, color, fn)
	local b = make("TextButton", { Text = text, Position = pos, Size = size, BackgroundColor3 = color or C.card,
		TextColor3 = (color == C.yellow or color == C.cyan) and C.ink or C.text, Font = Enum.Font.GothamBold,
		TextSize = 12, AutoButtonColor = false, BorderSizePixel = 0, ClipsDescendants = true }, parentObj)
	round(b, 9)
	local sc = make("UIScale", {}, b)
	on(b.InputBegan, function(i)
		if i.UserInputType ~= Enum.UserInputType.Touch and i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
		tween(sc, 0.08, { Scale = 0.93 })
		local dot = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 0.6,
			BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
			Position = UDim2.fromOffset(i.Position.X - b.AbsolutePosition.X, i.Position.Y - b.AbsolutePosition.Y) }, b)
		round(dot, 200)
		tween(dot, 0.5, { Size = UDim2.fromOffset(220, 220), BackgroundTransparency = 1 })
		task.delay(0.5, function() dot:Destroy() end)
	end)
	on(b.InputEnded, function() tween(sc, 0.35, { Scale = 1 }, Enum.EasingStyle.Back) end)
	if fn then on(b.Activated, fn) end
	return b
end

local function drag(handle, onStart, onMove, onEnd)
	local active, origin
	on(handle.InputBegan, function(i)
		if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
			active, origin = i, i.Position
			onStart(i.Position)
		end
	end)
	on(UIS.InputChanged, function(i)
		if active and (i == active or i.UserInputType == Enum.UserInputType.MouseMovement) then
			onMove(i.Position - origin, i.Position)
		end
	end)
	on(UIS.InputEnded, function(i)
		if active and (i == active or i.UserInputType == Enum.UserInputType.MouseButton1) then active = nil; if onEnd then onEnd() end end
	end)
end

local function label(parentObj, text, pos, size, color, textSize)
	return make("TextLabel", { Text = text, Position = pos, Size = size, BackgroundTransparency = 1, TextColor3 = color or C.dim,
		Font = Enum.Font.Gotham, TextSize = textSize or 11, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true }, parentObj)
end

local function slider(parentObj, y, name, lo, hi, key, fn, tbl, done, step)
	local t = label(parentObj, "", UDim2.fromOffset(0, y), UDim2.new(1, -8, 0, 14))
	local hit = make("TextButton", { Text = "", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, y + 14), Size = UDim2.new(1, -8, 0, 22) }, parentObj)
	local track = make("Frame", { Position = UDim2.new(0, 8, 0.5, -3), Size = UDim2.new(1, -16, 0, 6), BackgroundColor3 = C.card, BorderSizePixel = 0 }, hit)
	round(track, 3)
	local fill = make("Frame", { BackgroundColor3 = C.yellow, BorderSizePixel = 0 }, track)
	round(fill, 3)
	local knob = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = C.text, BorderSizePixel = 0 }, track)
	round(knob, 8)
	local function paint()
		local v = (tbl or S)[key]
		local a = clamp((v - lo) / (hi - lo), 0, 1)
		t.Text = name .. ": " .. v
		fill.Size = UDim2.fromScale(a, 1); knob.Position = UDim2.fromScale(a, 0.5)
	end
	local function set(pos)
		local a = clamp((pos.X - track.AbsolutePosition.X) / max(track.AbsoluteSize.X, 1), 0, 1)
		local v = floor((lo + (hi - lo) * a) / (step or 1) + 0.5) * (step or 1)
		if v == (tbl or S)[key] then return end
		;(tbl or S)[key] = v
		paint()
		if fn then fn() end
	end
	local function scroll(on_) if parentObj:IsA("ScrollingFrame") then parentObj.ScrollingEnabled = on_ end end
	drag(hit, function(pos) scroll(false); set(pos) end, function(_, pos) set(pos) end, function() scroll(true); if done then done() end end)
	paint()
	return paint
end

-- arrasta uma janela pela alça, sem deixar sair da tela
local function makeMovable(handle, window)
	local start
	drag(handle, function() start = window.Position end, function(d)
		local inset = GuiService:GetGuiInset().Y -- a tela começa acima do y = 0 da interface
		local w, h, a = window.AbsoluteSize.X, window.AbsoluteSize.Y, window.AnchorPoint
		local left = start.X.Scale * view.X + start.X.Offset + d.X - a.X * w
		local top = start.Y.Scale * (view.Y - inset) + start.Y.Offset + d.Y - a.Y * h
		left = clamp(left, 90 - w, view.X - 90)
		top = clamp(top, -inset, view.Y - inset - 44) -- o cabeçalho nunca some
		window.Position = UDim2.fromOffset(left + a.X * w, top + a.Y * h)
	end)
end

---------------------------------------------------------------- toasts
local toastBox = make("TextLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, -60), Size = UDim2.fromOffset(340, 40),
	BackgroundColor3 = C.bg, TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 12, TextWrapped = true, Text = "", ZIndex = 50, Visible = false }, gui)
round(toastBox, 12); neon(toastBox)
local toastId = 0
local function toast(msg)
	if S.drawing then return end -- nada na tela enquanto desenha
	toastId = toastId + 1
	local id = toastId
	toastBox.Text = msg
	toastBox.Visible = true
	tween(toastBox, 0.4, { Position = UDim2.new(0.5, 0, 0, 8) }, Enum.EasingStyle.Back)
	task.delay(2.2, function()
		if id ~= toastId then return end
		tween(toastBox, 0.25, { Position = UDim2.new(0.5, 0, 0, -140) })
		task.delay(0.3, function() if id == toastId then toastBox.Visible = false end end)
	end)
end

---------------------------------------------------------------- moldura (área de desenho)
local canvas = make("Frame", { BackgroundColor3 = C.paper, BackgroundTransparency = 0.8, BorderSizePixel = 0, Active = true }, gui)
neon(canvas, 3)
local preview = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ClipsDescendants = true }, canvas)
local handle = make("TextButton", { Text = "↘", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(34, 34),
	BackgroundColor3 = C.yellow, TextColor3 = C.ink, Font = Enum.Font.GothamBlack, TextSize = 16, ZIndex = 5 }, canvas)
round(handle, 17)

local function setRect(x, y, w, h) -- coordenadas de GUI (mesmo espaço do AbsolutePosition)
	local o = gui.AbsolutePosition
	canvas.Position = UDim2.fromOffset(x - o.X, y - o.Y)
	canvas.Size = UDim2.fromOffset(max(w, 40), max(h, 40))
end
local function rect()
	local p, s = canvas.AbsolutePosition, canvas.AbsoluteSize
	return p.X, p.Y, s.X, s.Y
end
local function applySize()
	local x, y, w, h = rect()
	local side = view.Y * S.size / 60
	local k = side / max(w, h, 1)
	setRect(x + w / 2 - w * k / 2, y + h / 2 - h * k / 2, w * k, h * k)
end
do
	local sx, sy, sw, sh, resizing
	local function grab(pos) -- o canto inferior direito redimensiona, o resto move
		sx, sy, sw, sh = rect()
		resizing = (Vector2.new(pos.X - sx - sw, pos.Y - sy - sh)).Magnitude < 34
	end
	local function move(d)
		if resizing then setRect(sx, sy, sw + d.X, sh + d.Y) else setRect(sx + d.X, sy + d.Y, sw, sh) end
	end
	drag(canvas, grab, move)
	drag(handle, grab, move)
	local side = view.Y * 0.6
	canvas.Position = UDim2.fromOffset(view.X * 0.62 - side / 2, view.Y * 0.45 - side / 2)
	canvas.Size = UDim2.fromOffset(side, side)
end

local renderId, lastFile = 0, nil
local function imagePreview(id)
	local bytes = S.original
	if not S.showOriginal then
		local px, W, H = rasterize(S.layers, S.gw, S.gh, 420, S.bw, { 246, 243, 232 }, task.wait)
		bytes = encodePNG(px, W, H, task.wait)
	end
	if id ~= renderId or not bytes then return end
	local file = FOLDER .. "/previa_" .. id .. "_" .. floor(os.clock() * 1000) .. ".png"
	writefile(file, bytes); Store.note(file, #bytes)
	local asset = getcustomasset(file)
	if id ~= renderId then return end
	preview:ClearAllChildren()
	local reveal = make("Frame", { BackgroundTransparency = 1, ClipsDescendants = true, Size = UDim2.fromScale(1, 0) }, preview)
	local image = make("ImageLabel", { BackgroundTransparency = 1, Image = asset, ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromOffset(preview.AbsoluteSize.X, preview.AbsoluteSize.Y) }, reveal)
	tween(reveal, 1.1, { Size = UDim2.fromScale(1, 1) }, Enum.EasingStyle.Sine).Completed:Connect(function()
		if image.Parent then image.Size = UDim2.fromScale(1, 1); image.Parent = preview; reveal:Destroy() end
	end)
	if lastFile and delfile then pcall(delfile, lastFile) end
	lastFile = file
end
local function renderPreview()
	renderId = renderId + 1
	local id = renderId
	if not S.layers then preview:ClearAllChildren(); return end
	if canAsset and pcall(imagePreview, id) then return end
	preview:ClearAllChildren()
	local step = max(1, max(S.gw, S.gh) / 150)
	local cols, rows = math.ceil(S.gw / step), math.ceil(S.gh / step)
	local holder = make("Frame", { BackgroundColor3 = C.paper, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, preview)
	make("UIAspectRatioConstraint", { AspectRatio = cols / rows }, holder)
	local grid = {}
	local function dot(x, y, c)
		local gx, gy = floor(x / step), floor(y / step)
		if gx >= 0 and gy >= 0 and gx < cols and gy < rows then grid[gy * cols + gx] = c end
	end
	for _, L in ipairs(S.layers) do
		local c = L.color and Color3.fromRGB(L.color[1], L.color[2], L.color[3]) or C.ink
		for _, p in ipairs(L.paths) do
			for i = 2, #p do
				local a, b = p[i-1], p[i]
				local n = max(1, math.ceil(max(abs(b[1]-a[1]), abs(b[2]-a[2])) / step))
				for k = 0, n do dot(a[1] + (b[1]-a[1]) * k / n, a[2] + (b[2]-a[2]) * k / n, c) end
			end
		end
	end
	for y = 0, rows - 1 do
		if id ~= renderId then return end
		local x = 0
		while x < cols do
			local c, from = grid[y * cols + x], x
			x = x + 1
			while x < cols and grid[y * cols + x] == c do x = x + 1 end
			if c then
				make("Frame", { BackgroundColor3 = c, BorderSizePixel = 0, Position = UDim2.fromScale(from / cols, y / rows),
					Size = UDim2.new((x - from) / cols, 1, 1 / rows, 1) }, holder)
			end
		end
		if y % 3 == 0 then task.wait() end
	end
end

local eye = make("TextButton", { Text = "👁", Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(28, 24), BackgroundColor3 = C.bg,
	TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 13, ZIndex = 6 }, canvas)
round(eye, 8)
on(eye.Activated, function() S.showOriginal = not S.showOriginal; task.spawn(renderPreview) end)

---------------------------------------------------------------- painel
local panel = make("Frame", { Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(300, 404), BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true }, gui)
round(panel, 16); neon(panel)
local panelScale = make("UIScale", { Scale = 0 }, panel)
local fitScale = min(1, (view.Y - 70) / 404)
local header = make("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Active = true }, panel)
local title = label(header, "Ateliê AutoDraw", UDim2.fromOffset(12, 0), UDim2.new(1, -152, 1, 0), C.text, 15)
title.Font = Enum.Font.FredokaOne
do
	local start
	drag(header, function() start = panel.Position end, function(d)
		panel.Position = UDim2.fromOffset(start.X.Offset + d.X, start.Y.Offset + d.Y)
	end)
end
local orb = button(gui, "✏️", UDim2.new(0, 12, 0.3, 0), UDim2.fromOffset(52, 52), C.card)
orb.TextSize = 24; orb.Visible = false; orb:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0); neon(orb, 3)
local function setOpen(open)
	if open then
		orb.Visible = false; panel.Visible = true; canvas.Visible = true
		tween(panelScale, 0.45, { Scale = fitScale }, Enum.EasingStyle.Back)
	else
		tween(panelScale, 0.25, { Scale = 0 }).Completed:Wait()
		panel.Visible = false; canvas.Visible = false; orb.Visible = true
	end
end
button(header, "–", UDim2.new(1, -72, 0, 7), UDim2.fromOffset(28, 26), C.card, function() setOpen(false) end)
on(orb.Activated, function() setOpen(true) end)

local tabs, pages = {}, {}
local indicator = make("Frame", { Position = UDim2.fromOffset(12, 70), Size = UDim2.fromOffset(66, 3), BackgroundColor3 = C.pink, BorderSizePixel = 0 }, panel)
local function showTab(n)
	for i, p in ipairs(pages) do
		p.Visible = i == n
		tabs[i].TextColor3 = i == n and C.text or C.dim
		if i == n then p.Position = UDim2.fromOffset(40, 80); tween(p, 0.3, { Position = UDim2.fromOffset(12, 80) }) end
	end
	tween(indicator, 0.35, { Position = UDim2.fromOffset(12 + (n - 1) * 70, 70) }, Enum.EasingStyle.Back)
end
for i, name in ipairs({ "Imagem", "Tela", "Cores", "Ajustes" }) do
	tabs[i] = button(panel, name, UDim2.fromOffset(12 + (i - 1) * 70, 42), UDim2.fromOffset(66, 26), C.bg, function() showTab(i) end)
	pages[i] = make(i == 4 and "ScrollingFrame" or "Frame", { Size = UDim2.new(1, -24, 0, 176), BackgroundTransparency = 1, BorderSizePixel = 0 }, panel)
end
pages[4].ScrollBarThickness = 3

local status = label(panel, "Cole um link e toque em Carregar.", UDim2.fromOffset(12, 258), UDim2.new(1, -24, 0, 26))
local bar = make("Frame", { Position = UDim2.fromOffset(12, 286), Size = UDim2.new(1, -24, 0, 4), BackgroundColor3 = C.card, BorderSizePixel = 0 }, panel)
local barFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.cyan, BorderSizePixel = 0 }, bar)

---------------------------------------------------------------- link -> pixels
local function fetch(url, headers)
	assert(httpRequest, "executor sem função request")
	for _ = 1, 5 do
		local res = httpRequest({ Url = url, Method = "GET", Headers = headers or { ["User-Agent"] = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120 Mobile" } })
		assert(res, "sem resposta do servidor")
		if res.StatusCode >= 300 and res.StatusCode < 400 then
			local loc
			for k, v in pairs(res.Headers or {}) do if k:lower() == "location" then loc = v end end
			assert(loc and loc:match("^https?://"), "redirecionamento sem destino")
			url = loc
		else
			assert(res.StatusCode == 200 and res.Body, "HTTP " .. tostring(res.StatusCode))
			return res.Body, url
		end
	end
	error("redirecionamentos demais")
end
local function urlDecode(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function fromPage(url)
	local html = fetch(url)
	local found
	for tag in html:gmatch("<meta[^>]->") do
		if tag:find("og:image", 1, true) then found = tag:match('content="(http[^"]+)"'); if found then break end end
	end
	assert(found and not found:find("s.pinimg.com", 1, true), "não achei imagem na página; copie o endereço da imagem")
	return (found:gsub("&amp;", "&"))
end

local function pinId(url) return url:match("/pin/(%d+)") or url:match("/pin/[^/?#]-%-%-(%d+)") end
-- a imagem vem do número do pin, nunca do banner genérico da página
local function resolvePin(url)
	local id = pinId(url)
	if not id then
		local code = url:match("pin%.it/([%w_%-]+)")
		local body, final = fetch(code and ("https://api.pinterest.com/url_shortener/" .. code .. "/redirect/") or url)
		id = pinId(final)
		for _, pat in ipairs({ 'rel="canonical"[^>]-/pin/(%d+)', 'og:url"[^>]-/pin/(%d+)', "pinterest://pin/(%d+)", "/pin/(%d+)/sent" }) do
			id = id or body:match(pat)
		end
	end
	assert(id, "não achei o número do pin; segure a imagem e copie o endereço dela")
	local info = HttpService:JSONDecode((fetch("https://widgets.pinterest.com/v3/pidgets/pins/info/?pin_ids=" .. id)))
	local pin = info.data and info.data[1]
	local best, width = nil, 0
	for _, v in pairs(pin and pin.images or {}) do
		if v.url and (v.width or 1) > width then best, width = v.url, v.width or 1 end
	end
	assert(best, "o Pinterest não liberou esse pin; copie o endereço da imagem")
	return best
end

local cache = {}
local function loadImage(url, side)
	url = url:match("^%s*(.-)%s*$")
	assert(url:match("^https?://"), "o link precisa começar com http")
	local inner = url:match("[?&]imgurl=([^&]+)")
	if inner then url = urlDecode(inner) end
	local key = url .. "|" .. side
	if cache[key] then return cache[key] end
	local pinterest = url:find("pin%.it/") or url:find("pinterest%.[%a%.]+/")
	if pinterest then url = resolvePin(url) end
	local function viaProxy(u)
		local body = fetch("https://wsrv.nl/?url=" .. HttpService:UrlEncode(u) .. "&w=" .. side .. "&h=" .. side .. "&fit=inside&output=png")
		local d = decodePNG(body, task.wait)
		d.png = body
		return d
	end
	local big = url:gsub("(i%.pinimg%.com/)%d+x/", "%1736x/")
	local ok, img = pcall(viaProxy, big)
	if not ok and big ~= url then ok, img = pcall(viaProxy, url) end
	if not ok then
		assert(not pinterest, "não consegui baixar a imagem do pin")
		img = viaProxy(fromPage(url)) -- o link era uma página
	end
	cache[key] = img
	return img
end

local function signature()
	local _, _, w, h = rect()
	local parts = { S.url, S.style, S.sens, S.brush, S.hexCount, floor(w), floor(h), #S.palette, tostring(S.hexBox), tostring(S.picker.ready) }
	for _, k in ipairs({ "res", "smooth", "shake", "easing", "detail", "black", "fill", "shade", "denoise", "pause", "passes", "flow", "seams", "bg", "subject", "paint", "turbo", "rate", "safety", "overlap", "straight" }) do
		parts[#parts + 1] = S.cfg[k]
	end
	for i = 1, #parts do parts[i] = tostring(parts[i]) end
	return table.concat(parts, "|")
end

local function prepare(forDraw)
	if S.busy or S.drawing then return false end
	local key = signature()
	if forDraw and S.layers and S.key == key then return true end
	S.busy = true
	status.Text = "Baixando e processando..."
	barFill.Size = UDim2.fromScale(0.15, 1)
	local ok, err = pcall(function()
		local _, _, w, h = rect()
		local turbo = S.cfg.turbo
		local side = turbo and clamp(floor(max(w, h) / (S.brush * (1 - S.cfg.overlap / 100))) * 3, 360, 720) or S.cfg.res
		local got, img = pcall(loadImage, S.url, side)
		if not got and S.fallback and S.fallbackFor == S.url then got, img = pcall(loadImage, S.fallback, side) end
		assert(got, img)
		S.original = img.png
		tween(barFill, 0.3, { Size = UDim2.fromScale(0.6, 1) })
		status.Text = "Desenhando as linhas na memória..."
		local style, pal, sub = S.style, {}, nil
		if style == "cores" then
			if turbo and S.cfg.subject then sub = subjectMask(img, inkWall(img), img.w, img.h) end
			if (S.hexBox and S.hexBox.Parent) or S.picker.ready then pal = kmeans(img, S.hexCount, task.wait, sub)
			elseif #S.palette >= 2 then for i, p in ipairs(S.palette) do pal[i] = p.rgb; pal[i].entry = p end
			else style = "sombra"; toast("Sem cores calibradas: usando sombra em preto e branco.") end
		end
		local _, _, rw, rh = rect()
		local cell
		if turbo then -- uma célula = uma passada do pincel
			local scale = min(rw / img.w, rh / img.h)
			local gw = clamp(floor(img.w * scale / (S.brush * (1 - S.cfg.overlap / 100))), 16, 400)
			local gh = clamp(floor(img.h * scale / (S.brush * (1 - S.cfg.overlap / 100))), 16, 400)
			S.layers = turboLayers(img, gw, gh, style, S.sens, pal, sub, S.cfg, breathe)
			S.layers.noSubject = style == "cores" and S.cfg.subject and not sub
			S.gw, S.gh, S.bw = gw, gh, 1 / (1 - S.cfg.overlap / 100)
			cell = min(rw / gw, rh / gh)
		else
			cell = min(rw / img.w, rh / img.h)
			S.bw = max(1, S.brush / cell)
			S.layers = buildLayers(img, style, S.sens, pal, S.bw, task.wait, S.cfg)
			S.gw, S.gh = img.w, img.h
		end
		local seconds, strokes = 0, 0
		local fps = max(20, S.fps)
		for _, L in ipairs(S.layers) do
			for _, p in ipairs(L.paths) do
				strokes = strokes + 1
				local moves = 0
				for i = 2, #p do
					local d = max(abs(p[i][1] - p[i-1][1]), abs(p[i][2] - p[i-1][2])) * cell
					moves = moves + max(1, math.ceil(d / (turbo and 48 or S.speed)))
				end
				if turbo then seconds = seconds + (2 * S.cfg.safety + 1 + moves / S.cfg.rate) / fps
				else seconds = seconds + (0.11 + S.cfg.pause / 1000 + max(3, moves) / fps) * S.cfg.passes end
			end
		end
		if S.layers.noSubject then toast("Não separei o personagem do fundo; vou pintar tudo.") end
		assert(strokes > 0, "nada para desenhar; mude o estilo ou a sensibilidade")
		local eta = math.ceil(seconds)
		status.Text = string.format("%s%dx%d · %d traços · ~%d:%02d", turbo and "⚡ " or "", S.gw, S.gh, strokes, floor(eta / 60), eta % 60)
	end)
	barFill.Size = UDim2.fromScale(ok and 1 or 0, 1)
	S.busy = false
	S.key = ok and key or nil
	if ok then if not forDraw then task.spawn(renderPreview) end
	else S.layers = nil; status.Text = "Falhou: " .. tostring(err):gsub("^.-:%d+: ", "") end
	return ok
end

---------------------------------------------------------------- entrada virtual
local function rawSend(kind, state, x, y) -- state: 0 início, 1 mover, 2 fim
	if kind == "toque" then
		VIM:SendTouchEvent(7, state, x, y)
	elseif kind == "mouse" then
		if state == 1 then VIM:SendMouseMoveEvent(x, y, game)
		else
			if state == 0 then VIM:SendMouseMoveEvent(x, y, game) end
			VIM:SendMouseButtonEvent(x, y, 0, state == 0, game, 1)
		end
	else
		mousemoveabs(x, y)
		if state == 0 then mouse1press() elseif state == 2 then mouse1release() end
	end
end
local pressed, lastX, lastY = false, 0, 0
local function send(state, gx, gy)
	local c = S.calib
	lastX, lastY = gx, gy
	rawSend(c.kind, state, gx * c.sx + c.ox, gy * c.sy + c.oy)
	pressed = state ~= 2
end
local function release() if pressed then pcall(send, 2, lastX, lastY) end end
local function frames(n) for _ = 1, n do RunService.Heartbeat:Wait() end end

local function captureTap(prompt)
	local shield = make("TextButton", { Text = prompt, Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.bg, BackgroundTransparency = 0.75,
		TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 16, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 100 }, gui)
	local got
	local c = UIS.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then got = Vector2.new(i.Position.X, i.Position.Y) end
	end)
	return shield, function(timeout)
		local t = os.clock()
		while not got and os.clock() - t < timeout do task.wait() end
		local p = got
		got = nil
		return p
	end, function() c:Disconnect(); shield:Destroy() end
end

local function isPress(i) return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 end
-- um método só vale se o jogo receber começo, movimento E fim (arrasto de verdade)
local function probe(kind, a, b)
	local first, last, final, moved = nil, nil, nil, 0
	local c = {
		UIS.InputBegan:Connect(function(i) if isPress(i) then first = first or Vector2.new(i.Position.X, i.Position.Y) end end),
		UIS.InputChanged:Connect(function(i)
			if first and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
				moved = moved + 1; last = Vector2.new(i.Position.X, i.Position.Y)
			end
		end),
		UIS.InputEnded:Connect(function(i) if first and isPress(i) then final = Vector2.new(i.Position.X, i.Position.Y) end end),
	}
	if pcall(rawSend, kind, 0, a.X, a.Y) then
		frames(4)
		for k = 1, 10 do
			pcall(rawSend, kind, 1, a.X + (b.X - a.X) * k / 10, a.Y + (b.Y - a.Y) * k / 10)
			frames(2)
		end
		pcall(rawSend, kind, 2, b.X, b.Y)
		task.wait(0.25)
	end
	for _, x in ipairs(c) do x:Disconnect() end
	local report = kind .. ": início " .. (first and 1 or 0) .. ", mover " .. moved .. ", fim " .. (final and 1 or 0)
	if not (first and final and moved >= 3 and last and (last - first).Magnitude > 40) then return nil, report end
	if abs(final.X - first.X) < 20 or abs(final.Y - first.Y) < 20 then return nil, report end
	local sx, sy = (b.X - a.X) / (final.X - first.X), (b.Y - a.Y) / (final.Y - first.Y)
	if sx < 0.4 or sx > 4 or sy < 0.4 or sy > 4 then return nil, report end
	return { kind = kind, sx = sx, sy = sy, ox = a.X - sx * first.X, oy = a.Y - sy * first.Y }, report
end

local function calibrate()
	S.calib, S.methods, S.methodIndex = nil, {}, 1
	local _, _, close = captureTap("Testando o arrasto, não encoste na tela")
	task.wait(0.3)
	local reports = {}
	for _, kind in ipairs({ "toque", "mouse", "executor" }) do
		local c, report = probe(kind, Vector2.new(view.X * 0.35, view.Y * 0.4), Vector2.new(view.X * 0.65, view.Y * 0.7))
		reports[#reports + 1] = report
		if c then S.methods[#S.methods + 1] = c end
		task.wait(0.15)
	end
	close()
	S.calib = S.methods[1]
	if S.calib then toast("Arrasto calibrado (método: " .. S.calib.kind .. ")")
	else
		status.Text = table.concat(reports, " | ")
		toast("Nenhum método conseguiu arrastar. Me mande um print do painel.")
	end
	return S.calib ~= nil
end

-- arrasta como um dedo: encosta, segura, anda no máximo S.speed px por quadro, solta
local shieldList = {}
local function shield(active)
	for _, c in ipairs(shieldList) do pcall(function() if active then c:Disable() else c:Enable() end end) end
end
local function buildShield()
	shield(false); shieldList = {}
	if not (S.cfg.shield and getconnections) then return end
	-- só os avisos de "um dedo encostou"; movimento e soltar continuam chegando ao jogo
	local signals = { UIS.InputBegan, UIS.TouchStarted, UIS.TouchTap, UIS.TouchTapInWorld }
	pcall(function() signals[#signals + 1] = LP:GetMouse().Button1Down end)
	for _, sig in ipairs(signals) do
		pcall(function()
			for _, c in ipairs(getconnections(sig)) do
				local f = c.Function
				if type(f) == "function" and not OURS[f] then shieldList[#shieldList + 1] = c end
			end
		end)
	end
end

local function swipe(points, alive, hold)
	shield(false); send(0, points[1][1], points[1][2]); task.wait(0.05); shield(true)
	for _, p in ipairs(resample(points, S.speed, S.cfg.easing)) do
		if hold() then shield(false); send(0, lastX, lastY); task.wait(0.05); shield(true) end
		if not alive() then break end
		send(1, p[1], p[2])
		frames(1)
	end
	task.wait(0.06); release(); task.wait(S.cfg.pause / 1000)
end

-- turbo: vai direto de quina em quina, sem esperas; o jogo liga os pontos
local function turboSwipe(points, alive, hold)
	local gap = S.cfg.safety
	shield(false); send(0, points[1][1], points[1][2]); frames(gap)
	if #shieldList > 0 then frames(1); shield(true) end -- o jogo já recebeu o nosso toque
	for i = 2, #points do
		local tx, ty, fx, fy = points[i][1], points[i][2], points[i-1][1], points[i-1][2]
		local steps = max(1, math.ceil(max(abs(tx - fx), abs(ty - fy)) / 48))
		for k = 1, steps do
			if hold() then shield(false); send(0, lastX, lastY); frames(gap + 1); shield(true) end
			if not alive() then release(); return end
			send(1, fx + (tx - fx) * k / steps, fy + (ty - fy) * k / steps)
			frames(1)
		end
	end
	frames(gap); release(); frames(1)
end

local function clearPreview() renderId = renderId + 1; preview:ClearAllChildren() end

-- botão Calibrar: risca uma linha de teste; tocar de novo passa para o próximo método
local function testLine()
	if S.drawing or S.busy then return end
	S.busy = true
	local ok, err = pcall(function()
		local rx, ry, rw, rh = rect()
		panel.Visible = false; canvas.Visible = false
		if S.calib then
			S.methodIndex = S.methodIndex % #S.methods + 1
			S.calib = S.methods[S.methodIndex]
		elseif not calibrate() then return end
		clearPreview()
		task.wait(0.3)
		local yes, no = function() return true end, function() return false end
		if S.cfg.turbo then -- bloco em zigue-zague: mostra frestas (pincel) e cantos cortados (velocidade)
			local block, step = {}, S.brush * (1 - S.cfg.overlap / 100)
			for row = 0, 11 do
				local y = ry + rh * 0.4 + row * step
				local a, b = { rx + rw * 0.3, y }, { rx + rw * 0.7, y }
				if row % 2 == 1 then a, b = b, a end
				block[#block + 1] = a; block[#block + 1] = b
			end
			turboSwipe(block, yes, no)
			toast("Bloco cheio e reto = ok. Com frestas, diminua a Espessura.")
		else
			swipe({ { rx + rw * 0.2, ry + rh * 0.3 }, { rx + rw * 0.8, ry + rh * 0.7 } }, yes, no)
			toast("Método " .. S.calib.kind .. ". Apareceu um risco? Se não, toque em Calibrar de novo.")
		end
	end)
	shield(false)
	release()
	panel.Visible = true; canvas.Visible = true
	S.busy = false
	if not ok then status.Text = "Falhou: " .. tostring(err):gsub("^.-:%d+: ", "") end
end

---------------------------------------------------------------- reconhecimento do jogo
local function shown(o)
	while o and o:IsA("GuiObject") do
		if not o.Visible then return false end
		o = o.Parent
	end
	return o ~= nil and (not o:IsA("LayerCollector") or o.Enabled)
end
local function matches(name, words)
	name = name:lower()
	for _, w in ipairs(words) do if name:find(w, 1, true) then return true end end
	return false
end
local function detect()
	local pg = LP:FindFirstChildOfClass("PlayerGui")
	local best, area = nil, 0
	for _, o in ipairs(pg and pg:GetDescendants() or {}) do
		if o:IsA("GuiObject") and o:FindFirstAncestorOfClass("ScreenGui") and matches(o.Name, { "canvas", "board", "drawarea", "drawing", "paint", "quadro", "sketch", "pixel" }) and shown(o) then
			local s = o.AbsoluteSize
			if s.X > 120 and s.Y > 120 and s.X < view.X * 0.95 and s.X * s.Y > area then best, area = o, s.X * s.Y end
		end
	end
	S.tool = nil
	if best then
		S.mode = "tela"
		setRect(best.AbsolutePosition.X, best.AbsolutePosition.Y, best.AbsoluteSize.X, best.AbsoluteSize.Y)
		toast("Tela fixa encontrada: " .. best.Name .. ". Confira a moldura.")
		return
	end
	for _, box in ipairs({ LP.Character or LP, LP:FindFirstChildOfClass("Backpack") }) do
		for _, t in ipairs(box:GetChildren()) do
			if not S.tool and t:IsA("Tool") and matches(t.Name, { "pencil", "brush", "pen", "spray", "paint", "marker", "chalk", "crayon", "draw", "lapis", "lápis", "pincel" }) then
				S.tool = t
			end
		end
	end
	S.mode = S.tool and "mundo" or "manual"
	toast(S.tool and ("Desenho no mapa com '" .. S.tool.Name .. "'. Aponte a câmera e ponha a moldura na superfície.")
		or "Não reconheci sozinho. Abra o quadro ou equipe o lápis, e ajuste a moldura.")
end

local function colorOf(o)
	if o.BackgroundTransparency < 0.4 then return o.BackgroundColor3 end
	if (o:IsA("ImageButton") or o:IsA("ImageLabel")) and o.ImageTransparency < 0.4 then return o.ImageColor3 end
end
local swatches
local function paintSwatches()
	swatches:ClearAllChildren()
	make("UIGridLayout", { CellSize = UDim2.fromOffset(20, 20), CellPadding = UDim2.fromOffset(4, 4) }, swatches)
	for _, p in ipairs(S.palette) do
		round(make("Frame", { BackgroundColor3 = Color3.fromRGB(p.rgb[1], p.rgb[2], p.rgb[3]) }, swatches), 6)
	end
end
local function addColor(color, x, y)
	local rgb = { floor(color.R * 255 + 0.5), floor(color.G * 255 + 0.5), floor(color.B * 255 + 0.5) }
	for _, p in ipairs(S.palette) do
		if dist(rgb[1], rgb[2], rgb[3], p.rgb) < 100 then return false end
	end
	S.palette[#S.palette + 1] = { rgb = rgb, x = x, y = y }
	return true
end
local function findPalette()
	local groups = {}
	for _, o in ipairs(LP.PlayerGui:GetDescendants()) do
		if o:IsA("GuiButton") and shown(o) then
			local s, c = o.AbsoluteSize, colorOf(o)
			if c and s.X >= 12 and s.X <= 90 and s.Y >= 12 and s.Y <= 90 and s.X / s.Y > 0.6 and s.X / s.Y < 1.6 then
				groups[o.Parent] = groups[o.Parent] or {}
				table.insert(groups[o.Parent], { o = o, c = c })
			end
		end
	end
	local best = {}
	for _, g in pairs(groups) do if #g > #best then best = g end end
	S.palette = {}
	if #best >= 4 then
		for _, e in ipairs(best) do
			local p, s = e.o.AbsolutePosition, e.o.AbsoluteSize
			addColor(e.c, p.X + s.X / 2, p.Y + s.Y / 2)
		end
	end
	paintSwatches()
	toast(#S.palette >= 2 and (#S.palette .. " cores encontradas. Confira as amostras.") or "Paleta não encontrada. Abra-a ou use Marcar cor.")
end
local function pickAt(prompt, accept)
	task.spawn(function()
		panel.Visible = false; canvas.Visible = false
		local shield, wait, close = captureTap(prompt)
		local p = wait(12)
		if p then
			shield.Visible = false
			local found = false
			for _, o in ipairs(LP.PlayerGui:GetGuiObjectsAtPosition(p.X, p.Y)) do
				if accept(o, p) then found = true; break end
			end
			if not found then toast("Não reconheci nada nesse ponto.") end
		end
		close()
		panel.Visible = true; canvas.Visible = true
	end)
end

---------------------------------------------------------------- desenhar
local pill = make("Frame", { Size = UDim2.fromOffset(236, 56), BackgroundColor3 = C.bg, BorderSizePixel = 0, Visible = false, Active = true }, gui)
round(pill, 16); neon(pill, 1.5)
local grip = make("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(70, 30) }, pill) -- alça para mover
local pct = label(grip, "0%", UDim2.fromOffset(9, 0), UDim2.fromOffset(62, 30), C.text, 10)
local pauseBtn, seekFill, seekKnob
do
	local function small(x, text, color, fn)
		local b = button(pill, text, UDim2.fromOffset(x, 5), UDim2.fromOffset(25, 22), color, fn)
		b.TextSize = 9
		return b
	end
	for i, d in ipairs({ -5, -1, 1, 5 }) do
		small(({ 72, 99, 153, 180 })[i], (d > 0 and "+" or "") .. d .. "s", C.card, function() S.seek = (S.seek or 0) + d end)
	end
	pauseBtn = small(126, "II", C.card, function() S.paused = not S.paused end)
	small(207, "■", C.pink, function() S.stop = true end)
	local hit = make("TextButton", { Text = "", BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 32), Size = UDim2.fromOffset(216, 18) }, pill)
	local track = make("Frame", { Position = UDim2.new(0, 0, 0.5, -2), Size = UDim2.new(1, 0, 0, 5), BackgroundColor3 = C.card, BorderSizePixel = 0 }, hit)
	round(track, 3)
	seekFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.cyan, BorderSizePixel = 0 }, track)
	round(seekFill, 3)
	seekKnob = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(11, 11), BackgroundColor3 = C.text, BorderSizePixel = 0 }, track)
	round(seekKnob, 6)
	local at
	local function set(pos)
		at = clamp((pos.X - track.AbsolutePosition.X) / max(track.AbsoluteSize.X, 1), 0, 1)
		seekFill.Size = UDim2.fromScale(at, 1); seekKnob.Position = UDim2.fromScale(at, 0.5)
		S.scrubbing = true
	end
	drag(hit, set, function(_, pos) set(pos) end, function() S.seekTo = at; S.scrubbing = false end)
end
makeMovable(grip, pill)
on(grip.InputBegan, function() S.pillMoved = true end)

local function placePill()
	if S.pillMoved then return end -- a pessoa escolheu o lugar
	local x, y, w, h = rect()
	local spots = { Vector2.new((view.X - 236) / 2, view.Y - 122), Vector2.new(8, 8), Vector2.new(view.X - 244, 8), Vector2.new(8, view.Y - 122), Vector2.new(view.X - 244, view.Y - 122) }
	for _, sp in ipairs(spots) do
		if sp.X + 236 < x or sp.X > x + w or sp.Y + 56 < y or sp.Y > y + h then pill.Position = UDim2.fromOffset(sp.X, sp.Y); return end
	end
	pill.Position = UDim2.fromOffset(8, 8)
end

local function confetti()
	for i = 1, 45 do
		local f = make("Frame", { Size = UDim2.fromOffset(8, 12), Position = UDim2.new(math.random(), 0, 0, -20), BorderSizePixel = 0,
			BackgroundColor3 = ({ C.pink, C.yellow, C.cyan })[i % 3 + 1] }, gui)
		local t = 1.2 + math.random()
		tween(f, t, { Position = UDim2.new(f.Position.X.Scale + (math.random() - 0.5) * 0.2, 0, 1, 20), Rotation = math.random(-360, 360) },
			Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(t, function() f:Destroy() end)
	end
end

local function tap(x, y)
	shield(false)
	send(0, x, y); frames(3); send(1, x + 1, y); frames(2); send(2, x + 1, y); frames(8)
end
local function pickColor(color)
	local P = S.picker
	if S.cfg.pickButtons and P.open then tap(P.open[1], P.open[2]); task.wait(0.45) end
	for _, q in ipairs(pickerTaps(color, P)) do tap(q[1], q[2]) end
	if S.cfg.pickButtons and P.ok then tap(P.ok[1], P.ok[2]); task.wait(0.35) end
end
local function chooseColor(color)
	if not color then return end
	local mediaShown = S.mediaWindow and S.mediaWindow.Visible
	if mediaShown then S.mediaWindow.Visible = false end
	if color.entry then tap(color.entry.x, color.entry.y)
	elseif S.hexBox and S.hexBox.Parent then
		S.hexBox:CaptureFocus()
		S.hexBox.Text = string.format("#%02X%02X%02X", floor(color[1] + 0.5), floor(color[2] + 0.5), floor(color[3] + 0.5))
		S.hexBox:ReleaseFocus(true)
		frames(10)
	elseif S.picker.ready then pickColor(color)
	end
	if mediaShown then S.mediaWindow.Visible = true end
end

local function draw()
	if S.drawing or S.busy then return end
	if not prepare(true) then return end
	S.drawing, S.stop, S.paused = true, false, false
	toastId = toastId + 1; toastBox.Visible = false
	local camera = workspace.CurrentCamera
	local oldType, oldTouch = camera.CameraType, nil
	local ok, err = pcall(function()
		local rx, ry, rw, rh = rect()
		panel.Visible = false; canvas.Visible = false; orb.Visible = false
		if not S.calib then assert(calibrate(), "toque não calibrado") end
		if S.mode == "mundo" then
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			assert(hum and S.tool and S.tool.Parent, "lápis não encontrado; use Detectar de novo")
			hum:EquipTool(S.tool)
			camera.CameraType = Enum.CameraType.Scriptable
			pcall(function() oldTouch = GuiService.TouchControlsEnabled; GuiService.TouchControlsEnabled = false end)
			frames(20)
		end
		placePill(); pill.Visible = true
		S.seek, S.seekTo, S.redo = nil, nil, false
		local character = LP.Character
		local cell = min(rw / S.gw, rh / S.gh)
		local ox, oy = rx + (rw - S.gw * cell) / 2, ry + (rh - S.gh * cell) / 2
		local function screen(p) return ox + (p[1] + 0.5) * cell, oy + (p[2] + 0.5) * cell end
		local total, done = 0, 0
		-- linha do tempo: todos os traços em ordem, com o instante estimado de cada um
		local jobs, length_, fps = {}, 0, max(20, S.fps)
		for _, L in ipairs(S.layers) do
			for _, path in ipairs(L.paths) do
				local moves = 0
				for i = 2, #path do
					local d = max(abs(path[i][1] - path[i-1][1]), abs(path[i][2] - path[i-1][2])) * cell
					moves = moves + max(1, math.ceil(d / (S.cfg.turbo and 48 or S.speed)))
				end
				jobs[#jobs + 1] = { path = path, color = L.color, t = length_ }
				length_ = length_ + (S.cfg.turbo and (2 * S.cfg.safety + 1 + moves / S.cfg.rate) / fps or 0.11 + S.cfg.pause / 1000 + max(3, moves) / fps)
			end
		end
		total = #jobs
		local index, current, spent = 1, nil, 0
		local function timeAt(i) return jobs[i] and jobs[i].t or length_ end
		local function show()
			local rate = done > 3 and spent / max(0.1, timeAt(index)) or 1 -- quanto o celular está mais lento que o previsto
			local left = (length_ - timeAt(index)) * clamp(rate, 0.5, 4)
			pct.Text = string.format("%d%% · %d:%02d", floor((index - 1) / total * 100), floor(left / 60), floor(left % 60))
			if not S.scrubbing then
				local a = timeAt(index) / max(length_, 0.01)
				seekFill.Size = UDim2.fromScale(a, 1); seekKnob.Position = UDim2.fromScale(a, 0.5)
			end
			barFill.Size = UDim2.fromScale((index - 1) / total, 1)
		end
		local function alive() return not S.stop and not S.redo and LP.Character == character end
		local function applySeek()
			if not (S.seek or S.seekTo) then return end
			local target = S.seekTo and S.seekTo * length_ or timeAt(index) + S.seek
			S.seek, S.seekTo = nil, nil
			local i = 1
			while i <= total and jobs[i].t < target - 0.001 do i = i + 1 end
			if i < index and S.cfg.undoRewind and S.undoAt then -- apaga pelo botão Desfazer: 1 traço = 1 toque
				release()
				pill.Visible = false
				for _ = 1, min(index - i, 300) do tap(S.undoAt[1], S.undoAt[2]); if not alive() then break end end
				pill.Visible = true
			end
			index, current = i, nil
			show()
		end
		local function hold() -- true se precisou soltar (pausa ou app em segundo plano)
			if not (S.paused or not S.focus) then return false end
			release(); shield(false)
			pauseBtn.Text = "▶"
			while (S.paused or not S.focus) and alive() do applySeek(); task.wait(0.1) end
			pauseBtn.Text = "II"
			return true
		end
		task.wait(0.3)
		buildShield()
		local began = os.clock()
		while index <= total and alive() do
			hold(); applySeek()
			if not alive() or index > total then break end
			local job = jobs[index]
			-- janelas nossas saem da frente de onde o dedo virtual vai encostar
			local points = {}
			for i = 1, #job.path do points[i] = { screen(job.path[i]) } end
			if #points == 1 then points[2] = { points[1][1] + 3, points[1][2] } end
			if job.color ~= current then -- a barra sai da frente do seletor de cores
				pill.Visible = false
				chooseColor(job.color); current = job.color
				pill.Visible = true
			end
			local hidden = {}
			for _, w_ in ipairs({ pill, S.mediaWindow }) do
				local p, sz, x, y = w_.AbsolutePosition, w_.AbsoluteSize, points[1][1], points[1][2]
				if w_.Visible and x >= p.X - 4 and x <= p.X + sz.X + 4 and y >= p.Y - 4 and y <= p.Y + sz.Y + 4 then
					hidden[#hidden + 1] = w_; w_.Visible = false
				end
			end
			if S.cfg.turbo then turboSwipe(points, alive, hold)
			else for _ = 1, S.cfg.passes do if alive() then swipe(points, alive, hold) end end end
			for _, w_ in ipairs(hidden) do w_.Visible = true end
			if S.redo then -- um dedo encostou durante o traço: desfaz e refaz este traço
				S.redo = false
				release(); task.wait(0.6)
				pill.Visible = false; tap(S.undoAt[1], S.undoAt[2]); pill.Visible = true
			else
				index = index + 1; done = done + 1
				spent = os.clock() - began
				show()
			end
		end
		done = index - 1
		shield(false); S.redo = false
		status.Text = done == total and "Desenho concluído." or ("Parado em " .. done .. "/" .. total .. " traços.")
		if done == total then confetti() end
	end)
	release()
	shield(false)
	camera.CameraType = oldType
	if oldTouch ~= nil then pcall(function() GuiService.TouchControlsEnabled = oldTouch end) end
	S.drawing = false
	pill.Visible = false
	clearPreview() -- a prévia cobriria o desenho feito
	setOpen(true)
	if not ok then status.Text = "Falhou: " .. tostring(err):gsub("^.-:%d+: ", "") end
end

---------------------------------------------------------------- componentes
local function gradientOf(o, colors, rotation)
	local keys = {}
	for i, c in ipairs(colors) do keys[i] = ColorSequenceKeypoint.new((i - 1) / (#colors - 1), c) end
	return make("UIGradient", { Color = ColorSequence.new(keys), Rotation = rotation or 0 }, o)
end
-- janela com cabeçalho arrastável, usada pela busca e pelo seletor
local function window(title, subtitle, w, h, home, onClose)
	local win = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = home, Size = UDim2.fromOffset(w, h), BackgroundColor3 = C.bg,
		BorderSizePixel = 0, Visible = false, Active = true, ZIndex = 20 }, gui)
	round(win, 18); neon(win, 1.5)
	local scale = make("UIScale", { Scale = 0 }, win)
	local header = make("Frame", { Size = UDim2.new(1, -46, 0, 44), BackgroundTransparency = 1, Active = true }, win)
	local accent = make("Frame", { Position = UDim2.fromOffset(12, 11), Size = UDim2.fromOffset(4, 22), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, header)
	round(accent, 2); gradientOf(accent, { C.pink, C.yellow }, 90)
	label(header, title, UDim2.fromOffset(24, 5), UDim2.new(1, -24, 0, 20), C.text, 16).Font = Enum.Font.FredokaOne
	label(header, subtitle, UDim2.fromOffset(24, 25), UDim2.new(1, -24, 0, 14), C.dim, 10)
	make("Frame", { Position = UDim2.fromOffset(12, 45), Size = UDim2.new(1, -24, 0, 1), BackgroundColor3 = C.card, BorderSizePixel = 0 }, win)
	makeMovable(header, win)
	local turn = 0
	local function fit() return min(0.82, (view.Y - GuiService:GetGuiInset().Y - 10) / h, (view.X - 12) / w) end
	local function open()
		turn = turn + 1
		win.Visible = true; scale.Scale = fit() * 0.82
		tween(scale, 0.38, { Scale = fit() }, Enum.EasingStyle.Back)
	end
	local function close()
		turn = turn + 1
		local mine = turn
		tween(scale, 0.16, { Scale = fit() * 0.85 })
		task.delay(0.16, function() if mine == turn then win.Visible = false end end)
	end
	button(win, "×", UDim2.new(1, -38, 0, 9), UDim2.fromOffset(28, 26), C.card, onClose)
	return win, open, close
end

---------------------------------------------------------------- conteúdo das abas
local input = make("TextBox", { Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = C.card, TextColor3 = C.text, PlaceholderText = "Link do Pinterest, Google ou imagem",
	PlaceholderColor3 = C.dim, Text = "", Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false, ClipsDescendants = true }, pages[1])
round(input, 9)
on(input.FocusLost, function() S.url = input.Text end)
local F = {}
button(pages[1], "Carregar", UDim2.fromOffset(0, 40), UDim2.fromOffset(134, 34), C.cyan, function() S.url = input.Text; prepare() end)
button(pages[1], "🔎 Buscar imagens", UDim2.fromOffset(142, 40), UDim2.fromOffset(134, 34), C.yellow, function() F.gallery() end)
local chips = {}
local function refresh() if S.url ~= "" and S.layers then task.spawn(prepare) end end
for i, s in ipairs({ { "contorno", "Contorno" }, { "sombra", "Arte" }, { "solido", "Sólido" }, { "cores", "Colorido" } }) do
	chips[s[1]] = button(pages[1], s[2], UDim2.fromOffset((i - 1) * 70, 82), UDim2.fromOffset(66, 30), C.card, function()
		S.style = s[1]
		for k, b in pairs(chips) do tween(b, 0.2, { BackgroundColor3 = k == S.style and C.pink or C.card }) end
		refresh()
	end)
end
chips[S.style].BackgroundColor3 = C.pink
slider(pages[1], 124, "Sensibilidade do traço", 0, 100, "sens")

slider(pages[2], 0, "Tamanho do desenho", 15, 100, "size", applySize)
slider(pages[2], 40, "Espessura do pincel (px)", 1, 20, "brush", nil, nil, nil, 0.5)
slider(pages[2], 80, "Velocidade", 1, 30, "speed")
button(pages[2], "Detectar jogo", UDim2.fromOffset(0, 128), UDim2.fromOffset(134, 34), C.yellow, detect)
button(pages[2], "Calibrar toque", UDim2.fromOffset(142, 128), UDim2.fromOffset(134, 34), C.card, function() task.spawn(testLine) end)

button(pages[3], "Achar paleta", UDim2.fromOffset(0, 0), UDim2.fromOffset(134, 30), C.yellow, findPalette)
button(pages[3], "Marcar cor", UDim2.fromOffset(142, 0), UDim2.fromOffset(134, 30), C.card, function()
	pickAt("Toque num botão de cor do jogo", function(o, p)
		local c = o:IsA("GuiObject") and colorOf(o)
		if not c then return false end
		if addColor(c, p.X, p.Y) then paintSwatches() end
		return true
	end)
end)
button(pages[3], "Marcar campo HEX", UDim2.fromOffset(0, 36), UDim2.fromOffset(134, 30), C.card, function()
	pickAt("Toque na caixa de código HEX do jogo", function(o)
		if not o:IsA("TextBox") then return false end
		S.hexBox = o
		toast("Campo HEX marcado: cores livres ativadas.")
		return true
	end)
end)
button(pages[3], "Limpar cores", UDim2.fromOffset(142, 36), UDim2.fromOffset(134, 30), C.card, function() S.palette = {}; S.hexBox = nil; S.picker = {}; paintSwatches() end)
button(pages[3], "⭕ Marcar roda de cores do jogo", UDim2.fromOffset(0, 72), UDim2.fromOffset(276, 30), C.cyan, function() F.picker() end)
slider(pages[3], 106, "Quantidade de cores", 2, 24, "hexCount")
swatches = make("Frame", { Position = UDim2.fromOffset(0, 148), Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, ClipsDescendants = true }, pages[3])

local go = button(panel, "Desenhar", UDim2.fromOffset(12, 296), UDim2.fromOffset(148, 32), C.yellow, function() S.url = input.Text; draw() end)
go.TextSize = 15

---------------------------------------------------------------- ajustes: modos em cima, ajuste fino embaixo
do
	local paints, chipsP, switches, dirs, pending, before = {}, {}, {}, {}, 0, "Equilíbrio"
	local arte, turboButton
	local function paintAll()
		for _, f in ipairs(paints) do f() end
		for name, b in pairs(chipsP) do tween(b, 0.2, { BackgroundColor3 = name == S.preset and C.pink or C.card }) end
		for _, f in ipairs(switches) do f() end
		for name, b in pairs(dirs) do tween(b, 0.2, { BackgroundColor3 = name == S.cfg.paint and C.pink or C.card }) end
		tween(arte, 0.2, { BackgroundColor3 = S.preset == "Obra-prima" and C.pink or C.card })
		tween(turboButton, 0.2, { BackgroundColor3 = S.cfg.turbo and C.cyan or C.card })
		turboButton.TextColor3 = S.cfg.turbo and C.ink or C.text
	end
	local function redo() -- refaz a prévia depois que a pessoa para de mexer
		save()
		pending = pending + 1
		local id = pending
		if S.layers then task.delay(0.9, function() if id == pending then prepare() end end) end
	end
	local function custom()
		S.preset = "Personalizado"; S.custom = copy(S.cfg)
		paintAll()
	end
	local function preset(name)
		S.preset = name
		local from = PRESETS[name] or S.custom or S.cfg
		for k, v in pairs(copy(from)) do
			if k ~= "turbo" and k ~= "overlap" and k ~= "straight" and k ~= "pickButtons" and k ~= "undoRewind" and k ~= "shield" and k ~= "fixTouch" and k ~= "rate" and k ~= "safety" and k ~= "subject" and k ~= "paint" then S.cfg[k] = v end
		end
		if not PRESETS[name] then S.custom = copy(S.cfg) end
		paintAll(); redo()
	end
	local function toggleTurbo()
		S.cfg.turbo = not S.cfg.turbo
		paintAll(); redo()
		toast(S.cfg.turbo and "⚡ Turbo ligado. Use Calibrar toque para conferir o pincel." or "Turbo desligado.")
	end
	local page = pages[4]
	button(page, "🌐 Language", UDim2.fromOffset(0, 0), UDim2.fromOffset(132, 28), C.cyan, function() F.help(true) end)
	button(page, "💾 Armazenamento", UDim2.fromOffset(136, 0), UDim2.fromOffset(132, 28), C.yellow, function() F.storage() end)
	for i, name in ipairs({ "Rápido", "Equilíbrio", "Obra-prima", "Personalizado" }) do
		chipsP[name] = button(page, name, UDim2.fromOffset((i - 1) % 2 * 136, 34 + floor((i - 1) / 2) * 32), UDim2.fromOffset(132, 28), C.card, function() preset(name) end)
	end
	local function switch(y, text, key, tapped)
		local row = button(page, "", UDim2.fromOffset(0, y), UDim2.fromOffset(268, 30), C.card, tapped)
		label(row, text, UDim2.fromOffset(12, 0), UDim2.new(1, -62, 1, 0), C.text, 12)
		local track = make("Frame", { Position = UDim2.new(1, -48, 0.5, -10), Size = UDim2.fromOffset(40, 20), BackgroundColor3 = C.bg, BorderSizePixel = 0 }, row)
		round(track, 10)
		local knob = make("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(2, 2), BackgroundColor3 = C.dim, BorderSizePixel = 0 }, track)
		round(knob, 8)
		switches[#switches + 1] = function()
			local on_ = S.cfg[key] and true or false
			tween(track, 0.2, { BackgroundColor3 = on_ and C.pink or C.bg })
			tween(knob, 0.28, { Position = UDim2.fromOffset(on_ and 22 or 2, 2), BackgroundColor3 = on_ and C.text or C.dim }, Enum.EasingStyle.Back)
		end
	end
	switch(102, "⚡ Turbo (desenho mega rápido)", "turbo", toggleTurbo)
	for i, d in ipairs({ { "subject", "Colorir só o personagem" }, { "bg", "Apagar fundo" }, { "flow", "Hachura segue a forma" }, { "seams", "Detalhes claros na roupa" } }) do
		switch(102 + i * 33, d[2], d[1], function() S.cfg[d[1]] = not S.cfg[d[1]]; custom(); redo() end)
	end
	switch(267, "Turbo sem falhas (mais lento)", "straight", function() S.cfg.straight = not S.cfg.straight; paintAll(); redo() end)
	label(page, "Direção da pintura", UDim2.fromOffset(0, 303), UDim2.fromOffset(268, 14))
	for i, name in ipairs({ "Humana", "Contorno", "Diagonal" }) do
		dirs[name] = button(page, name, UDim2.fromOffset((i - 1) * 90, 319), UDim2.fromOffset(86, 28), C.card, function() S.cfg.paint = name; custom(); redo() end)
	end
	switch(353, "Voltar apagando (Desfazer do jogo)", "undoRewind", function()
		S.cfg.undoRewind = not S.cfg.undoRewind; paintAll(); save()
		if S.cfg.undoRewind and not S.undoAt then toast("Agora toque em Marcar botão Desfazer.") end
	end)
	button(page, "Marcar botão Desfazer", UDim2.fromOffset(0, 386), UDim2.fromOffset(268, 28), C.card, function()
		task.spawn(function()
			panel.Visible = false; canvas.Visible = false
			local _, wait, finishTap = captureTap("Toque no botão DESFAZER do jogo")
			local at = wait(12)
			finishTap()
			panel.Visible = true; canvas.Visible = true
			if at then S.undoAt = { at.X, at.Y }; save(); toast("Desfazer marcado.") end
		end)
	end)
	switch(420, "Escudo de toque (evita o risco)", "shield", function() S.cfg.shield = not S.cfg.shield; paintAll(); save() end)
	switch(453, "Apagar risco com Desfazer", "fixTouch", function()
		S.cfg.fixTouch = not S.cfg.fixTouch; paintAll(); save()
		if S.cfg.fixTouch and not S.undoAt then toast("Agora toque em Marcar botão Desfazer.") end
	end)
	button(page, "Restaurar desenho padrão", UDim2.fromOffset(0, 486), UDim2.fromOffset(268, 28), C.cyan, function()
		for k, v in pairs(PRESETS["Equilíbrio"]) do S.cfg[k] = v end
		S.preset, S.custom = "Equilíbrio", nil
		S.cfg.safety, S.cfg.overlap, S.cfg.straight, S.cfg.subject, S.cfg.paint = 1, 20, false, true, "Humana"
		S.brush, S.speed, S.sens = 2, 4, 50
		paintAll(); redo(); toast("Desenho restaurado ao padrão.")
	end)
	local y = 522
	for _, d in ipairs({
		{ "safety", "Turbo: folga entre traços", 1, 4, true },
		{ "overlap", "Turbo: sobrepor linhas (%)", 0, 50, true },
		{ "res", "Resolução da imagem (px)", 320, 900 }, { "smooth", "Suavização das curvas", 0, 100 },
		{ "shake", "Tremor de mão humana", 0, 100 }, { "easing", "Ritmo natural (freia nas pontas)", 0, 100 },
		{ "detail", "Ignorar riscos pequenos", 1, 10 }, { "black", "Corte do preto", 60, 180 },
		{ "fill", "Espaço do preenchimento (%)", 40, 130 }, { "shade", "Sombreado em hachura", 0, 100 },
		{ "denoise", "Limpar ruído da foto", 0, 3 }, { "pause", "Pausa entre traços (ms)", 0, 200 },
		{ "passes", "Passadas por traço", 1, 3 },
	}) do
		paints[#paints + 1] = slider(page, y, d[2], d[3], d[4], d[1], d[5] and paintAll or custom, S.cfg, redo)
		y = y + 40
	end
	page.CanvasSize = UDim2.fromOffset(0, y + 4)
	turboButton = button(panel, "⚡Turbo", UDim2.fromOffset(164, 296), UDim2.fromOffset(60, 32), C.card, toggleTurbo)
	arte = button(panel, "✨Arte+", UDim2.fromOffset(228, 296), UDim2.fromOffset(60, 32), C.card, function()
		if S.preset == "Obra-prima" then preset(before)
		else before = S.preset; preset("Obra-prima"); toast("Obra-prima ligada: curvas suaves, mão humana e hachura que segue a forma.") end
	end)
	turboButton.TextSize, arte.TextSize = 11, 11
	paintAll()
end

---------------------------------------------------------------- colar idêntico: escreve a foto direto no quadro
do
	local P = { undo = nil, sender = nil, rec = nil, sink = nil, hooked = false, busy = false, style = "foto" }

	local function fail(msg)
		status.Text = msg
		toast(msg)
	end

	-- quadro colável = qualquer imagem editável (EditableImage) visível na tela ou num quadro do mapa
	function P.editable(o)
		if not (o:IsA("ImageLabel") or o:IsA("ImageButton")) then return nil end
		local ok, ei = pcall(function()
			local c = o.ImageContent
			if c and c.SourceType == Enum.ContentSourceType.Object then return c.Object end
		end)
		if ok and ei and ei:IsA("EditableImage") then return ei end
		return nil
	end

	function P.find()
		local best, bestScore = nil, 0
		local function scan(root)
			for _, o in ipairs(root:GetDescendants()) do
				local ei = not o:IsDescendantOf(gui) and P.editable(o)
				if ei and shown(o) and ei.Size.X >= 64 and ei.Size.Y >= 64 then
					local a = o.AbsoluteSize
					local score = a.X * a.Y * (o.Name == "RenderImageLabel" and 8 or 1)
					if a.X >= 80 and a.Y >= 80 and score > bestScore then best, bestScore = { label = o, ei = ei }, score end
				end
			end
		end
		local pg = LP:FindFirstChildOfClass("PlayerGui")
		if pg then scan(pg) end
		if not best then scan(workspace) end
		return best
	end

	-- função pura: foto (R,G,B) centralizada no quadro sem distorcer; o que sobra continua como estava
	function P.build(img, cw, ch, base)
		local out = buffer.create(cw * ch * 4)
		buffer.copy(out, 0, base)
		local s = math.min(cw / img.w, ch / img.h)
		local w = math.max(1, math.min(cw, math.floor(img.w * s + 0.5)))
		local h = math.max(1, math.min(ch, math.floor(img.h * s + 0.5)))
		local ox, oy = math.floor((cw - w) / 2), math.floor((ch - h) / 2)
		local R, G, B, iw, ih = img.R, img.G, img.B, img.w, img.h
		for y = 0, h - 1 do
			local sy = math.max(0, math.min(ih - 1, (y + 0.5) * ih / h - 0.5))
			local y0 = math.floor(sy)
			local y1, fy = math.min(y0 + 1, ih - 1), sy - y0
			for x = 0, w - 1 do
				local sx = math.max(0, math.min(iw - 1, (x + 0.5) * iw / w - 0.5))
				local x0 = math.floor(sx)
				local x1, fx = math.min(x0 + 1, iw - 1), sx - x0
				local a, b, c, d = y0 * iw + x0 + 1, y0 * iw + x1 + 1, y1 * iw + x0 + 1, y1 * iw + x1 + 1
				local wa, wb, wc, wd = (1 - fx) * (1 - fy), fx * (1 - fy), (1 - fx) * fy, fx * fy
				local at = ((oy + y) * cw + ox + x) * 4
				buffer.writeu8(out, at, math.floor(R[a] * wa + R[b] * wb + R[c] * wc + R[d] * wd + 0.5))
				buffer.writeu8(out, at + 1, math.floor(G[a] * wa + G[b] * wb + G[c] * wc + G[d] * wd + 0.5))
				buffer.writeu8(out, at + 2, math.floor(B[a] * wa + B[b] * wb + B[c] * wc + B[d] * wd + 0.5))
				buffer.writeu8(out, at + 3, 255)
			end
			if y % 48 == 47 then task.wait() end
		end
		return out
	end

	------------------------------------------------ a cópia do desenho que o jogo guarda na memória
	-- jogo que "apaga" a colagem ao riscar, ou envia o quadro em branco, redesenha a partir desta cópia
	function P.copies(cw, ch, snap, skip)
		local get = getgc or (debug and debug.getgc)
		if not get then return {} end
		local upv = (debug and debug.getupvalues) or getupvalues
		local n = cw * ch
		local ref = buffer.tostring(snap)
		local samples, step = {}, math.max(1, math.floor(n / 1500))
		for i = 0, n - 1, step do samples[#samples + 1] = i end
		local function close(i, r, g, b)
			local at = i * 4
			return math.abs(r - ref:byte(at + 1)) <= 3 and math.abs(g - ref:byte(at + 2)) <= 3 and math.abs(b - ref:byte(at + 3)) <= 3
		end
		local found, seen = {}, {}
		local function checkBuffer(v)
			local len = buffer.len(v)
			local bpp = len == n * 4 and 4 or (len == n * 3 and 3) or nil
			if not bpp then return end
			local hit = 0
			for _, i in ipairs(samples) do
				if close(i, buffer.readu8(v, i * bpp), buffer.readu8(v, i * bpp + 1), buffer.readu8(v, i * bpp + 2)) then hit = hit + 1 end
			end
			if hit >= #samples * 0.97 then found[#found + 1] = { kind = "buffer", ref = v, bpp = bpp } end
		end
		local function checkTable(t)
			local len = rawlen(t)
			if len ~= n and len ~= n * 3 and len ~= n * 4 then return end
			local first = rawget(t, 1)
			local hit = 0
			if len == n and typeof(first) == "Color3" then
				for _, i in ipairs(samples) do
					local c = rawget(t, i + 1)
					if typeof(c) == "Color3" and close(i, c.R * 255, c.G * 255, c.B * 255) then hit = hit + 1 end
				end
				if hit >= #samples * 0.97 then found[#found + 1] = { kind = "color3", ref = t } end
			elseif len ~= n and type(first) == "number" then
				local bpp = len == n * 4 and 4 or 3
				for _, scale in ipairs({ 1, 255 }) do
					hit = 0
					for _, i in ipairs(samples) do
						local r, g, b = rawget(t, i * bpp + 1), rawget(t, i * bpp + 2), rawget(t, i * bpp + 3)
						if type(r) == "number" and type(g) == "number" and type(b) == "number" and close(i, r * scale, g * scale, b * scale) then hit = hit + 1 end
					end
					if hit >= #samples * 0.97 then
						found[#found + 1] = { kind = "numbers", ref = t, bpp = bpp, scale = scale }
						return
					end
				end
			end
		end
		local function visit(v)
			if seen[v] or skip[v] then return end
			local t = typeof(v)
			if t == "buffer" then
				seen[v] = true
				checkBuffer(v)
			elseif t == "table" then
				seen[v] = true
				checkTable(v)
			end
		end
		local ok, all = pcall(get, true)
		if not ok then return {} end
		local last = os.clock()
		for _, obj in next, all do
			local kind = type(obj)
			if kind == "table" and not skip[obj] then
				visit(obj)
				local looked = 0
				for _, v in next, obj do
					if typeof(v) == "buffer" then visit(v) end
					looked = looked + 1
					if looked > 64 then break end
				end
			elseif kind == "function" and upv and not (iscclosure and iscclosure(obj)) then
				local good, ups = pcall(upv, obj)
				if good and ups then
					for _, v in next, ups do visit(v) end
				end
			end
			if os.clock() - last > 0.004 then
				task.wait()
				last = os.clock()
			end
		end
		return found
	end

	-- escreve a foto na cópia do jogo e devolve uma função que desfaz
	function P.writeCopy(c, pixels, n)
		if c.kind == "buffer" then
			local old = buffer.create(buffer.len(c.ref))
			buffer.copy(old, 0, c.ref)
			if c.bpp == 4 then
				buffer.copy(c.ref, 0, pixels)
			else
				for i = 0, n - 1 do
					for k = 0, 2 do buffer.writeu8(c.ref, i * 3 + k, buffer.readu8(pixels, i * 4 + k)) end
				end
			end
			return function() buffer.copy(c.ref, 0, old) end
		end
		local old = {}
		for i = 1, rawlen(c.ref) do old[i] = rawget(c.ref, i) end
		for i = 0, n - 1 do
			local r, g, b = buffer.readu8(pixels, i * 4), buffer.readu8(pixels, i * 4 + 1), buffer.readu8(pixels, i * 4 + 2)
			if c.kind == "color3" then
				c.ref[i + 1] = Color3.fromRGB(r, g, b)
			else
				local at = i * c.bpp
				c.ref[at + 1], c.ref[at + 2], c.ref[at + 3] = r / c.scale, g / c.scale, b / c.scale
			end
		end
		return function()
			for i = 1, #old do c.ref[i] = old[i] end
		end
	end

	------------------------------------------------ envio do jogo (aprendido enquanto você desenha)
	-- cópia dos argumentos feita dentro do gancho: nada de chamadas com ":" aqui
	local function copy(v, depth)
		local t = typeof(v)
		if t == "buffer" then return { __buf = buffer.tostring(v) } end
		if t == "table" and depth < 5 then
			local out = {}
			for k, x in next, v do out[k] = copy(x, depth + 1) end
			return out
		end
		return v
	end

	function P.hook()
		if P.hooked then return true end
		if not (hookmetamethod and getnamecallmethod) then return false end
		local old
		local function handler(self, ...)
			local sink = P.sink
			if sink and not (checkcaller and checkcaller()) then
				local m = getnamecallmethod()
				if m == "FireServer" or m == "InvokeServer" then pcall(sink, self, m, ...) end
			end
			return old(self, ...)
		end
		P.hooked = pcall(function()
			old = hookmetamethod(game, "__namecall", newcclosure and newcclosure(handler) or handler)
		end)
		return P.hooked
	end

	-- procura um argumento que seja o quadro inteiro (4 ou 3 bytes por pixel)
	function P.findFull(args, n, cw, ch)
		local function walk(v, path, depth)
			local data, isBuf
			if type(v) == "string" then data = v end
			if type(v) == "table" and v.__buf then data, isBuf = v.__buf, true end
			if data then
				for _, bpp in ipairs({ 4, 3 }) do
					if #data == cw * ch * bpp then return { path = path, bpp = bpp, isBuf = isBuf } end
				end
				return nil
			end
			if type(v) == "table" and depth < 5 then
				for k, x in pairs(v) do
					local p = { table.unpack(path) }
					p[#p + 1] = k
					local hit = walk(x, p, depth + 1)
					if hit then return hit end
				end
			end
			return nil
		end
		for i = 1, n do
			local hit = walk(args[i], { i }, 0)
			if hit then return hit end
		end
		return nil
	end

	local function revive(v)
		if type(v) ~= "table" then return v end
		if v.__buf then return buffer.fromstring(v.__buf) end
		local out = {}
		for k, x in pairs(v) do out[k] = revive(x) end
		return out
	end

	function P.send(pixels)
		local s = P.sender
		if not s then return false end
		local data = buffer.tostring(pixels)
		if s.bpp == 3 then data = data:gsub("(...).", "%1") end
		local args = {}
		for i = 1, s.n do args[i] = revive(s.args[i]) end
		local at = args
		for i = 1, #s.path - 1 do at = at[s.path[i]] end
		at[s.path[#s.path]] = s.isBuf and buffer.fromstring(data) or data
		task.spawn(function()
			pcall(function()
				if s.method == "FireServer" then
					s.remote:FireServer(table.unpack(args, 1, s.n))
				else
					s.remote:InvokeServer(table.unpack(args, 1, s.n))
				end
			end)
		end)
		return true
	end

	local function hex(str, max)
		return (str:sub(1, max):gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
	end
	local function describe(v, depth)
		local t = typeof(v)
		if t == "table" and v.__buf then return "buffer[" .. #v.__buf .. "] " .. hex(v.__buf, 96) end
		if t == "string" then
			if v:find("[%z\1-\8\14-\31]") then return "bytes[" .. #v .. "] " .. hex(v, 96) end
			return string.format("%q", v:sub(1, 120))
		end
		if t == "table" then
			if depth >= 3 then return "{...}" end
			local out, n = {}, 0
			for k, x in pairs(v) do
				n = n + 1
				if n > 24 then out[#out + 1] = "..." break end
				out[#out + 1] = tostring(k) .. "=" .. describe(x, depth + 1)
			end
			return "{" .. table.concat(out, ", ") .. "}"
		end
		return t .. " " .. tostring(v)
	end

	function P.finishLearn()
		local rec = P.rec
		if not rec then return end
		P.rec, P.sink = nil, nil
		local lines = { "Atelie envio | PlaceId " .. tostring(game.PlaceId) .. " | quadro " .. rec.cw .. "x" .. rec.ch, "" }
		local full
		for i, c in ipairs(rec.calls) do
			local parts = {}
			for j = 1, c.n do parts[#parts + 1] = describe(c.args[j], 0) end
			local ok, name = pcall(function() return c.remote:GetFullName() end)
			lines[#lines + 1] = string.format("#%d +%.2fs %s %s :: %s", i, c.t, c.method, ok and name or tostring(c.remote), table.concat(parts, " | "))
			local hit = rec.cw > 0 and P.findFull(c.args, c.n, rec.cw, rec.ch)
			if hit then
				hit.remote, hit.method, hit.args, hit.n = c.remote, c.method, c.args, c.n
				full = hit
			end
		end
		local file = FOLDER .. "/envio_" .. tostring(game.PlaceId) .. ".txt"
		local saved = canFile and pcall(writefile, file, table.concat(lines, "\n"))
		if full then
			P.sender = full
			fail("Envio aprendido! O próximo Colar também manda a foto pro jogo.")
		elseif #rec.calls == 0 then
			fail("O jogo não enviou nada. Desenhe um risco durante a gravação.")
		else
			fail(saved and ("Formato próprio do jogo: me mande " .. file) or "Formato próprio do jogo e não consegui salvar o arquivo.")
		end
	end

	function P.learn()
		if P.rec then return P.finishLearn() end
		if not P.hook() then return fail("Este executor não permite aprender o envio.") end
		local cv = P.find()
		local rec = { calls = {}, t0 = os.clock(), cw = cv and cv.ei.Size.X or 0, ch = cv and cv.ei.Size.Y or 0 }
		P.rec = rec
		local bytes = 0
		P.sink = function(remote, method, ...)
			if #rec.calls >= 250 or bytes > 12000000 then return end
			local n = select("#", ...)
			local args = {}
			for i = 1, n do
				local v = select(i, ...)
				args[i] = copy(v, 0)
				if type(args[i]) == "table" and args[i].__buf then bytes = bytes + #args[i].__buf end
			end
			rec.calls[#rec.calls + 1] = { remote = remote, method = method, args = args, n = n, t = os.clock() - rec.t0 }
		end
		fail("Gravando: faça UM risco (e envie, se tiver botão). Toque em Envio de novo.")
		task.delay(40, function()
			if P.rec == rec then P.finishLearn() end
		end)
	end

	------------------------------------------------ colar, traços de verdade e desfazer
	local STYLE_NAMES = { foto = "Foto", contorno = "Contorno", sombra = "Arte", solido = "Sólido", cores = "Colorido" }

	-- imagem a colar: a foto, ou o mesmo desenho que o ateliê faria (contorno, arte, sólido, colorido)
	function P.picture(url, cw, ch, screenW)
		if P.style == "foto" then return loadImage(url, math.min(1024, math.max(cw, ch))) end
		local img = loadImage(url, math.min(S.cfg.res or 480, math.max(cw, ch)))
		local cell = math.min(cw / img.w, ch / img.h)
		local bw = math.max(1, math.max(1.5, S.brush * cw / math.max(screenW, 1)) / cell)
		local palette = {}
		if P.style == "cores" then palette = kmeans(img, math.max(12, math.min(32, S.hexCount or 16)), task.wait) end
		status.Text = "Desenhando " .. STYLE_NAMES[P.style] .. " na memória..."
		local layers = buildLayers(img, P.style, S.sens, palette, bw, task.wait, S.cfg)
		local size = math.floor(math.max(img.w, img.h) * math.min(cell, 768 / math.max(img.w, img.h)) + 0.5)
		local px, w, h = rasterize(layers, img.w, img.h, size, bw, { 255, 255, 255 }, task.wait)
		local out = { w = w, h = h, R = {}, G = {}, B = {} }
		for i = 1, w * h do
			out.R[i], out.G[i], out.B[i] = px[i * 3 - 2], px[i * 3 - 1], px[i * 3]
		end
		return out
	end

	-- traços de verdade pelo motor do ateliê: conta em qualquer jogo, porque é o dedo desenhando
	function P.strokes()
		if S.drawing or S.busy then return end
		local url = input.Text:match("^%s*(.-)%s*$")
		if url == "" then return fail("Cole um link ou escolha uma imagem na busca.") end
		S.url = url
		S.style = P.style == "foto" and "cores" or P.style
		for k, b in pairs(chips) do tween(b, 0.2, { BackgroundColor3 = k == S.style and C.pink or C.card }) end
		pcall(detect)
		draw()
	end

	function P.paste()
		if P.busy or S.drawing or S.busy then return end
		local url = input.Text:match("^%s*(.-)%s*$")
		if url == "" then return fail("Cole um link ou escolha uma imagem na busca.") end
		local cv = P.find()
		if not cv then
			toast("Sem quadro colável neste jogo: desenhando com traços.")
			task.spawn(P.strokes)
			return
		end
		P.busy = true
		task.spawn(function()
			local fallback = false
			local ok, err = pcall(function()
				local size = cv.ei.Size
				local cw, ch = math.floor(size.X), math.floor(size.Y)
				status.Text = "Carregando a imagem em " .. cw .. "x" .. ch .. "..."
				local img = P.picture(url, cw, ch, cv.label.AbsoluteSize.X)
				local before = cv.ei:ReadPixelsBuffer(Vector2.zero, size)
				local pixels = P.build(img, cw, ch, before)
				status.Text = "Procurando a cópia do desenho que o jogo guarda..."
				local copies = P.copies(cw, ch, before, { [before] = true, [pixels] = true, [P] = true })
				local undo = {}
				for _, c in ipairs(copies) do
					local good, back = pcall(P.writeCopy, c, pixels, cw * ch)
					if good then undo[#undo + 1] = back end
				end
				cv.ei:WritePixelsBuffer(Vector2.zero, size, pixels)
				P.undo = { ei = cv.ei, size = size, pixels = before, copies = undo }
				local sent = P.send(pixels)
				local mark = make("UIStroke", { Color = C.yellow, Thickness = 4 }, cv.label)
				task.delay(1.2, function() mark:Destroy() end)
				task.wait(1.2)
				if sent then
					fail("Colada e enviada ao jogo.")
				elseif #undo > 0 then
					fail("Colada no quadro e na memória do jogo. Faça um ponto num canto e envie. Branco pros outros? Use Traços.")
				else
					P.revert(true)
					fallback = true
				end
			end)
			P.busy = false
			if not ok then
				fail("Falhou: " .. tostring(err):gsub("^.-:%d+: ", ""))
			elseif fallback then
				toast("O jogo não aceita colagem direta: desenhando com traços.")
				P.strokes()
			end
		end)
	end

	function P.revert(quiet)
		local u = P.undo
		if not u then
			if not quiet then toast("Nada pra desfazer") end
			return
		end
		pcall(function() u.ei:WritePixelsBuffer(Vector2.zero, u.size, u.pixels) end)
		for _, back in ipairs(u.copies or {}) do pcall(back) end
		P.undo = nil
		if not quiet then toast("Colagem desfeita") end
	end

	button(panel, "📋 Colar", UDim2.fromOffset(12, 332), UDim2.fromOffset(116, 32), C.yellow, function() P.paste() end)
	button(panel, "✍️ Traços", UDim2.fromOffset(132, 332), UDim2.fromOffset(76, 32), C.card, function() P.strokes() end)
	button(panel, "📡", UDim2.fromOffset(212, 332), UDim2.fromOffset(44, 32), C.card, function() P.learn() end)
	button(panel, "↩", UDim2.fromOffset(260, 332), UDim2.fromOffset(28, 32), C.card, function() P.revert() end)
	local picks = {}
	for i, id in ipairs({ "foto", "contorno", "sombra", "solido", "cores" }) do
		picks[id] = button(panel, STYLE_NAMES[id], UDim2.fromOffset(12 + (i - 1) * 56, 368), UDim2.fromOffset(52, 26), id == "foto" and C.pink or C.card, function()
			P.style = id
			for k, b in pairs(picks) do tween(b, 0.2, { BackgroundColor3 = k == id and C.pink or C.card }) end
		end)
		picks[id].TextSize = 10
	end
end

---------------------------------------------------------------- galeria: busca imagens sem sair do jogo
do
	local source, first, gen, count, chipsG = "Pinterest", 1, 0, 0, {}
	local STYLES = { { "Fofo", "cute kawaii" }, { "Clean art", "clean art simple flat color" }, { "Line art", "lineart black and white outline" },
		{ "Anime", "anime art" }, { "Chibi", "chibi" }, { "Pixel art", "pixel art" }, { "Desenho fácil", "easy drawing" },
		{ "Aesthetic", "aesthetic art" }, { "Preto e branco", "black and white" }, { "Realista", "realistic drawing" } }
	local chosen, similar, close, hide
	local win, open = nil, nil
	win, open, hide = window("Buscar imagens", "Toque para usar  ·  ≈ traz parecidas  ·  busca segura", 440, 356, UDim2.fromScale(0.5, 0.5), function() close() end)
	local box = make("Frame", { Position = UDim2.fromOffset(12, 54), Size = UDim2.fromOffset(312, 32), BackgroundColor3 = C.card, BorderSizePixel = 0 }, win)
	round(box, 16)
	label(box, "🔎", UDim2.fromOffset(12, 0), UDim2.fromOffset(20, 32), C.dim, 13)
	local query = make("TextBox", { Position = UDim2.fromOffset(36, 0), Size = UDim2.new(1, -46, 1, 0), BackgroundTransparency = 1, TextColor3 = C.text,
		PlaceholderText = "ex.: anime girl line art", PlaceholderColor3 = C.dim, Text = "", Font = Enum.Font.Gotham, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false }, box)
	local seg = make("Frame", { Position = UDim2.fromOffset(12, 92), Size = UDim2.fromOffset(180, 28), BackgroundColor3 = C.card, BorderSizePixel = 0 }, win)
	round(seg, 14)
	local grid = make("ScrollingFrame", { Position = UDim2.fromOffset(12, 160), Size = UDim2.fromOffset(418, 156), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.pink, CanvasSize = UDim2.fromOffset(0, 0) }, win)
	make("UIGridLayout", { CellSize = UDim2.fromOffset(98, 98), CellPadding = UDim2.fromOffset(7, 7), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	local hint = label(win, "Busque um tema para começar ✨", UDim2.fromOffset(12, 214), UDim2.fromOffset(416, 40), C.dim, 13)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	local info = label(win, "", UDim2.fromOffset(16, 320), UDim2.fromOffset(290, 28))
	function close()
		gen = gen + 1
		hide()
		panel.Visible = true; canvas.Visible = true
	end
	local function thumb(cell, url, id)
		if canAsset then
			local file = FOLDER .. "/mini_" .. id .. "_" .. cell.LayoutOrder .. ".jpg"
			local data = fetch(url)
			writefile(file, data); Store.note(file, #data)
			cell.Image = getcustomasset(file)
		else -- sem getcustomasset: desenha a miniatura com quadrinhos
			local img = decodePNG((fetch("https://wsrv.nl/?url=" .. HttpService:UrlEncode(url) .. "&w=24&h=24&fit=cover&output=png")))
			for y = 0, img.h - 1 do
				for x = 0, img.w - 1 do
					local i = y * img.w + x + 1
					make("Frame", { BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(img.R[i], img.G[i], img.B[i]),
						Position = UDim2.fromScale(x / img.w, y / img.h), Size = UDim2.new(1 / img.w, 1, 1 / img.h, 1), ZIndex = 21 }, cell)
				end
				if y % 6 == 5 then task.wait() end
			end
		end
	end
	local function loadThumb(cell, url, id)
		hint.Visible = false
		local pulse = TweenService:Create(cell, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundTransparency = 0.55 })
		pulse:Play() -- "esqueleto" pulsando enquanto baixa
		cell.ImageTransparency = 1
		pcall(thumb, cell, url, id)
		pcall(function() pulse:Cancel() end)
		cell.BackgroundTransparency = 0
		tween(cell, 0.35, { ImageTransparency = 0 })
	end
	local function bing(q, from)
		for _, f in ipairs(STYLES) do
			if S.filters[f[1]] then q = q .. " " .. f[2] end
		end
		local body = fetch("https://www.bing.com/images/async?q=" .. HttpService:UrlEncode(q .. (source == "Pinterest" and " pinterest" or "")) .. "&first=" .. from .. "&count=24&adlt=strict&mmasync=1",
			{ ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120 Safari/537.36", ["Cookie"] = "SRCHHPGUSR=ADLT=STRICT" })
		local list = parseBing(body)
		if source == "Pinterest" then
			local pins = {}
			for _, r in ipairs(list) do if r.full:find("pinimg.com", 1, true) then pins[#pins + 1] = r end end
			if #pins >= 6 then list = pins end
		end
		return list
	end
	local function empty()
		first, count = 1, 0
		for _, c in ipairs(grid:GetChildren()) do if c:IsA("ImageButton") then c:Destroy() end end
	end
	local function show(list, id)
		for _, r in ipairs(list) do
			if id ~= gen then return end
			count = count + 1
			local cell = make("ImageButton", { BackgroundColor3 = C.card, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop, Image = "", LayoutOrder = count, ZIndex = 21 }, grid)
			round(cell, 8)
			on(cell.Activated, function()
				chosen = { thumb = r.thumb, title = r.title, query = query.Text }
				S.url, S.fallback, S.fallbackFor = r.full, r.thumb, r.full
				input.Text = r.full
				close(); task.spawn(prepare)
			end)
			local like = button(cell, "≈", UDim2.new(1, -30, 1, -28), UDim2.fromOffset(28, 26), C.pink, function()
				chosen = { thumb = r.thumb, title = r.title, query = query.Text }
				similar()
			end)
			like.ZIndex = 23
			grid.CanvasSize = UDim2.fromOffset(0, math.ceil(count / 4) * 102)
			loadThumb(cell, r.thumb, id)
		end
	end
	local function search(more)
		if query.Text:match("^%s*$") and not next(S.filters) then info.Text = "Escreva o que procurar."; return end
		gen = gen + 1
		local id = gen
		if not more then empty() end
		info.Text = "Procurando..."
		task.spawn(function()
			local ok, list = pcall(bing, query.Text, first)
			if id ~= gen then return end
			if not ok or #list == 0 then info.Text = "Nada encontrado ou a busca falhou. Tente outras palavras."; return end
			first = first + 24
			info.Text = "Toque para usar. ≈ procura parecidas."
			show(list, id)
		end)
	end
	-- palavras do título + comparação visual (cor, traço, fundo) com a escolhida
	function similar()
		if not chosen then info.Text = "Escolha uma imagem primeiro."; return end
		gen = gen + 1
		local id = gen
		empty()
		info.Text = "Procurando parecidas..."
		task.spawn(function()
			local function signatureOf(url)
				return styleSignature(decodePNG((fetch("https://wsrv.nl/?url=" .. HttpService:UrlEncode(url) .. "&w=48&h=48&fit=inside&output=png")), breathe))
			end
			local words = {}
			for word in ((chosen.query or "") .. " " .. (chosen.title or ""):gsub("&[#%w]+;", " ")):lower():gmatch("[^%s%p]+") do
				if #word > 2 and word ~= "pinterest" and word ~= "pin" and not words[word] and #words < 7 then words[word] = true; words[#words + 1] = word end
			end
			if #words == 0 then info.Text = "Escreva uma palavra sobre a imagem e toque em ≈ de novo."; return end
			local ok, err = pcall(function()
				local ref = signatureOf(chosen.thumb)
				local found, seen = {}, { [chosen.thumb] = true }
				for _, from in ipairs({ 1, 25 }) do
					local got, list = pcall(bing, table.concat(words, " "), from)
					for _, r in ipairs(got and list or {}) do
						if not seen[r.thumb] then seen[r.thumb] = true; found[#found + 1] = r end
					end
				end
				local ranked = {}
				for k, r in ipairs(found) do
					if id ~= gen or k > 36 then break end
					info.Text = "Comparando estilo " .. k .. "/" .. min(36, #found)
					local got, sig = pcall(signatureOf, r.thumb)
					if got then r.score = styleDistance(ref, sig); ranked[#ranked + 1] = r end
				end
				assert(#ranked > 0, "nada")
				table.sort(ranked, function(a, b) return a.score < b.score end)
				while #ranked > 20 do table.remove(ranked) end
				if id == gen then info.Text = "Mais parecidas primeiro."; show(ranked, id) end
			end)
			if not ok and id == gen then info.Text = "Não consegui comparar agora. Tente de novo." end
		end)
	end
	button(win, "Buscar", UDim2.fromOffset(330, 54), UDim2.fromOffset(98, 32), C.cyan, function() search(false) end)
	do
		local row = make("ScrollingFrame", { Position = UDim2.fromOffset(12, 126), Size = UDim2.fromOffset(418, 30), BackgroundTransparency = 1,
			BorderSizePixel = 0, ScrollBarThickness = 0, CanvasSize = UDim2.fromOffset(#STYLES * 98, 0), ScrollingDirection = Enum.ScrollingDirection.X }, win)
		for i, f in ipairs(STYLES) do
			local chip
			chip = button(row, f[1], UDim2.fromOffset((i - 1) * 98, 1), UDim2.fromOffset(92, 26), S.filters[f[1]] and C.pink or C.card, function()
				S.filters[f[1]] = not S.filters[f[1]] or nil
				tween(chip, 0.2, { BackgroundColor3 = S.filters[f[1]] and C.pink or C.card })
				save()
				if query.Text ~= "" then search(false) end
			end)
		end
	end
	for i, name in ipairs({ "Pinterest", "Web" }) do
		chipsG[name] = button(seg, name, UDim2.fromOffset(2 + (i - 1) * 89, 2), UDim2.fromOffset(87, 24), name == source and C.pink or C.card, function()
			source = name
			for k, b in pairs(chipsG) do tween(b, 0.25, { BackgroundColor3 = k == source and C.pink or C.card }) end
			if query.Text ~= "" then search(false) end
		end)
	end
	button(win, "≈ Parecidas", UDim2.fromOffset(200, 92), UDim2.fromOffset(112, 28), C.card, function() similar() end)
	if getclipboard then
		button(win, "📋 Colar link", UDim2.fromOffset(318, 92), UDim2.fromOffset(110, 28), C.card, function()
			local ok, text = pcall(getclipboard)
			if ok and type(text) == "string" and text:match("^%s*https?://") then input.Text = text; S.url = text; close(); task.spawn(prepare)
			else info.Text = "A área de transferência não tem um link." end
		end)
	end
	button(win, "Mais  ↓", UDim2.fromOffset(318, 320), UDim2.fromOffset(110, 28), C.card, function() search(true) end)
	on(query.FocusLost, function(enter) if enter then search(false) end end)
	function F.gallery()
		panel.Visible = false; canvas.Visible = false
		open()
	end
end

---------------------------------------------------------------- seletor de cores do jogo (6 formatos)
do
	local P, M, open_ = {}, {}, false
	local KINDS = {
		{ "anel", "Anel+quadrado", { wheel = "RODA", box = "QUADRADO" } },
		{ "disco", "Disco+barra", { wheel = "DISCO", b1 = "BARRA" } },
		{ "quadro", "Quadro+escuro", { box = "CORES", b1 = "ESCURECER" } },
		{ "svbarra", "Quadrado+matiz", { box = "QUADRADO", b1 = "MATIZ" } },
		{ "rgb", "3 barras RGB", { b1 = "VERMELHO", b2 = "VERDE", b3 = "AZUL" } },
		{ "hsv", "3 barras HSV", { b1 = "MATIZ", b2 = "SATURAÇÃO", b3 = "BRILHO" } },
	}
	local function used() for _, k in ipairs(KINDS) do if k[1] == P.kind then return k[3] end end end
	local function get(f)
		local p, sz = f.AbsolutePosition, f.AbsoluteSize
		return { x = p.X, y = p.Y, w = sz.X, h = sz.Y }
	end
	local function put(f, x, y, w, h)
		local o = gui.AbsolutePosition
		f.Position = UDim2.fromOffset(x - o.X, y - o.Y); f.Size = UDim2.fromOffset(max(w, 10), max(h, 10))
	end
	local function read()
		for name in pairs(used()) do P[name] = get(M[name].frame) end
		S.picker = P
	end
	-- bolinhas mostram onde o script acha que cada cor está
	local dots = {}
	for i = 1, 12 do
		dots[i] = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, Visible = false, ZIndex = 33,
			Size = UDim2.fromOffset(i == 1 and 16 or 9, i == 1 and 16 or 9), BackgroundColor3 = Color3.fromHSV((i - 1) / 12, 1, 1) }, gui)
		round(dots[i], 8)
		make("UIStroke", { Color = i == 1 and Color3.new(1, 1, 1) or Color3.new(0, 0, 0), Thickness = i == 1 and 3 or 1 }, dots[i])
	end
	local function paintDots()
		local visible = open_ and P.kind ~= "rgb"
		if visible then read() end
		local o = gui.AbsolutePosition
		for i, d in ipairs(dots) do
			d.Visible = visible
			if visible then
				local q = huePoint(P, (i - 1) / 12)
				d.Position = UDim2.fromOffset(q[1] - o.X, q[2] - o.Y)
			end
		end
	end
	local function marker(name, round_)
		local f = make("Frame", { BackgroundColor3 = C.cyan, BackgroundTransparency = 0.9, BorderSizePixel = 0, Active = true, Visible = false, ZIndex = 30 }, gui)
		neon(f, 2)
		make("UICorner", { CornerRadius = UDim.new(round_ and 1 or 0, 2) }, f)
		local tag = make("TextLabel", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 0, -2), Size = UDim2.fromOffset(72, 13),
			BackgroundColor3 = C.bg, TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 9, ZIndex = 31 }, f)
		local h = make("TextButton", { Text = "↘", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(24, 24),
			BackgroundColor3 = C.yellow, TextColor3 = C.ink, Font = Enum.Font.GothamBlack, TextSize = 12, ZIndex = 32 }, f)
		round(h, 12)
		local start, resize
		local function grab(pos)
			start = get(f)
			resize = Vector2.new(pos.X - start.x - start.w, pos.Y - start.y - start.h).Magnitude < 24
		end
		local function move(d)
			if not resize then put(f, start.x + d.X, start.y + d.Y, start.w, start.h)
			elseif round_ then local side = start.w + (d.X + d.Y) / 2; put(f, start.x, start.y, side, side)
			else put(f, start.x, start.y, start.w + d.X, start.h + d.Y) end
			paintDots()
		end
		drag(f, grab, move)
		drag(h, grab, move)
		M[name] = { frame = f, tag = tag }
	end
	marker("wheel", true); marker("box"); marker("b1"); marker("b2"); marker("b3")
	local function place() -- posições iniciais para o formato escolhido
		local x, y = view.X * 0.52, view.Y * 0.22
		if P.kind == "anel" or P.kind == "disco" then
			put(M.wheel.frame, x, y, 130, 130)
			put(M.box.frame, x + 34, y + 34, 62, 62); put(M.b1.frame, x + 150, y, 16, 130)
		elseif P.kind == "quadro" or P.kind == "svbarra" then
			put(M.box.frame, x, y, 130, 130); put(M.b1.frame, x + 148, y, 16, 130)
		else
			for i = 1, 3 do put(M["b" .. i].frame, x, y + (i - 1) * 40, 170, 16) end
		end
	end

	local win, open, hide, cancel
	win, open, hide = window("Cores do jogo", "1 · formato   2 · alinhar   3 · testar e salvar", 356, 290, UDim2.new(0, 186, 0.5, 8), function() cancel() end)
	local kindButtons = {}
	local function markers(v)
		for name, m in pairs(M) do
			local text = used()[name]
			m.frame.Visible = v and text ~= nil
			m.tag.Text = text or ""
		end
	end
	local function show(v)
		open_ = v
		if v then open() else hide() end
		markers(v); paintDots()
	end
	function cancel()
		show(false)
		panel.Visible = true; canvas.Visible = true
	end
	local function refreshKinds()
		for name, b in pairs(kindButtons) do tween(b, 0.2, { BackgroundColor3 = name == P.kind and C.pink or C.card }) end
	end
	local function setKind(k)
		P = { kind = k, off = k == "disco" and 0.25 or 0, dir = k == "disco" and -1 or 1, open = P.open, ok = P.ok }
		markers(true); place(); refreshKinds(); paintDots()
	end
	local rainbow = { Color3.fromRGB(255, 40, 40), Color3.fromRGB(255, 230, 0), Color3.fromRGB(40, 220, 80), Color3.fromRGB(0, 200, 255), Color3.fromRGB(170, 60, 255) }
	local function chip(parentObj, x, y, w, h, colors, radius, rotation)
		local f = make("Frame", { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, parentObj)
		round(f, radius or 2); gradientOf(f, colors, rotation)
		return f
	end
	local black, white = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
	local icons = { -- desenhos dos seis formatos
		anel = function(b) chip(b, 30, 4, 20, 20, rainbow, 10, 45); chip(b, 34, 8, 12, 12, { C.bg, C.bg }, 6); chip(b, 37, 11, 6, 6, { white, black }, 1, 90) end,
		disco = function(b) chip(b, 24, 4, 20, 20, rainbow, 10, 45); chip(b, 50, 4, 6, 20, { white, black }, 3, 90) end,
		quadro = function(b) chip(b, 24, 4, 20, 20, rainbow, 3); chip(b, 50, 4, 6, 20, { white, black }, 3, 90) end,
		svbarra = function(b) chip(b, 24, 4, 20, 20, { white, C.pink }, 3); chip(b, 50, 4, 6, 20, rainbow, 3, 90) end,
		rgb = function(b) for k, c in ipairs({ { black, rainbow[1] }, { black, rainbow[3] }, { black, rainbow[4] } }) do chip(b, 22, -2 + k * 7, 36, 4, c) end end,
		hsv = function(b) chip(b, 22, 5, 36, 4, rainbow); chip(b, 22, 12, 36, 4, { white, C.pink }); chip(b, 22, 19, 36, 4, { black, white }) end,
	}
	local names = { anel = "Anel", disco = "Disco", quadro = "Quadro", svbarra = "Quad.+matiz", rgb = "RGB", hsv = "HSV" }
	for i, k in ipairs(KINDS) do
		local b = button(win, "", UDim2.fromOffset(12 + (i - 1) % 2 * 84, 56 + floor((i - 1) / 2) * 56), UDim2.fromOffset(80, 50), C.card, function() setKind(k[1]) end)
		icons[k[1]](b)
		label(b, names[k[1]], UDim2.fromOffset(0, 30), UDim2.new(1, 0, 0, 14), C.text, 10).TextXAlignment = Enum.TextXAlignment.Center
		kindButtons[k[1]] = b
	end
	local function btn(x, y, w, text, color, fn) return button(win, text, UDim2.fromOffset(x, y), UDim2.fromOffset(w, 28), color, fn) end
	local function capture(prompt)
		local shield, wait, finishTap = captureTap(prompt)
		local at = wait(12)
		finishTap()
		return at and { at.X, at.Y }
	end
	btn(184, 56, 160, "🎯 Vermelho e verde", C.cyan, function()
		if P.kind == "rgb" then toast("Barras RGB não precisam desse passo."); return end
		task.spawn(function()
			read(); show(false)
			local red = capture("Toque no VERMELHO puro do seletor")
			task.wait(0.25)
			local green = red and capture("Agora toque no VERDE puro")
			show(true)
			if red and green then solveHue(P, red, green); paintDots(); toast("Cores alinhadas. Confira as bolinhas.")
			else toast("Nada marcado.") end
		end)
	end)
	btn(184, 90, 50, "⟲", C.card, function() P.off = (P.off - 1 / 24) % 1; paintDots() end)
	btn(239, 90, 50, "⟳", C.card, function() P.off = (P.off + 1 / 24) % 1; paintDots() end)
	btn(294, 90, 50, "⇆", C.card, function() P.dir = -P.dir; paintDots() end)
	btn(184, 124, 78, "Saturação", C.card, function() P.flipS = not P.flipS; paintDots(); toast("Saturação invertida.") end)
	btn(266, 124, 78, "Brilho", C.card, function() P.flipV = not P.flipV; toast("Brilho invertido.") end)
	local useButtons
	local function paintUse()
		useButtons.Text = "Abrir/confirmar: " .. (S.cfg.pickButtons and "LIGADO" or "desligado")
		tween(useButtons, 0.2, { BackgroundColor3 = S.cfg.pickButtons and C.pink or C.card })
	end
	useButtons = btn(184, 158, 160, "", C.card, function() S.cfg.pickButtons = not S.cfg.pickButtons; paintUse(); save() end)
	paintUse()
	local function mark(key, prompt)
		task.spawn(function()
			read(); show(false)
			local at = capture(prompt)
			local inside = false
			for name in pairs(used()) do
				local r = P[name]
				if at and r and at[1] >= r.x and at[1] <= r.x + r.w and at[2] >= r.y and at[2] <= r.y + r.h then inside = true end
			end
			P[key] = (not inside) and at or nil
			show(true)
			if inside then toast("Esse botão está em cima da roda de cores e mudaria a cor. Não salvei.")
			else
				if P[key] then S.cfg.pickButtons = true; paintUse(); save() end
				toast(P[key] and "Botão marcado." or "Nada marcado: esse passo será pulado.")
			end
		end)
	end
	btn(184, 192, 78, "Abrir", C.card, function() mark("open", "Toque no botão que ABRE as cores") end)
	btn(266, 192, 78, "Confirmar ✓", C.card, function() mark("ok", "Toque no botão que CONFIRMA a cor") end)
	-- se o jogo mostra o código #RRGGBB, o teste confere a cor
	local function readHex()
		for _, o in ipairs(LP.PlayerGui:GetDescendants()) do
			if (o:IsA("TextLabel") or o:IsA("TextBox") or o:IsA("TextButton")) and shown(o) then
				local r, g, b = o.Text:match("^%s*#(%x%x)(%x%x)(%x%x)%s*$")
				if r then return { tonumber(r, 16), tonumber(g, 16), tonumber(b, 16) } end
			end
		end
	end
	button(win, "Testar R·G·B", UDim2.fromOffset(12, 240), UDim2.fromOffset(160, 36), C.card, function()
		task.spawn(function()
			if S.busy or S.drawing then return end
			S.busy = true
			read(); show(false)
			local message = "Confira no jogo se passou por vermelho, verde e azul."
			local ok, err = pcall(function()
				if not S.calib then assert(calibrate(), "toque não calibrado") end
				pickColor({ 255, 0, 0 }); task.wait(0.6)
				local got = readHex()
				if got and (P.kind == "anel" or P.kind == "svbarra") and got[1] > 120 and got[2] > 120 then
					P.flipS = not P.flipS
					pickColor({ 255, 0, 0 }); task.wait(0.6)
				end
				for _, c in ipairs({ { 0, 255, 0 }, { 0, 0, 255 } }) do pickColor(c); task.wait(0.8) end
				local last = readHex()
				if last then message = string.format("O jogo marcou #%02X%02X%02X (esperado #0000FF).", last[1], last[2], last[3]) end
			end)
			S.busy = false
			show(true)
			toast(ok and message or "Teste falhou: " .. tostring(err):gsub("^.-:%d+: ", ""))
		end)
	end)
	button(win, "Salvar e usar", UDim2.fromOffset(184, 240), UDim2.fromOffset(160, 36), C.yellow, function()
		read(); P.ready = true; save(); show(false)
		panel.Visible = true; canvas.Visible = true
		S.style = "cores"
		for k, b in pairs(chips) do tween(b, 0.2, { BackgroundColor3 = k == S.style and C.pink or C.card }) end
		toast("Seletor salvo. Estilo Colorido ativado.")
		refresh()
	end)
	function F.picker()
		panel.Visible = false; canvas.Visible = false
		P = upgradePicker(copy(S.picker)); P.kind = P.kind or "anel"
		if P.off == nil then P.off, P.dir = 0, 1 end
		open_ = true; markers(true)
		if P.ready then
			for name in pairs(used()) do
				local r = P[name]
				if r then put(M[name].frame, r.x, r.y, r.w, r.h) end
			end
		else place() end
		refreshKinds(); show(true)
	end
end

---------------------------------------------------------------- música e vídeos (em desenvolvimento)
local function buildMusic()
	local win, open, hide
	win, open, hide = window("Música e vídeo", "Em desenvolvimento", 300, 190, UDim2.fromScale(0.5, 0.5), function() hide() end)
	S.mediaWindow = win
	local disc = make("Frame", { Position = UDim2.fromOffset(22, 70), Size = UDim2.fromOffset(72, 72), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, win)
	round(disc, 36); gradientOf(disc, { C.pink, C.bg, C.cyan, C.bg, C.yellow }, 30)
	local hole = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(24, 24), BackgroundColor3 = C.bg, BorderSizePixel = 0 }, disc)
	round(hole, 12)
	label(win, "🔒", UDim2.fromOffset(108, 66), UDim2.fromOffset(40, 30), C.yellow, 24)
	label(win, "Em breve, por aqui: música e vídeo.", UDim2.fromOffset(108, 100), UDim2.fromOffset(176, 48), C.text, 13)
	local spin = 0
	on(RunService.RenderStepped, function(dt)
		if win.Visible then spin = (spin + (dt or 0) * 60) % 360; disc.Rotation = spin end
	end)
	S.media = function() if win.Visible then hide() else open() end end
end
buildMusic()

---------------------------------------------------------------- armazenamento
local function buildStorage()
	local win, open, hide
	local turn, rowsMade = 0, {}
	win, open, hide = window("Armazenamento", "Prévias e miniaturas salvas no celular", 440, 356, UDim2.fromScale(0.5, 0.5), function()
		turn = turn + 1; hide(); panel.Visible = true; canvas.Visible = true
	end)
	local function mb(n)
		if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
		return string.format("%.0f KB", n / 1024)
	end
	local KINDS = { { "previa", "Prévias", C.pink }, { "mini", "Miniaturas", C.cyan }, { "outro", "Outros", C.yellow } }
	local function card(y, h)
		local f = make("Frame", { Position = UDim2.fromOffset(12, y), Size = UDim2.fromOffset(416, h), BackgroundColor3 = C.card, BorderSizePixel = 0 }, win)
		round(f, 14)
		return f
	end
	-- resumo: total, quantidade e barra dividida por tipo
	local top = card(52, 76)
	local total = label(top, "0 KB", UDim2.fromOffset(14, 6), UDim2.fromOffset(150, 34), C.text, 26)
	total.Font = Enum.Font.FredokaOne
	local count = label(top, "0", UDim2.fromOffset(14, 42), UDim2.fromOffset(56, 16), C.yellow, 12)
	count.Font = Enum.Font.GothamBold
	label(top, "arquivos", UDim2.fromOffset(70, 42), UDim2.fromOffset(90, 16), C.dim, 12)
	local measuring = label(top, "", UDim2.fromOffset(14, 58), UDim2.fromOffset(160, 14), C.dim, 10)
	local bar = make("Frame", { Position = UDim2.fromOffset(176, 16), Size = UDim2.fromOffset(226, 14), BackgroundColor3 = C.bg, BorderSizePixel = 0, ClipsDescendants = true }, top)
	round(bar, 7)
	local segs, legends = {}, {}
	for i, k in ipairs(KINDS) do
		segs[i] = make("Frame", { Size = UDim2.fromOffset(0, 14), BackgroundColor3 = k[3], BorderSizePixel = 0 }, bar)
		local dot = make("Frame", { Position = UDim2.fromOffset(176 + (i - 1) * 78, 41), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = k[3], BorderSizePixel = 0 }, top)
		round(dot, 4)
		label(top, k[2], UDim2.fromOffset(188 + (i - 1) * 78, 38), UDim2.fromOffset(66, 14), C.text, 10)
		legends[i] = label(top, "0 KB", UDim2.fromOffset(188 + (i - 1) * 78, 53), UDim2.fromOffset(66, 14), C.dim, 10)
	end
	-- limpeza automática
	local auto = card(134, 68)
	label(auto, "Limpeza automática", UDim2.fromOffset(14, 6), UDim2.fromOffset(180, 18), C.text, 12).Font = Enum.Font.GothamBold
	local closeB
	local function paintClose()
		closeB.Text = S.cleanOnClose and "LIGADO" or "desligado"
		tween(closeB, 0.2, { BackgroundColor3 = S.cleanOnClose and C.pink or C.bg })
	end
	label(auto, "Apagar ao fechar", UDim2.fromOffset(232, 6), UDim2.fromOffset(100, 18), C.dim, 11)
	closeB = button(auto, "", UDim2.fromOffset(336, 4), UDim2.fromOffset(68, 22), C.bg, function() S.cleanOnClose = not S.cleanOnClose; paintClose(); save() end)
	closeB.TextSize = 10
	local chips_, custom = {}, nil
	local function paintChips()
		for m, b in pairs(chips_) do tween(b, 0.2, { BackgroundColor3 = S.autoClean == m and C.pink or C.bg }) end
		custom.Text = (S.autoClean > 0 and not chips_[S.autoClean]) and tostring(S.autoClean) or ""
	end
	local function setAuto(m)
		S.autoClean = m; S.cleanedAt = os.clock(); save(); paintChips()
	end
	for i, m in ipairs({ 0, 1, 5, 15, 30 }) do
		chips_[m] = button(auto, m == 0 and "Desligado" or (m .. " min"), UDim2.fromOffset(14 + (i - 1) * 54 + (i > 1 and 12 or 0), 34), UDim2.fromOffset(i == 1 and 62 or 50, 26), C.bg, function() setAuto(m) end)
		chips_[m].TextSize = 10
	end
	custom = make("TextBox", { Position = UDim2.fromOffset(298, 34), Size = UDim2.fromOffset(48, 26), BackgroundColor3 = C.bg, TextColor3 = C.text, Text = "",
		PlaceholderText = "min", PlaceholderColor3 = C.dim, Font = Enum.Font.Gotham, TextSize = 11, ClearTextOnFocus = false }, auto)
	round(custom, 8)
	on(custom.FocusLost, function()
		local m = tonumber((custom.Text:gsub(",", ".")))
		if m then setAuto(clamp(floor(m), 0, 1440)) else paintChips() end
	end)
	local countdown = label(auto, "", UDim2.fromOffset(354, 39), UDim2.fromOffset(56, 16), C.cyan, 12)
	countdown.Font = Enum.Font.GothamBold
	-- lista dos maiores
	local list = make("ScrollingFrame", { Position = UDim2.fromOffset(12, 208), Size = UDim2.fromOffset(416, 102), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 3, ScrollBarImageColor3 = C.pink, CanvasSize = UDim2.fromOffset(0, 0) }, win)
	local empty = label(win, "Nada guardado por aqui ✨", UDim2.fromOffset(12, 240), UDim2.fromOffset(416, 24), C.dim, 12)
	empty.TextXAlignment = Enum.TextXAlignment.Center
	local refresh_
	local function fill(files)
		for _, r in ipairs(rowsMade) do r:Destroy() end
		rowsMade = {}
		table.sort(files, function(a, b) return (Store.sizes[a] or 0) > (Store.sizes[b] or 0) end)
		local biggest = max(1, Store.sizes[files[1] or ""] or 1)
		empty.Visible = #files == 0
		for i = 1, min(#files, 30) do
			local name, y = files[i], (i - 1) * 34
			local row = make("Frame", { Position = UDim2.fromOffset(40, y), Size = UDim2.fromOffset(408, 30), BackgroundColor3 = C.card, BorderSizePixel = 0 }, list)
			round(row, 8)
			rowsMade[#rowsMade + 1] = row
			tween(row, 0.25 + min(i, 10) * 0.03, { Position = UDim2.fromOffset(0, y) })
			local thumb = make("ImageLabel", { Position = UDim2.fromOffset(3, 2), Size = UDim2.fromOffset(26, 26), BackgroundColor3 = C.paper, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop, Image = "" }, row)
			round(thumb, 6)
			if i <= 12 and getcustomasset then pcall(function() thumb.Image = getcustomasset(FOLDER .. "/" .. name) end) end
			local t = label(row, name, UDim2.fromOffset(36, 0), UDim2.fromOffset(180, 30), C.text, 10)
			t.TextTruncate = Enum.TextTruncate.AtEnd; t.TextWrapped = false
			local track = make("Frame", { Position = UDim2.fromOffset(222, 13), Size = UDim2.fromOffset(80, 4), BackgroundColor3 = C.bg, BorderSizePixel = 0 }, row)
			local used = make("Frame", { Size = UDim2.fromOffset(0, 4), BackgroundColor3 = C.cyan, BorderSizePixel = 0 }, track)
			tween(used, 0.6, { Size = UDim2.fromOffset(max(2, floor(80 * (Store.sizes[name] or 0) / biggest)), 4) })
			label(row, Store.sizes[name] and mb(Store.sizes[name]) or "…", UDim2.fromOffset(310, 0), UDim2.fromOffset(58, 30), C.dim, 10)
			button(row, "🗑", UDim2.fromOffset(372, 3), UDim2.fromOffset(32, 24), C.bg, function()
				Store.drop(name); Store.save()
				tween(row, 0.2, { Position = UDim2.fromOffset(420, y) })
				task.delay(0.22, function() refresh_() end)
			end)
		end
		list.CanvasSize = UDim2.fromOffset(0, min(#files, 30) * 34)
	end
	local function summary(files)
		local sums, all_, known = { previa = 0, mini = 0, outro = 0 }, 0, 0
		for _, name in ipairs(files) do
			local n = Store.sizes[name]
			if n then sums[Store.kind(name)] = sums[Store.kind(name)] + n; all_ = all_ + n; known = known + 1 end
		end
		if known > 0 and known < #files then -- ainda medindo: estima o resto pela média
			local k = #files / known
			all_ = all_ * k; for key, v in pairs(sums) do sums[key] = v * k end
		end
		total.Text, count.Text = mb(all_), tostring(#files)
		local x = 0
		for i, k in ipairs(KINDS) do
			local w = all_ > 0 and floor(226 * sums[k[1]] / all_ + 0.5) or 0
			tween(segs[i], 0.6, { Position = UDim2.fromOffset(x, 0), Size = UDim2.fromOffset(w, 14) })
			legends[i].Text = mb(sums[k[1]])
			x = x + w
		end
	end
	function refresh_()
		turn = turn + 1
		local mine = turn
		local files = Store.list()
		summary(files); fill(files)
		task.spawn(function() -- o executor não informa o tamanho: lê aos poucos e guarda num índice
			local done = 0
			for _, name in ipairs(files) do
				if mine ~= turn or not win.Visible then break end
				if not Store.sizes[name] then
					pcall(function() Store.sizes[name] = #readfile(FOLDER .. "/" .. name) end)
					done = done + 1
					if done % 6 == 0 then task.wait() end
					if done % 60 == 0 then measuring.Text = "… " .. done; summary(files) end
				end
			end
			if done > 0 then Store.save(); if mine == turn then measuring.Text = ""; summary(files); fill(files) end end
		end)
	end
	local armed
	local function wipe(x, w, text, color, kind)
		local b
		b = button(win, text, UDim2.fromOffset(x, 318), UDim2.fromOffset(w, 28), color, function()
			if armed ~= b then
				armed = b; b.Text = "Toque de novo para confirmar"
				task.delay(3, function() if armed == b then armed = nil; b.Text = text end end)
				return
			end
			armed = nil; turn = turn + 1
			task.spawn(function()
				Store.clear(kind, function(i, n) measuring.Text = i .. " / " .. n end)
				measuring.Text = ""; b.Text = text
				refresh_()
			end)
		end)
		b.TextSize = 11
	end
	wipe(12, 132, "Apagar miniaturas", C.card, "mini")
	wipe(154, 132, "Apagar prévias", C.card, "previa")
	wipe(296, 132, "Apagar tudo", C.pink, nil)
	local acc = 0
	on(RunService.RenderStepped, function(dt)
		acc = acc + (dt or 0)
		if acc < 0.5 then return end
		acc = 0
		if S.autoClean > 0 then
			local left = S.autoClean * 60 - (os.clock() - S.cleanedAt)
			if left <= 0 and not S.drawing then
				S.cleanedAt = os.clock()
				task.spawn(function() Store.clear(); if win.Visible then refresh_() end end)
			end
			countdown.Text = string.format("%d:%02d", floor(max(0, left) / 60), floor(max(0, left) % 60))
		else countdown.Text = "" end
	end)
	function F.storage()
		if not canFile or not listfiles then toast("Este executor não deixa listar arquivos."); return end
		panel.Visible = false; canvas.Visible = false
		open(); paintChips(); paintClose(); refresh_()
	end
end
buildStorage()

---------------------------------------------------------------- idiomas
local LANGS = { { "pt", "Português" }, { "en", "English" }, { "es", "Español" }, { "fr", "Français" }, { "de", "Deutsch" }, { "ru", "Русский" },
	{ "tr", "Türkçe" }, { "id", "Indonesia" }, { "vi", "Tiếng Việt" }, { "th", "ไทย" }, { "fil", "Filipino" } }
local translateAll
do
	-- chave em português | en | es | fr | de | ru | tr | id | vi | th | fil
	local DICT, order_ = {}, { "en", "es", "fr", "de", "ru", "tr", "id", "vi", "th", "fil" }
	for line in ([==[
Imagem|Image|Imagen|Image|Bild|Картинка|Görsel|Gambar|Ảnh|รูปภาพ|Larawan
Tela|Canvas|Lienzo|Toile|Leinwand|Холст|Tuval|Kanvas|Khung vẽ|ผืนผ้าใบ|Canvas
Cores|Colors|Colores|Couleurs|Farben|Цвета|Renkler|Warna|Màu|สี|Kulay
Ajustes|Settings|Ajustes|Réglages|Optionen|Настройки|Ayarlar|Setelan|Cài đặt|ตั้งค่า|Settings
Carregar|Load|Cargar|Charger|Laden|Загрузить|Yükle|Muat|Tải|โหลด|I-load
🔎 Buscar imagens|🔎 Search images|🔎 Buscar imágenes|🔎 Chercher images|🔎 Bilder suchen|🔎 Поиск картинок|🔎 Görsel ara|🔎 Cari gambar|🔎 Tìm ảnh|🔎 ค้นหารูป|🔎 Maghanap
Contorno|Outline|Contorno|Contour|Umriss|Контур|Kontur|Garis|Viền|เส้นขอบ|Balangkas
Arte|Art|Arte|Art|Kunst|Арт|Sanat|Seni|Nghệ thuật|อาร์ต|Sining
Sólido|Solid|Sólido|Plein|Fläche|Заливка|Dolu|Padat|Đặc|ทึบ|Solido
Colorido|Color|A color|Couleur|Farbig|Цветной|Renkli|Berwarna|Có màu|สีเต็ม|May kulay
Desenhar|Draw|Dibujar|Dessiner|Zeichnen|Рисовать|Çiz|Gambar|Vẽ|วาด|Iguhit
Detectar jogo|Detect game|Detectar juego|Détecter jeu|Spiel erkennen|Найти холст|Oyunu algıla|Deteksi game|Nhận diện game|ตรวจหาเกม|Tukuyin laro
Calibrar toque|Calibrate touch|Calibrar toque|Calibrer|Kalibrieren|Калибровка|Kalibre et|Kalibrasi|Hiệu chỉnh|ปรับเทียบ|I-calibrate
Achar paleta|Find palette|Buscar paleta|Trouver palette|Palette finden|Найти палитру|Palet bul|Cari palet|Tìm bảng màu|หาจานสี|Hanapin palette
Marcar cor|Mark color|Marcar color|Marquer couleur|Farbe markieren|Отметить цвет|Renk işaretle|Tandai warna|Đánh dấu màu|เลือกสี|Markahan kulay
Marcar campo HEX|Mark HEX box|Marcar campo HEX|Marquer champ HEX|HEX-Feld wählen|Поле HEX|HEX kutusu|Tandai HEX|Chọn ô HEX|ช่อง HEX|Markahan HEX
Limpar cores|Clear colors|Borrar colores|Effacer couleurs|Farben löschen|Сбросить цвета|Renkleri sil|Hapus warna|Xóa màu|ล้างสี|Burahin kulay
⭕ Marcar roda de cores do jogo|⭕ Mark game color wheel|⭕ Marcar rueda de colores|⭕ Marquer roue des couleurs|⭕ Farbrad markieren|⭕ Отметить палитру игры|⭕ Renk çarkını işaretle|⭕ Tandai roda warna|⭕ Đánh dấu vòng màu|⭕ เลือกวงล้อสี|⭕ Markahan color wheel
Sensibilidade do traço|Line sensitivity|Sensibilidad del trazo|Sensibilité du trait|Linienempfindlichkeit|Чувствительность линий|Çizgi hassasiyeti|Sensitivitas garis|Độ nhạy nét|ความไวของเส้น|Sensitivity ng linya
Tamanho do desenho|Drawing size|Tamaño del dibujo|Taille du dessin|Bildgröße|Размер рисунка|Çizim boyutu|Ukuran gambar|Kích thước|ขนาดภาพ|Laki ng guhit
Espessura do pincel (px)|Brush size (px)|Grosor del pincel (px)|Taille du pinceau (px)|Pinselgröße (px)|Толщина кисти (px)|Fırça boyutu (px)|Ukuran kuas (px)|Cỡ cọ (px)|ขนาดแปรง (px)|Laki ng brush (px)
Velocidade|Speed|Velocidad|Vitesse|Tempo|Скорость|Hız|Kecepatan|Tốc độ|ความเร็ว|Bilis
Quantidade de cores|Number of colors|Cantidad de colores|Nombre de couleurs|Farbanzahl|Число цветов|Renk sayısı|Jumlah warna|Số màu|จำนวนสี|Dami ng kulay
Rápido|Fast|Rápido|Rapide|Schnell|Быстро|Hızlı|Cepat|Nhanh|เร็ว|Mabilis
Equilíbrio|Balanced|Equilibrado|Équilibré|Ausgewogen|Баланс|Dengeli|Seimbang|Cân bằng|สมดุล|Balanse
Obra-prima|Masterpiece|Obra maestra|Chef-d’œuvre|Meisterwerk|Шедевр|Başyapıt|Mahakarya|Kiệt tác|ผลงานเอก|Obra maestra
Personalizado|Custom|Personalizado|Personnalisé|Eigene|Свои|Özel|Kustom|Tùy chỉnh|กำหนดเอง|Custom
⚡ Turbo (desenho mega rápido)|⚡ Turbo (mega fast)|⚡ Turbo (súper rápido)|⚡ Turbo (ultra rapide)|⚡ Turbo (super schnell)|⚡ Турбо|⚡ Turbo (çok hızlı)|⚡ Turbo (super cepat)|⚡ Turbo (siêu nhanh)|⚡ เทอร์โบ|⚡ Turbo (sobrang bilis)
Colorir só o personagem|Color character only|Colorear solo personaje|Colorier le personnage|Nur Figur färben|Красить только героя|Sadece karakteri boya|Warnai karakter saja|Chỉ tô nhân vật|ระบายเฉพาะตัวละคร|Karakter lang
Apagar fundo|Remove background|Quitar fondo|Effacer le fond|Hintergrund weg|Убрать фон|Arka planı sil|Hapus latar|Xóa nền|ลบพื้นหลัง|Alisin background
Hachura segue a forma|Shading follows shape|Trazos siguen la forma|Hachures suivent la forme|Schraffur folgt Form|Штрихи по форме|Tarama şekli izler|Arsiran ikut bentuk|Nét theo hình|แรเงาตามรูป|Sunod sa hugis
Detalhes claros na roupa|Light clothing details|Detalles claros en ropa|Détails clairs|Helle Details|Светлые детали|Açık detaylar|Detail terang|Chi tiết sáng|รายละเอียดสว่าง|Maliwanag na detalye
Turbo sem falhas (mais lento)|Gap-free turbo (slower)|Turbo sin huecos (más lento)|Turbo sans trous (plus lent)|Lückenlos (langsamer)|Без пропусков (медленнее)|Boşluksuz (yavaş)|Tanpa celah (lambat)|Không hở (chậm hơn)|ไม่มีช่องว่าง (ช้ากว่า)|Walang puwang (mabagal)
Voltar apagando (Desfazer do jogo)|Rewind with game Undo|Retroceder con Deshacer|Reculer avec Annuler|Zurück mit Rückgängig|Откат кнопкой отмены|Geri Al ile sar|Mundur pakai Undo|Tua lại bằng Hoàn tác|ย้อนด้วยปุ่ม Undo|Bumalik gamit Undo
Marcar botão Desfazer|Mark Undo button|Marcar botón Deshacer|Marquer bouton Annuler|Rückgängig markieren|Отметить отмену|Geri Al düğmesi|Tandai tombol Undo|Chọn nút Hoàn tác|เลือกปุ่ม Undo|Markahan Undo
Direção da pintura|Paint direction|Dirección de pintura|Sens de peinture|Malrichtung|Направление мазков|Boyama yönü|Arah warna|Hướng tô|ทิศทางระบาย|Direksyon
Humana|Human|Humana|Humaine|Natürlich|Живое|Doğal|Alami|Tự nhiên|ธรรมชาติ|Natural
Diagonal|Diagonal|Diagonal|Diagonale|Diagonal|Диагональ|Çapraz|Diagonal|Chéo|แนวทแยง|Pahilis
Turbo: movimentos por quadro|Turbo: moves per frame|Turbo: movimientos por cuadro|Turbo : pas par image|Turbo: Züge pro Frame|Турбо: шагов за кадр|Turbo: kare başı hareket|Turbo: gerak per frame|Turbo: bước mỗi khung|เทอร์โบ: ก้าวต่อเฟรม|Turbo: galaw bawat frame
Turbo: folga entre traços|Turbo: stroke gap|Turbo: pausa entre trazos|Turbo : écart entre traits|Turbo: Strichpause|Турбо: пауза|Turbo: çizgi arası|Turbo: jeda garis|Turbo: nghỉ giữa nét|เทอร์โบ: เว้นเส้น|Turbo: pagitan
Turbo: sobrepor linhas (%)|Turbo: line overlap (%)|Turbo: superponer líneas (%)|Turbo : chevauchement (%)|Turbo: Überlappung (%)|Турбо: перекрытие (%)|Turbo: bindirme (%)|Turbo: tumpang garis (%)|Turbo: chồng nét (%)|เทอร์โบ: ซ้อนเส้น (%)|Turbo: patong (%)
Resolução da imagem (px)|Image resolution (px)|Resolución (px)|Résolution (px)|Auflösung (px)|Разрешение (px)|Çözünürlük (px)|Resolusi (px)|Độ phân giải (px)|ความละเอียด (px)|Resolution (px)
Suavização das curvas|Curve smoothing|Suavizado de curvas|Lissage des courbes|Kurvenglättung|Сглаживание|Eğri yumuşatma|Kehalusan kurva|Làm mượt|ความเนียนเส้น|Pakinis ng kurba
Tremor de mão humana|Hand shake|Temblor de mano|Tremblement|Handzittern|Дрожание руки|El titremesi|Getaran tangan|Rung tay|มือสั่น|Panginginig
Ritmo natural (freia nas pontas)|Natural rhythm|Ritmo natural|Rythme naturel|Natürlicher Rhythmus|Естественный ритм|Doğal ritim|Ritme alami|Nhịp tự nhiên|จังหวะธรรมชาติ|Natural na ritmo
Ignorar riscos pequenos|Skip tiny strokes|Ignorar trazos pequeños|Ignorer petits traits|Kleine Striche weglassen|Пропуск мелких штрихов|Küçük çizgileri atla|Abaikan garis kecil|Bỏ nét nhỏ|ข้ามเส้นเล็ก|Laktawan maliliit
Corte do preto|Black cutoff|Umbral de negro|Seuil du noir|Schwarzschwelle|Порог чёрного|Siyah eşiği|Batas hitam|Ngưỡng đen|ระดับสีดำ|Antas ng itim
Espaço do preenchimento (%)|Fill spacing (%)|Espaciado de relleno (%)|Espacement (%)|Füllabstand (%)|Шаг заливки (%)|Dolgu aralığı (%)|Jarak isian (%)|Khoảng tô (%)|ระยะเติมสี (%)|Pagitan ng punô (%)
Sombreado em hachura|Hatch shading|Sombreado|Ombrage|Schattierung|Штриховка|Tarama gölge|Arsiran|Đổ bóng|แรเงา|Pagsasalitan
Limpar ruído da foto|Denoise photo|Quitar ruido|Réduire le bruit|Rauschen entfernen|Убрать шум|Gürültü azalt|Kurangi noise|Khử nhiễu|ลดนอยส์|Alisin noise
Pausa entre traços (ms)|Pause between strokes (ms)|Pausa entre trazos (ms)|Pause entre traits (ms)|Strichpause (ms)|Пауза (мс)|Çizgi arası (ms)|Jeda garis (ms)|Nghỉ giữa nét (ms)|พักระหว่างเส้น (ms)|Pahinga (ms)
Passadas por traço|Passes per stroke|Pasadas por trazo|Passages par trait|Durchgänge|Проходы|Geçiş sayısı|Ulangan per garis|Số lượt mỗi nét|จำนวนรอบ|Ulit bawat linya
Buscar imagens|Search images|Buscar imágenes|Chercher des images|Bilder suchen|Поиск картинок|Görsel ara|Cari gambar|Tìm ảnh|ค้นหารูป|Maghanap ng larawan
Toque para usar  ·  ≈ traz parecidas  ·  busca segura|Tap to use · ≈ similar · safe search|Toca para usar · ≈ similares · búsqueda segura|Touchez · ≈ similaires · filtre sûr|Antippen · ≈ ähnliche · sicher|Нажмите · ≈ похожие · безопасно|Dokun · ≈ benzer · güvenli|Ketuk · ≈ mirip · aman|Chạm · ≈ tương tự · an toàn|แตะใช้ · ≈ คล้ายกัน · ปลอดภัย|Pindutin · ≈ katulad · ligtas
Busque um tema para começar ✨|Search a theme to start ✨|Busca un tema ✨|Cherchez un thème ✨|Suche ein Thema ✨|Найдите тему ✨|Bir tema ara ✨|Cari tema ✨|Tìm chủ đề ✨|ค้นหาหัวข้อ ✨|Maghanap ng tema ✨
Buscar|Search|Buscar|Chercher|Suchen|Найти|Ara|Cari|Tìm|ค้นหา|Hanap
≈ Parecidas|≈ Similar|≈ Similares|≈ Similaires|≈ Ähnliche|≈ Похожие|≈ Benzer|≈ Mirip|≈ Tương tự|≈ คล้ายกัน|≈ Katulad
Mais  ↓|More  ↓|Más  ↓|Plus  ↓|Mehr  ↓|Ещё  ↓|Daha  ↓|Lagi  ↓|Thêm  ↓|เพิ่ม  ↓|Iba pa  ↓
Fofo|Cute|Tierno|Mignon|Süß|Милое|Sevimli|Imut|Dễ thương|น่ารัก|Cute
Desenho fácil|Easy drawing|Dibujo fácil|Dessin facile|Einfach|Простое|Kolay çizim|Gambar mudah|Dễ vẽ|วาดง่าย|Madaling guhit
Preto e branco|Black & white|Blanco y negro|Noir et blanc|Schwarz-Weiß|Чёрно-белое|Siyah beyaz|Hitam putih|Đen trắng|ขาวดำ|Itim at puti
Realista|Realistic|Realista|Réaliste|Realistisch|Реализм|Gerçekçi|Realistis|Chân thực|สมจริง|Makatotohanan
Cores do jogo|Game colors|Colores del juego|Couleurs du jeu|Spielfarben|Цвета игры|Oyun renkleri|Warna game|Màu trong game|สีของเกม|Kulay ng laro
🎯 Vermelho e verde|🎯 Red and green|🎯 Rojo y verde|🎯 Rouge et vert|🎯 Rot und Grün|🎯 Красный и зелёный|🎯 Kırmızı ve yeşil|🎯 Merah dan hijau|🎯 Đỏ và xanh lá|🎯 แดงและเขียว|🎯 Pula at berde
Saturação|Saturation|Saturación|Saturation|Sättigung|Насыщенность|Doygunluk|Saturasi|Bão hòa|ความอิ่มสี|Saturation
Brilho|Brightness|Brillo|Luminosité|Helligkeit|Яркость|Parlaklık|Kecerahan|Độ sáng|ความสว่าง|Liwanag
Abrir|Open|Abrir|Ouvrir|Öffnen|Открыть|Aç|Buka|Mở|เปิด|Buksan
Confirmar ✓|Confirm ✓|Confirmar ✓|Valider ✓|Bestätigen ✓|ОК ✓|Onayla ✓|Konfirmasi ✓|Xác nhận ✓|ยืนยัน ✓|Kumpirma ✓
Abrir/confirmar|Open/confirm|Abrir/confirmar|Ouvrir/valider|Öffnen/OK|Открыть/ОК|Aç/onayla|Buka/OK|Mở/xác nhận|เปิด/ยืนยัน|Buksan/OK
LIGADO|ON|SÍ|OUI|AN|ВКЛ|AÇIK|NYALA|BẬT|เปิด|ON
desligado|OFF|NO|NON|AUS|ВЫКЛ|KAPALI|MATI|TẮT|ปิด|OFF
Testar R·G·B|Test R·G·B|Probar R·G·B|Tester R·V·B|Testen R·G·B|Тест R·G·B|Test R·G·B|Tes R·G·B|Thử R·G·B|ทดสอบ R·G·B|Subukan R·G·B
Salvar e usar|Save and use|Guardar y usar|Enregistrer|Speichern|Сохранить|Kaydet ve kullan|Simpan & pakai|Lưu và dùng|บันทึกและใช้|I-save at gamitin
Música e vídeo|Music & video|Música y video|Musique et vidéo|Musik & Video|Музыка и видео|Müzik ve video|Musik & video|Nhạc & video|เพลงและวิดีโอ|Musika at video
Toca enquanto desenha|Plays while drawing|Suena mientras dibujas|Joue pendant le dessin|Spielt beim Zeichnen|Играет во время рисования|Çizerken çalar|Main saat menggambar|Phát khi đang vẽ|เล่นขณะวาด|Tumutugtog habang gumuguhit
Procurar música ou artista|Search song or artist|Buscar canción o artista|Chercher titre ou artiste|Song oder Künstler|Песня или артист|Şarkı veya sanatçı|Cari lagu/artis|Tìm bài hát, ca sĩ|ค้นหาเพลง/ศิลปิน|Kanta o artist
Vídeos|Videos|Videos|Vidéos|Videos|Видео|Videolar|Video|Video|วิดีโอ|Mga video
Cole um link e toque em Carregar.|Paste a link and tap Load.|Pega un enlace y toca Cargar.|Collez un lien puis Charger.|Link einfügen und Laden.|Вставьте ссылку и Загрузить.|Bağlantı yapıştır, Yükle.|Tempel tautan lalu Muat.|Dán link rồi bấm Tải.|วางลิงก์แล้วกดโหลด|I-paste ang link, I-load.
Link do Pinterest, Google ou imagem|Pinterest, Google or image link|Enlace de Pinterest, Google o imagen|Lien Pinterest, Google ou image|Pinterest-, Google- oder Bildlink|Ссылка Pinterest, Google|Pinterest, Google veya görsel linki|Link Pinterest, Google, gambar|Link Pinterest, Google, ảnh|ลิงก์ Pinterest, Google, รูป|Link ng Pinterest o larawan
Baixando e processando...|Downloading...|Descargando...|Téléchargement...|Lädt...|Загрузка...|İndiriliyor...|Mengunduh...|Đang tải...|กำลังโหลด...|Dina-download...
Desenhando as linhas na memória...|Preparing strokes...|Preparando trazos...|Préparation des traits...|Striche vorbereiten...|Готовлю штрихи...|Çizgiler hazırlanıyor...|Menyiapkan garis...|Đang chuẩn bị nét...|กำลังเตรียมเส้น...|Inihahanda...
Desenho concluído.|Drawing finished.|Dibujo terminado.|Dessin terminé.|Zeichnung fertig.|Рисунок готов.|Çizim bitti.|Gambar selesai.|Vẽ xong.|วาดเสร็จแล้ว|Tapos na.
Falhou: |Failed: |Falló: |Échec : |Fehler: |Ошибка: |Hata: |Gagal: |Lỗi: |ล้มเหลว: |Nabigo: 
traços|strokes|trazos|traits|Striche|штрихов|çizgi|garis|nét|เส้น|linya
Armazenamento|Storage|Almacenamiento|Stockage|Speicher|Хранилище|Depolama|Penyimpanan|Bộ nhớ|พื้นที่เก็บ|Storage
💾 Armazenamento|💾 Storage|💾 Memoria|💾 Stockage|💾 Speicher|💾 Память|💾 Depo|💾 Memori|💾 Bộ nhớ|💾 พื้นที่|💾 Storage
Prévias e miniaturas salvas no celular|Previews and thumbnails on your phone|Vistas y miniaturas en tu móvil|Aperçus et miniatures du téléphone|Vorschauen und Miniaturen|Превью и миниатюры на телефоне|Telefondaki önizlemeler|Pratinjau di ponsel|Ảnh xem trước trên máy|รูปตัวอย่างในเครื่อง|Mga preview sa phone
arquivos|files|archivos|fichiers|Dateien|файлов|dosya|berkas|tệp|ไฟล์|file
Prévias|Previews|Vistas|Aperçus|Vorschauen|Превью|Önizleme|Pratinjau|Xem trước|ตัวอย่าง|Preview
Miniaturas|Thumbnails|Miniaturas|Miniatures|Miniaturen|Миниатюры|Küçük resim|Miniatur|Ảnh nhỏ|รูปย่อ|Thumbnail
Outros|Other|Otros|Autres|Andere|Другое|Diğer|Lainnya|Khác|อื่นๆ|Iba pa
Limpeza automática|Auto clean|Limpieza automática|Nettoyage auto|Automatisch löschen|Автоочистка|Otomatik temizlik|Bersihkan otomatis|Tự dọn dẹp|ล้างอัตโนมัติ|Auto linis
Apagar ao fechar|Delete on close|Borrar al cerrar|Effacer à la fermeture|Beim Schließen löschen|Удалять при выходе|Kapatınca sil|Hapus saat tutup|Xóa khi đóng|ลบเมื่อปิด|Burahin pagsara
Desligado|Off|No|Non|Aus|Выкл|Kapalı|Mati|Tắt|ปิด|Off
Apagar miniaturas|Delete thumbnails|Borrar miniaturas|Effacer miniatures|Miniaturen löschen|Удалить миниатюры|Küçükleri sil|Hapus miniatur|Xóa ảnh nhỏ|ลบรูปย่อ|Burahin thumbnail
Apagar prévias|Delete previews|Borrar vistas|Effacer aperçus|Vorschauen löschen|Удалить превью|Önizlemeleri sil|Hapus pratinjau|Xóa xem trước|ลบตัวอย่าง|Burahin preview
Apagar tudo|Delete all|Borrar todo|Tout effacer|Alles löschen|Удалить всё|Hepsini sil|Hapus semua|Xóa tất cả|ลบทั้งหมด|Burahin lahat
Toque de novo para confirmar|Tap again to confirm|Toca otra vez|Touchez à nouveau|Nochmal tippen|Нажмите ещё раз|Tekrar dokun|Ketuk lagi|Chạm lần nữa|แตะอีกครั้ง|Pindutin ulit
Nada guardado por aqui ✨|Nothing stored ✨|Nada guardado ✨|Rien de stocké ✨|Nichts gespeichert ✨|Пусто ✨|Boş ✨|Kosong ✨|Trống ✨|ว่างเปล่า ✨|Walang laman ✨
Em desenvolvimento|In development|En desarrollo|En développement|In Entwicklung|В разработке|Geliştiriliyor|Dalam pengembangan|Đang phát triển|กำลังพัฒนา|Ginagawa pa
Em breve, por aqui: música e vídeo.|Coming soon: music and video.|Pronto: música y video.|Bientôt : musique et vidéo.|Bald: Musik und Video.|Скоро: музыка и видео.|Yakında: müzik ve video.|Segera: musik dan video.|Sắp có: nhạc và video.|เร็วๆ นี้: เพลงและวิดีโอ|Malapit na: musika at video.
Escudo de toque (evita o risco)|Touch shield (no stray line)|Escudo táctil (sin rayas)|Bouclier tactile|Touch-Schutz|Защита от касаний|Dokunma kalkanı|Pelindung sentuh|Khiên chạm|กันแตะ|Panangga sa touch
Apagar risco com Desfazer|Undo stray lines|Borrar rayas con Deshacer|Annuler les traits parasites|Streifen rückgängig|Отменять лишние линии|Çizgiyi Geri Al ile sil|Hapus coretan dgn Undo|Xóa vệt bằng Hoàn tác|ลบเส้นด้วย Undo|Burahin guhit gamit Undo
Restaurar desenho padrão|Restore default drawing|Restaurar dibujo estándar|Rétablir le dessin par défaut|Standard wiederherstellen|Вернуть настройки|Varsayılana dön|Pulihkan bawaan|Khôi phục mặc định|คืนค่าเริ่มต้น|Ibalik ang default
Testando o arrasto, não encoste na tela|Testing touch, don’t touch the screen|Probando el toque, no toques|Test du toucher, ne touchez pas|Berührungstest, nicht antippen|Проверка касания, не трогайте|Dokunma testi, ekrana dokunma|Menguji sentuhan, jangan sentuh|Đang thử chạm, đừng chạm|กำลังทดสอบ อย่าแตะจอ|Sinusubok, huwag hawakan
Arrasto calibrado (método: |Touch calibrated (method: |Toque calibrado (método: |Toucher calibré (méthode : |Kalibriert (Methode: |Касание настроено (метод: |Kalibre edildi (yöntem: |Terkalibrasi (metode: |Đã hiệu chỉnh (cách: |ปรับเทียบแล้ว (วิธี: |Na-calibrate (paraan: 
Sem cores calibradas: usando sombra em preto e branco.|No colors set: using black and white.|Sin colores: usando blanco y negro.|Pas de couleurs : noir et blanc.|Keine Farben: Schwarz-Weiß.|Цвета не заданы: чёрно-белое.|Renk yok: siyah beyaz.|Warna belum diatur: hitam putih.|Chưa có màu: dùng đen trắng.|ยังไม่ตั้งสี ใช้ขาวดำ|Walang kulay: itim at puti.
Não separei o personagem do fundo; vou pintar tudo.|Couldn’t separate the character; painting all.|No separé el personaje; pinto todo.|Personnage non isolé : je peins tout.|Figur nicht trennbar; male alles.|Не удалось отделить героя.|Karakter ayrılamadı; hepsi boyanacak.|Karakter tak terpisah; warnai semua.|Không tách được nhân vật; tô hết.|แยกตัวละครไม่ได้ จะระบายทั้งหมด|Di maihiwalay; kukulayan lahat.
Músicas completas de artistas independentes.|Full songs by independent artists.|Canciones completas de artistas independientes.|Titres complets d’artistes indépendants.|Ganze Songs unabhängiger Künstler.|Полные треки независимых артистов.|Bağımsız sanatçılardan tam şarkılar.|Lagu penuh artis independen.|Bài đầy đủ của nghệ sĩ độc lập.|เพลงเต็มจากศิลปินอิสระ|Buong kanta ng indie artists.
Prévias de 30 s de músicas famosas.|30 s previews of popular songs.|Muestras de 30 s de éxitos.|Extraits de 30 s de tubes.|30-s-Vorschauen bekannter Hits.|30-секундные отрывки хитов.|Popüler şarkılardan 30 sn.|Cuplikan 30 dtk lagu populer.|Đoạn 30 giây bài nổi tiếng.|ตัวอย่างเพลงดัง 30 วินาที|30 s ng sikat na kanta.
Toque numa música.|Tap a song.|Toca una canción.|Touchez un titre.|Song antippen.|Выберите песню.|Bir şarkıya dokun.|Ketuk lagu.|Chạm vào bài hát.|แตะเพลง|Pumili ng kanta.
Baixando...|Downloading...|Descargando...|Téléchargement...|Lädt...|Загрузка...|İndiriliyor...|Mengunduh...|Đang tải...|กำลังโหลด...|Dina-download...
Procurando...|Searching...|Buscando...|Recherche...|Suche...|Поиск...|Aranıyor...|Mencari...|Đang tìm...|กำลังค้นหา...|Naghahanap...
Nada encontrado ou a busca falhou.|Nothing found or search failed.|Nada o la búsqueda falló.|Rien trouvé ou échec.|Nichts gefunden.|Ничего не найдено.|Sonuç yok veya hata.|Tidak ditemukan.|Không tìm thấy.|ไม่พบผลลัพธ์|Walang nahanap.
Nada encontrado ou a busca falhou. Tente outras palavras.|Nothing found. Try other words.|Nada. Prueba otras palabras.|Rien. Essayez d’autres mots.|Nichts. Andere Wörter versuchen.|Ничего. Попробуйте другие слова.|Sonuç yok. Başka kelime dene.|Tidak ada. Coba kata lain.|Không thấy. Thử từ khác.|ไม่พบ ลองคำอื่น|Wala. Ibang salita.
Toque para usar. ≈ procura parecidas.|Tap to use. ≈ finds similar.|Toca para usar. ≈ similares.|Touchez. ≈ similaires.|Antippen. ≈ ähnliche.|Нажмите. ≈ похожие.|Dokun. ≈ benzerleri.|Ketuk. ≈ yang mirip.|Chạm để dùng. ≈ tương tự.|แตะเพื่อใช้ ≈ คล้ายกัน|Pindutin. ≈ katulad.
⚡ Turbo ligado. Use Calibrar toque para conferir o pincel.|⚡ Turbo on. Use Calibrate touch to check the brush.|⚡ Turbo activado. Usa Calibrar toque.|⚡ Turbo activé. Utilisez Calibrer.|⚡ Turbo an. Mit Kalibrieren prüfen.|⚡ Турбо включён. Проверьте калибровкой.|⚡ Turbo açık. Kalibre ile kontrol et.|⚡ Turbo aktif. Cek dengan Kalibrasi.|⚡ Đã bật Turbo. Bấm Hiệu chỉnh để kiểm tra.|⚡ เปิดเทอร์โบ กดปรับเทียบเพื่อเช็ก|⚡ Turbo on. I-calibrate para suriin.
Turbo desligado.|Turbo off.|Turbo desactivado.|Turbo désactivé.|Turbo aus.|Турбо выключен.|Turbo kapalı.|Turbo mati.|Đã tắt Turbo.|ปิดเทอร์โบ|Turbo off.
Toque no VERMELHO puro do seletor|Tap pure RED on the picker|Toca el ROJO puro|Touchez le ROUGE pur|Reines ROT antippen|Нажмите чистый КРАСНЫЙ|Saf KIRMIZIya dokun|Ketuk MERAH murni|Chạm màu ĐỎ thuần|แตะสีแดงล้วน|Pindutin ang PULA
Agora toque no VERDE puro|Now tap pure GREEN|Ahora toca el VERDE puro|Touchez le VERT pur|Jetzt reines GRÜN|Теперь чистый ЗЕЛЁНЫЙ|Şimdi saf YEŞİL|Sekarang HIJAU murni|Giờ chạm XANH LÁ|แตะสีเขียวล้วน|Ngayon ang BERDE
Toque num botão de cor do jogo|Tap a color button in the game|Toca un botón de color|Touchez un bouton de couleur|Farbknopf im Spiel antippen|Нажмите кнопку цвета|Oyunda bir renk düğmesine dokun|Ketuk tombol warna|Chạm một nút màu|แตะปุ่มสีในเกม|Pindutin ang color button
Toque no botão DESFAZER do jogo|Tap the game’s UNDO button|Toca el botón DESHACER|Touchez le bouton ANNULER|RÜCKGÄNGIG antippen|Нажмите кнопку ОТМЕНА|GERİ AL düğmesine dokun|Ketuk tombol UNDO|Chạm nút HOÀN TÁC|แตะปุ่ม UNDO|Pindutin ang UNDO
SATURAÇÃO|SATURATION|SATURACIÓN|SATURATION|SÄTTIGUNG|НАСЫЩЕННОСТЬ|DOYGUNLUK|SATURASI|BÃO HÒA|ความอิ่มสี|SATURATION
]==]):gmatch("[^\n]+") do
		local parts = {}
		for piece in (line .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = piece end
		DICT[parts[1]] = parts
	end
	local column = {}
	for i, code in ipairs(order_) do column[code] = i + 1 end
	local function T(text)
		local i = column[S.lang]
		if not i or type(text) ~= "string" or text == "" then return text end
		local hit = DICT[text]
		if hit and hit[i] then return hit[i] end
		local head_, rest = text:match("^(.-: )(.*)$")
		if head_ then
			local key = head_:sub(1, -3)
			if DICT[key] then return DICT[key][i] .. ": " .. T(rest) end
			if DICT[head_] then return DICT[head_][i] .. T(rest) end
		end
		if DICT["traços"] and text:find(" traços", 1, true) then return (text:gsub(" traços", " " .. DICT["traços"][i])) end
		return text
	end
	local original, written = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	local function apply(o, key)
		local new = T(original[o])
		written[o] = new
		if o[key] ~= new then o[key] = new end
	end
	local function watch(o)
		local key = (o:IsA("TextLabel") or o:IsA("TextButton")) and "Text" or (o:IsA("TextBox") and "PlaceholderText")
		if not key or original[o] then return end
		original[o] = o[key]; apply(o, key)
		on(o:GetPropertyChangedSignal(key), function()
			if o[key] ~= written[o] then original[o] = o[key]; apply(o, key) end
		end)
	end
	local active = false
	local function activate()
		if active then return end
		active = true
		for _, o in ipairs(gui:GetDescendants()) do watch(o) end
		on(gui.DescendantAdded, watch)
	end
	if S.lang ~= "pt" then activate() end
	function translateAll()
		if S.lang ~= "pt" then activate() end
		for o in pairs(original) do apply(o, o:IsA("TextBox") and "PlaceholderText" or "Text") end
	end
end

---------------------------------------------------------------- ajuda animada
do
	-- por idioma: 8 pares "título|explicação" + botões Tentar|Voltar|Próximo
	local HELP = {
		pt = [==[Começar|Cole o link de uma imagem (Pinterest, Google ou direto) e toque em Carregar. A prévia aparece na moldura; o 👁 mostra o original.|Moldura|Arraste a moldura para cima da área de desenho. A bolinha amarela muda o tamanho. Em Tela, ajuste a espessura igual ao pincel do jogo.|Desenhar|Escolha Contorno, Arte, Sólido ou Colorido e toque em Desenhar. Na primeira vez o script testa o toque sozinho: não encoste na tela.|Cores|Em Cores, marque a roda do jogo, escolha o formato e encaixe os marcadores. Use vermelho e verde para alinhar. Botões abrir/confirmar nunca em cima da roda.|Turbo|⚡ pinta na grade do pincel, muito mais rápido. Sobraram falhas? Aumente a sobreposição ou ligue Turbo sem falhas em Ajustes.|Buscar|Procure sem sair do jogo. Os filtros (Fofo, Line art, Anime...) entram em toda busca. ≈ traz imagens parecidas.|Armazenamento|Em Ajustes, 💾 mostra quanto as prévias e miniaturas ocupam. Apague uma a uma, por tipo ou tudo, ou ligue a limpeza automática por minutos.|Progresso|Na barra do desenho, volte ou avance 1 s e 5 s, ou arraste. Voltar redesenha; com o Desfazer marcado, apaga antes.|Tentar agora|Voltar|Próximo]==],
		en = [==[Start|Paste an image link (Pinterest, Google or direct) and tap Load. The preview shows in the frame; 👁 shows the original.|Frame|Drag the frame over the drawing area. The yellow dot resizes it. In Canvas, set the brush size to match the game brush.|Draw|Pick Outline, Art, Solid or Color, then tap Draw. The first time the script tests touch by itself: don't touch the screen.|Colors|In Colors, mark the game wheel, pick its shape and fit the markers. Use red and green to align. Never put open/confirm buttons over the wheel.|Turbo|⚡ paints on the brush grid, much faster. Gaps left? Raise the overlap or turn on Gap-free turbo in Settings.|Search|Search without leaving the game. Style filters (Cute, Line art, Anime...) apply to every search. ≈ finds similar images.|Storage|In Settings, 💾 shows how much previews and thumbnails use. Delete one by one, by type or all, or turn on auto clean every few minutes.|Progress|On the drawing bar, jump 1 s or 5 s back or forward, or drag. Going back redraws; with Undo marked it erases first.|Try it|Back|Next]==],
		es = [==[Empezar|Pega el enlace de una imagen (Pinterest, Google o directo) y toca Cargar. La vista previa sale en el marco; 👁 muestra el original.|Marco|Arrastra el marco sobre el área de dibujo. El punto amarillo cambia el tamaño. En Lienzo, iguala el grosor al pincel del juego.|Dibujar|Elige Contorno, Arte, Sólido o A color y toca Dibujar. La primera vez prueba el toque solo: no toques la pantalla.|Colores|En Colores, marca la rueda del juego, elige la forma y ajusta los marcadores. Alinea con rojo y verde. Los botones abrir/confirmar nunca sobre la rueda.|Turbo|⚡ pinta en la cuadrícula del pincel, mucho más rápido. ¿Huecos? Sube la superposición o activa Turbo sin huecos.|Buscar|Busca sin salir del juego. Los filtros (Tierno, Line art, Anime...) se aplican a todo. ≈ trae similares.|Memoria|En Ajustes, 💾 muestra cuánto ocupan las vistas y miniaturas. Borra una a una, por tipo o todo, o activa la limpieza cada pocos minutos.|Progreso|En la barra, retrocede o avanza 1 s o 5 s, o arrastra. Retroceder redibuja; con Deshacer marcado, borra antes.|Probar|Atrás|Siguiente]==],
		fr = [==[Démarrer|Collez le lien d’une image (Pinterest, Google ou direct) puis Charger. L’aperçu s’affiche dans le cadre ; 👁 montre l’original.|Cadre|Glissez le cadre sur la zone de dessin. Le point jaune change la taille. Dans Toile, réglez la taille comme le pinceau du jeu.|Dessiner|Choisissez Contour, Art, Plein ou Couleur puis Dessiner. La première fois, le toucher est testé seul : ne touchez pas l’écran.|Couleurs|Dans Couleurs, marquez la roue du jeu, choisissez sa forme et placez les repères. Alignez avec rouge et vert. Jamais de bouton sur la roue.|Turbo|⚡ peint sur la grille du pinceau, bien plus vite. Des trous ? Augmentez le chevauchement ou activez Turbo sans trous.|Chercher|Cherchez sans quitter le jeu. Les filtres (Mignon, Line art, Anime...) s’appliquent à tout. ≈ trouve des images similaires.|Stockage|Dans Réglages, 💾 montre la place des aperçus et miniatures. Effacez un par un, par type ou tout, ou activez le nettoyage toutes les x minutes.|Progression|Sur la barre, reculez ou avancez de 1 s ou 5 s, ou glissez. Reculer redessine ; avec Annuler marqué, efface d’abord.|Essayer|Retour|Suivant]==],
		de = [==[Start|Bildlink einfügen (Pinterest, Google oder direkt) und Laden. Die Vorschau erscheint im Rahmen; 👁 zeigt das Original.|Rahmen|Ziehe den Rahmen auf die Zeichenfläche. Der gelbe Punkt ändert die Größe. Unter Leinwand die Pinselgröße wie im Spiel einstellen.|Zeichnen|Umriss, Kunst, Fläche oder Farbig wählen, dann Zeichnen. Beim ersten Mal wird die Berührung getestet: nicht antippen.|Farben|Unter Farben das Farbrad markieren, Form wählen, Marker anpassen. Mit Rot und Grün ausrichten. Öffnen/OK nie auf dem Rad.|Turbo|⚡ malt im Pinselraster, viel schneller. Lücken? Überlappung erhöhen oder Lückenlos einschalten.|Suche|Suche ohne das Spiel zu verlassen. Stilfilter (Süß, Line art, Anime...) gelten immer. ≈ findet ähnliche Bilder.|Speicher|Unter Optionen zeigt 💾, wie viel Vorschauen und Miniaturen belegen. Einzeln, nach Typ oder alles löschen, oder automatisch alle x Minuten.|Fortschritt|Auf der Leiste 1 s oder 5 s zurück oder vor, oder ziehen. Zurück zeichnet neu; mit Rückgängig wird erst gelöscht.|Ausprobieren|Zurück|Weiter]==],
		ru = [==[Начало|Вставьте ссылку на картинку (Pinterest, Google или прямую) и нажмите Загрузить. Превью появится в рамке; 👁 покажет оригинал.|Рамка|Перетащите рамку на область рисования. Жёлтая точка меняет размер. В разделе Холст выставьте толщину как у кисти игры.|Рисование|Выберите Контур, Арт, Заливку или Цветной и нажмите Рисовать. В первый раз проверяется касание: не трогайте экран.|Цвета|В Цветах отметьте палитру игры, выберите форму и совместите маркеры. Выровняйте по красному и зелёному. Кнопки не должны быть на круге.|Турбо|⚡ красит по сетке кисти, намного быстрее. Пропуски? Увеличьте перекрытие или включите режим без пропусков.|Поиск|Ищите, не выходя из игры. Фильтры стиля (Милое, Line art, Anime...) действуют всегда. ≈ ищет похожие.|Память|В Настройках 💾 показывает, сколько занимают превью и миниатюры. Удаляйте по одной, по типу или всё, либо включите автоочистку по минутам.|Прогресс|На полосе перематывайте на 1 или 5 с назад и вперёд или тяните. Назад перерисовывает; с кнопкой отмены сначала стирает.|Попробовать|Назад|Дальше]==],
		tr = [==[Başlangıç|Bir görsel linki yapıştır (Pinterest, Google veya direkt) ve Yükle’ye dokun. Önizleme çerçevede; 👁 orijinali gösterir.|Çerçeve|Çerçeveyi çizim alanına sürükle. Sarı nokta boyutu değiştirir. Tuval’de fırça boyutunu oyundakiyle eşitle.|Çizim|Kontur, Sanat, Dolu veya Renkli seç, Çiz’e dokun. İlk seferde dokunma testi yapılır: ekrana dokunma.|Renkler|Renkler’de oyun çarkını işaretle, şeklini seç, işaretleri yerleştir. Kırmızı ve yeşille hizala. Düğmeler çarkın üstünde olmasın.|Turbo|⚡ fırça ızgarasında boyar, çok daha hızlı. Boşluk mu kaldı? Bindirmeyi artır veya Boşluksuz’u aç.|Arama|Oyundan çıkmadan ara. Stil filtreleri (Sevimli, Line art, Anime...) her aramaya eklenir. ≈ benzerlerini bulur.|Depolama|Ayarlar’da 💾 önizleme ve küçük resimlerin yerini gösterir. Tek tek, türe göre ya da hepsini sil, veya dakikalık otomatik temizliği aç.|İlerleme|Çubukta 1 veya 5 sn geri-ileri git ya da sürükle. Geri gitmek yeniden çizer; Geri Al işaretliyse önce siler.|Dene|Geri|İleri]==],
		id = [==[Mulai|Tempel tautan gambar (Pinterest, Google, atau langsung) lalu Muat. Pratinjau muncul di bingkai; 👁 menampilkan aslinya.|Bingkai|Seret bingkai ke area gambar. Titik kuning mengubah ukuran. Di Kanvas, samakan ukuran dengan kuas game.|Menggambar|Pilih Garis, Seni, Padat, atau Berwarna lalu Gambar. Pertama kali sentuhan diuji otomatis: jangan sentuh layar.|Warna|Di Warna, tandai roda warna game, pilih bentuk, pasang penanda. Sejajarkan dengan merah dan hijau. Tombol jangan di atas roda.|Turbo|⚡ mewarnai pada kisi kuas, jauh lebih cepat. Ada celah? Naikkan tumpang garis atau aktifkan Tanpa celah.|Cari|Cari tanpa keluar game. Filter gaya (Imut, Line art, Anime...) dipakai di tiap pencarian. ≈ mencari yang mirip.|Memori|Di Setelan, 💾 menunjukkan ukuran pratinjau dan miniatur. Hapus satu per satu, per jenis, semua, atau nyalakan pembersihan tiap beberapa menit.|Progres|Di bar gambar, mundur/maju 1 atau 5 dtk, atau seret. Mundur menggambar ulang; bila Undo ditandai, dihapus dulu.|Coba|Kembali|Lanjut]==],
		vi = [==[Bắt đầu|Dán link ảnh (Pinterest, Google hoặc trực tiếp) rồi bấm Tải. Bản xem trước hiện trong khung; 👁 xem ảnh gốc.|Khung|Kéo khung vào vùng vẽ. Chấm vàng đổi kích thước. Ở Khung vẽ, chỉnh cỡ cọ giống cọ trong game.|Vẽ|Chọn Viền, Nghệ thuật, Đặc hoặc Có màu rồi bấm Vẽ. Lần đầu script tự thử chạm: đừng chạm màn hình.|Màu|Ở mục Màu, đánh dấu vòng màu, chọn kiểu, đặt các mốc. Căn bằng đỏ và xanh lá. Đừng đặt nút lên vòng màu.|Turbo|⚡ tô theo lưới cọ, nhanh hơn nhiều. Còn hở? Tăng chồng nét hoặc bật chế độ Không hở.|Tìm ảnh|Tìm ảnh ngay trong game. Bộ lọc kiểu (Dễ thương, Line art, Anime...) áp dụng cho mọi lần tìm. ≈ tìm ảnh tương tự.|Bộ nhớ|Trong Cài đặt, 💾 cho biết ảnh xem trước và ảnh nhỏ chiếm bao nhiêu. Xóa từng cái, theo loại, tất cả, hoặc tự dọn sau vài phút.|Tiến trình|Trên thanh vẽ, lùi hoặc tới 1 giây, 5 giây, hoặc kéo. Lùi sẽ vẽ lại; nếu đã chọn Hoàn tác thì xóa trước.|Thử ngay|Lùi|Tiếp]==],
		th = [==[เริ่มต้น|วางลิงก์รูป (Pinterest, Google หรือลิงก์ตรง) แล้วกดโหลด ตัวอย่างจะอยู่ในกรอบ ปุ่ม 👁 ดูรูปต้นฉบับ|กรอบ|ลากกรอบไปบนพื้นที่วาด จุดสีเหลืองปรับขนาด ในหน้าผืนผ้าใบ ตั้งขนาดแปรงให้ตรงกับเกม|การวาด|เลือกเส้นขอบ อาร์ต ทึบ หรือสีเต็ม แล้วกดวาด ครั้งแรกสคริปต์จะทดสอบการแตะเอง อย่าแตะจอ|สี|ในหน้าสี เลือกวงล้อสีของเกม เลือกรูปแบบ วางตัวชี้ ปรับด้วยสีแดงและเขียว อย่าให้ปุ่มทับวงล้อ|เทอร์โบ|⚡ ระบายตามตารางแปรง เร็วกว่ามาก ถ้ามีช่องว่างให้เพิ่มการซ้อนเส้นหรือเปิดโหมดไม่มีช่องว่าง|ค้นหา|ค้นหารูปได้ในเกม ตัวกรองสไตล์ (น่ารัก Line art Anime...) ใช้กับทุกการค้นหา ≈ หารูปคล้ายกัน|พื้นที่|ในตั้งค่า 💾 แสดงขนาดรูปตัวอย่างและรูปย่อ ลบทีละไฟล์ ตามประเภท หรือทั้งหมด หรือเปิดล้างอัตโนมัติทุกกี่นาที|ความคืบหน้า|บนแถบวาด ย้อนหรือข้าม 1 หรือ 5 วินาที หรือลาก การย้อนจะวาดซ้ำ ถ้าเลือกปุ่ม Undo จะลบก่อน|ลองเลย|กลับ|ถัดไป]==],
		fil = [==[Simula|I-paste ang link ng larawan (Pinterest, Google o direkta) at I-load. Nasa frame ang preview; 👁 ang orihinal.|Frame|I-drag ang frame sa lugar ng pagguhit. Ang dilaw na tuldok ang nagre-resize. Sa Canvas, itugma ang laki sa brush ng laro.|Pagguhit|Pumili ng Balangkas, Sining, Solido o May kulay, saka Iguhit. Sa unang beses, sinusubukan ang touch: huwag galawin ang screen.|Kulay|Sa Kulay, markahan ang color wheel, piliin ang hugis at ilagay ang mga marker. Itama gamit ang pula at berde. Huwag ilagay ang button sa wheel.|Turbo|⚡ nagkukulay sa grid ng brush, mas mabilis. May puwang? Taasan ang patong o buksan ang Walang puwang.|Maghanap|Maghanap nang hindi umaalis sa laro. Ang mga filter (Cute, Line art, Anime...) ay sama sa bawat hanap. ≈ para sa katulad.|Storage|Sa Settings, ipinapakita ng 💾 ang laki ng preview at thumbnail. Burahin isa-isa, ayon sa uri o lahat, o i-auto linis kada ilang minuto.|Progreso|Sa bar, umatras o sumulong ng 1 s o 5 s, o i-drag. Ang pag-atras ay muling gumuguhit; kung may Undo, binubura muna.|Subukan|Balik|Susunod]==],
	}
	local ICONS = { "🔗", "🖼", "✏", "🎨", "⚡", "🔎", "💾", "⏩" }
	local win, open, hide
	win, open, hide = window("Como usar tudo", "?  ·  🌐", 430, 330, UDim2.fromScale(0.5, 0.5), function() hide(); panel.Visible = true; canvas.Visible = true end)
	local page, run, tabs_, langs = 1, 0, {}, {}
	local langRow = make("ScrollingFrame", { Position = UDim2.fromOffset(12, 52), Size = UDim2.fromOffset(406, 28), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 0, CanvasSize = UDim2.fromOffset(#LANGS * 80, 0), ScrollingDirection = Enum.ScrollingDirection.X }, win)
	local stage = make("Frame", { Position = UDim2.fromOffset(12, 122), Size = UDim2.fromOffset(406, 88), BackgroundColor3 = C.card, BorderSizePixel = 0, ClipsDescendants = true }, win)
	round(stage, 12)
	local heading = label(win, "", UDim2.fromOffset(16, 214), UDim2.fromOffset(398, 20), C.yellow, 15)
	heading.Font = Enum.Font.FredokaOne
	local body = label(win, "", UDim2.fromOffset(16, 236), UDim2.fromOffset(398, 52), C.text, 11)
	body.TextYAlignment = Enum.TextYAlignment.Top
	local function block_(x, y, w, h, color, r)
		local f = make("Frame", { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundColor3 = color, BorderSizePixel = 0 }, stage)
		round(f, r or 4)
		return f
	end
	local function loop(mine, fn) -- repete a animação enquanto a página estiver aberta
		task.spawn(function()
			while mine == run and win.Visible do fn(); task.wait(1.6) end
		end)
	end
	local DEMOS = {
		function(m) -- link sendo colado
			local field = block_(40, 30, 326, 28, C.bg, 14)
			local text = block_(14, 11, 0, 6, C.cyan, 3); text.Parent = field
			loop(m, function() text.Size = UDim2.fromOffset(0, 6); tween(text, 1.1, { Size = UDim2.fromOffset(290, 6) }, Enum.EasingStyle.Sine) end)
		end,
		function(m) -- moldura redimensionando
			local f = block_(150, 14, 60, 40, C.paper)
			local h = block_(204, 48, 14, 14, C.yellow, 7)
			loop(m, function()
				tween(f, 0.7, { Size = UDim2.fromOffset(120, 62) }); tween(h, 0.7, { Position = UDim2.fromOffset(264, 70) })
				task.delay(0.8, function() tween(f, 0.6, { Size = UDim2.fromOffset(60, 40) }); tween(h, 0.6, { Position = UDim2.fromOffset(204, 48) }) end)
			end)
		end,
		function(m) -- lápis riscando
			local dots = {}
			for k = 1, 30 do dots[k] = block_(50 + k * 10, 44 + math.sin(k / 3) * 22, 7, 7, C.text, 4) end
			loop(m, function()
				for k = 1, 30 do dots[k].BackgroundTransparency = 1 end
				for k = 1, 30 do if m ~= run then return end; tween(dots[k], 0.15, { BackgroundTransparency = 0 }); task.wait(0.025) end
			end)
		end,
		function(m) -- marcador indo até as cores
			local colors = { C.pink, C.yellow, C.cyan, Color3.fromRGB(90, 220, 110) }
			for k, c in ipairs(colors) do block_(70 + (k - 1) * 70, 24, 40, 40, c, 20) end
			local ring = block_(66, 20, 48, 48, C.text, 24); ring.BackgroundTransparency = 0.6
			local k = 0
			loop(m, function() k = k % 4 + 1; tween(ring, 0.5, { Position = UDim2.fromOffset(66 + (k - 1) * 70, 20) }, Enum.EasingStyle.Back) end)
		end,
		function(m) -- zigue-zague turbo
			local lines = {}
			for k = 1, 6 do lines[k] = block_(70, 6 + k * 11, 0, 9, C.cyan, 4) end
			loop(m, function()
				for k = 1, 6 do lines[k].Size = UDim2.fromOffset(0, 9) end
				for k = 1, 6 do if m ~= run then return end; tween(lines[k], 0.16, { Size = UDim2.fromOffset(266, 9) }, Enum.EasingStyle.Linear); task.wait(0.11) end
			end)
		end,
		function(m) -- miniaturas aparecendo
			local tiles = {}
			for k = 1, 6 do tiles[k] = block_(20 + (k - 1) * 63, 18, 52, 52, ({ C.pink, C.yellow, C.cyan })[k % 3 + 1], 8) end
			loop(m, function()
				for k = 1, 6 do tiles[k].Size = UDim2.fromOffset(0, 0) end
				for k = 1, 6 do if m ~= run then return end; tween(tiles[k], 0.3, { Size = UDim2.fromOffset(52, 52) }, Enum.EasingStyle.Back); task.wait(0.08) end
			end)
		end,
		function(m) -- barras do armazenamento enchendo e sendo limpas
			local bars = {}
			for k, c in ipairs({ C.pink, C.cyan, C.yellow }) do block_(40, 6 + k * 20, 326, 12, C.bg); bars[k] = block_(40, 6 + k * 20, 0, 12, c) end
			loop(m, function()
				for k = 1, 3 do tween(bars[k], 0.6, { Size = UDim2.fromOffset(320 - k * 70, 12) }) end
				task.delay(1, function() for k = 1, 3 do tween(bars[k], 0.35, { Size = UDim2.fromOffset(0, 12) }) end end)
			end)
		end,
		function(m) -- barra indo e voltando
			block_(30, 40, 346, 8, C.bg)
			local f = block_(30, 40, 0, 8, C.cyan)
			loop(m, function()
				tween(f, 0.8, { Size = UDim2.fromOffset(280, 8) })
				task.delay(0.9, function() tween(f, 0.4, { Size = UDim2.fromOffset(140, 8) }, Enum.EasingStyle.Back) end)
			end)
		end,
	}
	local try, prev, nxt
	local function show(n)
		page = (n - 1) % 8 + 1
		run = run + 1
		for _, c in ipairs(stage:GetChildren()) do if c:IsA("Frame") then c:Destroy() end end
		local parts = {}
		for piece in (HELP[S.lang] or HELP.en):gmatch("[^|]+") do parts[#parts + 1] = piece end
		heading.Text, body.Text = ICONS[page] .. "  " .. parts[page * 2 - 1], parts[page * 2]
		try.Text, prev.Text, nxt.Text = parts[17], "◀ " .. parts[18], parts[19] .. " ▶"
		for i, b in ipairs(tabs_) do tween(b, 0.2, { BackgroundColor3 = i == page and C.pink or C.card }) end
		heading.TextTransparency, body.TextTransparency = 1, 1
		tween(heading, 0.3, { TextTransparency = 0 }); tween(body, 0.45, { TextTransparency = 0 })
		DEMOS[page](run)
	end
	for i = 1, 8 do
		tabs_[i] = button(win, ICONS[i], UDim2.fromOffset(12 + (i - 1) * 51, 86), UDim2.fromOffset(47, 30), C.card, function() show(i) end)
		tabs_[i].TextSize = 15
	end
	for i, l in ipairs(LANGS) do
		langs[l[1]] = button(langRow, l[2], UDim2.fromOffset((i - 1) * 80, 1), UDim2.fromOffset(76, 26), S.lang == l[1] and C.pink or C.card, function()
			S.lang = l[1]; save(); translateAll()
			for code, b in pairs(langs) do tween(b, 0.2, { BackgroundColor3 = code == S.lang and C.pink or C.card }) end
			show(page)
		end)
	end
	local stageTap = make("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5 }, stage)
	stageTap.Name = "repetir"
	on(stageTap.Activated, function() show(page) end)
	prev = button(win, "", UDim2.fromOffset(12, 292), UDim2.fromOffset(110, 28), C.card, function() show(page - 1) end)
	try = button(win, "", UDim2.fromOffset(130, 292), UDim2.fromOffset(170, 28), C.yellow, function()
		hide(); panel.Visible = true; canvas.Visible = true
		if page == 6 then F.gallery() elseif page == 7 then F.storage()
		elseif page == 4 then showTab(3) elseif page == 5 then showTab(4) elseif page == 2 then showTab(2) else showTab(1) end
	end)
	nxt = button(win, "", UDim2.fromOffset(308, 292), UDim2.fromOffset(110, 28), C.cyan, function() show(page + 1) end)
	function F.help()
		panel.Visible = false; canvas.Visible = false
		open(); show(page)
	end
end
button(header, "?", UDim2.new(1, -106, 0, 7), UDim2.fromOffset(28, 26), C.yellow, function() F.help() end)
button(header, "♪", UDim2.new(1, -140, 0, 7), UDim2.fromOffset(28, 26), C.card, function() S.media() end)

---------------------------------------------------------------- vida útil
on(RunService.RenderStepped, function(dt)
	if dt and dt > 0 then S.fps = S.fps * 0.95 + min(120, 1 / dt) * 0.05 end
	local r = (os.clock() * 70) % 360
	for _, g in ipairs(gradients) do g.Rotation = r end
	view = workspace.CurrentCamera.ViewportSize
end)
on(UIS.WindowFocusReleased, function() S.focus = false; release() end)
on(UIS.InputBegan, function(i)
	if not (S.drawing and pressed and S.cfg.fixTouch and S.undoAt) then return end
	if i.UserInputType ~= Enum.UserInputType.Touch and i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	-- só conta se for bem longe do dedo virtual
	if (i.Position.X - lastX) ^ 2 + (i.Position.Y - lastY) ^ 2 > 90 * 90 then S.redo = true end
end)
on(UIS.WindowFocused, function() S.focus = true end)

env.AtelieUnload = function()
	S.stop = true
	shield(false)
	if S.cleanOnClose then pcall(Store.clear, nil, nil, true) end
	release()
	for _, c in ipairs(conns) do c:Disconnect() end
	gui:Destroy()
	env.AtelieUnload = nil
end
button(header, "×", UDim2.new(1, -38, 0, 7), UDim2.fromOffset(28, 26), C.pink, function()
	if S.drawing then S.stop = true else env.AtelieUnload() end
end)

---------------------------------------------------------------- tela de carregamento
local function splash(done)
	local veil = make("CanvasGroup", { Position = UDim2.fromOffset(0, -80), Size = UDim2.new(1, 0, 1, 160), BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.06, BorderSizePixel = 0, ZIndex = 200 }, gui)
	local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(320, 150), BackgroundTransparency = 1 }, veil)
	local glow = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 34), Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = C.pink, BackgroundTransparency = 0.75, BorderSizePixel = 0 }, box)
	round(glow, 200)
	tween(glow, 1.4, { Size = UDim2.fromOffset(190, 190), BackgroundTransparency = 1 })
	local i = 0
	for letter in ("Ateliê AutoDraw"):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		local x = 16 + i * 19.5
		local l = make("TextLabel", { Text = letter, Position = UDim2.fromOffset(x, 46), Size = UDim2.fromOffset(22, 34), BackgroundTransparency = 1,
			TextColor3 = C.text, TextTransparency = 1, Font = Enum.Font.FredokaOne, TextSize = 30, Rotation = -18 }, box)
		task.delay(i * 0.035, function() tween(l, 0.45, { Position = UDim2.fromOffset(x, 16), TextTransparency = 0, Rotation = 0 }, Enum.EasingStyle.Back) end)
		i = i + 1
	end
	local pencil = make("TextLabel", { Text = "✏️", AnchorPoint = Vector2.new(0.2, 0.8), Position = UDim2.fromOffset(20, 84), Size = UDim2.fromOffset(28, 28),
		BackgroundTransparency = 1, TextSize = 22, Font = Enum.Font.Gotham, TextColor3 = C.text, ZIndex = 3 }, box)
	local bar = make("Frame", { Position = UDim2.fromOffset(60, 122), Size = UDim2.fromOffset(200, 5), BackgroundColor3 = C.card, BorderSizePixel = 0 }, box)
	round(bar, 3)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, bar)
	round(fill, 3); gradientOf(fill, { C.pink, C.yellow, C.cyan })
	tween(fill, 1.35, { Size = UDim2.fromScale(1, 1) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	task.spawn(function()
		local colors = { C.pink, C.yellow, C.cyan }
		for k = 0, 47 do -- a "pincelada" colorida desenhada pelo lápis
			local t = k / 47
			local x, y = 22 + t * 276, 92 + math.sin(t * math.pi * 2.4) * 10
			local seg = (t * 2) % 1
			local a, b = colors[floor(t * 2) % 3 + 1], colors[(floor(t * 2) + 1) % 3 + 1]
			local dot = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(0, 0),
				BorderSizePixel = 0, BackgroundColor3 = a:Lerp(b, seg) }, box)
			round(dot, 6)
			local size = 3 + 6 * math.sin(t * math.pi)
			tween(dot, 0.25, { Size = UDim2.fromOffset(size, size) }, Enum.EasingStyle.Back)
			pencil.Position = UDim2.fromOffset(x, y)
			if k % 2 == 1 then task.wait() end
		end
	end)
	task.delay(1.55, function()
		tween(veil, 0.35, { GroupTransparency = 1 })
		tween(box, 0.35, { Position = UDim2.new(0.5, 0, 0.46, 0) })
		task.delay(0.36, function() veil:Destroy() end)
		done()
	end)
end

showTab(1)
panel.Visible = false; canvas.Visible = false
splash(function() setOpen(true) end)
task.delay(2.4, detect)
print("[Ateliê] pronto")
--ATELIE_FIM
