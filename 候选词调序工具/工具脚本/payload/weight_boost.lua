--[[
  weight_boost.lua —— 直接改候选权重（Ctrl+Shift+数字）

  用法（候选栏出现时）：
    Ctrl+Shift+1 ~ 9  把当前页第 N 个候选的权重抬高，并直接把它上屏；
                      下次打同一个编码时它排在同编码最前
    Ctrl+Shift+Backspace  清除当前编码的全部权重改动，恢复词库原序

  数据文件：<Rime 用户目录>/候选词调序工具/临时权重.txt
    每行 “编码<TAB>词<TAB>权重”，靠上的最先显示；文件就在本工具目录里，
    桌面的「候选词调序工具」快捷方式指向它。

  说明：
    1) 这是运行时的权重覆盖，立刻生效、不用重新部署；
    2) 想让改动真正写进词库（wubi.dict.yaml 的第三列），
       用菜单 4（或 工具脚本\apply_weights.ps1）批量写回并重新部署。

  规则（按键语义之外的一切）见 README.md「权重数字怎么变」。
]]

local M = {}

-- 每档步长 / 硬上限（第 1 名拿 STEP_W × 候选数，逐名递减）
local STEP_W, MAX_W = 10, 100

-- 有的方案把全局 log 换成函数，直接 log.info 会抛错；
-- 处理器里一旦抛错，后面的 commit_text 就执行不到（表现为「只调权重、不上屏」）。
local function logmsg(m)
  if type(log) == "table" and log.info then
    pcall(log.info, m)
  end
end

-- 数据文件：<用户目录>\候选词调序工具\临时权重.txt
-- 路径里的中文在安装时由工具换算成 GBK 字节转义（librime-lua 的 io.open 只认 ANSI 路径，
-- 直接写 UTF-8 中文字面量会打不开），所以下面两个常量是占位符，别手工改。
local SUB_DIR = __DIR__
local FILE_NAME = __FILE__
local loaded, weights = false, {}
local orders = {}

local function sep()
  return package.config:sub(1, 1)
end

local function data_path()
  local dir = rime_api.get_user_data_dir()
  if not dir or dir == "" then
    return nil
  end
  local tail = dir:sub(-1)
  if tail ~= "/" and tail ~= "\\" then
    dir = dir .. sep()
  end
  return dir .. SUB_DIR .. sep() .. FILE_NAME
end

local function read_all()
  local map = {}
  local path = data_path()
  if not path then
    return map
  end
  local f = io.open(path, "r")
  if not f then
    return map
  end
  for raw in f:lines() do
    local line = raw:gsub("\r$", "")
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local code, text, weight = line:match("^(%S+)\t(.+)\t(%d+)$")
      if code and text and weight then
        local list = map[code]
        if not list then
          list = {}
          map[code] = list
        end
        list[#list + 1] = { text = text, weight = tonumber(weight) }
      end
    end
  end
  f:close()
  return map
end

local function save(map)
  local path = data_path()
  if not path then
    return false
  end
  local f = io.open(path, "w")
  if not f then
    return false
  end
  f:write("# 权重覆盖表（Ctrl+Shift+1~9 自动写入，可手工编辑）\n")
  f:write("# 格式：编码<TAB>词<TAB>权重；同一编码里权重大的排前面。\n")
  f:write("# 规则见 README.md「权重数字怎么变」。\n")
  f:write("# 删掉某个编码的全部行，该编码即恢复词库原序；Ctrl+Shift+Backspace 也能清除当前编码。\n")
  local codes = {}
  for code in pairs(map) do
    codes[#codes + 1] = code
  end
  table.sort(codes)
  for _, code in ipairs(codes) do
    for _, item in ipairs(map[code]) do
      f:write(code, "\t", item.text, "\t", tostring(item.weight), "\n")
    end
  end
  f:close()
  return true
end

local function ensure_loaded()
  if not loaded then
    weights = read_all()
    loaded = true
  end
end

local function refresh(env)
  local ctx = env.engine.context
  if not pcall(function() ctx:refresh_non_confirmed_composition() end) then
    pcall(function() env.engine:compose() end)
  end
end

-- 过滤器：被改过权重的词按权重降序提到前面，其余保持原有次序。
-- 同一个词可能被多个 translator 重复产出（table_translator 与 @fixed），
-- 这里按 text + 注释做一次最终去重，只留第一个。
local function wb_filter(input, env)
  ensure_loaded()
  local emitted = {}
  local function emit(cand)
    local key = (cand.text or "") .. "\t" .. (cand.comment or "")
    if emitted[key] then
      return false
    end
    emitted[key] = true
    return true
  end

  local code = env.engine.context.input
  local list = weights[code]
  if not list or #list == 0 then
    local seq = {}
    for cand in input:iter() do
      if emit(cand) then
        seq[#seq + 1] = cand.text
        yield(cand)
      end
    end
    orders[code] = seq
    return
  end
  local rank = {}
  for _, item in ipairs(list) do
    rank[item.text] = item.weight
  end
  local picked, rest, seen = {}, {}, {}
  for cand in input:iter() do
    if rank[cand.text] and not seen[cand.text] then
      seen[cand.text] = true
      picked[#picked + 1] = cand
    else
      rest[#rest + 1] = cand
    end
  end
  table.sort(picked, function(a, b)
    return (rank[a.text] or 0) > (rank[b.text] or 0)
  end)
  local seq = {}
  for _, cand in ipairs(picked) do
    if emit(cand) then
      seq[#seq + 1] = cand.text
      yield(cand)
    end
  end
  for _, cand in ipairs(rest) do
    if emit(cand) then
      seq[#seq + 1] = cand.text
      yield(cand)
    end
  end
  orders[code] = seq
end

-- Shift 按下时数字键会变成符号键码，这里把两套都映射回 1~9 / 0
local SHIFT_DIGITS = {
  [0x21] = 1,  -- !
  [0x40] = 2,  -- @
  [0x23] = 3,  -- #
  [0x24] = 4,  -- $
  [0x25] = 5,  -- %
  [0x5E] = 6,  -- ^
  [0x26] = 7,  -- &
  [0x2A] = 8,  -- *
  [0x28] = 9,  -- (
  [0x29] = 0,  -- )
}

local function digit_of(keycode)
  if keycode >= 0x31 and keycode <= 0x39 then
    return keycode - 0x30
  end
  if keycode == 0x30 then
    return 0
  end
  return SHIFT_DIGITS[keycode]
end

-- 处理器：Alt+数字 或 Ctrl+Shift+数字 改权重
local function wb_processor(key, env)
  if key:release() then
    return 2  -- kNoop
  end
  local use_alt = key:alt() and not key:ctrl() and not key:shift()
  local use_cs = key:ctrl() and key:shift() and not key:alt()
  if not (use_alt or use_cs) then
    return 2
  end
  local d = digit_of(key.keycode)
  local is_clear = (key.keycode == 0xFF08 or key.keycode == 0x08)  -- BackSpace（X11 keysym 0xFF08）
  if d == nil and not is_clear then
    return 2
  end

  local ctx = env.engine.context
  if not ctx:has_menu() then
    return 2
  end
  local comp = ctx.composition
  if comp:empty() then
    return 2
  end

  local code = ctx.input
  if not code:match("^%a+$") then
    return 2
  end

  local seg = comp:back()
  local menu = seg.menu
  if not menu then
    return 2
  end
  if seg:has_tag("raw") then
    return 2
  end

  ensure_loaded()

  if is_clear or d == 0 then
    if weights[code] then
      weights[code] = nil
      if save(weights) then
        logmsg("[weight_boost] 清除 " .. code)
        refresh(env)
        return 1
      end
    end
    return 1
  end

  local page_size = env.engine.schema.page_size
  if type(page_size) ~= "number" or page_size <= 0 then
    page_size = 5
  end
  local selected = seg.selected_index or 0
  if selected < 0 then
    selected = 0
  end
  local page_start = math.floor(selected / page_size) * page_size
  local target = page_start + d - 1

  local cand = menu:get_candidate_at(target)
  if not cand or not cand.text then
    return 2
  end
  -- 该编码当前显示顺序：过滤器按去重后的真实顺序记下来的
  local shown = orders[code]
  local cur = weights[code]

  -- 目标候选置顶，其余依次跟上；三个来源合并，避免任何一方不完整时写丢词
  --   1) 过滤器的显示顺序   2) 表里已有的条目   3) 菜单里的全部候选
  local order = {}
  local seen = {}
  local function push(t)
    if t and t ~= "" and not seen[t] then
      seen[t] = true
      order[#order + 1] = t
    end
  end
  push(cand.text)
  if shown then
    for _, t in ipairs(shown) do
      push(t)
    end
  end
  if cur then
    for _, item in ipairs(cur) do
      push(item.text)
    end
  end
  pcall(function() menu:prepare(MAX_W) end)
  local i = 0
  while i < MAX_W do
    local okc, c = pcall(function() return menu:get_candidate_at(i) end)
    if not okc or not c or not c.text then
      break
    end
    push(c.text)
    i = i + 1
  end

  local n = #order
  if n == 0 then
    return 2
  end

  -- 生成目标表：第 1 名 STEP_W × n，往下每名少 STEP_W
  local list = {}
  for idx, t in ipairs(order) do
    local w = STEP_W * (n - idx + 1)
    if w > MAX_W then
      w = MAX_W
    end
    list[idx] = { text = t, weight = w }
  end

  -- 与表里现状完全一致就不重写
  local unchanged = false
  if cur and #cur == n then
    unchanged = true
    for idx, item in ipairs(cur) do
      if item.text ~= list[idx].text or item.weight ~= list[idx].weight then
        unchanged = false
        break
      end
    end
  end

  if not unchanged then
    weights[code] = list
    if save(weights) then
      loaded = true
      logmsg("[weight_boost] " .. code .. " " .. cand.text .. " -> " .. tostring(STEP_W * n))
    else
      loaded = false
    end
  end

  -- 组合键的语义：抬权重，并把这个候选直接上屏
  local committed = pcall(function()
    env.engine:commit_text(cand.text)
  end)
  if committed then
    pcall(function() ctx:clear() end)
    return 1
  end
  return 2
end

M.filter = wb_filter
M.processor = wb_processor

return M
