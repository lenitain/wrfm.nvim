local M = {}

-- Field of view the reference rasterizer (and every golden frame) assumes.
M.FOV_DEG = 60
local FIT_MARGIN = 2
local MIN_DIM = 1e-9
local NEAR = 0.1
local DEFAULT_DISTANCE = 8

local function half_fov_tan(fov_deg)
  return math.tan(math.rad((fov_deg or M.FOV_DEG) / 2))
end

-- A braille cell packs eight dots as U+2800 + bitmask, but the bit for a
-- row-major dot index (col + 2*row) is NOT that power of two: Unicode orders
-- the left column as dots 1/2/3/7 (bits 0/1/2/6) and the right as 4/5/6/8.
local DOT_BIT = { 0x01, 0x08, 0x02, 0x10, 0x04, 0x20, 0x40, 0x80 }

local BRAILLE = { " " }
for pattern = 1, 255 do
  local code = 0x2800
  for k = 0, 7 do
    local weight = 2 ^ k
    if pattern % (2 * weight) >= weight then
      code = code + DOT_BIT[k + 1]
    end
  end
  BRAILLE[pattern + 1] = string.char(
    0xE0 + math.floor(code / 0x1000),
    0x80 + math.floor(code / 0x40) % 0x40,
    0x80 + code % 0x40
  )
end

local function set_bit(pattern, k)
  local weight = 2 ^ k
  if pattern % (2 * weight) < weight then
    return pattern + weight
  end
  return pattern
end

---World-frame rotation: turntable yaw around Y, then pitch around X
-- (`rot_y(-yaw) * rot_x(pitch)`, matching wireforge's HUD angles).
---@param pitch number radians
---@param yaw number radians
---@return number[][] 3x3 row-major matrix
function M.rotation(pitch, yaw)
  local cp, sp = math.cos(pitch), math.sin(pitch)
  local cy, sy = math.cos(yaw), math.sin(yaw)
  return {
    { cy, -sy * sp, -sy * cp },
    { 0, cp, -sp },
    { sy, cy * sp, cy * cp },
  }
end

---Multiply two 3x3 row-major matrices.
---@param a number[][]
---@param b number[][]
---@return number[][]
function M.mat_mul(a, b)
  local c = {}
  for i = 1, 3 do
    local ai = a[i]
    c[i] = {
      ai[1] * b[1][1] + ai[2] * b[2][1] + ai[3] * b[3][1],
      ai[1] * b[1][2] + ai[2] * b[2][2] + ai[3] * b[3][2],
      ai[1] * b[1][3] + ai[2] * b[2][3] + ai[3] * b[3][3],
    }
  end
  return c
end

---Rotation around the world Y axis (positive angle turns +Z toward +X).
---@param a number radians
---@return number[][]
function M.rot_y(a)
  local s, c = math.sin(a), math.cos(a)
  return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } }
end

---Project model-space vertices to screen coordinates (+y up), camera fixed at
-- [0, 0, dist]; `visible[i]` is false for vertices at or behind the near plane.
---@param vertices WrfmVec3[]
---@param rot number[][] rotation matrix from `rotation()`
---@param dist number camera distance
---@param ref_h integer viewport height in dots (px rows)
---@param fov_deg? number field of view in degrees (default `M.FOV_DEG`)
---@return number[] xs screen x per vertex
---@return number[] ys screen y per vertex
---@return boolean[] visible per-vertex near-plane visibility
function M.project(vertices, rot, dist, ref_h, fov_deg)
  local focal = (ref_h / 2) / half_fov_tan(fov_deg)
  local r00, r01, r02 = rot[1][1], rot[1][2], rot[1][3]
  local r10, r11, r12 = rot[2][1], rot[2][2], rot[2][3]
  local r20, r21, r22 = rot[3][1], rot[3][2], rot[3][3]
  local xs, ys, visible = {}, {}, {}
  for i, v in ipairs(vertices) do
    local x, y, z = v[1], v[2], v[3]
    local depth = dist - (r20 * x + r21 * y + r22 * z)
    if depth <= NEAR then
      visible[i] = false
    else
      visible[i] = true
      xs[i] = focal * (r00 * x + r01 * y + r02 * z) / depth
      ys[i] = focal * (r10 * x + r11 * y + r12 * z) / depth
    end
  end
  return xs, ys, visible
end

---Geometric mean of a model's bounding-box dimensions (world units): the
---extent auto-fit frames from.
---@param vertices WrfmVec3[]
---@return number
function M.model_extent(vertices)
  local min_x, min_y, min_z = math.huge, math.huge, math.huge
  local max_x, max_y, max_z = -math.huge, -math.huge, -math.huge
  for _, v in ipairs(vertices) do
    local x, y, z = v[1], v[2], v[3]
    min_x = math.min(min_x, x)
    min_y = math.min(min_y, y)
    min_z = math.min(min_z, z)
    max_x = math.max(max_x, x)
    max_y = math.max(max_y, y)
    max_z = math.max(max_z, z)
  end
  return (
    math.max(max_x - min_x, MIN_DIM)
    * math.max(max_y - min_y, MIN_DIM)
    * math.max(max_z - min_z, MIN_DIM)
  ) ^ (1 / 3)
end

---Camera distance framing the model's bounding extent into the canvas; empty
---geometry falls back to a nominal distance.
---@param vertices WrfmVec3[]
---@param fov_deg? number field of view in degrees (default `M.FOV_DEG`)
---@return number
function M.fit_distance(vertices, fov_deg)
  if #vertices == 0 then
    return DEFAULT_DISTANCE
  end
  return M.model_extent(vertices) / half_fov_tan(fov_deg) * FIT_MARGIN
end

---Wrap any angle into [-pi, pi].
---@param angle number radians
---@return number
function M.normalize_angle(angle)
  angle = angle % (2 * math.pi)
  if angle > math.pi then
    angle = angle - 2 * math.pi
  end
  return angle
end

---@class WrfmView 一帧的相机与裁剪框
---@field rot? number[][] 3x3 rotation matrix; without it, pitch/yaw seed the frame
---@field pitch? number radians
---@field yaw? number radians
---@field dist number camera distance (world units)
---@field width integer canvas width in braille cells
---@field height integer canvas height in braille cells
---@field fov_deg? number field of view in degrees (default `renderer.FOV_DEG`)

---@class WrfmRect 屏幕单位矩形（+y 向上）
---@field left number
---@field right number
---@field top number
---@field bottom number

local LEFT, RIGHT, BOTTOM, TOP = 1, 2, 4, 8

local function region_code(x, y, bounds)
  local code = 0
  if x < bounds.left then
    code = code + LEFT
  elseif x > bounds.right then
    code = code + RIGHT
  end
  if y < bounds.bottom then
    code = code + BOTTOM
  elseif y > bounds.top then
    code = code + TOP
  end
  return code
end

-- Cohen-Sutherland region codes pack two exclusive pairs (left/right in bits
-- 0-1, bottom/top in bit 2+), so a shared bit reduces to equal nonzero parts.
local function codes_overlap(a, b)
  local ha, hb = a % 4, b % 4
  local va, vb = math.floor(a / 4), math.floor(b / 4)
  return (ha > 0 and ha == hb) or (va > 0 and va == vb)
end

local function boundary_intersection(x1, y1, x2, y2, code, bounds)
  local dx = x2 - x1
  local dy = y2 - y1
  local horizontal = code % 4
  if horizontal == LEFT then
    return bounds.left, y1 + (bounds.left - x1) * dy / dx
  elseif horizontal == RIGHT then
    return bounds.right, y1 + (bounds.right - x1) * dy / dx
  elseif code == BOTTOM then
    return x1 + (bounds.bottom - y1) * dx / dy, bounds.bottom
  else
    return x1 + (bounds.top - y1) * dx / dy, bounds.top
  end
end

local function clip_segment(x1, y1, x2, y2, bounds)
  local code1 = region_code(x1, y1, bounds)
  local code2 = region_code(x2, y2, bounds)
  while true do
    if codes_overlap(code1, code2) then
      return nil
    elseif code1 > 0 then
      x1, y1 = boundary_intersection(x1, y1, x2, y2, code1, bounds)
      code1 = region_code(x1, y1, bounds)
    elseif code2 > 0 then
      x2, y2 = boundary_intersection(x2, y2, x1, y1, code2, bounds)
      code2 = region_code(x2, y2, bounds)
    else
      return x1, y1, x2, y2
    end
  end
end

-- Round like Rust's f64::round (half away from zero); floor(v + 0.5) is not
-- equivalent because the addition itself can carry for doubles just under .5.
local function round(value)
  local sign = value < 0 and -1 or 1
  value = value * sign
  local floor = math.floor(value)
  if value - floor >= 0.5 then
    floor = floor + 1
  end
  return floor * sign
end

-- Dot indices are canvas-anchored: the reference rasterizer maps the canvas
-- rect [-px/2, px/2] onto dot indices [0, px-1].
local function dot_to_screen(dot, px)
  return -px / 2 + (dot * px) / (px - 1)
end

---@param canvas_w integer
---@param canvas_h integer
---@param px_w integer
---@param px_h integer
---@return WrfmRect
local function canvas_rect(canvas_w, canvas_h, px_w, px_h)
  return {
    left = dot_to_screen(0, px_w),
    right = dot_to_screen(2 * canvas_w - 1, px_w),
    -- +y is up, so screen top/bottom swap against dot row order.
    top = -dot_to_screen(0, px_h),
    bottom = -dot_to_screen(4 * canvas_h - 1, px_h),
  }
end

---@param clip WrfmRect
---@param px_w integer
---@param px_h integer
---@return integer? dx canvas-anchored dot column
---@return integer? dy canvas-anchored dot row
local function snap_to_dot(x, y, clip, px_w, px_h)
  if x < clip.left or x > clip.right or y < clip.bottom or y > clip.top then
    return nil
  end
  return round((x + px_w / 2) * (px_w - 1) / px_w), round((px_h / 2 - y) * (px_h - 1) / px_h)
end

-- Direction matters for tie-breaks (odd dx flips the diagonal choice), so
-- low/high variants only ever run ascending, like the reference rasterizer.
local function walk_line_low(x1, y1, x2, y2, plot)
  local dx = x2 - x1
  local dy = math.abs(y2 - y1)
  local err = 2 * dy - dx
  local y = y1
  for x = x1, x2 do
    plot(x, y)
    if err > 0 then
      y = y1 > y2 and y - 1 or y + 1
      err = err - 2 * dx
    end
    err = err + 2 * dy
  end
end

local function walk_line_high(x1, y1, x2, y2, plot)
  local dx = math.abs(x2 - x1)
  local dy = y2 - y1
  local err = 2 * dx - dy
  local x = x1
  for y = y1, y2 do
    plot(x, y)
    if err > 0 then
      x = x1 > x2 and x - 1 or x + 1
      err = err - 2 * dy
    end
    err = err + 2 * dx
  end
end

local function walk_line(x1, y1, x2, y2, plot)
  local dx = math.abs(x2 - x1)
  local dy = math.abs(y2 - y1)
  if dx == 0 then
    for y = math.min(y1, y2), math.max(y1, y2) do
      plot(x1, y)
    end
  elseif dy == 0 then
    for x = math.min(x1, x2), math.max(x1, x2) do
      plot(x, y1)
    end
  elseif dy < dx then
    if x1 > x2 then
      walk_line_low(x2, y2, x1, y1, plot)
    else
      walk_line_low(x1, y1, x2, y2, plot)
    end
  elseif y1 > y2 then
    walk_line_high(x2, y2, x1, y1, plot)
  else
    walk_line_high(x1, y1, x2, y2, plot)
  end
end

---@class WrfmRaster
---@field cells integer[]
---@field grid_w integer
---@field grid_h integer
---@field px_w integer
---@field px_h integer
---@field clip WrfmRect

---Set the dot's bit in the grid cell it belongs to, dropping dots outside the
---grid.
---@param raster WrfmRaster
---@param x integer
---@param y integer
local function paint_dot(raster, x, y)
  local col, row = math.floor(x / 2), math.floor(y / 4)
  if col < 0 or col >= raster.grid_w or row < 0 or row >= raster.grid_h then
    return
  end
  local cell = row * raster.grid_w + col + 1
  raster.cells[cell] = set_bit(raster.cells[cell], (x % 2) + 2 * (y % 4))
end

local function paint_segment(raster, x1, y1, x2, y2)
  local ax, ay, bx, by = clip_segment(x1, y1, x2, y2, raster.clip)
  if not ax then
    return
  end
  local dx1, dy1 = snap_to_dot(ax, ay, raster.clip, raster.px_w, raster.px_h)
  if not dx1 then
    return
  end
  local dx2, dy2 = snap_to_dot(bx, by, raster.clip, raster.px_w, raster.px_h)
  if not dx2 then
    return
  end
  walk_line(dx1, dy1, dx2, dy2, function(x, y)
    paint_dot(raster, x, y)
  end)
end

---@param model { vertices: WrfmVec3[], edges: WrfmEdge[] }
---@param view WrfmView
---@return WrfmRaster
local function rasterize(model, view)
  local canvas_w, canvas_h = view.width, view.height
  local px_w, px_h = canvas_w * 2, canvas_h * 4
  ---@type WrfmRaster
  local raster = {
    cells = {},
    grid_w = canvas_w,
    grid_h = canvas_h,
    px_w = px_w,
    px_h = px_h,
    clip = canvas_rect(canvas_w, canvas_h, px_w, px_h),
  }
  for i = 1, canvas_w * canvas_h do
    raster.cells[i] = 0
  end
  local rot = view.rot or M.rotation(view.pitch or 0, view.yaw or 0)
  local xs, ys, visible = M.project(model.vertices, rot, view.dist, px_h, view.fov_deg)
  for _, edge in ipairs(model.edges) do
    local a, b = edge[1] + 1, edge[2] + 1
    if visible[a] and visible[b] then
      paint_segment(raster, xs[a], ys[a], xs[b], ys[b])
    end
  end
  return raster
end

---Lay a raster out as text lines: `grid_h` lines, right-trimmed (may be empty).
---Leading blank cells are kept, so the art stays aligned to its canvas cells.
---@param raster WrfmRaster
---@return string[]
local function raster_lines(raster)
  local lines = {}
  for row = 0, raster.grid_h - 1 do
    local base = row * raster.grid_w
    local last = 0
    for col = raster.grid_w, 1, -1 do
      if raster.cells[base + col] > 0 then
        last = col
        break
      end
    end
    local cells = {}
    for col = 1, last do
      cells[col] = BRAILLE[raster.cells[base + col] + 1]
    end
    lines[row + 1] = table.concat(cells)
  end
  return lines
end

---Rasterize a wireframe into braille text lines. `view` holds `rot` (3x3
---matrix, see mat_mul) or `pitch`/`yaw` (radians), `dist` (camera distance),
---the canvas size `width` x `height` in character cells (each cell is a 2x4
---dot grid), and `fov_deg`. Frames are clipped to the canvas, so output stays
---byte-identical to the wrfm CLI and `view.height` lines always describe the
---whole canvas.
---@param model { vertices: WrfmVec3[], edges: WrfmEdge[] }
---@param view WrfmView
---@return string[] exactly `height` lines, right-trimmed (may be empty)
function M.render_frame(model, view)
  return raster_lines(rasterize(model, view))
end

return M
