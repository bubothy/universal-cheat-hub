--[[ ==================================================================
     UNIVERSAL CHEAT HUB  v1.0.0
     One-file standalone executor hub. No MCP, no bridge, no server.
     Runs in Delta (phone / Chromebook) with loadstring + HttpGet.

     HOW TO USE
       1. Recon tab  -> Refresh scan. It reads THIS game's remotes.
       2. Spy tab    -> do a normal action in the game (attack, buy).
       3. Build tab  -> tap a captured call, then "Use for Farm / Aura".
       4. Farm / Aura -> press Start. Watch the console print.
       5. Dump button -> copy the dump, send it back if something fails.

     CONFIG — edit after Recon/Spy found real paths. Never type a
     remote name from memory: the hub never guesses one.
     ================================================================== ]]

local CONFIG = {
    version = "1.0.0",
    build = "2026-12-11",

    ui = {
        accent = "E8EBEF",
        startTab = "home",
    },

    -- Set from the Build tab. An empty path disables attack features.
    attack = {
        path = "",
        args = {}, -- list of arg specs: {kind="targetName"} / {kind="string", value="x"} ...
    },

    farm = {
        enabled = false,
        range = 45,
        cooldown = 0.35,
        teleportUnder = true,
        ignoreFriends = true,
        ignoreKnocked = true,
        mode = "nearest",
    },

    aura = {
        enabled = false,
        radius = 18,
        rate = 8,
        ignoreFriends = true,
        ignoreKnocked = true,
        mode = "one",
    },

    movement = {
        walkSpeed = 16,
        jumpPower = 50,
        keepSpeed = false,
        infiniteJump = false,
        fly = false,
        flySpeed = 55,
        noclip = false,
    },

    guard = {
        block = {},
        lockSpeed = false,
        lockJump = false,
        lockPosition = false,
    },

    spy = {
        enabled = true,
        maxLog = 200,
        ignore = {},
    },

    fuzz = {
        path = "",
    },

    config = {
        name = "default",
        folder = "UniversalCheatHub",
    },

    saved = {}, -- saved locations: {name=, pos={x,y,z}}
}

-- ==================================================================
-- SERVICES
-- ==================================================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

-- ==================================================================
-- EXECUTOR GUARDS — every executor function is checked before use.
-- A missing function never breaks the hub.
-- ==================================================================
local EXEC = {}
local function grab(fn)
    local ok, value = pcall(fn)
    if ok and type(value) == "function" then
        return value
    end
    return nil
end

EXEC.hookmetamethod = grab(function() return hookmetamethod end)
EXEC.getnamecallmethod = grab(function() return getnamecallmethod end)
EXEC.setclipboard = grab(function() return setclipboard end) or grab(function() return toclipboard end)
EXEC.writefile = grab(function() return writefile end)
EXEC.readfile = grab(function() return readfile end)
EXEC.isfile = grab(function() return isfile end)
EXEC.makefolder = grab(function() return makefolder end)
EXEC.listfiles = grab(function() return listfiles end)
EXEC.delfile = grab(function() return delfile end)
EXEC.getconnections = grab(function() return getconnections end)
EXEC.firesignal = grab(function() return firesignal end)
EXEC.decompile = grab(function() return decompile end)
EXEC.getscripts = grab(function() return getscripts end)
EXEC.getcustomasset = grab(function() return getcustomasset end)
EXEC.isreadonly = grab(function() return isreadonly end)

local GENV = (function()
    local ok, env = pcall(function()
        if type(getgenv) == "function" then
            return getgenv()
        end
        return nil
    end)
    if ok and type(env) == "table" then
        return env
    end
    return _G
end)()

local function executorReport()
    local have, missing = {}, {}
    local order = {
        "hookmetamethod", "getnamecallmethod", "setclipboard", "writefile",
        "readfile", "isfile", "makefolder", "listfiles", "delfile",
        "getconnections", "firesignal", "decompile", "getscripts",
    }
    for _, name in ipairs(order) do
        if EXEC[name] then
            table.insert(have, name)
        else
            table.insert(missing, name)
        end
    end
    return have, missing
end

-- ==================================================================
-- SMALL UTILS
-- ==================================================================
local function now()
    return os.clock()
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function trim(s)
    return (string.gsub(tostring(s), "^%s*(.-)%s*$", "%1"))
end

local function safeCall(fn, ...)
    local ok, err = pcall(fn, ...)
    return ok, err
end

local function getChar()
    local ok, ch = pcall(function() return LocalPlayer.Character end)
    if ok and ch then return ch end
    return nil
end

local function getHum()
    local ch = getChar()
    if not ch then return nil end
    local ok, hum = pcall(function() return ch:FindFirstChildOfClass("Humanoid") end)
    if ok and hum then return hum end
    return nil
end

local function getHRP()
    local ch = getChar()
    if not ch then return nil end
    local ok, part = pcall(function()
        return ch:FindFirstChild("HumanoidRootPart") or ch.PrimaryPart
    end)
    if ok and part and part:IsA("BasePart") then return part end
    return nil
end

-- Path helpers ------------------------------------------------------
local function pathOf(obj)
    if not obj then return "" end
    local ok, name = pcall(function() return obj:GetFullName() end)
    if ok and type(name) == "string" then return name end
    return ""
end

local function resolvePath(path)
    if type(path) ~= "string" then return nil end
    path = trim(path)
    if path == "" then return nil end
    local parts = {}
    for seg in string.gmatch(path, "[^%.]+") do
        table.insert(parts, seg)
    end
    local node = game
    local start = 1
    if #parts > 0 and string.lower(parts[1]) == "game" then
        start = 2
    end
    for i = start, #parts do
        local seg = parts[i]
        local nextNode = nil
        if node == game then
            local ok, svc = pcall(function() return game:GetService(seg) end)
            if ok and svc then nextNode = svc end
            if not nextNode then
                local ok2, child = pcall(function() return game:FindFirstChild(seg) end)
                if ok2 then nextNode = child end
            end
        else
            local ok, child = pcall(function() return node:FindFirstChild(seg) end)
            if ok then nextNode = child end
            if not nextNode then
                local okKids, kids = pcall(function() return node:GetChildren() end)
                if okKids then
                    for _, c in ipairs(kids) do
                        if string.lower(c.Name) == string.lower(seg) then
                            nextNode = c
                            break
                        end
                    end
                end
            end
        end
        if not nextNode then return nil end
        node = nextNode
    end
    return node
end

local function isRemote(obj)
    if not obj then return false end
    local ok, hit = pcall(function()
        return obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction")
    end)
    return ok and hit == true
end

-- Type / signature helpers ------------------------------------------
local function typeName(v)
    local ok, t = pcall(function() return typeof(v) end)
    if ok and t then return t end
    return type(v)
end

local function shortValue(v)
    local t = typeName(v)
    if t == "string" then
        local s = v
        if #s > 34 then s = string.sub(s, 1, 31) .. "..." end
        return '"' .. string.gsub(s, "\n", " ") .. '"'
    elseif t == "number" or t == "boolean" then
        return tostring(v)
    elseif t == "nil" then
        return "nil"
    elseif t == "Instance" then
        local ok, n = pcall(function() return v:GetFullName() end)
        return ok and n or "<Instance>"
    elseif t == "Vector3" then
        return string.format("(%.1f, %.1f, %.1f)", v.X, v.Y, v.Z)
    elseif t == "CFrame" then
        local p = v.Position
        return string.format("CF(%d,%d,%d)", math.floor(p.X), math.floor(p.Y), math.floor(p.Z))
    elseif t == "table" then
        local n = 0
        for _ in pairs(v) do n = n + 1 end
        return "table(" .. n .. ")"
    end
    return "<" .. t .. ">"
end

local function joinTypes(types)
    if not types or #types == 0 then return "()" end
    return "(" .. table.concat(types, ", ") .. ")"
end

local function signatureOf(types)
    if not types or #types == 0 then return "" end
    return table.concat(types, "|")
end

local function escapeLuaString(s)
    s = tostring(s)
    s = string.gsub(s, "\\", "\\\\")
    s = string.gsub(s, "\"", "\\\"")
    s = string.gsub(s, "\n", "\\n")
    s = string.gsub(s, "\r", "\\r")
    return s
end

-- Copy helper: setclipboard, toclipboard, then console. ------------
local function copyText(text, label)
    text = tostring(text or "")
    if EXEC.setclipboard then
        local ok = pcall(EXEC.setclipboard, text)
        if ok then
            return true, "Copied " .. (label or "text") .. " to the clipboard."
        end
    end
    print("----- COPY FALLBACK: " .. (label or "text") .. " -----")
    print(text)
    print("----- END COPY -----")
    return false, "No clipboard function. The text is in the console. Select and copy it there."
end

-- ==================================================================
-- HUB STATE
-- ==================================================================
-- Forward declarations shared by all parts of this one file.
local Spy, Targets, Farm, Aura, Attack, Guard, Probe, ConfigStore, Build, Movement, Fuzz

local Hub = {
    name = "Universal Cheat Hub",
    version = CONFIG.version,
    log = {},
    connections = {},
    loadedAt = now(),
    unloaded = false,
}

function Hub.logLine(msg)
    local line = string.format("[%s] %s", os.date("%H:%M:%S"), tostring(msg))
    table.insert(Hub.log, line)
    if #Hub.log > 300 then table.remove(Hub.log, 1) end
    print("[UCH] " .. tostring(msg))
end

function Hub.track(conn)
    if conn then table.insert(Hub.connections, conn) end
    return conn
end

function Hub.disconnectAll()
    for _, conn in ipairs(Hub.connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(Hub.connections)
end

-- Before / after probe used by every attack feature. ----------------
function Hub.probe()
    local snap = {}
    local okP = pcall(function()
        local ls = LocalPlayer:FindFirstChild("leaderstats")
        if ls then
            for _, v in ipairs(ls:GetChildren()) do
                local okV, val = pcall(function() return v.Value end)
                if okV then snap["leaderstats." .. v.Name] = tostring(val) end
            end
        end
        local ch = getChar()
        if ch then
            for _, obj in ipairs(ch:GetChildren()) do
                if obj:IsA("ValueBase") then
                    local okV, val = pcall(function() return obj.Value end)
                    if okV then snap["character." .. obj.Name] = tostring(val) end
                end
            end
        end
    end)
    if not okP then return snap end
    return snap
end

function Hub.probeDiff(before, after)
    local out = {}
    local seen = {}
    for k, v in pairs(before) do
        seen[k] = true
        local nowV = after[k]
        if nowV ~= nil and tostring(nowV) ~= tostring(v) then
            table.insert(out, string.format("%s: %s -> %s", k, tostring(v), tostring(nowV)))
        end
    end
    for k, v in pairs(after) do
        if not seen[k] then
            table.insert(out, string.format("%s: (new) %s", k, tostring(v)))
        end
    end
    return out
end

-- ==================================================================
-- ICONS — Lucide v0.468.0 (ISC). Official path data, embedded so the
-- set is always identical and needs no image host. Optional online
-- refresh in the Config tab (guarded HttpGet).
-- ==================================================================
local IconData = {
    search = '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>',
    eye = '<path d="M2.062 12.348a1 1 0 0 1 0-.696 10.75 10.75 0 0 1 19.876 0 1 1 0 0 1 0 .696 10.75 10.75 0 0 1-19.876 0"/><circle cx="12" cy="12" r="3"/>',
    wrench = '<path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/>',
    swords = '<polyline points="14.5 17.5 3 6 3 3 6 3 17.5 14.5"/><line x1="13" x2="19" y1="19" y2="13"/><line x1="16" x2="20" y1="16" y2="20"/><line x1="19" x2="21" y1="21" y2="19"/><polyline points="14.5 6.5 18 3 21 3 21 6 17.5 9.5"/><line x1="5" x2="9" y1="14" y2="18"/><line x1="7" x2="4" y1="17" y2="20"/><line x1="3" x2="5" y1="19" y2="21"/>',
    crosshair = '<circle cx="12" cy="12" r="10"/><line x1="22" x2="18" y1="12" y2="12"/><line x1="6" x2="2" y1="12" y2="12"/><line x1="12" x2="12" y1="6" y2="2"/><line x1="12" x2="12" y1="22" y2="18"/>',
    zap = '<path d="M4 14a1 1 0 0 1-.78-1.63l9.9-10.2a.5.5 0 0 1 .86.46l-1.92 6.02A1 1 0 0 0 13 10h7a1 1 0 0 1 .78 1.63l-9.9 10.2a.5.5 0 0 1-.86-.46l1.92-6.02A1 1 0 0 0 11 14z"/>',
    move = '<path d="M12 2v20"/><path d="m15 19-3 3-3-3"/><path d="m19 9 3 3-3 3"/><path d="M2 12h20"/><path d="m5 9-3 3 3 3"/><path d="m9 5 3-3 3 3"/>',
    bug = '<path d="m8 2 1.88 1.88"/><path d="M14.12 3.88 16 2"/><path d="M9 7.13v-1a3.003 3.003 0 1 1 6 0v1"/><path d="M12 20c-3.3 0-6-2.7-6-6v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3c0 3.3-2.7 6-6 6"/><path d="M12 20v-9"/><path d="M6.53 9C4.6 8.8 3 7.1 3 5"/><path d="M6 13H2"/><path d="M3 21c0-2.1 1.7-3.9 3.8-4"/><path d="M20.97 5c0 2.1-1.6 3.8-3.5 4"/><path d="M22 13h-4"/><path d="M17.2 17c2.1.1 3.8 1.9 3.8 4"/>',
    shield = '<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/>',
    activity = '<path d="M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2"/>',
    database = '<ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5V19A9 3 0 0 0 21 19V5"/><path d="M3 12A9 3 0 0 0 21 12"/>',
    user = '<path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
    settings = '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
    copy = '<rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/>',
    download = '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" x2="12" y1="15" y2="3"/>',
    play = '<polygon points="6 3 20 12 6 21 6 3"/>',
    pause = '<rect x="14" y="4" width="4" height="16" rx="1"/><rect x="6" y="4" width="4" height="16" rx="1"/>',
    x = '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
    ["chevron-down"] = '<path d="m6 9 6 6 6-6"/>',
    ["chevron-up"] = '<path d="m18 15-6-6-6 6"/>',
    folder = '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>',
    terminal = '<polyline points="4 17 10 11 4 5"/><line x1="12" x2="20" y1="19" y2="19"/>',
    minus = '<path d="M5 12h14"/>',
    power = '<path d="M12 2v10"/><path d="M18.4 6.6a9 9 0 1 1-12.77.04"/>',
    radio = '<path d="M4.9 19.1C1 15.2 1 8.8 4.9 4.9"/><path d="M7.8 16.2c-2.3-2.3-2.3-6.1 0-8.5"/><circle cx="12" cy="12" r="2"/><path d="M16.2 7.8c2.3 2.3 2.3 6.1 0 8.5"/><path d="M19.1 4.9C23 8.8 23 15.1 19.1 19"/>',
    ["circle-dot"] = '<circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="1"/>',
    gauge = '<path d="m12 14 4-4"/><path d="M3.34 19a10 10 0 1 1 17.32 0"/>',
}

local Icon = { cache = {}, cdnTried = false }
local ICON_CDN = "https://cdn.jsdelivr.net/npm/lucide-static@0.468.0/icons/%s.svg"

local function svgAttr(tag, name)
    local v = string.match(tag, "[%s]" .. name .. '="([^"]*)"')
    if not v then v = string.match(tag, "[%s]" .. name .. "='([^']*)'") end
    return v
end

local function tokenizePath(d)
    local out = {}
    local i, n = 1, #d
    while i <= n do
        local c = string.sub(d, i, i)
        if string.match(c, "%a") then
            table.insert(out, c)
            i = i + 1
        elseif string.match(c, "[%d%.%-%+]") then
            local numStr = string.match(d, "^[%-+]?%d*%.?%d+", i)
            if numStr and numStr ~= "" then
                table.insert(out, tonumber(numStr))
                i = i + #numStr
            else
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    return out
end

local function arcPoints(x1, y1, x2, y2, rx, ry, largeArc, sweep)
    rx, ry = math.abs(rx), math.abs(ry)
    if rx == 0 or ry == 0 then return { { x2, y2 } } end
    largeArc = (largeArc ~= 0)
    sweep = (sweep ~= 0)
    local dx2, dy2 = (x1 - x2) / 2, (y1 - y2) / 2
    local lambda = (dx2 * dx2) / (rx * rx) + (dy2 * dy2) / (ry * ry)
    if lambda > 1 then
        local s = math.sqrt(lambda)
        rx, ry = rx * s, ry * s
    end
    local num = rx * rx * ry * ry - rx * rx * dy2 * dy2 - ry * ry * dx2 * dx2
    local den = rx * rx * dy2 * dy2 + ry * ry * dx2 * dx2
    local coef = 0
    if den ~= 0 and num > 0 then coef = math.sqrt(num / den) end
    if largeArc == sweep then coef = -coef end
    local cxp = coef * (rx * dy2) / ry
    local cyp = -coef * (ry * dx2) / rx
    local acx = cxp + (x1 + x2) / 2
    local acy = cyp + (y1 + y2) / 2
    local function angle(ux, uy, vx, vy)
        local dot = ux * vx + uy * vy
        local len = math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
        if len == 0 then return 0 end
        local a = math.acos(clamp(dot / len, -1, 1))
        if ux * vy - uy * vx < 0 then a = -a end
        return a
    end
    local t1 = angle(1, 0, (dx2 - cxp) / rx, (dy2 - cyp) / ry)
    local t2 = angle((dx2 - cxp) / rx, (dy2 - cyp) / ry, (-dx2 - cxp) / rx, (-dy2 - cyp) / ry)
    if not sweep and t2 > 0 then
        t2 = t2 - 2 * math.pi
    elseif sweep and t2 < 0 then
        t2 = t2 + 2 * math.pi
    end
    local steps = math.max(7, math.ceil(math.abs(t2) / (math.pi / 7)))
    local pts = {}
    for i = 1, steps do
        local a = t1 + t2 * (i / steps)
        pts[i] = { acx + rx * math.cos(a), acy + ry * math.sin(a) }
    end
    return pts
end

local function parsePath(d)
    local t = tokenizePath(d)
    local i = 1
    local strokes = {}
    local cur = nil
    local cx, cy, sx, sy = 0, 0, 0, 0
    local cmd = nil
    local prevCmd = nil
    local lastCtrlX, lastCtrlY = 0, 0
    local lastQx, lastQy = 0, 0

    local function sub(x, y)
        cur = { { x, y } }
        table.insert(strokes, cur)
        cx, cy = x, y
    end

    local function lineTo(x, y)
        if not cur then
            cur = { { cx, cy } }
            table.insert(strokes, cur)
        end
        table.insert(cur, { x, y })
        cx, cy = x, y
    end

    local function num()
        local v = t[i]
        if type(v) == "number" then
            i = i + 1
            return v
        end
        return nil
    end

    while i <= #t do
        local tok = t[i]
        if type(tok) == "string" then
            i = i + 1
            cmd = tok
        end
        if not cmd then break end
        local rel = (cmd == string.lower(cmd))
        local C = string.upper(cmd)

        if C == "M" then
            local x, y = num(), num()
            if not x or not y then break end
            if rel then x, y = cx + x, cy + y end
            sx, sy = x, y
            sub(x, y)
            cmd = rel and "l" or "L"
            prevCmd = "M"
        elseif C == "L" then
            local x, y = num(), num()
            if not x or not y then break end
            if rel then x, y = cx + x, cy + y end
            lineTo(x, y)
            prevCmd = "L"
        elseif C == "H" then
            local x = num()
            if not x then break end
            if rel then x = cx + x end
            lineTo(x, cy)
            prevCmd = "L"
        elseif C == "V" then
            local y = num()
            if not y then break end
            if rel then y = cy + y end
            lineTo(cx, y)
            prevCmd = "L"
        elseif C == "C" or C == "S" then
            local c1x, c1y, c2x, c2y, ex, ey
            if C == "C" then
                c1x, c1y, c2x, c2y, ex, ey = num(), num(), num(), num(), num(), num()
            else
                c2x, c2y, ex, ey = num(), num(), num(), num()
                c1x, c1y = cx, cy
                if (prevCmd == "C" or prevCmd == "S") and lastCtrlX then
                    c1x, c1y = 2 * cx - lastCtrlX, 2 * cy - lastCtrlY
                end
            end
            if not c2x or not c2y or not ex or not ey then break end
            if rel then
                c1x, c1y = cx + c1x, cy + c1y
                c2x, c2y = cx + c2x, cy + c2y
                ex, ey = cx + ex, cy + ey
            end
            local x0, y0 = cx, cy
            for k = 1, 7 do
                local u = k / 7
                local v = 1 - u
                local px = v * v * v * x0 + 3 * v * v * u * c1x + 3 * v * u * u * c2x + u * u * u * ex
                local py = v * v * v * y0 + 3 * v * v * u * c1y + 3 * v * u * u * c2y + u * u * u * ey
                lineTo(px, py)
            end
            lastCtrlX, lastCtrlY = c2x, c2y
            prevCmd = "C"
        elseif C == "Q" or C == "T" then
            local qx, qy, ex, ey
            if C == "Q" then
                qx, qy, ex, ey = num(), num(), num(), num()
            else
                ex, ey = num(), num()
                qx, qy = cx, cy
                if prevCmd == "Q" or prevCmd == "T" then
                    qx, qy = 2 * cx - lastQx, 2 * cy - lastQy
                end
            end
            if not ex or not ey then break end
            if rel then
                qx, qy = cx + qx, cy + qy
                ex, ey = cx + ex, cy + ey
            end
            local x0, y0 = cx, cy
            for k = 1, 6 do
                local u = k / 6
                local v = 1 - u
                lineTo(v * v * x0 + 2 * v * u * qx + u * u * ex, v * v * y0 + 2 * v * u * qy + u * u * ey)
            end
            lastQx, lastQy = qx, qy
            prevCmd = "Q"
        elseif C == "A" then
            local rx, ry, rot, large, sweep, ex, ey = num(), num(), num(), num(), num(), num(), num()
            if not ex or not ey then break end
            if rel then ex, ey = cx + ex, cy + ey end
            local pts = arcPoints(cx, cy, ex, ey, rx, ry, large, sweep)
            for _, p in ipairs(pts) do
                lineTo(p[1], p[2])
            end
            prevCmd = "A"
        elseif C == "Z" then
            lineTo(sx, sy)
            cur = nil
            cx, cy = sx, sy
            prevCmd = "Z"
            cmd = nil
        else
            break
        end
    end
    return strokes
end

local function ellipsePoints(cx, cy, rx, ry, steps)
    local pts = {}
    local count = steps or 18
    for i = 0, count do
        local a = (i / count) * math.pi * 2
        pts[#pts + 1] = { cx + rx * math.cos(a), cy + ry * math.sin(a) }
    end
    return pts
end

local function parseMarkup(markup)
    local strokes = {}
    local ok = pcall(function()
        for tag in string.gmatch(markup, "<([^>]+)>") do
            local name = string.match(tag, "^%s*([%w%-]+)")
            if name == "path" then
                local d = svgAttr(tag, "d")
                if d then
                    for _, s in ipairs(parsePath(d)) do
                        table.insert(strokes, s)
                    end
                end
            elseif name == "circle" then
                local ccx = tonumber(svgAttr(tag, "cx") or "0") or 0
                local ccy = tonumber(svgAttr(tag, "cy") or "0") or 0
                local r = tonumber(svgAttr(tag, "r") or "0") or 0
                if r > 0 then
                    strokes[#strokes + 1] = ellipsePoints(ccx, ccy, r, r, 18)
                end
            elseif name == "ellipse" then
                local ccx = tonumber(svgAttr(tag, "cx") or "0") or 0
                local ccy = tonumber(svgAttr(tag, "cy") or "0") or 0
                local rx = tonumber(svgAttr(tag, "rx") or "0") or 0
                local ry = tonumber(svgAttr(tag, "ry") or "0") or 0
                if rx > 0 and ry > 0 then
                    strokes[#strokes + 1] = ellipsePoints(ccx, ccy, rx, ry, 20)
                end
            elseif name == "rect" then
                local x = tonumber(svgAttr(tag, "x") or "0") or 0
                local y = tonumber(svgAttr(tag, "y") or "0") or 0
                local w = tonumber(svgAttr(tag, "width") or "0") or 0
                local h = tonumber(svgAttr(tag, "height") or "0") or 0
                if w > 0 and h > 0 then
                    strokes[#strokes + 1] = {
                        { x, y }, { x + w, y }, { x + w, y + h }, { x, y + h }, { x, y },
                    }
                end
            elseif name == "line" then
                local x1 = tonumber(svgAttr(tag, "x1") or "0") or 0
                local y1 = tonumber(svgAttr(tag, "y1") or "0") or 0
                local x2 = tonumber(svgAttr(tag, "x2") or "0") or 0
                local y2 = tonumber(svgAttr(tag, "y2") or "0") or 0
                strokes[#strokes + 1] = { { x1, y1 }, { x2, y2 } }
            elseif name == "polyline" or name == "polygon" then
                local pts = svgAttr(tag, "points")
                if pts then
                    local seq = {}
                    for x, y in string.gmatch(pts, "([%-%d%.]+)[, ]+([%-%d%.]+)") do
                        table.insert(seq, { tonumber(x), tonumber(y) })
                    end
                    if name == "polygon" and #seq > 1 then
                        table.insert(seq, { seq[1][1], seq[1][2] })
                    end
                    if #seq > 1 then strokes[#strokes + 1] = seq end
                end
            end
        end
    end)
    if not ok or #strokes == 0 then return nil end
    return strokes
end

function Icon.strokes(name)
    local cached = Icon.cache[name]
    if cached ~= nil then return cached or nil end
    local markup = IconData[name]
    local parsed = markup and parseMarkup(markup) or nil
    Icon.cache[name] = parsed or false
    return parsed
end

function Icon.refreshFromCDN()
    if Icon.cdnTried then return 0, "Icons were already refreshed once this session." end
    Icon.cdnTried = true
    local got = 0
    for name, markup in pairs(IconData) do
        local ok, body = pcall(function()
            return game:HttpGet(string.format(ICON_CDN, name))
        end)
        if ok and type(body) == "string" and string.find(body, "<svg", 1, true) then
            local inner = string.match(body, "<svg[^>]*>(.*)</svg>")
            local parsed = inner and parseMarkup(inner) or nil
            if parsed then
                Icon.cache[name] = parsed
                IconData[name] = inner
                got = got + 1
            end
        end
    end
    if got > 0 then
        return got, string.format("Reloaded %d icons from Lucide online.", got)
    end
    return 0, "Online icon fetch failed. The built-in Lucide set stays in use."
end

function Icon.draw(parent, name, size, color, zIndex)
    local holder = Instance.new("Frame")
    holder.Name = "Icon_" .. tostring(name)
    holder.BackgroundTransparency = 1
    holder.BorderSizePixel = 0
    holder.Size = UDim2.fromOffset(size, size)
    holder.ZIndex = zIndex or 1
    holder.ClipsDescendants = false

    local strokes = Icon.strokes(name)
    if not strokes then
        local fallback = Instance.new("TextLabel")
        fallback.BackgroundTransparency = 1
        fallback.Size = UDim2.fromScale(1, 1)
        fallback.Font = Enum.Font.GothamMedium
        fallback.TextSize = math.floor(size * 0.66)
        fallback.TextColor3 = color
        fallback.Text = string.upper(string.sub(tostring(name), 1, 1))
        fallback.ZIndex = holder.ZIndex
        fallback.Parent = holder
        return holder
    end

    local pad = size * 0.12
    local scale = (size - pad * 2) / 24
    local thickness = math.max(1, size * 0.095)
    for _, stroke in ipairs(strokes) do
        for k = 2, #stroke do
            local x1, y1 = stroke[k - 1][1], stroke[k - 1][2]
            local x2, y2 = stroke[k][1], stroke[k][2]
            local dx, dy = (x2 - x1) * scale, (y2 - y1) * scale
            if math.abs(dx) > 0.05 or math.abs(dy) > 0.05 then
                local seg = Instance.new("Frame")
                seg.BackgroundColor3 = color
                seg.BorderSizePixel = 0
                seg.AnchorPoint = Vector2.new(0.5, 0.5)
                seg.Position = UDim2.fromOffset(pad + (x1 + x2) / 2 * scale, pad + (y1 + y2) / 2 * scale)
                seg.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy) + thickness * 0.5, thickness)
                seg.Rotation = math.deg(math.atan2(dy, dx))
                seg.ZIndex = holder.ZIndex
                seg.Parent = holder
            end
        end
    end
    return holder
end
-- ==================================================================
-- UI — Delta-style dark shell, responsive, touch first.
-- No gradients, no glow, no neon. Rounded panels, light accent.
-- ==================================================================
local UI = {
    pages = {},
    tabs = {},
    tabOrder = {},
    activeTab = nil,
    dirty = {},
    scale = 1,
    landscape = false,
    mounted = false,
}

UI.theme = {
    bg = Color3.fromRGB(15, 16, 18),
    panel = Color3.fromRGB(22, 23, 26),
    panel2 = Color3.fromRGB(27, 29, 33),
    control = Color3.fromRGB(32, 34, 38),
    controlHover = Color3.fromRGB(39, 42, 47),
    border = Color3.fromRGB(42, 45, 50),
    text = Color3.fromRGB(234, 236, 239),
    dim = Color3.fromRGB(144, 149, 156),
    accent = Color3.fromRGB(233, 236, 240),
    accentInk = Color3.fromRGB(17, 18, 20),
    ok = Color3.fromRGB(137, 190, 150),
    warn = Color3.fromRGB(222, 188, 120),
    danger = Color3.fromRGB(219, 130, 130),
    radius = 10,
}

local T = UI.theme
local TOUCH = 46

local function new(class, props, parent)
    local obj = Instance.new(class)
    for k, v in pairs(props or {}) do
        obj[k] = v
    end
    if parent then obj.Parent = parent end
    return obj
end

local function round(obj, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius or T.radius)
    corner.Parent = obj
    return corner
end

local function stroke(obj, color, thickness)
    local line = Instance.new("UIStroke")
    line.Color = color or T.border
    line.Thickness = thickness or 1
    line.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    line.Parent = obj
    return line
end

local function textLabel(parent, props)
    props = props or {}
    props.BackgroundTransparency = props.BackgroundTransparency or 1
    local label = new("TextLabel", props, parent)
    return label
end

-- ==================================================================
-- TOAST + STATUS
-- ==================================================================
function UI.notify(message, kind)
    message = tostring(message or "")
    Hub.logLine(message)
    if not UI.toast or not UI.toast.Parent then return end
    local color = T.text
    if kind == "ok" then color = T.ok end
    if kind == "warn" then color = T.warn end
    if kind == "error" then color = T.danger end
    UI.toastLabel.TextColor3 = color
    UI.toastLabel.Text = message
    UI.toast.Visible = true
    if UI.toastToken then
        UI.toastToken = UI.toastToken + 1
    else
        UI.toastToken = 1
    end
    local token = UI.toastToken
    task.delay(3.2, function()
        if UI.toastToken == token and UI.toast then
            UI.toast.Visible = false
        end
    end)
end

function UI.updateStatus()
    if not UI.statusSpy then return end
    local spy = Spy and Spy.enabled
    UI.statusSpy.Text = spy and "Spy on" or "Spy off"
    UI.statusSpy.TextColor3 = spy and T.ok or T.dim
    UI.statusDot.BackgroundColor3 = spy and T.ok or T.dim
    UI.statusCalls.Text = string.format("%d calls", Spy and Spy.count or 0)
    local n = Targets and Targets.count() or 0
    UI.statusTargets.Text = string.format("%d targets", n)
    if UI.homeRefresh then pcall(UI.homeRefresh) end
end

-- ==================================================================
-- FLOW / STACK / CARD
-- ==================================================================
local function stack(parent, padding)
    local frame = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Vertical
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 8)
    layout.Parent = frame
    if padding then
        local p = Instance.new("UIPadding")
        p.PaddingLeft = UDim.new(0, padding)
        p.PaddingRight = UDim.new(0, padding)
        p.Parent = frame
    end
    return frame
end

-- Flow: a grid that reflows 1..4 columns from its real width.
function UI.flow(parent, opts)
    opts = opts or {}
    local cellH = opts.cellHeight or TOUCH
    local minW = opts.minCellWidth or 132
    local gap = opts.gap or 8
    local container = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, cellH),
    }, parent)
    local children = {}
    local api = { frame = container }

    function api.arrange()
        local width = container.AbsoluteSize.X
        if width <= 0 then return end
        local cols = math.max(1, math.floor((width + gap) / (minW + gap)))
        if opts.maxColumns then cols = math.min(cols, opts.maxColumns) end
        local cellW = (width - gap * (cols - 1)) / cols
        local rows = math.ceil(math.max(#children, 1) / cols)
        for index, child in ipairs(children) do
            local col = (index - 1) % cols
            local row = math.floor((index - 1) / cols)
            child.Position = UDim2.fromOffset(col * (cellW + gap), row * (cellH + gap))
            child.Size = UDim2.fromOffset(cellW, cellH)
        end
        container.Size = UDim2.new(1, 0, 0, rows * cellH + (rows - 1) * gap)
    end

    function api.add(child)
        child.Parent = container
        table.insert(children, child)
        api.arrange()
        return child
    end

    container:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        api.arrange()
    end)
    task.defer(api.arrange)
    return api
end

function UI.card(parent, title, subtitle)
    local card = new("Frame", {
        BackgroundColor3 = T.panel,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        ClipsDescendants = false,
    }, parent)
    round(card, 12)
    stroke(card, T.border, 1)
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 12)
    pad.PaddingRight = UDim.new(0, 12)
    pad.PaddingTop = UDim.new(0, 12)
    pad.PaddingBottom = UDim.new(0, 12)
    pad.Parent = card

    local wrap = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, card)
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Vertical
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 8)
    layout.Parent = wrap

    if title then
        local head = new("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 22),
            LayoutOrder = 0,
        }, wrap)
        textLabel(head, {
            Size = UDim2.new(1, -100, 0, 22),
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextColor3 = T.text,
            TextXAlignment = Enum.TextXAlignment.Left,
            Text = title,
            TextTruncate = Enum.TextTruncate.AtEnd,
        })
        if subtitle then
            textLabel(head, {
                Size = UDim2.fromOffset(96, 22),
                Position = UDim2.new(1, -96, 0, 0),
                Font = Enum.Font.Gotham,
                TextSize = 10,
                TextColor3 = T.dim,
                TextXAlignment = Enum.TextXAlignment.Right,
                Text = subtitle,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })
        end
    end

    return card, wrap
end

-- ==================================================================
-- BUTTONS / TOGGLES / SLIDERS / INPUTS
-- ==================================================================
function UI.button(parent, opts)
    opts = opts or {}
    local variant = opts.variant or "default"
    local bg = T.control
    local fg = T.text
    local border = T.border
    if variant == "primary" then
        bg = T.accent
        fg = T.accentInk
        border = T.accent
    elseif variant == "danger" then
        bg = T.control
        fg = T.danger
    elseif variant == "ghost" then
        bg = T.panel2
        fg = T.dim
    end
    local button = new("TextButton", {
        BackgroundColor3 = bg,
        AutoButtonColor = false,
        Text = "",
        Size = opts.size or UDim2.new(1, 0, 0, opts.height or TOUCH),
        LayoutOrder = opts.order or 0,
        ClipsDescendants = true,
    }, parent)
    round(button, 9)
    stroke(button, border, 1)

    local hasIcon = opts.icon ~= nil
    local iconSize = 18
    if hasIcon then
        local icon = Icon.draw(button, opts.icon, iconSize, fg, 2)
        icon.AnchorPoint = Vector2.new(0, 0.5)
        icon.Position = UDim2.new(0, 12, 0.5, 0)
    end
    local label = textLabel(button, {
        Size = UDim2.new(1, hasIcon and -38 or -16, 1, 0),
        Position = UDim2.new(0, hasIcon and 36 or 0, 0, 0),
        Font = Enum.Font.GothamMedium,
        TextSize = opts.textSize or 12,
        TextColor3 = fg,
        TextXAlignment = hasIcon and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
        Text = opts.text or "Button",
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 2,
    })
    if opts.align == "left" then
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Position = UDim2.new(0, hasIcon and 36 or 12, 0, 0)
    end

    button.MouseEnter:Connect(function()
        if variant ~= "primary" then button.BackgroundColor3 = T.controlHover end
    end)
    button.MouseLeave:Connect(function()
        button.BackgroundColor3 = bg
    end)
    button.MouseButton1Click:Connect(function()
        if opts.onClick then
            local ok, err = pcall(opts.onClick)
            if not ok then UI.notify("Button error: " .. tostring(err), "error") end
        end
    end)
    return button, label
end

function UI.toggle(parent, opts)
    opts = opts or {}
    local value = opts.value and true or false
    local row = new("TextButton", {
        BackgroundColor3 = T.panel2,
        AutoButtonColor = false,
        Text = "",
        Size = UDim2.new(1, 0, 0, 48),
        LayoutOrder = opts.order or 0,
        ClipsDescendants = true,
    }, parent)
    round(row, 9)
    stroke(row, T.border, 1)

    local iconSize = 18
    local labelX = 12
    if opts.icon then
        local icon = Icon.draw(row, opts.icon, iconSize, T.dim, 2)
        icon.AnchorPoint = Vector2.new(0, 0.5)
        icon.Position = UDim2.new(0, 12, 0.5, 0)
        labelX = 38
    end

    textLabel(row, {
        Size = UDim2.new(1, -labelX - 70, 1, 0),
        Position = UDim2.new(0, labelX, 0, 0),
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = opts.text or "Toggle",
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 2,
    })

    local track = new("Frame", {
        Size = UDim2.fromOffset(38, 21),
        Position = UDim2.new(1, -12, 0.5, 0),
        AnchorPoint = Vector2.new(1, 0.5),
        BackgroundColor3 = T.control,
        ZIndex = 2,
    }, row)
    round(track, 11)
    stroke(track, T.border, 1)

    local knob = new("Frame", {
        Size = UDim2.fromOffset(15, 15),
        Position = UDim2.new(0, 3, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        BackgroundColor3 = T.dim,
        ZIndex = 3,
    }, track)
    round(knob, 8)

    local function paint(on)
        track.BackgroundColor3 = on and T.accent or T.control
        knob.BackgroundColor3 = on and T.accentInk or T.dim
        TweenService:Create(knob, TweenInfo.new(0.12, Enum.EasingStyle.Quad), {
            Position = UDim2.new(0, on and 20 or 3, 0.5, 0),
        }):Play()
    end

    local api = {}
    function api.get()
        return value
    end
    function api.set(on, silent)
        value = on and true or false
        paint(value)
        if not silent and opts.onChange then
            local ok, err = pcall(opts.onChange, value)
            if not ok then UI.notify("Toggle error: " .. tostring(err), "error") end
        end
    end

    row.MouseButton1Click:Connect(function()
        api.set(not value)
    end)
    paint(value)
    return api
end

function UI.slider(parent, opts)
    opts = opts or {}
    local minV = opts.min or 0
    local maxV = opts.max or 100
    local step = opts.step or 1
    local value = clamp(opts.value or minV, minV, maxV)
    local height = opts.height or 58

    local wrap = new("Frame", {
        BackgroundColor3 = T.panel2,
        Size = UDim2.new(1, 0, 0, height),
        LayoutOrder = opts.order or 0,
    }, parent)
    round(wrap, 9)
    stroke(wrap, T.border, 1)

    local label = textLabel(wrap, {
        Size = UDim2.new(1, -96, 0, 22),
        Position = UDim2.new(0, 12, 0, 5),
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = opts.text or "Slider",
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local valueLabel = textLabel(wrap, {
        Size = UDim2.fromOffset(80, 22),
        Position = UDim2.new(1, -92, 0, 5),
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = tostring(value),
    })

    local hit = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -24, 0, 28),
        Position = UDim2.new(0, 12, 1, -30),
    }, wrap)
    local track = new("Frame", {
        Size = UDim2.new(1, 0, 0, 4),
        Position = UDim2.new(0, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        BackgroundColor3 = T.control,
    }, hit)
    round(track, 3)
    local fill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = T.accent,
    }, track)
    round(fill, 3)
    local knob = new("Frame", {
        Size = UDim2.fromOffset(14, 14),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BackgroundColor3 = T.accent,
        BorderSizePixel = 0,
    }, hit)
    round(knob, 8)

    local dragging = false
    local api = {}

    local function paint()
        local alpha = (maxV > minV) and ((value - minV) / (maxV - minV)) or 0
        alpha = clamp(alpha, 0, 1)
        fill.Size = UDim2.new(alpha, 0, 1, 0)
        knob.Position = UDim2.new(alpha, 0, 0.5, 0)
        valueLabel.Text = opts.format and opts.format(value) or tostring(value)
    end

    function api.get()
        return value
    end

    function api.set(v, silent)
        v = tonumber(v) or minV
        v = clamp(v, minV, maxV)
        if step > 0 then
            v = minV + math.floor((v - minV) / step + 0.5) * step
            v = clamp(v, minV, maxV)
        end
        value = v
        paint()
        if not silent and opts.onChange then
            local ok, err = pcall(opts.onChange, value)
            if not ok then UI.notify("Slider error: " .. tostring(err), "error") end
        end
    end

    local function fromX(px)
        local width = hit.AbsoluteSize.X
        if width <= 0 then return end
        local alpha = clamp((px - hit.AbsolutePosition.X) / width, 0, 1)
        api.set(minV + (maxV - minV) * alpha)
    end

    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            fromX(input.Position.X)
        end
    end)
    local changedConn = UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
            fromX(input.Position.X)
        end
    end)
    local endConn = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)
    Hub.track(changedConn)
    Hub.track(endConn)
    paint()
    return api
end

function UI.input(parent, opts)
    opts = opts or {}
    local height = opts.height or TOUCH
    local box = new("Frame", {
        BackgroundColor3 = T.panel2,
        Size = UDim2.new(1, 0, 0, height),
        LayoutOrder = opts.order or 0,
    }, parent)
    round(box, 9)
    stroke(box, T.border, 1)

    local x = 12
    if opts.icon then
        local icon = Icon.draw(box, opts.icon, 17, T.dim, 2)
        icon.AnchorPoint = Vector2.new(0, 0.5)
        icon.Position = UDim2.new(0, 12, 0.5, 0)
        x = 38
    end

    local textBox = new("TextBox", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -x - 12, 1, 0),
        Position = UDim2.new(0, x, 0, 0),
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = T.text,
        PlaceholderColor3 = T.dim,
        PlaceholderText = opts.placeholder or "Type here",
        Text = opts.value or "",
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
        ZIndex = 2,
    }, box)
    local api = {}
    function api.get()
        return trim(textBox.Text)
    end
    function api.set(v, silent)
        textBox.Text = tostring(v or "")
        if not silent and opts.onChange then pcall(opts.onChange, api.get()) end
    end
    textBox.FocusLost:Connect(function()
        if opts.onSubmit then
            local ok, err = pcall(opts.onSubmit, api.get())
            if not ok then UI.notify("Input error: " .. tostring(err), "error") end
        end
    end)
    return api, textBox
end

-- ==================================================================
-- SEARCH + LIST + CONSOLE
-- ==================================================================
function UI.search(parent, placeholder, onChange)
    local box, textBox = UI.input(parent, {
        placeholder = placeholder or "Search",
        icon = "search",
        height = TOUCH,
    })
    local token = 0
    textBox:GetPropertyChangedSignal("Text"):Connect(function()
        token = token + 1
        local mine = token
        task.delay(0.15, function()
            if mine == token then
                local ok, err = pcall(onChange, trim(textBox.Text))
                if not ok then UI.notify("Search error: " .. tostring(err), "error") end
            end
        end)
    end)
    return box, textBox
end

UI.list = function(parent, height)
    local frame = new("ScrollingFrame", {
        BackgroundColor3 = T.bg,
        Size = UDim2.new(1, 0, 0, height or 220),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = T.dim,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, parent)
    round(frame, 8)
    stroke(frame, T.border, 1)
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 4)
    pad.PaddingRight = UDim.new(0, 4)
    pad.PaddingTop = UDim.new(0, 4)
    pad.PaddingBottom = UDim.new(0, 4)
    pad.Parent = frame
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Vertical
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 2)
    layout.Parent = frame
    local api = { frame = frame, rows = 0 }
    function api.clear()
        for _, child in ipairs(frame:GetChildren()) do
            if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
                child:Destroy()
            end
        end
        api.rows = 0
    end
    function api.row(text, onClick, opts)
        opts = opts or {}
        local row = new("TextButton", {
            BackgroundColor3 = opts.highlight and T.panel2 or T.bg,
            AutoButtonColor = false,
            Text = "",
            Size = UDim2.new(1, 0, 0, opts.height or 40),
            LayoutOrder = api.rows + 1,
            ClipsDescendants = true,
        }, frame)
        round(row, 6)
        local label = new("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -12, 1, 0),
            Position = UDim2.new(0, 8, 0, 0),
            Font = opts.mono and Enum.Font.Code or Enum.Font.Gotham,
            TextSize = opts.textSize or 11,
            TextColor3 = opts.color or T.text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Text = text,
            ZIndex = 2,
        }, row)
        api.rows = api.rows + 1
        if onClick then
            row.MouseButton1Click:Connect(function()
                local ok, err = pcall(onClick)
                if not ok then UI.notify("List error: " .. tostring(err), "error") end
            end)
        end
        return row, label
    end
    function api.empty(text)
        api.row(text or "Nothing here yet.", nil, { color = T.dim, highlight = false })
    end
    return api
end

function UI.console(parent, height, readOnly)
    local box = new("TextBox", {
        BackgroundColor3 = T.bg,
        Size = UDim2.new(1, 0, 0, height or 160),
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        MultiLine = true,
        ClearTextOnFocus = false,
        TextEditable = not readOnly,
        Text = "",
        ClipsDescendants = true,
    }, parent)
    round(box, 8)
    stroke(box, T.border, 1)
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 8)
    pad.PaddingRight = UDim.new(0, 8)
    pad.PaddingTop = UDim.new(0, 8)
    pad.PaddingBottom = UDim.new(0, 8)
    pad.Parent = box
    return box
end

-- ==================================================================
-- SHELL
-- ==================================================================
local function computeScale(viewport)
    return clamp(math.min(viewport.X / 390, viewport.Y / 720), 0.95, 1.15)
end

local function clampWindow(gui)
    local camera = Workspace.CurrentCamera
    if not camera then return end
    local vp = camera.ViewportSize
    if vp.X <= 0 or vp.Y <= 0 then return end
    local pos = gui.Position
    local size = gui.AbsoluteSize
    local x = clamp(pos.X.Offset, 2, math.max(2, vp.X - size.X - 2))
    local y = clamp(pos.Y.Offset, 2, math.max(2, vp.Y - size.Y - 2))
    gui.Position = UDim2.fromOffset(x, y)
end

function UI.makeDraggable(frame, handle)
    local dragging = false
    local startInput, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            startInput = input.Position
            startPos = frame.Position
        end
    end)
    local conn = UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - startInput
            frame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
    local endConn = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
    Hub.track(conn)
    Hub.track(endConn)
end

function UI.setWindowOpen(open)
    if not UI.window then return end
    UI.windowOpen = open
    UI.window.Visible = open
    if UI.floating then UI.floating.Visible = not open end
    if open then
        UI.layoutAll()
    end
end

function UI.setCollapsed(collapsed)
    if not UI.window then return end
    UI.collapsed = collapsed
    UI.header.Visible = true
    UI.body.Visible = not collapsed
    UI.statusBar.Visible = not collapsed
    local width = UI.window.Size.X
    UI.window.Size = UDim2.new(width.Scale, width.Offset, 0, collapsed and 50 or UI.expandedHeight)
    if not collapsed then
        task.defer(UI.layoutAll)
    else
        task.defer(clampWindow, UI.window)
    end
end

local function buildTabButton(parent, id, label, icon, horizontal)
    local button = new("TextButton", {
        BackgroundColor3 = T.panel,
        AutoButtonColor = false,
        Text = "",
        Size = horizontal and UDim2.fromOffset(86, 46) or UDim2.new(1, 0, 0, 44),
        LayoutOrder = UI.tabOrder[id] or 0,
        ClipsDescendants = true,
    }, parent)
    round(button, 8)
    local line = stroke(button, T.border, 1)
    line.Transparency = 1

    local iconHolder = Icon.draw(button, icon, 18, T.dim, 2)
    if horizontal then
        iconHolder.AnchorPoint = Vector2.new(0.5, 0)
        iconHolder.Position = UDim2.new(0.5, 0, 0, 5)
    else
        iconHolder.AnchorPoint = Vector2.new(0, 0.5)
        iconHolder.Position = UDim2.new(0, 11, 0.5, 0)
    end

    local nameLabel = textLabel(button, {
        Size = horizontal and UDim2.new(1, 0, 0, 13) or UDim2.new(1, -36, 1, 0),
        Position = horizontal and UDim2.new(0, 0, 1, -16) or UDim2.new(0, 36, 0, 0),
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextColor3 = T.dim,
        TextXAlignment = horizontal and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left,
        Text = label,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 2,
    })

    local tab = {
        id = id,
        button = button,
        label = nameLabel,
        icon = iconHolder,
        line = line,
    }

    local function paint(active)
        button.BackgroundColor3 = active and T.control or T.panel
        nameLabel.TextColor3 = active and T.text or T.dim
        line.Transparency = active and 0 or 1
        line.Color = T.border
    end
    tab.paint = paint
    paint(false)

    button.MouseButton1Click:Connect(function()
        UI.showTab(id)
    end)
    return tab
end

function UI.showTab(id)
    if not UI.pages[id] then return end
    UI.activeTab = id
    for pageId, page in pairs(UI.pages) do
        page.Visible = (pageId == id)
    end
    for tabId, tab in pairs(UI.tabs) do
        tab.paint(tabId == id)
    end
    local page = UI.pages[id]
    if page and UI.dirty[id] then
        UI.dirty[id] = false
    end
    if UI.reflow and UI.reflow[id] then
        task.defer(UI.reflow[id])
    end
end

function UI.page(id)
    local page = new("ScrollingFrame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = T.dim,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Visible = false,
        BorderSizePixel = 0,
    }, UI.content)
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 12)
    pad.PaddingRight = UDim.new(0, 12)
    pad.PaddingTop = UDim.new(0, 10)
    pad.PaddingBottom = UDim.new(0, 14)
    pad.Parent = page
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Vertical
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 10)
    layout.Parent = page
    UI.pages[id] = page
    return page
end

function UI.rebuildNav()
    local isLandscape = UI.landscape
    if UI.rail then
        UI.rail.Visible = isLandscape
    end
    if UI.strip then
        UI.strip.Visible = not isLandscape
    end
end

function UI.layoutAll()
    if not UI.window then return end
    local camera = Workspace.CurrentCamera
    if not camera then return end
    local viewport = camera.ViewportSize
    if viewport.X <= 0 or viewport.Y <= 0 then return end

    UI.scale = computeScale(viewport)
    if UI.scaleObj then
        UI.scaleObj.Scale = UI.scale
    end
    local logical = Vector2.new(viewport.X / UI.scale, viewport.Y / UI.scale)
    local landscape = logical.X > logical.Y and logical.X >= 520
    UI.landscape = landscape

    local width, height
    if landscape then
        width = clamp(logical.X - 24, 520, 760)
        height = clamp(logical.Y - 20, 320, 520)
    else
        width = clamp(logical.X - 16, 292, 430)
        height = clamp(logical.Y - 26, 380, 660)
    end
    UI.expandedHeight = height
    UI.window.Size = UDim2.new(0, width, 0, UI.collapsed and 50 or height)

    UI.rail.Size = UDim2.new(0, 128, 1, 0)
    UI.rail.Visible = landscape
    UI.strip.Visible = not landscape
    if landscape then
        UI.content.Position = UDim2.new(0, 128, 0, 0)
        UI.content.Size = UDim2.new(1, -128, 1, 0)
    else
        UI.content.Position = UDim2.new(0, 0, 0, 56)
        UI.content.Size = UDim2.new(1, 0, 1, -56)
    end

    if not UI.placed then
        UI.placed = true
        UI.window.Position = UDim2.fromOffset(
            math.floor((viewport.X - width * UI.scale) / 2),
            math.floor((viewport.Y - height * UI.scale) / 2)
        )
    end
    clampWindow(UI.window)
    UI.windowPos = UI.window.Position

    for id, page in pairs(UI.pages) do
        page.Size = UDim2.new(1, 0, 1, 0)
        if UI.reflow and UI.reflow[id] then
            task.defer(UI.reflow[id])
        end
    end
    if UI.onLayout then
        pcall(UI.onLayout)
    end
    UI.updateStatus()
end

function UI.mount()
    if UI.mounted then return end
    UI.mounted = true

    if Hub.gui then pcall(function() Hub.gui:Destroy() end) end
    local gui = new("ScreenGui", {
        Name = "UniversalCheatHub",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 1000,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })
    local parented = pcall(function() gui.Parent = game:GetService("CoreGui") end)
    if not parented then
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
            or LocalPlayer:WaitForChild("PlayerGui", 5)
        if playerGui then gui.Parent = playerGui end
    end
    Hub.gui = gui

    local window = new("Frame", {
        Name = "Window",
        BackgroundColor3 = T.bg,
        Size = UDim2.fromOffset(360, 600),
        Position = UDim2.fromOffset(12, 12),
        ClipsDescendants = true,
        BorderSizePixel = 0,
    }, gui)
    round(window, 14)
    stroke(window, T.border, 1)
    UI.window = window

    local uiScale = new("UIScale", { Scale = 1 }, window)
    UI.scaleObj = uiScale

    local header = new("Frame", {
        Name = "Header",
        BackgroundColor3 = T.panel,
        Size = UDim2.new(1, 0, 0, 50),
        BorderSizePixel = 0,
    }, window)
    UI.header = header

    local mark = new("Frame", {
        BackgroundColor3 = T.control,
        Size = UDim2.fromOffset(30, 30),
        Position = UDim2.new(0, 12, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
    }, header)
    round(mark, 8)
    local markIcon = Icon.draw(mark, "terminal", 17, T.accent, 2)
    markIcon.AnchorPoint = Vector2.new(0.5, 0.5)
    markIcon.Position = UDim2.new(0.5, 0, 0.5, 0)

    local title = textLabel(header, {
        Size = UDim2.new(1, -220, 0, 18),
        Position = UDim2.new(0, 52, 0, 8),
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "UNIVERSAL HUB",
    })
    local subtitle = textLabel(header, {
        Size = UDim2.new(1, -220, 0, 14),
        Position = UDim2.new(0, 52, 0, 26),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = T.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "v" .. CONFIG.version .. " - recon, spy, generic farm",
    })

    local function headerButton(iconName, rightOffset, onClick)
        local button = new("TextButton", {
            BackgroundColor3 = T.control,
            AutoButtonColor = false,
            Text = "",
            Size = UDim2.fromOffset(38, 38),
            Position = UDim2.new(1, rightOffset, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
        }, header)
        round(button, 8)
        local icon = Icon.draw(button, iconName, 17, T.dim, 2)
        icon.AnchorPoint = Vector2.new(0.5, 0.5)
        icon.Position = UDim2.new(0.5, 0, 0.5, 0)
        button.MouseEnter:Connect(function() button.BackgroundColor3 = T.controlHover end)
        button.MouseLeave:Connect(function() button.BackgroundColor3 = T.control end)
        button.MouseButton1Click:Connect(function()
            local ok, err = pcall(onClick)
            if not ok then UI.notify("Header error: " .. tostring(err), "error") end
        end)
        return button
    end

    headerButton("copy", -50, function()
        Hub.copyDump()
    end)
    headerButton("minus", -94, function()
        UI.setCollapsed(not UI.collapsed)
    end)
    headerButton("x", -138, function()
        UI.setWindowOpen(false)
    end)

    local body = new("Frame", {
        Name = "Body",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, -80),
        Position = UDim2.new(0, 0, 0, 50),
    }, window)
    UI.body = body

    -- Landscape rail (vertical, scrolls)
    local rail = new("ScrollingFrame", {
        Name = "Rail",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 128, 1, -36),
        Position = UDim2.new(0, 0, 0, 0),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = T.border,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        BorderSizePixel = 0,
    }, body)
    local railPad = Instance.new("UIPadding")
    railPad.PaddingLeft = UDim.new(0, 8)
    railPad.PaddingRight = UDim.new(0, 8)
    railPad.PaddingTop = UDim.new(0, 8)
    railPad.PaddingBottom = UDim.new(0, 8)
    railPad.Parent = rail
    local railLayout = Instance.new("UIListLayout")
    railLayout.SortOrder = Enum.SortOrder.LayoutOrder
    railLayout.Padding = UDim.new(0, 4)
    railLayout.Parent = rail
    UI.rail = rail

    -- Portrait strip (horizontal, scrolls)
    local strip = new("ScrollingFrame", {
        Name = "Strip",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 54),
        Position = UDim2.new(0, 0, 0, 0),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.X,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = T.border,
        ScrollingDirection = Enum.ScrollingDirection.X,
        BorderSizePixel = 0,
    }, body)
    local stripPad = Instance.new("UIPadding")
    stripPad.PaddingLeft = UDim.new(0, 10)
    stripPad.PaddingRight = UDim.new(0, 10)
    stripPad.PaddingTop = UDim.new(0, 4)
    stripPad.Parent = strip
    local stripLayout = Instance.new("UIListLayout")
    stripLayout.FillDirection = Enum.FillDirection.Horizontal
    stripLayout.SortOrder = Enum.SortOrder.LayoutOrder
    stripLayout.Padding = UDim.new(0, 6)
    stripLayout.Parent = strip
    UI.strip = strip

    local content = new("Frame", {
        Name = "Content",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -128, 1, -36),
        Position = UDim2.new(0, 128, 0, 0),
    }, body)
    UI.content = content

    local statusBar = new("Frame", {
        Name = "StatusBar",
        BackgroundColor3 = T.panel,
        Size = UDim2.new(1, 0, 0, 30),
        Position = UDim2.new(0, 0, 1, -30),
        BorderSizePixel = 0,
    }, window)
    UI.statusBar = statusBar

    UI.statusDot = new("Frame", {
        BackgroundColor3 = T.dim,
        Size = UDim2.fromOffset(6, 6),
        Position = UDim2.new(0, 12, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
    }, statusBar)
    round(UI.statusDot, 3)

    UI.statusSpy = textLabel(statusBar, {
        Size = UDim2.fromOffset(70, 18),
        Position = UDim2.new(0, 24, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = T.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "Spy off",
    })
    UI.statusCalls = textLabel(statusBar, {
        Size = UDim2.fromOffset(90, 18),
        Position = UDim2.new(0.5, -60, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = T.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "0 calls",
    })
    UI.statusTargets = textLabel(statusBar, {
        Size = UDim2.fromOffset(80, 18),
        Position = UDim2.new(1, -12, 0.5, 0),
        AnchorPoint = Vector2.new(1, 0.5),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = T.dim,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "0 targets",
    })

    -- Toast
    local toast = new("Frame", {
        Name = "Toast",
        BackgroundColor3 = T.panel2,
        Size = UDim2.new(1, -24, 0, 34),
        Position = UDim2.new(0, 12, 1, -72),
        Visible = false,
        ClipsDescendants = true,
    }, window)
    round(toast, 8)
    stroke(toast, T.border, 1)
    UI.toast = toast
    UI.toastLabel = textLabel(toast, {
        Size = UDim2.new(1, -20, 1, 0),
        Position = UDim2.new(0, 10, 0, 0),
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "",
    })

    -- Floating toggle
    local floating = new("TextButton", {
        Name = "FloatingToggle",
        BackgroundColor3 = T.panel,
        AutoButtonColor = false,
        Text = "",
        Size = UDim2.fromOffset(46, 46),
        Position = UDim2.new(1, -60, 1, -96),
        Visible = false,
        ClipsDescendants = true,
    }, gui)
    round(floating, 14)
    stroke(floating, T.border, 1)
    local floatIcon = Icon.draw(floating, "terminal", 20, T.accent, 2)
    floatIcon.AnchorPoint = Vector2.new(0.5, 0.5)
    floatIcon.Position = UDim2.new(0.5, 0, 0.5, 0)
    floating.MouseButton1Click:Connect(function()
        UI.setWindowOpen(true)
    end)
    UI.floating = floating

    UI.makeDraggable(window, header)

    -- Build nav buttons in this order, on both bars.
    local order = UI.tabOrderList or {}
    for _, info in ipairs(order) do
        local railTab = buildTabButton(rail, info.id, info.label, info.icon, false)
        local stripTab = buildTabButton(strip, info.id, info.label, info.icon, true)
        UI.tabs[info.id] = {
            paint = function(active)
                railTab.paint(active)
                stripTab.paint(active)
            end,
        }
    end

    local camera = Workspace.CurrentCamera
    if camera then
        Hub.track(camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
            local flag = UI.resizeFlag
            if flag then return end
            UI.resizeFlag = true
            task.delay(0.15, function()
                UI.resizeFlag = false
                UI.layoutAll()
            end)
        end))
    end

    UI.layoutAll()
    UI.showTab(UI.firstTab or CONFIG.ui.startTab or "home")
    UI.updateStatus()
end
-- ==================================================================
-- TARGET FINDER (universal: any workspace model with a Humanoid)
-- ==================================================================
local friendCache = {}

local function rememberFriends()
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and friendCache[p.UserId] == nil then
            local ok, res = pcall(function()
                return LocalPlayer:IsFriendsWith(p.UserId)
            end)
            friendCache[p.UserId] = ok and res == true or false
        end
    end
end
task.spawn(function()
    pcall(rememberFriends)
end)
Hub.track(Players.PlayerAdded:Connect(function()
    task.spawn(function() pcall(rememberFriends) end)
end))
Hub.track(Players.PlayerRemoving:Connect(function(p)
    friendCache[p.UserId] = nil
end))

Targets = {}

local function humPart(hum, model)
    if not hum then return nil end
    local ok, root = pcall(function() return hum.RootPart end)
    if ok and root and root:IsA("BasePart") then return root end
    local ok2, part = pcall(function()
        return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
    end)
    if ok2 and part and part:IsA("BasePart") then return part end
    return nil
end

function Targets.isKnocked(hum)
    if not hum then return true end
    local ok, knocked = pcall(function()
        if hum.Health <= 0 then return true end
        if hum.PlatformStand then return true end
        local state = hum:GetState()
        return state == Enum.HumanoidStateType.Dead
            or state == Enum.HumanoidStateType.FallingDown
            or state == Enum.HumanoidStateType.Ragdoll
    end)
    return ok and knocked == true
end

local function shouldSkipModel(model, hum, opts)
    local selfChar = getChar()
    if model == selfChar then return true end
    if model:FindFirstChildOfClass("Humanoid") ~= hum then return true end

    local player = Players:GetPlayerFromCharacter(model)
    if player then
        if player == LocalPlayer then return true end
        if opts.ignoreFriends and friendCache[player.UserId] == true then return true end
    end
    if opts.ignoreKnocked and Targets.isKnocked(hum) then return true end
    if hum.Health <= 0 then return true end
    return false
end

function Targets.collect(radius, opts)
    opts = opts or {}
    local list = {}
    local hrp = getHRP()
    local origin = hrp and hrp.Position or Vector3.new(0, 0, 0)
    radius = tonumber(radius) or 45

    pcall(function()
        for _, hum in ipairs(Workspace:GetDescendants()) do
            if hum:IsA("Humanoid") then
                local model = hum.Parent
                if model and model:IsA("Model") then
                    if not shouldSkipModel(model, hum, opts) then
                        local part = humPart(hum, model)
                        if part then
                            local distance = (part.Position - origin).Magnitude
                            if distance <= radius then
                                table.insert(list, {
                                    model = model,
                                    hum = hum,
                                    part = part,
                                    distance = distance,
                                    name = model.Name,
                                })
                            end
                        end
                    end
                end
            end
        end
    end)

    table.sort(list, function(a, b) return a.distance < b.distance end)
    Targets.cached = #list
    Targets.lastCollect = now()
    return list
end

function Targets.nearest(radius, opts)
    return Targets.collect(radius, opts)[1]
end

function Targets.count()
    return Targets.cached or 0
end

function Targets.refreshCount(opts)
    opts = opts or { ignoreFriends = CONFIG.farm.ignoreFriends, ignoreKnocked = false }
    local ok = pcall(Targets.collect, CONFIG.farm.range, opts)
    if not ok then Targets.cached = 0 end
    return Targets.count()
end

-- ==================================================================
-- ATTACK — one remote, args built from a captured call
-- ==================================================================
Attack = {}

local function callRemote(remote, args, n)
    if not remote then return false, "no remote" end
    local ok, result = pcall(function()
        if remote:IsA("RemoteFunction") then
            return remote:InvokeServer(table.unpack(args, 1, n))
        end
        return remote:FireServer(table.unpack(args, 1, n))
    end)
    if not ok then return false, tostring(result) end
    return true
end

function Attack.remote()
    local path = trim(CONFIG.attack.path or "")
    if path == "" then return nil, "no remote" end
    local obj = resolvePath(path)
    if not isRemote(obj) then return nil, "no remote" end
    return obj
end

function Attack.argsFor(target)
    local specs = CONFIG.attack.args or {}
    local args, n = {}, 0
    for _, spec in ipairs(specs) do
        local kind = spec.kind or "nil"
        local value = nil
        if kind == "targetName" then
            value = target and target.model and target.model.Name or ""
        elseif kind == "target" then
            value = target and target.part or nil
        elseif kind == "string" then
            value = tostring(spec.value or "")
        elseif kind == "number" then
            value = tonumber(spec.value) or 0
        elseif kind == "bool" then
            value = spec.value and true or false
        else
            value = nil
        end
        n = n + 1
        args[n] = value
    end
    return args, n
end

function Attack.fire(target)
    local remote, err = Attack.remote()
    if not remote then return false, err or "no remote" end
    local args, n = Attack.argsFor(target)
    return callRemote(remote, args, n)
end

-- ==================================================================
-- SPY — hookmetamethod __namecall + OnClientEvent observers
-- ==================================================================
Spy = {
    enabled = CONFIG.spy.enabled ~= false,
    log = {},
    byKey = {},
    count = 0,
    max = CONFIG.spy.maxLog or 200,
    ignore = CONFIG.spy.ignore or {},
    observers = {},
    hooked = false,
    original = nil,
    onUpdate = nil,
    updateQueued = false,
}

function Spy.isIgnored(path)
    path = tostring(path or "")
    for _, pattern in ipairs(Spy.ignore) do
        if pattern ~= "" and string.find(string.lower(path), string.lower(pattern), 1, true) then
            return true
        end
    end
    return false
end

function Spy.queueUpdate()
    if Spy.updateQueued then return end
    Spy.updateQueued = true
    task.delay(0.35, function()
        Spy.updateQueued = false
        if Spy.onUpdate then pcall(Spy.onUpdate) end
        UI.updateStatus()
    end)
end

function Spy.record(path, method, packed, count)
    if not Spy.enabled then return end
    if Spy.isIgnored(path) then return end
    local types, raws, playerLike = {}, {}, {}
    local char = getChar()
    local n = count or (packed and packed.n) or 0
    for i = 1, n do
        local v = packed and packed[i] or nil
        local t = typeName(v)
        types[i] = t
        if t == "string" or t == "number" or t == "boolean" then
            raws[i] = v
            if t == "string" then
                playerLike[i] = (v == LocalPlayer.Name)
                    or (v == LocalPlayer.DisplayName)
                    or (char and v == char.Name)
            end
        end
    end

    local key = tostring(path) .. "|" .. tostring(method) .. "|" .. signatureOf(types)
    Spy.count = Spy.count + 1
    local entry = Spy.byKey[key]
    if entry then
        entry.count = entry.count + 1
        entry.last = now()
    else
        entry = {
            path = path,
            method = method,
            types = types,
            raw = raws,
            playerLike = playerLike,
            count = 1,
            first = now(),
            last = now(),
            key = key,
        }
        Spy.byKey[key] = entry
        table.insert(Spy.log, 1, entry)
        while #Spy.log > Spy.max do
            local drop = table.remove(Spy.log)
            if drop then Spy.byKey[drop.key] = nil end
        end
    end
    Spy.queueUpdate()
end

function Spy.attach(remote)
    if not remote or Spy.observers[remote] then return end
    local okType, isEvent = pcall(function() return remote:IsA("RemoteEvent") end)
    if not okType or not isEvent then return end
    local ok, conn = pcall(function()
        return remote.OnClientEvent:Connect(function(...)
            if not Spy.enabled then return end
            if Spy.isIgnored(pathOf(remote)) then return end
            local packed = table.pack(...)
            Spy.record(pathOf(remote), "OnClientEvent", packed, select("#", ...))
        end)
    end)
    if ok and conn then
        Spy.observers[remote] = conn
        Hub.track(conn)
    end
end

function Spy.attachAll()
    if not Spy.enabled then return end
    local attached = 0
    pcall(function()
        for _, obj in ipairs(game:GetDescendants()) do
            if obj:IsA("RemoteEvent") then
                Spy.attach(obj)
                attached = attached + 1
                if attached >= 500 then break end
                if attached % 200 == 0 then task.wait() end
            end
        end
    end)
end

function Spy.detachAll()
    for remote, conn in pairs(Spy.observers) do
        pcall(function() conn:Disconnect() end)
        Spy.observers[remote] = nil
    end
end

function Spy.installHook()
    if Spy.hooked then return true end
    if not EXEC.hookmetamethod or not EXEC.getnamecallmethod then
        Hub.logLine("No hookmetamethod here. Spy stays off; Recon and Dump still work.")
        return false
    end

    local original
    local wrapper
    wrapper = function(self, ...)
        if Spy.enabled then
            local packed = table.pack(...)
            local count = select("#", ...)
            pcall(function()
                local method = EXEC.getnamecallmethod and EXEC.getnamecallmethod()
                if method ~= "FireServer" and method ~= "InvokeServer" and method ~= "FireAllClients" then
                    return
                end
                if not isRemote(self) then return end
                Spy.record(pathOf(self), method, packed, count)
            end)
        end
        if original then
            return original(self, ...)
        end
    end

    local ok, result = pcall(EXEC.hookmetamethod, game, "__namecall", wrapper)
    if not ok or type(result) ~= "function" then
        Hub.logLine("hookmetamethod was refused: " .. tostring(result))
        return false
    end
    original = result
    Spy.original = result
    Spy.hooked = true
    return true
end

local spyDescConn = nil

function Spy.start(silent)
    Spy.enabled = true
    CONFIG.spy.enabled = true
    local hooked = Spy.installHook()
    task.spawn(function() pcall(Spy.attachAll) end)
    if not spyDescConn then
        spyDescConn = game.DescendantAdded:Connect(function(obj)
            if not Spy.enabled then return end
            if isRemote(obj) then Spy.attach(obj) end
        end)
        Hub.track(spyDescConn)
    end
    if not silent then
        if hooked then
            UI.notify("Spy on. Do a normal action in the game.", "ok")
        else
            UI.notify("Spy could not hook in this executor.", "warn")
        end
    end
    UI.updateStatus()
    return hooked
end

function Spy.stop(silent)
    Spy.enabled = false
    CONFIG.spy.enabled = false
    Spy.detachAll()
    if not silent then UI.notify("Spy off.", "warn") end
    UI.updateStatus()
end

function Spy.clear()
    table.clear(Spy.log)
    table.clear(Spy.byKey)
    Spy.count = 0
    if Spy.onUpdate then pcall(Spy.onUpdate) end
    UI.updateStatus()
end

function Spy.addIgnore(path)
    if not path or path == "" then return end
    for _, existing in ipairs(Spy.ignore) do
        if existing == path then return end
    end
    table.insert(Spy.ignore, path)
    Hub.logLine("Ignoring: " .. path)
    if Spy.onUpdate then pcall(Spy.onUpdate) end
end

function Spy.removeIgnore(path)
    for index, existing in ipairs(Spy.ignore) do
        if existing == path then
            table.remove(Spy.ignore, index)
            if Spy.onUpdate then pcall(Spy.onUpdate) end
            return
        end
    end
end

function Spy.logText()
    local lines = {
        string.format("===== REMOTE SPY LOG — %d unique / %d calls =====", #Spy.log, Spy.count),
        "path | method | arg types | count",
    }
    for index, entry in ipairs(Spy.log) do
        local preview = {}
        for i, t in ipairs(entry.types) do
            if entry.raw[i] ~= nil then
                preview[i] = shortValue(entry.raw[i])
            else
                preview[i] = "<" .. t .. ">"
            end
        end
        table.insert(lines, string.format(
            "%d. %s %s%s  %d args  x%d  %s",
            index, entry.method, entry.path, joinTypes(entry.types), #entry.types, entry.count,
            table.concat(preview, ", ")
        ))
    end
    if #Spy.log == 0 then
        table.insert(lines, "(no calls captured yet)")
    end
    return table.concat(lines, "\n")
end

function Spy.copyLog()
    copyText(Spy.logText(), "spy log")
    UI.notify("Spy log copied.", "ok")
end

-- ==================================================================
-- BUILD — captured call -> CONFIG entry
-- ==================================================================
Build = { selected = nil }

function Build.specsFromEntry(entry)
    local specs = {}
    if not entry then return specs end
    for index, t in ipairs(entry.types) do
        local raw = entry.raw[index]
        if t == "string" then
            if entry.playerLike and entry.playerLike[index] then
                specs[index] = { kind = "targetName" }
            elseif raw ~= nil and #tostring(raw) <= 48 then
                specs[index] = { kind = "string", value = tostring(raw) }
            else
                specs[index] = { kind = "targetName" }
            end
        elseif t == "number" then
            specs[index] = { kind = "number", value = tonumber(raw) or 0 }
        elseif t == "boolean" then
            specs[index] = { kind = "bool", value = raw == true }
        elseif t == "nil" then
            specs[index] = { kind = "nil" }
        else
            specs[index] = { kind = "target" }
        end
    end
    return specs
end

local function specToLua(spec)
    local kind = spec.kind or "nil"
    if kind == "string" then
        return string.format('{ kind = "string", value = "%s" }', escapeLuaString(spec.value or ""))
    elseif kind == "number" then
        return string.format('{ kind = "number", value = %s }', tostring(tonumber(spec.value) or 0))
    elseif kind == "bool" then
        return string.format('{ kind = "bool", value = %s }', spec.value and "true" or "false")
    elseif kind == "targetName" or kind == "target" then
        return string.format('{ kind = "%s" }', kind)
    end
    return '{ kind = "nil" }'
end

function Build.codeFor(path, specs, name)
    local lines = {
        string.format("%s = {", name or "attack"),
        string.format('    path = "%s",', escapeLuaString(path or "")),
    }
    if specs and #specs > 0 then
        table.insert(lines, "    args = {")
        for _, spec in ipairs(specs) do
            table.insert(lines, "        " .. specToLua(spec) .. ",")
        end
        table.insert(lines, "    },")
    else
        table.insert(lines, "    args = {},")
    end
    table.insert(lines, "},")
    return table.concat(lines, "\n")
end

function Build.codeForEntry(entry, name)
    if not entry then return "" end
    return Build.codeFor(entry.path, Build.specsFromEntry(entry), name)
end

function Build.apply(entry, name)
    if not entry then
        UI.notify("Tap a captured call in the Spy list first.", "warn")
        return false
    end
    CONFIG.attack.path = entry.path
    CONFIG.attack.args = Build.specsFromEntry(entry)
    Build.selected = entry
    if Build.onApplied then pcall(Build.onApplied) end
    Hub.logLine(string.format("Attack remote set: %s %s", entry.path, joinTypes(entry.types)))
    Hub.logLine("Argument template: " .. Build.codeForEntry(entry))
    UI.notify("Remote set for Farm and Aura.", "ok")
    return true
end

-- ==================================================================
-- FARM — nearest humanoid, generic remote, cooldown, counters
-- ==================================================================
Farm = {
    running = false,
    thread = nil,
    stats = { kills = 0, errors = 0, fires = 0, lastError = nil, lastTarget = nil },
    killed = setmetatable({}, { __mode = "k" }),
    onToggle = nil,
    onStats = nil,
}

local function farmRefresh()
    if Farm.onStats then pcall(Farm.onStats) end
    UI.updateStatus()
end

function Farm.stop(silent)
    Farm.running = false
    Farm.thread = nil
    if Farm.onToggle then pcall(Farm.onToggle, false) end
    if not silent then
        local after = Hub.probe()
        print("[FARM] stopped. kills=" .. Farm.stats.kills
            .. " fires=" .. Farm.stats.fires
            .. " errors=" .. Farm.stats.errors)
        for _, line in ipairs(Hub.probeDiff(Farm.before or {}, after)) do
            print("[FARM][after] " .. line)
        end
        UI.notify("Farm stopped. " .. Farm.stats.kills .. " kills, " .. Farm.stats.errors .. " errors.", "warn")
    end
    farmRefresh()
end

function Farm.start()
    if Farm.running then return true end
    local remote = Attack.remote()
    if not remote then
        Hub.logLine("No attack remote selected. Recon scan, Spy capture, Build apply. Farm stays off.")
        UI.notify("No attack remote yet. Farm stays off.", "warn")
        if Farm.onToggle then pcall(Farm.onToggle, false) end
        return false
    end

    Farm.running = true
    Farm.stats.kills = 0
    Farm.stats.errors = 0
    Farm.stats.fires = 0
    Farm.stats.lastError = nil
    Farm.before = Hub.probe()
    print("[FARM] started. remote=" .. CONFIG.attack.path .. " range=" .. CONFIG.farm.range)

    Farm.thread = task.spawn(function()
        while Farm.running and not Hub.unloaded do
            local ok, err = pcall(function()
                local list = Targets.collect(CONFIG.farm.range, {
                    ignoreFriends = CONFIG.farm.ignoreFriends,
                    ignoreKnocked = CONFIG.farm.ignoreKnocked,
                })
                if #list == 0 then return end
                local target = list[1]
                Farm.stats.lastTarget = target.name

                if CONFIG.farm.teleportUnder then
                    local hrp = getHRP()
                    if hrp and target.part then
                        pcall(function()
                            hrp.CFrame = target.part.CFrame * CFrame.new(0, 3, 0)
                            hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
                        end)
                        task.wait(0.05)
                    end
                end

                local fired, fireErr = Attack.fire(target)
                if fired then
                    Farm.stats.fires = Farm.stats.fires + 1
                else
                    Farm.stats.errors = Farm.stats.errors + 1
                    Farm.stats.lastError = tostring(fireErr)
                    if fireErr == "no remote" then
                        Farm.running = false
                        Hub.logLine("Attack remote disappeared. Farm stopped, hub still running.")
                        if Farm.onToggle then pcall(Farm.onToggle, false) end
                        return
                    end
                end

                task.wait(0.03)
                local hp = target.hum and target.hum.Health or 0
                if hp <= 0 and target.model and not Farm.killed[target.model] then
                    Farm.killed[target.model] = true
                    Farm.stats.kills = Farm.stats.kills + 1
                end
            end)
            if not ok then
                Farm.stats.errors = Farm.stats.errors + 1
                Farm.stats.lastError = tostring(err)
            end
            farmRefresh()
            task.wait(math.max(0.05, tonumber(CONFIG.farm.cooldown) or 0.35))
        end
        Farm.running = false
        farmRefresh()
    end)
    farmRefresh()
    return true
end

-- ==================================================================
-- AURA — rate limited, one or all targets, same attack remote
-- ==================================================================
Aura = {
    running = false,
    thread = nil,
    fires = 0,
    errors = 0,
    onToggle = nil,
    onStats = nil,
}

function Aura.stop(silent)
    Aura.running = false
    Aura.thread = nil
    if Aura.onToggle then pcall(Aura.onToggle, false) end
    if not silent then UI.notify("Aura off. " .. Aura.fires .. " hits sent.", "warn") end
    UI.updateStatus()
end

function Aura.start()
    if Aura.running then return true end
    local remote = Attack.remote()
    if not remote then
        Hub.logLine("No attack remote selected. Recon scan, Spy capture, Build apply. Aura stays off.")
        UI.notify("No attack remote yet. Aura stays off.", "warn")
        if Aura.onToggle then pcall(Aura.onToggle, false) end
        return false
    end
    Aura.running = true
    Aura.fires = 0
    Aura.errors = 0
    print("[AURA] started. remote=" .. CONFIG.attack.path .. " radius=" .. CONFIG.aura.radius)

    Aura.thread = task.spawn(function()
        while Aura.running and not Hub.unloaded do
            local interval = 1 / math.max(1, tonumber(CONFIG.aura.rate) or 8)
            local ok, err = pcall(function()
                local list = Targets.collect(CONFIG.aura.radius, {
                    ignoreFriends = CONFIG.aura.ignoreFriends,
                    ignoreKnocked = CONFIG.aura.ignoreKnocked,
                })
                if CONFIG.aura.mode == "all" then
                    for _, target in ipairs(list) do
                        local fired, fireErr = Attack.fire(target)
                        if fired then Aura.fires = Aura.fires + 1 else
                            Aura.errors = Aura.errors + 1
                            if fireErr == "no remote" then Aura.running = false; return end
                        end
                    end
                else
                    local target = list[1]
                    if target then
                        local fired, fireErr = Attack.fire(target)
                        if fired then Aura.fires = Aura.fires + 1 else
                            Aura.errors = Aura.errors + 1
                            if fireErr == "no remote" then Aura.running = false; return end
                        end
                    end
                end
            end)
            if not ok then Aura.errors = Aura.errors + 1 end
            if Aura.onStats then pcall(Aura.onStats) end
            task.wait(interval)
        end
        Aura.running = false
        UI.updateStatus()
    end)
    UI.updateStatus()
    return true
end

-- ==================================================================
-- RECON — every remote in THIS game, grouped by keyword
-- ==================================================================
local Recon = {
    remotes = {},
    groups = {},
    moduleScripts = {},
    scripts = {},
    scanning = false,
    scanned = false,
    lastScan = 0,
    suggested = nil,
    onReady = nil,
    errorText = nil,
}

Recon.groups.defs = {
    { key = "combat", words = { "attack", "combat", "fight", "damage", "weapon", "skill" } },
    { key = "hit", words = { "hit", "hits", "hitted" } },
    { key = "punch", words = { "punch", "strike", "slash", "swing", "kick" } },
    { key = "stomp", words = { "stomp", "slam", "smash", "ground" } },
    { key = "weave", words = { "weave", "dodge", "parry", "block" } },
    { key = "style", words = { "style", "stance", "form", "combo", "moveset" } },
    { key = "shop", words = { "shop", "store", "buy", "purchase", "sell" } },
    { key = "economy", words = { "coin", "gold", "gem", "cash", "money", "currency", "wallet", "credit", "token" } },
    { key = "quest", words = { "quest", "mission", "task", "objective", "reward", "claim" } },
    { key = "teleport", words = { "teleport", "warp", "travel", "zone" } },
    { key = "admin", words = { "admin", "debug", "grant", "command", "dev" } },
}

local function matchesGroup(lowerPath, def)
    for _, word in ipairs(def.words) do
        if string.find(lowerPath, word, 1, true) then
            return true
        end
    end
    return false
end

function Recon.groupKeys(path)
    local lower = string.lower(tostring(path or ""))
    local keys = {}
    for _, def in ipairs(Recon.groups.defs) do
        if matchesGroup(lower, def) then table.insert(keys, def.key) end
    end
    return keys
end

function Recon.scan(callback)
    if Recon.scanning then return end
    Recon.scanning = true
    Recon.errorText = nil
    local startedAt = now()
    task.spawn(function()
        local remotes, modules, scripts = {}, {}, {}
        local ok, err = pcall(function()
            local descendants = game:GetDescendants()
            for index, obj in ipairs(descendants) do
                local class = obj.ClassName
                if class == "RemoteEvent" or class == "RemoteFunction" then
                    table.insert(remotes, {
                        class = class,
                        path = pathOf(obj),
                        name = obj.Name,
                    })
                elseif class == "ModuleScript" then
                    table.insert(modules, pathOf(obj))
                end
                if index % 400 == 0 then task.wait() end
            end
        end)
        if not ok then Recon.errorText = tostring(err) end

        table.sort(remotes, function(a, b) return a.path < b.path end)
        table.sort(modules)

        if EXEC.getscripts then
            local okScripts, list = pcall(EXEC.getscripts)
            if okScripts and type(list) == "table" then
                for _, script in ipairs(list) do
                    local okPath, p = pcall(function() return script:GetFullName() end)
                    if okPath and p then table.insert(scripts, p) end
                end
            end
        end

        Recon.remotes = remotes
        Recon.moduleScripts = modules
        Recon.scripts = scripts
        Recon.lastScan = now()
        Recon.scanned = true
        Recon.scanning = false

        local groups = {}
        for _, def in ipairs(Recon.groups.defs) do
            groups[def.key] = {}
        end
        for _, remote in ipairs(remotes) do
            remote.groups = Recon.groupKeys(remote.path)
            for _, key in ipairs(remote.groups) do
                table.insert(groups[key], remote.path)
            end
        end
        Recon.groups.map = groups

        -- Auto suggest an attack remote: a real path, never a guessed one.
        local best, bestScore = nil, -1
        for _, remote in ipairs(remotes) do
            if remote.class == "RemoteEvent" then
                local lower = string.lower(remote.path)
                local score = 0
                if string.find(lower, "attack", 1, true) then score = score + 3 end
                if string.find(lower, "hit", 1, true) then score = score + 2 end
                if string.find(lower, "damage", 1, true) then score = score + 2 end
                if string.find(lower, "combat", 1, true) then score = score + 1 end
                if string.find(lower, "replicatedstorage", 1, true) then score = score + 1 end
                if score > bestScore or (score == bestScore and best and #remote.path < #best) then
                    best, bestScore = remote.path, score
                end
            end
        end
        Recon.suggested = (bestScore > 0) and best or nil

        print(string.format("[RECON] %d remotes, %d module scripts, %d script paths (%.2fs)",
            #remotes, #modules, #scripts, now() - startedAt))

        if Spy.enabled then
            task.spawn(function() pcall(Spy.attachAll) end)
        end
        Targets.refreshCount()
        if Recon.onReady then pcall(Recon.onReady) end
        UI.updateStatus()
        if callback then pcall(callback) end
    end)
end

function Recon.groupCount(key)
    local map = Recon.groups.map
    if not map or not map[key] then return 0 end
    return #map[key]
end

function Recon.filtered(query)
    query = string.lower(tostring(query or ""))
    local out = {}
    for _, remote in ipairs(Recon.remotes) do
        if query == "" or string.find(string.lower(remote.path), query, 1, true) then
            table.insert(out, remote)
        end
    end
    return out
end

function Recon.dumpLines()
    local lines = {}
    table.insert(lines, string.format("-- REMOTES (%d) --", #Recon.remotes))
    for _, remote in ipairs(Recon.remotes) do
        table.insert(lines, remote.class .. "  " .. remote.path
            .. (#remote.groups > 0 and ("  [" .. table.concat(remote.groups, ",") .. "]") or ""))
    end
    table.insert(lines, string.format("-- MODULESCRIPTS (%d) --", #Recon.moduleScripts))
    for _, path in ipairs(Recon.moduleScripts) do
        table.insert(lines, path)
    end
    table.insert(lines, string.format("-- MATCHED GROUPS --"))
    for _, def in ipairs(Recon.groups.defs) do
        table.insert(lines, string.format("%s (%d): %s", def.key, Recon.groupCount(def.key),
            table.concat(Recon.groups.map and Recon.groups.map[def.key] or {}, ", ")))
    end
    return lines
end
-- ==================================================================
-- MOVEMENT — speed, jump, infinite jump, fly, noclip, teleport
-- ==================================================================
Movement = {
    flyOn = false,
    flyBV = nil,
    flyBG = nil,
    flyConn = nil,
    noclipOn = false,
    noclipConn = nil,
    jumpConn = nil,
    infiniteJump = false,
    vertical = 0,
    saved = CONFIG.saved,
    onUpdate = nil,
}

local function moveInputDirection()
    local dir = Vector3.new(0, 0, 0)
    local hum = getHum()
    if hum then
        local ok, move = pcall(function() return hum.MoveDirection end)
        if ok and move then dir = move end
    end
    if dir.Magnitude < 0.1 then
        local cam = Workspace.CurrentCamera
        if cam then
            local okKeys, v = pcall(function()
                local vec = Vector3.new(0, 0, 0)
                if UserInputService:IsKeyDown(Enum.KeyCode.W) then vec = vec + cam.CFrame.LookVector end
                if UserInputService:IsKeyDown(Enum.KeyCode.S) then vec = vec - cam.CFrame.LookVector end
                if UserInputService:IsKeyDown(Enum.KeyCode.D) then vec = vec + cam.CFrame.RightVector end
                if UserInputService:IsKeyDown(Enum.KeyCode.A) then vec = vec - cam.CFrame.RightVector end
                return vec
            end)
            if okKeys and v and v.Magnitude > 0 then dir = v.Unit end
        end
    end
    if dir.Magnitude > 1 then dir = dir.Unit end
    return dir
end

function Movement.applySpeed(value)
    value = tonumber(value) or 16
    CONFIG.movement.walkSpeed = value
    local hum = getHum()
    if hum then pcall(function() hum.WalkSpeed = value end) end
    if Movement.onUpdate then pcall(Movement.onUpdate) end
end

function Movement.applyJump(value)
    value = tonumber(value) or 50
    CONFIG.movement.jumpPower = value
    local hum = getHum()
    if hum then
        pcall(function()
            hum.UseJumpPower = true
            hum.JumpPower = value
        end)
    end
    if Movement.onUpdate then pcall(Movement.onUpdate) end
end

local function humanoidDead(hum)
    local ok, state = pcall(function() return hum:GetState() end)
    return ok and state == Enum.HumanoidStateType.Dead
end

function Movement.setInfiniteJump(on)
    Movement.infiniteJump = on and true or false
    CONFIG.movement.infiniteJump = Movement.infiniteJump
    if Movement.jumpConn then
        pcall(function() Movement.jumpConn:Disconnect() end)
        Movement.jumpConn = nil
    end
    if Movement.infiniteJump then
        Movement.jumpConn = UserInputService.JumpRequest:Connect(function()
            local hum = getHum()
            if hum and not humanoidDead(hum) then
                pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
            end
        end)
        Hub.track(Movement.jumpConn)
    end
    if Movement.onUpdate then pcall(Movement.onUpdate) end
end

function Movement.setNoclip(on)
    Movement.noclipOn = on and true or false
    CONFIG.movement.noclip = Movement.noclipOn
    if Movement.noclipConn then
        pcall(function() Movement.noclipConn:Disconnect() end)
        Movement.noclipConn = nil
    end
    if Movement.noclipOn then
        Movement.noclipConn = RunService.Stepped:Connect(function()
            local ch = getChar()
            if not ch then return end
            for _, part in ipairs(ch:GetDescendants()) do
                if part:IsA("BasePart") then
                    pcall(function() part.CanCollide = false end)
                end
            end
        end)
        Hub.track(Movement.noclipConn)
    else
        local ch = getChar()
        if ch then
            for _, part in ipairs(ch:GetDescendants()) do
                if part:IsA("BasePart") then pcall(function() part.CanCollide = true end) end
            end
        end
    end
    if Movement.onUpdate then pcall(Movement.onUpdate) end
end

function Movement.setFly(on)
    on = on and true or false
    if on == Movement.flyOn then return true end
    if on then
        local hrp = getHRP()
        local hum = getHum()
        if not hrp or not hum then
            UI.notify("Fly needs a character. Respawn, then turn fly on.", "warn")
            return false
        end
        local bv = Instance.new("BodyVelocity")
        bv.Name = "UCH_FlyVelocity"
        bv.MaxForce = Vector3.new(1e6, 1e6, 1e6)
        bv.P = 1250
        bv.Velocity = Vector3.new(0, 0, 0)
        bv.Parent = hrp
        local bg = Instance.new("BodyGyro")
        bg.Name = "UCH_FlyGyro"
        bg.MaxTorque = Vector3.new(1e6, 1e6, 1e6)
        bg.P = 3000
        bg.Parent = hrp
        Movement.flyBV, Movement.flyBG = bv, bg
        Movement.flyOn = true
        CONFIG.movement.fly = true

        Movement.flyConn = RunService.RenderStepped:Connect(function()
            if not Movement.flyOn then return end
            pcall(function()
                local body = Movement.flyBV
                if not body or not body.Parent then return end
                local cam = Workspace.CurrentCamera
                local speed = tonumber(CONFIG.movement.flySpeed) or 55
                local dir = moveInputDirection()
                local up = Movement.vertical
                if UserInputService:IsKeyDown(Enum.KeyCode.Space) then up = up + 1 end
                if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then up = up - 1 end
                body.Velocity = dir * speed + Vector3.new(0, up * speed * 0.75, 0)
                if cam and Movement.flyBG then
                    Movement.flyBG.CFrame = cam.CFrame
                end
            end)
        end)
        Hub.track(Movement.flyConn)
    else
        if Movement.flyConn then
            pcall(function() Movement.flyConn:Disconnect() end)
            Movement.flyConn = nil
        end
        if Movement.flyBV then pcall(function() Movement.flyBV:Destroy() end) end
        if Movement.flyBG then pcall(function() Movement.flyBG:Destroy() end) end
        Movement.flyBV, Movement.flyBG = nil, nil
        Movement.flyOn = false
        CONFIG.movement.fly = false
        local hum = getHum()
        if hum then
            pcall(function()
                hum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end)
        end
    end
    if Movement.onUpdate then pcall(Movement.onUpdate) end
    return true
end

function Movement.teleportToMouse()
    local hrp = getHRP()
    if not hrp then
        UI.notify("No character to teleport.", "warn")
        return
    end
    local cam = Workspace.CurrentCamera
    local destination = nil

    local mouse = nil
    pcall(function() mouse = LocalPlayer:GetMouse() end)
    if cam and mouse then
        local ok, hitPart = pcall(function()
            local x, y = mouse.X, mouse.Y
            local ray = cam:ViewportPointToRay(x, y)
            local params = RaycastParams.new()
            pcall(function() params.FilterType = Enum.RaycastFilterType.Exclude end)
            local ch = getChar()
            if ch then
                local okFilter = pcall(function() params.FilterDescendantsInstances = { ch } end)
                if not okFilter then
                    pcall(function() params.FilterType = Enum.RaycastFilterType.Blacklist end)
                    pcall(function() params.FilterDescendantsInstances = { ch } end)
                end
            end
            local result = Workspace:Raycast(ray.Origin, ray.Direction * 800, params)
            if result then return result.Position end
            return nil
        end)
        destination = ok and hitPart or nil
    end

    if not destination and cam then
        local ray = cam.CFrame
        destination = ray.Position + ray.LookVector * 40
    end
    if destination then
        destination = destination + Vector3.new(0, 3, 0)
        pcall(function()
            hrp.CFrame = CFrame.new(destination)
            hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
        end)
    end
end

function Movement.saveLocation(name)
    local hrp = getHRP()
    if not hrp then
        UI.notify("No character. Cannot save this place.", "warn")
        return false
    end
    name = trim(name or "")
    if name == "" then name = "Spot " .. (#Movement.saved + 1) end
    table.insert(Movement.saved, {
        name = name,
        position = { hrp.Position.X, hrp.Position.Y, hrp.Position.Z },
    })
    if #Movement.saved > 25 then table.remove(Movement.saved, 1) end
    UI.notify("Saved: " .. name, "ok")
    if Movement.onUpdate then pcall(Movement.onUpdate) end
    return true
end

function Movement.gotoLocation(index)
    local spot = Movement.saved[index]
    if not spot or not spot.position then return end
    local hrp = getHRP()
    if not hrp then
        UI.notify("No character. Respawn, then teleport.", "warn")
        return
    end
    local p = Vector3.new(spot.position[1], spot.position[2], spot.position[3])
    pcall(function()
        hrp.CFrame = CFrame.new(p + Vector3.new(0, 3, 0))
        hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    end)
    UI.notify("Teleported to " .. tostring(spot.name), "ok")
end

function Movement.removeLocation(index)
    table.remove(Movement.saved, index)
    if Movement.onUpdate then pcall(Movement.onUpdate) end
end

function Movement.restoreAll()
    Movement.setFly(false)
    Movement.setNoclip(false)
    Movement.setInfiniteJump(false)
    Movement.vertical = 0
end

-- ==================================================================
-- GUARD — block incoming remotes, hold speed / jump / position
-- ==================================================================
Guard = {
    log = {},
    counted = 0,
    heartbeat = nil,
    lockedCFrame = nil,
    patternConn = nil,
}

function Guard.addLog(path, detail)
    table.insert(Guard.log, 1, string.format("%s  %s  %s", os.date("%H:%M:%S"), path, detail))
    while #Guard.log > 120 do table.remove(Guard.log) end
    Guard.counted = Guard.counted + 1
    if Guard.onUpdate then pcall(Guard.onUpdate) end
end

function Guard.blockRemote(remote, pattern)
    if not EXEC.getconnections then
        return 0, "getconnections missing"
    end
    local ok, conns = pcall(EXEC.getconnections, remote.OnClientEvent)
    if not ok or type(conns) ~= "table" then return 0, "no connections" end
    local count = 0
    for _, conn in ipairs(conns) do
        pcall(function()
            if type(conn.Disable) == "function" then
                conn:Disable()
            elseif type(conn.Disconnect) == "function" then
                conn:Disconnect()
            end
        end)
        count = count + 1
    end
    if count > 0 then Guard.addLog(pathOf(remote), "blocked " .. count .. " handler(s)")
    else Guard.addLog(pathOf(remote), "no handlers attached") end
    return count
end

local function scanForPattern(pattern, list)
    list = list or {}
    local found = 0
    pcall(function()
        for _, obj in ipairs(game:GetDescendants()) do
            if obj:IsA("RemoteEvent") then
                local path = pathOf(obj)
                if string.find(string.lower(path), string.lower(pattern), 1, true) then
                    table.insert(list, obj)
                    found = found + 1
                end
            end
        end
    end)
    return found, list
end

function Guard.addPattern(pattern)
    pattern = trim(pattern or "")
    if pattern == "" then
        UI.notify("Type a path part to block, like Reset.", "warn")
        return false
    end
    for _, existing in ipairs(CONFIG.guard.block) do
        if existing == pattern then
            UI.notify("Already blocked: " .. pattern, "warn")
            return false
        end
    end
    table.insert(CONFIG.guard.block, pattern)

    if not EXEC.getconnections then
        Hub.logLine("Blocking needs getconnections. This executor does not have it. List saved anyway.")
        UI.notify("No getconnections here. Block list is saved but inert.", "warn")
        if Guard.onUpdate then pcall(Guard.onUpdate) end
        return false
    end

    local found, list = scanForPattern(pattern)
    if found == 0 then
        Hub.logLine("Block rule saved: no incoming remote matches '" .. pattern .. "' right now.")
        UI.notify("No remote matches that text yet. Rule saved.", "warn")
    else
        local total = 0
        for _, remote in ipairs(list) do
            total = total + (Guard.blockRemote(remote, pattern))
        end
        UI.notify(string.format("Blocked %d handler(s) on %d remote(s).", total, found), "ok")
    end
    if Guard.onUpdate then pcall(Guard.onUpdate) end
    return true
end

function Guard.removePattern(index)
    table.remove(CONFIG.guard.block, index)
    if Guard.onUpdate then pcall(Guard.onUpdate) end
end

function Guard.setLock(kind, on)
    if kind == "speed" then
        CONFIG.guard.lockSpeed = on and true or false
    elseif kind == "jump" then
        CONFIG.guard.lockJump = on and true or false
    elseif kind == "position" then
        CONFIG.guard.lockPosition = on and true or false
        if on then
            local hrp = getHRP()
            Guard.lockedCFrame = hrp and hrp.CFrame or nil
        else
            Guard.lockedCFrame = nil
        end
    end
    if Guard.onUpdate then pcall(Guard.onUpdate) end
end

function Guard.startLoop()
    if Guard.heartbeat then return end
    Guard.heartbeat = RunService.Heartbeat:Connect(function()
        pcall(function()
            local hum = getHum()
            local hrp = getHRP()
            if CONFIG.guard.lockSpeed and hum then
                local want = tonumber(CONFIG.movement.walkSpeed) or 16
                if math.abs(hum.WalkSpeed - want) > 0.01 then hum.WalkSpeed = want end
            end
            if CONFIG.guard.lockJump and hum then
                local want = tonumber(CONFIG.movement.jumpPower) or 50
                if not hum.UseJumpPower then hum.UseJumpPower = true end
                if math.abs(hum.JumpPower - want) > 0.01 then hum.JumpPower = want end
            end
            if CONFIG.guard.lockPosition and hrp then
                if not Guard.lockedCFrame then Guard.lockedCFrame = hrp.CFrame end
                if (hrp.Position - Guard.lockedCFrame.Position).Magnitude > 2 then
                    hrp.CFrame = Guard.lockedCFrame
                    hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
                end
            end
        end)
    end)
    Hub.track(Guard.heartbeat)
end

-- Re-block new remotes that match saved rules, while guarded.
function Guard.watchNewRemotes()
    if Guard.patternConn then return end
    Guard.patternConn = game.DescendantAdded:Connect(function(obj)
        if not EXEC.getconnections then return end
        if not obj:IsA("RemoteEvent") then return end
        local path = pathOf(obj)
        if not path or path == "" then return end
        for _, pattern in ipairs(CONFIG.guard.block) do
            if string.find(string.lower(path), string.lower(pattern), 1, true) then
                Guard.blockRemote(obj, pattern)
                break
            end
        end
    end)
    Hub.track(Guard.patternConn)
end

function Guard.start()
    Guard.startLoop()
    Guard.watchNewRemotes()
end

-- ==================================================================
-- PROBE — player, economy, backpack, attributes
-- ==================================================================
Probe = { watched = {}, lastSnap = nil }

local CURRENCY_WORDS = {
    "coin", "gold", "gem", "cash", "money", "credit", "token", "point",
    "xp", "level", "shard", "buck", "bux", "diamond", "ruby", "crystal", "energy",
}

local function looksLikeCurrency(name)
    local lower = string.lower(tostring(name or ""))
    for _, word in ipairs(CURRENCY_WORDS) do
        if string.find(lower, word, 1, true) then return true end
    end
    return false
end

function Probe.snapshot()
    local snap = {
        leaderstats = {},
        attributes = {},
        character = {},
        backpack = {},
        currency = {},
    }
    pcall(function()
        local ls = LocalPlayer:FindFirstChild("leaderstats")
        if ls then
            for _, obj in ipairs(ls:GetChildren()) do
                local ok, value = pcall(function() return obj.Value end)
                if ok then
                    snap.leaderstats[obj.Name] = tostring(value)
                    if looksLikeCurrency(obj.Name) then snap.currency[obj.Name] = tostring(value) end
                end
            end
        end
        for _, attr in ipairs(LocalPlayer:GetAttributes()) do
            local ok, value = pcall(function() return LocalPlayer:GetAttribute(attr) end)
            if ok then
                snap.attributes[attr] = tostring(value)
                if looksLikeCurrency(attr) then snap.currency["attr_" .. attr] = tostring(value) end
            end
        end
        local ch = getChar()
        if ch then
            for _, obj in ipairs(ch:GetChildren()) do
                if obj:IsA("ValueBase") then
                    local ok, value = pcall(function() return obj.Value end)
                    if ok then snap.character[obj.Name] = tostring(value) end
                end
            end
            for _, attr in ipairs(ch:GetAttributes()) do
                local ok, value = pcall(function() return ch:GetAttribute(attr) end)
                if ok then snap.character["attr_" .. attr] = tostring(value) end
            end
        end
        local bag = LocalPlayer:FindFirstChildOfClass("Backpack")
        if bag then
            for _, tool in ipairs(bag:GetChildren()) do
                if tool:IsA("Tool") then table.insert(snap.backpack, tool.Name) end
            end
        end
    end)
    Probe.lastSnap = snap
    return snap
end

function Probe.flatten(snap)
    local flat = {}
    for key, value in pairs(snap.leaderstats) do flat["leaderstats." .. key] = value end
    for key, value in pairs(snap.attributes) do flat["player." .. key] = value end
    for key, value in pairs(snap.character) do flat["character." .. key] = value end
    for index, name in ipairs(snap.backpack) do flat["backpack." .. index] = name end
    return flat
end

function Probe.text()
    local snap = Probe.snapshot()
    local lines = { "===== PLAYER + ECONOMY PROBE =====" }
    table.insert(lines, "player: " .. LocalPlayer.Name .. " (" .. tostring(LocalPlayer.UserId) .. ")")
    table.insert(lines, "character: " .. pathOf(getChar()))
    local stats = LocalPlayer:FindFirstChild("leaderstats")
    table.insert(lines, "leaderstats: " .. (stats and "present" or "none"))
    for key, value in pairs(snap.leaderstats) do
        table.insert(lines, string.format("  %s = %s", key, value))
    end
    table.insert(lines, "-- attributes --")
    for key, value in pairs(snap.attributes) do
        table.insert(lines, string.format("  %s = %s", key, value))
    end
    table.insert(lines, "-- character values --")
    for key, value in pairs(snap.character) do
        table.insert(lines, string.format("  %s = %s", key, value))
    end
    table.insert(lines, "-- backpack --")
    for _, name in ipairs(snap.backpack) do table.insert(lines, name) end
    table.insert(lines, "-- currency-like --")
    for key, value in pairs(snap.currency) do
        table.insert(lines, string.format("  %s = %s", key, value))
    end
    if next(snap.currency) == nil then table.insert(lines, "  (none found)") end
    return table.concat(lines, "\n"), snap
end

function Probe.refreshWatched()
    local snap = Probe.lastSnap or Probe.snapshot()
    local flat = Probe.flatten(snap)
    Probe.watched = {}
    for key, value in pairs(flat) do
        table.insert(Probe.watched, { key = key, value = value })
    end
    table.sort(Probe.watched, function(a, b) return a.key < b.key end)
    return Probe.watched
end

-- ==================================================================
-- CONFIG STORE — one JSON file per named config set
-- ==================================================================
ConfigStore = {
    list = {},
    memory = {},
    onLoad = nil,
}

local function configPath(name)
    return CONFIG.config.folder .. "/" .. name .. ".json"
end

local function safeName(name)
    name = trim(name or "")
    name = string.gsub(name, "[^%w_%-]", "_")
    if name == "" then name = "default" end
    return name
end

local function copyArgs(list)
    local out = {}
    for index, spec in ipairs(list or {}) do
        out[index] = {
            kind = spec.kind,
            value = spec.value,
        }
    end
    return out
end

function ConfigStore.snapshot()
    return {
        version = CONFIG.version,
        attack = {
            path = CONFIG.attack.path,
            args = copyArgs(CONFIG.attack.args),
        },
        farm = {
            range = CONFIG.farm.range,
            cooldown = CONFIG.farm.cooldown,
            teleportUnder = CONFIG.farm.teleportUnder,
            ignoreFriends = CONFIG.farm.ignoreFriends,
            ignoreKnocked = CONFIG.farm.ignoreKnocked,
            mode = CONFIG.farm.mode,
        },
        aura = {
            radius = CONFIG.aura.radius,
            rate = CONFIG.aura.rate,
            ignoreFriends = CONFIG.aura.ignoreFriends,
            ignoreKnocked = CONFIG.aura.ignoreKnocked,
            mode = CONFIG.aura.mode,
        },
        movement = {
            walkSpeed = CONFIG.movement.walkSpeed,
            jumpPower = CONFIG.movement.jumpPower,
            keepSpeed = CONFIG.movement.keepSpeed,
            flySpeed = CONFIG.movement.flySpeed,
        },
        guard = {
            block = CONFIG.guard.block,
            lockSpeed = CONFIG.guard.lockSpeed,
            lockJump = CONFIG.guard.lockJump,
            lockPosition = CONFIG.guard.lockPosition,
        },
        spy = {
            ignore = CONFIG.spy.ignore,
        },
        fuzz = { path = CONFIG.fuzz.path },
        saved = Movement.saved,
    }
end

function ConfigStore.ensureFolder()
    if EXEC.makefolder then pcall(EXEC.makefolder, CONFIG.config.folder) end
end

function ConfigStore.save(name, quiet)
    name = safeName(name)
    CONFIG.config.name = name
    local data = ConfigStore.snapshot()
    local okJson, json = pcall(function() return HttpService:JSONEncode(data) end)
    if not okJson then
        UI.notify("Config encode failed.", "error")
        return false
    end
    ConfigStore.memory[name] = data
    if not EXEC.writefile then
        if not quiet then
            UI.notify("Saved in memory only. This executor has no writefile.", "warn")
        end
        ConfigStore.list = ConfigStore.memoryList()
        return true
    end
    ConfigStore.ensureFolder()
    local ok, err = pcall(EXEC.writefile, configPath(name), json)
    if not ok then
        UI.notify("Write failed: " .. tostring(err), "error")
        return false
    end
    if not quiet then UI.notify("Saved config '" .. name .. "'.", "ok") end
    ConfigStore.refreshList()
    return true
end

function ConfigStore.memoryList()
    local list = {}
    for name in pairs(ConfigStore.memory) do table.insert(list, name) end
    table.sort(list)
    return list
end

function ConfigStore.refreshList()
    local list = {}
    local seen = {}
    if EXEC.listfiles and EXEC.isfile then
        local ok, files = pcall(EXEC.listfiles, CONFIG.config.folder)
        if ok and type(files) == "table" then
            for _, file in ipairs(files) do
                local name = string.match(tostring(file), "([^/\\]+)%.json$")
                if name and not seen[name] then
                    seen[name] = true
                    table.insert(list, name)
                end
            end
        end
    end
    for name in pairs(ConfigStore.memory) do
        if not seen[name] then
            seen[name] = true
            table.insert(list, name)
        end
    end
    table.sort(list)
    ConfigStore.list = list
    return list
end

function ConfigStore.apply(data)
    if type(data) ~= "table" then return false end
    pcall(function()
        if type(data.attack) == "table" then
            CONFIG.attack.path = tostring(data.attack.path or "")
            CONFIG.attack.args = copyArgs(data.attack.args)
        end
        if type(data.farm) == "table" then
            CONFIG.farm.range = tonumber(data.farm.range) or CONFIG.farm.range
            CONFIG.farm.cooldown = tonumber(data.farm.cooldown) or CONFIG.farm.cooldown
            CONFIG.farm.teleportUnder = data.farm.teleportUnder ~= false
            CONFIG.farm.ignoreFriends = data.farm.ignoreFriends ~= false
            CONFIG.farm.ignoreKnocked = data.farm.ignoreKnocked ~= false
            CONFIG.farm.mode = tostring(data.farm.mode or CONFIG.farm.mode)
        end
        if type(data.aura) == "table" then
            CONFIG.aura.radius = tonumber(data.aura.radius) or CONFIG.aura.radius
            CONFIG.aura.rate = tonumber(data.aura.rate) or CONFIG.aura.rate
            CONFIG.aura.ignoreFriends = data.aura.ignoreFriends ~= false
            CONFIG.aura.ignoreKnocked = data.aura.ignoreKnocked ~= false
            CONFIG.aura.mode = tostring(data.aura.mode or CONFIG.aura.mode)
        end
        if type(data.movement) == "table" then
            CONFIG.movement.walkSpeed = tonumber(data.movement.walkSpeed) or CONFIG.movement.walkSpeed
            CONFIG.movement.jumpPower = tonumber(data.movement.jumpPower) or CONFIG.movement.jumpPower
            CONFIG.movement.keepSpeed = data.movement.keepSpeed == true
            CONFIG.movement.flySpeed = tonumber(data.movement.flySpeed) or CONFIG.movement.flySpeed
        end
        if type(data.guard) == "table" then
            if type(data.guard.block) == "table" then
                local list = {}
                for _, item in ipairs(data.guard.block) do
                    if type(item) == "string" and item ~= "" then table.insert(list, item) end
                end
                CONFIG.guard.block = list
            end
            CONFIG.guard.lockSpeed = data.guard.lockSpeed == true
            CONFIG.guard.lockJump = data.guard.lockJump == true
            CONFIG.guard.lockPosition = data.guard.lockPosition == true
        end
        if type(data.spy) == "table" and type(data.spy.ignore) == "table" then
            local list = {}
            for _, item in ipairs(data.spy.ignore) do
                if type(item) == "string" and item ~= "" then table.insert(list, item) end
            end
            CONFIG.spy.ignore = list
            Spy.ignore = list
        end
        if type(data.fuzz) == "table" then
            CONFIG.fuzz.path = tostring(data.fuzz.path or "")
        end
        if type(data.saved) == "table" then
            local list = {}
            for _, spot in ipairs(data.saved) do
                if type(spot) == "table" and type(spot.position) == "table" then
                    table.insert(list, {
                        name = tostring(spot.name or "Spot"),
                        position = {
                            tonumber(spot.position[1]) or 0,
                            tonumber(spot.position[2]) or 0,
                            tonumber(spot.position[3]) or 0,
                        },
                    })
                end
            end
            Movement.saved = list
        end
    end)
    return true
end

function ConfigStore.load(name, quiet)
    name = safeName(name)
    local data = nil
    if EXEC.readfile then
        local ok, body = pcall(EXEC.readfile, configPath(name))
        if ok and type(body) == "string" and body ~= "" then
            local okJson, decoded = pcall(function() return HttpService:JSONDecode(body) end)
            if okJson then
                data = decoded
            elseif not quiet then
                UI.notify("Config file is not valid JSON.", "error")
            end
        end
    end
    if not data then data = ConfigStore.memory[name] end
    if not data then
        if not quiet then UI.notify("No config named '" .. name .. "'.", "warn") end
        return false
    end
    ConfigStore.apply(data)
    CONFIG.config.name = name
    if not quiet then UI.notify("Loaded config '" .. name .. "'.", "ok") end
    if ConfigStore.onLoad then pcall(ConfigStore.onLoad) end
    return true
end

function ConfigStore.delete(name)
    name = safeName(name)
    ConfigStore.memory[name] = nil
    if EXEC.delfile then
        pcall(EXEC.delfile, configPath(name))
    end
    ConfigStore.refreshList()
    UI.notify("Deleted config '" .. name .. "'.", "warn")
end

-- ==================================================================
-- FUZZ — payload list with before/after probe
-- ==================================================================
Fuzz = { results = {} }

local function fuzzPayloads()
    return {
        { label = "empty", args = {}, n = 0 },
        { label = "nil", args = { nil }, n = 1 },
        { label = "0", args = { 0 }, n = 1 },
        { label = "-1", args = { -1 }, n = 1 },
        { label = "999999", args = { 999999 }, n = 1 },
        { label = '""', args = { "" }, n = 1 },
        { label = "true", args = { true }, n = 1 },
        { label = "false", args = { false }, n = 1 },
        { label = '"admin"', args = { "admin" }, n = 1 },
    }
end

function Fuzz.run(path, onProgress)
    path = trim(path or CONFIG.fuzz.path or "")
    if path == "" then
        UI.notify("Set a remote path for the fuzzer first.", "warn")
        return
    end
    local remote = resolvePath(path)
    if not isRemote(remote) then
        Hub.logLine("Fuzz: no remote at '" .. path .. "'. Nothing was sent.")
        UI.notify("No remote at that path. Nothing sent.", "warn")
        return
    end
    CONFIG.fuzz.path = path
    Fuzz.results = {}
    task.spawn(function()
        local before = Probe.flatten(Probe.snapshot())
        print("[FUZZ] target=" .. pathOf(remote) .. " class=" .. remote.ClassName)
        print("[FUZZ][before] currency/probe:")
        for key, value in pairs(before) do print("[FUZZ][before]   " .. key .. " = " .. value) end

        for index, payload in ipairs(fuzzPayloads()) do
            local ok, err = callRemote(remote, payload.args, payload.n)
            local after = Probe.flatten(Probe.snapshot())
            local changed = {}
            for key, value in pairs(after) do
                if before[key] ~= nil and before[key] ~= value then
                    table.insert(changed, key .. " " .. before[key] .. "->" .. value)
                elseif before[key] == nil then
                    table.insert(changed, key .. " (new) " .. value)
                end
            end
            local status = ok and "ok" or ("fail: " .. tostring(err))
            local line = string.format("%-9s %s%s", payload.label, status,
                #changed > 0 and (" changed: " .. table.concat(changed, ", ")) or "")
            table.insert(Fuzz.results, line)
            print("[FUZZ] " .. line)
            if onProgress then pcall(onProgress, Fuzz.results) end
            task.wait(0.25)
        end
        local after = Probe.flatten(Probe.snapshot())
        print("[FUZZ][after] currency/probe:")
        for key, value in pairs(after) do print("[FUZZ][after]   " .. key .. " = " .. value) end
        print("[FUZZ] done. Copy the log if a payload worked.")
        if onProgress then pcall(onProgress, Fuzz.results, true) end
    end)
end

-- ==================================================================
-- DUMP — everything the owner sends back when a feature fails
-- ==================================================================
function Hub.copyDump()
    local have, missing = executorReport()
    local lines = {}
    table.insert(lines, "===== UNIVERSAL CHEAT HUB DUMP =====")
    table.insert(lines, "version: " .. CONFIG.version .. "  build: " .. CONFIG.build)
    table.insert(lines, "time: " .. os.date("%Y-%m-%d %H:%M:%S"))
    local okPlace, placeId = pcall(function() return game.PlaceId end)
    local okName, gameName = pcall(function() return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId).Name end)
    table.insert(lines, "place: " .. tostring(okPlace and placeId or "?"))
    if okName and gameName then table.insert(lines, "game: " .. tostring(gameName)) end
    table.insert(lines, "player: " .. LocalPlayer.Name .. " (" .. tostring(LocalPlayer.UserId) .. ")")
    table.insert(lines, "character: " .. pathOf(getChar()))
    table.insert(lines, "executor have: " .. table.concat(have, ", "))
    table.insert(lines, "executor missing: " .. table.concat(missing, ", "))
    table.insert(lines, "")
    table.insert(lines, "attack remote: " .. (CONFIG.attack.path ~= "" and CONFIG.attack.path or "(none selected)"))
    table.insert(lines, "attack args: " .. Build.codeFor(CONFIG.attack.path, CONFIG.attack.args, "attack"))
    table.insert(lines, "")
    for _, line in ipairs(Recon.dumpLines()) do table.insert(lines, line) end
    table.insert(lines, "")
    for line in string.gmatch(Spy.logText(), "[^\n]+") do table.insert(lines, line) end
    table.insert(lines, "")
    table.insert(lines, "-- WATCHED VALUES --")
    for _, item in ipairs(Probe.refreshWatched()) do
        table.insert(lines, item.key .. " = " .. tostring(item.value))
    end
    table.insert(lines, "")
    table.insert(lines, "-- STATUS --")
    table.insert(lines, string.format("spy=%s calls=%d targets=%d farmKills=%d farmErrors=%d auraHits=%d",
        tostring(Spy.enabled), Spy.count, Targets.count(), Farm.stats.kills, Farm.stats.errors, Aura.fires))
    table.insert(lines, "saved spots: " .. #Movement.saved)
    table.insert(lines, "block rules: " .. table.concat(CONFIG.guard.block, ", "))
    table.insert(lines, "spy ignore: " .. table.concat(CONFIG.spy.ignore, ", "))
    table.insert(lines, "-- END DUMP --")

    local text = table.concat(lines, "\n")
    local ok, message = copyText(text, "dump")
    if ok then
        UI.notify("Full dump copied. Paste it to the owner.", "ok")
    else
        UI.notify(message, "warn")
    end
    print("[DUMP] " .. #text .. " characters ready.")
    return text
end

-- ==================================================================
-- RESPAWN + UNLOAD
-- ==================================================================
local function reapplyAfterRespawn()
    task.wait(1)
    if Hub.unloaded then return end
    Movement.applySpeed(CONFIG.movement.walkSpeed)
    Movement.applyJump(CONFIG.movement.jumpPower)
    if Movement.noclipOn then Movement.setNoclip(true) end
    if Movement.flyOn then
        Movement.setFly(false)
        task.wait(0.2)
        Movement.setFly(true)
    end
    if CONFIG.guard.lockPosition then
        local hrp = getHRP()
        Guard.lockedCFrame = hrp and hrp.CFrame or nil
    end
    Targets.refreshCount()
    print("[UCH] Respawn handled. Settings re-applied.")
end

Hub.track(LocalPlayer.CharacterAdded:Connect(function()
    task.spawn(reapplyAfterRespawn)
end))

function Hub.unload()
    if Hub.unloaded then return end
    Hub.unloaded = true
    Farm.running = false
    Aura.running = false
    pcall(Movement.restoreAll)
    local hum = getHum()
    if hum then
        pcall(function()
            hum.WalkSpeed = 16
            hum.JumpPower = 50
            hum.UseJumpPower = true
        end)
    end
    local ch = getChar()
    if ch then
        for _, part in ipairs(ch:GetDescendants()) do
            if part:IsA("BasePart") then pcall(function() part.CanCollide = true end) end
        end
    end
    Spy.enabled = false
    Spy.detachAll()
    if Spy.hooked and Spy.original and EXEC.hookmetamethod then
        pcall(EXEC.hookmetamethod, game, "__namecall", Spy.original)
    end
    Hub.disconnectAll()
    if Hub.gui then
        pcall(function() Hub.gui:Destroy() end)
        Hub.gui = nil
    end
    if GENV then GENV.UniversalCheatHub = nil end
    print("[UCH] Unloaded. Connections closed. WalkSpeed, JumpPower and CanCollide restored.")
end

pcall(function()
    local coreGui = game:GetService("CoreGui")
    Hub.track(coreGui.ChildRemoved:Connect(function(child)
        if child == Hub.gui then
            print("[UCH] GUI was removed by the game.")
        end
    end))
end)

-- Status loop: keeps the bottom line honest.
task.spawn(function()
    while not Hub.unloaded do
        pcall(function()
            if UI and UI.updateStatus then UI.updateStatus() end
            if Spy and Spy.onUpdate and UI and UI.pages and UI.activeTab then
                if UI.activeTab == "spy" then pcall(Spy.onUpdate) end
            end
        end)
        task.wait(0.6)
    end
end)
-- ==================================================================
-- TABS
-- ==================================================================
local function autoOrder(frame)
    local index = 0
    for _, child in ipairs(frame:GetChildren()) do
        if child:IsA("GuiObject") then
            index = index + 1
            child.LayoutOrder = index
        end
    end
end

local function pageOrder(page)
    local index = 0
    for _, child in ipairs(page:GetChildren()) do
        if child:IsA("GuiObject") then
            index = index + 1
            child.LayoutOrder = index
        end
    end
end

local function hint(parent, text, color)
    return textLabel(parent, {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = color or T.dim,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Text = text,
    })
end

local function stat(parent, labelText)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 22),
    }, parent)
    textLabel(row, {
        Size = UDim2.new(0.52, 0, 1, 0),
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = T.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = labelText,
    })
    return textLabel(row, {
        Size = UDim2.new(0.48, 0, 1, 0),
        Position = UDim2.new(0.52, 0, 0, 0),
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextColor3 = T.text,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "-",
    })
end

UI.tabOrderList = {
    { id = "home", label = "Home", icon = "circle-dot" },
    { id = "recon", label = "Recon", icon = "search" },
    { id = "spy", label = "Spy", icon = "eye" },
    { id = "build", label = "Build", icon = "wrench" },
    { id = "farm", label = "Farm", icon = "activity" },
    { id = "aura", label = "Aura", icon = "swords" },
    { id = "move", label = "Move", icon = "move" },
    { id = "fuzz", label = "Fuzz", icon = "bug" },
    { id = "guard", label = "Guard", icon = "shield" },
    { id = "probe", label = "Probe", icon = "database" },
    { id = "config", label = "Setup", icon = "settings" },
}
for index, info in ipairs(UI.tabOrderList) do
    UI.tabOrder[info.id] = index
end

-- ==================================================================
-- HOME
-- ==================================================================
local homeRefs = {}

local function buildHome()
    local page = UI.page("home")

    local statusCard, statusBody = UI.card(page, "Session", "live")
    homeRefs.spy = stat(statusBody, "Remote spy")
    homeRefs.calls = stat(statusBody, "Captured calls")
    homeRefs.targets = stat(statusBody, "Targets in range")
    homeRefs.attack = stat(statusBody, "Attack remote")
    homeRefs.exec = stat(statusBody, "Executor functions")
    homeRefs.files = stat(statusBody, "Config files")
    autoOrder(statusBody)

    local quickCard, quickBody = UI.card(page, "Start here", "tap a step")
    local quick = UI.flow(quickBody, { cellHeight = 46, minCellWidth = 142 })
    quick.add(UI.button(nil, {
        text = "1. Scan remotes", icon = "search", variant = "primary",
        onClick = function()
            Recon.scan()
            UI.showTab("recon")
        end,
    }))
    quick.add(UI.button(nil, {
        text = "2. Spy on", icon = "eye",
        onClick = function()
            Spy.start()
            UI.showTab("spy")
        end,
    }))
    quick.add(UI.button(nil, {
        text = "3. Build", icon = "wrench",
        onClick = function() UI.showTab("build") end,
    }))
    quick.add(UI.button(nil, {
        text = "Copy full dump", icon = "copy",
        onClick = function() Hub.copyDump() end,
    }))
    autoOrder(quickBody)

    local autoCard, autoBody = UI.card(page, "Auto-detect", "real paths only")
    homeRefs.suggest = hint(autoBody, "Run a scan. The hub never types a remote name for you.")
    local autoFlow = UI.flow(autoBody, { cellHeight = 46, minCellWidth = 160 })
    autoFlow.add(UI.button(nil, {
        text = "Use detected remote", icon = "zap",
        onClick = function()
            if not Recon.suggested then
                UI.notify("No attack-like remote detected yet. Scan first.", "warn")
                return
            end
            CONFIG.attack.path = Recon.suggested
            CONFIG.attack.args = {}
            if Build.onApplied then pcall(Build.onApplied) end
            UI.notify("Path set. Capture a real call to fill the arguments.", "ok")
        end,
    }))
    autoFlow.add(UI.button(nil, {
        text = "Open Build tab", icon = "wrench",
        onClick = function() UI.showTab("build") end,
    }))
    autoOrder(autoBody)

    local helpCard, helpBody = UI.card(page, "How it works", "4 lines")
    hint(helpBody, "1. Recon lists every remote in this game.\n"
        .. "2. Spy records the real arguments when you play normally.\n"
        .. "3. Build turns one capture into a CONFIG entry for Farm and Aura.\n"
        .. "4. If a feature fails, press Copy full dump and send that text back.")
    autoOrder(helpBody)
    pageOrder(page)

    UI.homeRefresh = function()
        if not homeRefs.spy then return end
        homeRefs.spy.Text = Spy.enabled and "on" or "off"
        homeRefs.spy.TextColor3 = Spy.enabled and T.ok or T.dim
        homeRefs.calls.Text = tostring(Spy.count)
        homeRefs.targets.Text = tostring(Targets.count())
        homeRefs.attack.Text = CONFIG.attack.path ~= "" and CONFIG.attack.path or "not set"
        homeRefs.attack.TextColor3 = CONFIG.attack.path ~= "" and T.text or T.warn
        local have, missing = executorReport()
        homeRefs.exec.Text = string.format("%d/%d", #have, #have + #missing)
        homeRefs.exec.TextColor3 = #missing == 0 and T.ok or T.warn
        homeRefs.files.Text = EXEC.writefile and "on" or "memory only"
        homeRefs.files.TextColor3 = EXEC.writefile and T.ok or T.warn
        if Recon.suggested then
            homeRefs.suggest.Text = "Detected: " .. Recon.suggested .. "\nTap below to use the path. Arguments still need a real capture."
            homeRefs.suggest.TextColor3 = T.text
        else
            homeRefs.suggest.Text = Recon.scanned
                and "No attack-like remote in this game. Use Spy to catch the action you want, then set that path yourself."
                or "Not scanned yet. Press Scan remotes."
            homeRefs.suggest.TextColor3 = T.dim
        end
    end
end

-- ==================================================================
-- RECON
-- ==================================================================
local reconRefs = { query = "", group = nil, selected = nil }

local function renderRemoteList()
    if not reconRefs.list then return end
    local list = reconRefs.list
    list.clear()
    local rows = {}
    if reconRefs.group then
        for _, path in ipairs(Recon.groups.map and Recon.groups.map[reconRefs.group] or {}) do
            if reconRefs.query == "" or string.find(string.lower(path), string.lower(reconRefs.query), 1, true) then
                table.insert(rows, { path = path })
            end
        end
    else
        rows = Recon.filtered(reconRefs.query)
    end

    if reconRefs.title then
        reconRefs.title.Text = string.format("Remotes: %d shown / %d total", #rows, #Recon.remotes)
    end
    if #rows == 0 then
        list.empty(Recon.scanned and "No remote matches that filter." or "Not scanned yet. Press Refresh scan.")
        return
    end
    local shown = 0
    for _, remote in ipairs(rows) do
        if shown >= 140 then break end
        shown = shown + 1
        local text = string.format("%s  %s", remote.class == "RemoteFunction" and "Func" or "Event", remote.path)
        list.row(text, function()
            reconRefs.selected = remote
            local path = remote.path
            UI.notify(path, "ok")
            copyText(path, "remote path")
            if reconRefs.selectedLabel then
                reconRefs.selectedLabel.Text = remote.class .. "  " .. path
            end
        end, { mono = true, height = 44 })
    end
    if #rows > shown then
        list.row(string.format("... %d more. Use search to narrow.", #rows - shown), nil, { color = T.dim })
    end
end

local function renderReconGroups()
    if not reconRefs.groupList then return end
    local list = reconRefs.groupList
    list.clear()
    list.row(string.format("All remotes  -  %d", #Recon.remotes), function()
        reconRefs.group = nil
        renderRemoteList()
    end, { highlight = reconRefs.group == nil, height = 40 })
    for _, def in ipairs(Recon.groups.defs) do
        local count = Recon.groupCount(def.key)
        list.row(string.format("%s  -  %d", def.key, count), function()
            reconRefs.group = def.key
            renderRemoteList()
            renderReconGroups()
        end, { highlight = reconRefs.group == def.key, height = 40 })
    end
end

local function renderScriptList()
    if not reconRefs.scriptList then return end
    reconRefs.scriptList.clear()
    local total = #Recon.moduleScripts
    local shown = 0
    for _, path in ipairs(Recon.moduleScripts) do
        if shown >= 120 then break end
        shown = shown + 1
        reconRefs.scriptList.row(path, function()
            reconRefs.scriptPath = path
            copyText(path, "module path")
            if reconRefs.scriptLabel then reconRefs.scriptLabel.Text = path end
        end, { mono = true, height = 40, textSize = 10 })
    end
    if shown == 0 then reconRefs.scriptList.empty("No ModuleScript found.") end
    if reconRefs.scriptCount then
        reconRefs.scriptCount.Text = string.format("%d shown of %d", shown, total)
    end
end

local function buildRecon()
    local page = UI.page("recon")

    local scanCard, scanBody = UI.card(page, "Scan", "this game only")
    reconRefs.summary = hint(scanBody, "Not scanned yet.")
    local scanFlow = UI.flow(scanBody, { cellHeight = 46, minCellWidth = 140 })
    scanFlow.add(UI.button(nil, {
        text = "Refresh scan", icon = "search", variant = "primary",
        onClick = function() Recon.scan() end,
    }))
    scanFlow.add(UI.button(nil, {
        text = "Copy dump", icon = "copy",
        onClick = function() Hub.copyDump() end,
    }))
    autoOrder(scanBody)

    local searchCard, searchBody = UI.card(page, "Search")
    UI.search(searchBody, "Path text, e.g. attack", function(text)
        reconRefs.query = text
        renderRemoteList()
    end)
    autoOrder(searchBody)

    local groupCard, groupBody = UI.card(page, "Groups", "tap to filter")
    reconRefs.groupList = UI.list(groupBody, 172)
    autoOrder(groupBody)

    local listCard, listBody = UI.card(page, "Remotes")
    reconRefs.title = hint(listBody, "Remotes: 0")
    reconRefs.list = UI.list(listBody, 240)
    local actionFlow = UI.flow(listBody, { cellHeight = 46, minCellWidth = 130 })
    actionFlow.add(UI.button(nil, {
        text = "Use for attack", icon = "swords", variant = "primary",
        onClick = function()
            local selected = reconRefs.selected
            if not selected then
                UI.notify("Tap a remote in the list first.", "warn")
                return
            end
            CONFIG.attack.path = selected.path
            CONFIG.attack.args = {}
            if Build.onApplied then pcall(Build.onApplied) end
            UI.notify("Path set. Spy a real call to fill the arguments.", "ok")
            UI.showTab("build")
        end,
    }))
    actionFlow.add(UI.button(nil, {
        text = "Set fuzz target", icon = "bug",
        onClick = function()
            if not reconRefs.selected then
                UI.notify("Tap a remote in the list first.", "warn")
                return
            end
            CONFIG.fuzz.path = reconRefs.selected.path
            if FUZZ_PATH_INPUT then FUZZ_PATH_INPUT.set(CONFIG.fuzz.path, true) end
            UI.notify("Fuzz target set: " .. CONFIG.fuzz.path, "ok")
        end,
    }))
    autoOrder(listBody)

    local scriptCard, scriptBody = UI.card(page, "Scripts", "ModuleScript paths")
    reconRefs.scriptCount = hint(scriptBody, "0 shown")
    reconRefs.scriptLabel = hint(scriptBody, "Tap a script, then press Decompile.")
    reconRefs.scriptList = UI.list(scriptBody, 170)
    local scriptFlow = UI.flow(scriptBody, { cellHeight = 46, minCellWidth = 130 })
    scriptFlow.add(UI.button(nil, {
        text = "Decompile", icon = "terminal",
        onClick = function()
            local path = reconRefs.scriptPath
            if not path then
                UI.notify("Tap a script in the list first.", "warn")
                return
            end
            if not EXEC.decompile then
                UI.notify("This executor has no decompile.", "warn")
                return
            end
            local obj = resolvePath(path)
            if not obj then
                UI.notify("Script not found now. Rescan.", "warn")
                return
            end
            local ok, source = pcall(EXEC.decompile, obj)
            if not ok or type(source) ~= "string" then
                UI.notify("Decompile failed: " .. tostring(source), "error")
                return
            end
            reconRefs.decompileBox.Text = source
            UI.notify("Decompiled " .. #source .. " characters.", "ok")
        end,
    }))
    scriptFlow.add(UI.button(nil, {
        text = "Copy path", icon = "copy",
        onClick = function()
            if reconRefs.scriptPath then
                copyText(reconRefs.scriptPath, "script path")
                UI.notify("Script path copied.", "ok")
            else
                UI.notify("Tap a script first.", "warn")
            end
        end,
    }))
    reconRefs.decompileBox = UI.console(scriptBody, 150, true)
    autoOrder(scriptBody)
    pageOrder(page)

    Recon.onReady = function()
        local scanned = Recon.lastScan > 0 and os.date("%H:%M:%S", Recon.lastScan) or "-"
        reconRefs.summary.Text = string.format(
            "%d remotes, %d module scripts.\nLast scan: %s%s",
            #Recon.remotes, #Recon.moduleScripts, scanned,
            Recon.errorText and ("\nScan error: " .. Recon.errorText) or ""
        )
        reconRefs.summary.TextColor3 = Recon.errorText and T.warn or T.dim
        renderRemoteList()
        renderReconGroups()
        renderScriptList()
    end
end

-- ==================================================================
-- SPY
-- ==================================================================
local spyRefs = {}

local function renderSpyList()
    if not spyRefs.list then return end
    spyRefs.list.clear()
    spyRefs.count.Text = string.format("%d unique / %d calls", #Spy.log, Spy.count)
    if #Spy.log == 0 then
        spyRefs.list.empty("No calls yet. Spy is " .. (Spy.enabled and "on. Play normally." or "off."))
    end
    for _, entry in ipairs(Spy.log) do
        local preview = {}
        for i, t in ipairs(entry.types) do
            preview[i] = entry.raw[i] ~= nil and shortValue(entry.raw[i]) or ("<" .. t .. ">")
        end
        spyRefs.list.row(
            string.format("%s  %s%s  %d args  x%d", entry.method, entry.path, joinTypes(entry.types), #entry.types, entry.count),
            function()
                Build.selected = entry
                if BUILD_REFRESH then BUILD_REFRESH() end
                UI.showTab("build")
            end,
            { mono = true, height = 44, textSize = 10 }
        )
    end
end

local function renderIgnoreList()
    if not spyRefs.ignoreList then return end
    spyRefs.ignoreList.clear()
    if #Spy.ignore == 0 then spyRefs.ignoreList.empty("Ignore list is empty.") end
    for index, path in ipairs(Spy.ignore) do
        spyRefs.ignoreList.row(path, function()
            Spy.removeIgnore(index)
            renderIgnoreList()
            renderSpyList()
            UI.notify("Removed from ignore list.", "warn")
        end, { mono = true, height = 38, color = T.warn })
    end
end

local function buildSpy()
    local page = UI.page("spy")

    local headCard, headBody = UI.card(page, "Remote spy", "namecall hook")
    local toggle = UI.toggle(headBody, {
        text = "Spy on",
        icon = "eye",
        value = Spy.enabled,
        onChange = function(on)
            if on then Spy.start(true) else Spy.stop(true) end
            renderSpyList()
            UI.updateStatus()
        end,
    })
    spyRefs.toggle = toggle
    spyRefs.count = hint(headBody, "0 unique / 0 calls")
    local spyFlow = UI.flow(headBody, { cellHeight = 46, minCellWidth = 140 })
    spyFlow.add(UI.button(nil, {
        text = "Copy whole log", icon = "copy", variant = "primary",
        onClick = function() Spy.copyLog() end,
    }))
    spyFlow.add(UI.button(nil, {
        text = "Clear log", icon = "x",
        onClick = function()
            Spy.clear()
            renderSpyList()
        end,
    }))
    autoOrder(headBody)

    local noteCard, noteBody = UI.card(page, "How to capture", "30 seconds")
    hint(noteBody, "Turn Spy on, then do the action once in the game: hit a mob, buy one item, open one menu. "
        .. "Come back and tap a captured line. Build turns it into a ready-to-use remote.")
    autoOrder(noteBody)

    local listCard, listBody = UI.card(page, "Captured calls", "tap one")
    spyRefs.list = UI.list(listBody, 260)
    autoOrder(listBody)

    local ignoreCard, ignoreBody = UI.card(page, "Ignore list", "path text")
    local ignoreInput = UI.input(ignoreBody, { placeholder = "Path part to hide, e.g. Heartbeat" })
    local ignoreFlow = UI.flow(ignoreBody, { cellHeight = 46, minCellWidth = 130 })
    ignoreFlow.add(UI.button(nil, {
        text = "Add ignore", icon = "minus",
        onClick = function()
            local text = ignoreInput.get()
            if text == "" then
                UI.notify("Type a path part first.", "warn")
                return
            end
            Spy.addIgnore(text)
            ignoreInput.set("", true)
            renderIgnoreList()
        end,
    }))
    spyRefs.ignoreList = UI.list(ignoreBody, 110)
    autoOrder(ignoreBody)
    pageOrder(page)

    Spy.onUpdate = function()
        if UI.activeTab == "spy" then
            renderSpyList()
            if spyRefs.toggle then
                if Spy.enabled ~= spyRefs.toggle.get() then spyRefs.toggle.set(Spy.enabled, true) end
            end
        end
    end
    renderSpyList()
    renderIgnoreList()
end

-- ==================================================================
-- BUILD
-- ==================================================================
local buildRefs = {}

local function buildRefresh()
    if not buildRefs.path then return end
    local entry = Build.selected
    if entry then
        buildRefs.path.Text = entry.method .. "  " .. entry.path
        buildRefs.types.Text = joinTypes(entry.types)
        local values = {}
        for i, t in ipairs(entry.types) do
            values[i] = entry.raw[i] ~= nil and shortValue(entry.raw[i]) or ("<" .. t .. ">")
        end
        buildRefs.values.Text = #values > 0 and table.concat(values, ", ") or "(no arguments)"
        buildRefs.code.Text = Build.codeForEntry(entry, "attack")
    else
        buildRefs.path.Text = CONFIG.attack.path ~= "" and CONFIG.attack.path or "none selected"
        buildRefs.types.Text = "-"
        buildRefs.values.Text = "-"
        buildRefs.code.Text = Build.codeFor(CONFIG.attack.path, CONFIG.attack.args, "attack")
    end
    buildRefs.current.Text = CONFIG.attack.path ~= "" and CONFIG.attack.path or "not set"
    buildRefs.current.TextColor3 = CONFIG.attack.path ~= "" and T.text or T.warn
    local specCount = #(CONFIG.attack.args or {})
    buildRefs.args.Text = specCount .. " argument spec(s)"
    if buildRefs.pathInput then buildRefs.pathInput.set(CONFIG.attack.path, true) end
end
BUILD_REFRESH = buildRefresh

local function buildBuild()
    local page = UI.page("build")

    local selCard, selBody = UI.card(page, "Selected capture", "from Spy")
    buildRefs.path = hint(selBody, "none selected")
    buildRefs.types = hint(selBody, "-")
    buildRefs.values = hint(selBody, "-")
    autoOrder(selBody)

    local codeCard, codeBody = UI.card(page, "CONFIG entry", "paste into CONFIG.attack")
    buildRefs.code = UI.console(codeBody, 170, true)
    local codeFlow = UI.flow(codeBody, { cellHeight = 46, minCellWidth = 150 })
    codeFlow.add(UI.button(nil, {
        text = "Copy entry", icon = "copy",
        onClick = function()
            if not Build.selected then
                UI.notify("Tap a captured call first.", "warn")
                return
            end
            copyText(Build.codeForEntry(Build.selected, "attack"), "CONFIG entry")
            UI.notify("Entry copied.", "ok")
        end,
    }))
    codeFlow.add(UI.button(nil, {
        text = "Use for Farm + Aura", icon = "zap", variant = "primary",
        onClick = function()
            Build.apply(Build.selected)
            buildRefresh()
        end,
    }))
    autoOrder(codeBody)

    local manualCard, manualBody = UI.card(page, "Manual path", "only real paths")
    buildRefs.pathInput = UI.input(manualBody, {
        placeholder = "ReplicatedStorage...remote",
        value = CONFIG.attack.path,
        icon = "terminal",
    })
    buildRefs.current = hint(manualBody, "not set")
    buildRefs.args = hint(manualBody, "0 argument spec(s)")
    local manualFlow = UI.flow(manualBody, { cellHeight = 46, minCellWidth = 150 })
    manualFlow.add(UI.button(nil, {
        text = "Apply path, no args", icon = "wrench",
        onClick = function()
            local path = buildRefs.pathInput.get()
            if path == "" or not isRemote(resolvePath(path)) then
                UI.notify("That path is not a RemoteEvent or RemoteFunction.", "warn")
                return
            end
            CONFIG.attack.path = path
            CONFIG.attack.args = {}
            if Build.onApplied then pcall(Build.onApplied) end
            buildRefresh()
            UI.notify("Path applied with no arguments.", "ok")
        end,
    }))
    manualFlow.add(UI.button(nil, {
        text = "Clear remote", icon = "x", variant = "danger",
        onClick = function()
            CONFIG.attack.path = ""
            CONFIG.attack.args = {}
            if Build.onApplied then pcall(Build.onApplied) end
            buildRefresh()
            UI.notify("Attack remote cleared.", "warn")
        end,
    }))
    autoOrder(manualBody)
    pageOrder(page)

    Build.onApplied = function()
        buildRefresh()
        if UI.homeRefresh then pcall(UI.homeRefresh) end
    end
    buildRefresh()
end

-- ==================================================================
-- FARM
-- ==================================================================
local farmRefs = {}

local function farmSync()
    if not farmRefs.remote then return end
    farmRefs.remote.Text = CONFIG.attack.path ~= "" and CONFIG.attack.path or "not set. Use Spy + Build first."
    farmRefs.remote.TextColor3 = CONFIG.attack.path ~= "" and T.text or T.warn
    farmRefs.kills.Text = tostring(Farm.stats.kills)
    farmRefs.fires.Text = tostring(Farm.stats.fires)
    farmRefs.errors.Text = tostring(Farm.stats.errors)
    farmRefs.target.Text = Farm.stats.lastTarget or "-"
    farmRefs.lastError.Text = Farm.stats.lastError or "-"
    farmRefs.state.Text = Farm.running and "running" or "stopped"
    farmRefs.state.TextColor3 = Farm.running and T.ok or T.dim
end

local function buildFarm()
    local page = UI.page("farm")

    local remoteCard, remoteBody = UI.card(page, "Attack remote", "shared with Aura")
    farmRefs.remote = hint(remoteBody, "not set")
    local remoteFlow = UI.flow(remoteBody, { cellHeight = 46, minCellWidth = 150 })
    remoteFlow.add(UI.button(nil, {
        text = "Open Build", icon = "wrench",
        onClick = function() UI.showTab("build") end,
    }))
    autoOrder(remoteBody)

    local setCard, setBody = UI.card(page, "Farm settings", "saved in Setup")
    UI.slider(setBody, {
        text = "Radius (studs)", min = 5, max = 300, step = 5, value = CONFIG.farm.range,
        onChange = function(v) CONFIG.farm.range = v end,
    })
    UI.slider(setBody, {
        text = "Cooldown", min = 0.05, max = 3, step = 0.05, value = CONFIG.farm.cooldown,
        format = function(v) return string.format("%.2fs", v) end,
        onChange = function(v) CONFIG.farm.cooldown = v end,
    })
    UI.toggle(setBody, {
        text = "Teleport under target", icon = "move", value = CONFIG.farm.teleportUnder,
        onChange = function(v) CONFIG.farm.teleportUnder = v end,
    })
    UI.toggle(setBody, {
        text = "Ignore friends", icon = "user", value = CONFIG.farm.ignoreFriends,
        onChange = function(v) CONFIG.farm.ignoreFriends = v end,
    })
    UI.toggle(setBody, {
        text = "Ignore knocked / dead", icon = "shield", value = CONFIG.farm.ignoreKnocked,
        onChange = function(v) CONFIG.farm.ignoreKnocked = v end,
    })
    autoOrder(setBody)

    local runCard, runBody = UI.card(page, "Run", "generic loop")
    farmRefs.state = hint(runBody, "stopped")
    local runFlow = UI.flow(runBody, { cellHeight = 46, minCellWidth = 130 })
    runFlow.add(UI.button(nil, {
        text = "Start farm", icon = "play", variant = "primary",
        onClick = function()
            if Farm.start() then
                UI.notify("Farm started.", "ok")
            end
            farmSync()
        end,
    }))
    runFlow.add(UI.button(nil, {
        text = "Stop farm", icon = "pause", variant = "danger",
        onClick = function()
            Farm.stop()
            farmSync()
        end,
    }))
    farmRefs.kills = stat(runBody, "Kills")
    farmRefs.fires = stat(runBody, "Hits sent")
    farmRefs.errors = stat(runBody, "Errors")
    farmRefs.target = stat(runBody, "Last target")
    farmRefs.lastError = stat(runBody, "Last error")
    autoOrder(runBody)
    pageOrder(page)

    Farm.onStats = farmSync
    Farm.onToggle = function() farmSync() end
    farmSync()
end

-- ==================================================================
-- AURA
-- ==================================================================
local auraRefs = {}

local function auraSync()
    if not auraRefs.state then return end
    auraRefs.state.Text = Aura.running and "running" or "stopped"
    auraRefs.state.TextColor3 = Aura.running and T.ok or T.dim
    auraRefs.hits.Text = tostring(Aura.fires)
    auraRefs.errors.Text = tostring(Aura.errors)
end

local function buildAura()
    local page = UI.page("aura")

    local setCard, setBody = UI.card(page, "Aura settings", "same remote as Farm")
    UI.slider(setBody, {
        text = "Radius (studs)", min = 5, max = 150, step = 1, value = CONFIG.aura.radius,
        onChange = function(v) CONFIG.aura.radius = v end,
    })
    UI.slider(setBody, {
        text = "Rate (hits per second)", min = 1, max = 30, step = 1, value = CONFIG.aura.rate,
        onChange = function(v) CONFIG.aura.rate = v end,
    })
    UI.toggle(setBody, {
        text = "Ignore friends", icon = "user", value = CONFIG.aura.ignoreFriends,
        onChange = function(v) CONFIG.aura.ignoreFriends = v end,
    })
    UI.toggle(setBody, {
        text = "Ignore knocked / dead", icon = "shield", value = CONFIG.aura.ignoreKnocked,
        onChange = function(v) CONFIG.aura.ignoreKnocked = v end,
    })
    local modeFlow = UI.flow(setBody, { cellHeight = 46, minCellWidth = 130 })
    modeFlow.add(UI.button(nil, {
        text = "One target", icon = "crosshair",
        variant = CONFIG.aura.mode == "one" and "primary" or "default",
        onClick = function()
            CONFIG.aura.mode = "one"
            UI.notify("Aura mode: one target.", "ok")
            UI.showTab("aura")
        end,
    }))
    modeFlow.add(UI.button(nil, {
        text = "All targets", icon = "radio",
        variant = CONFIG.aura.mode == "all" and "primary" or "default",
        onClick = function()
            CONFIG.aura.mode = "all"
            UI.notify("Aura mode: all targets in range.", "ok")
            UI.showTab("aura")
        end,
    }))
    autoOrder(setBody)

    local runCard, runBody = UI.card(page, "Run", "fires the Build remote")
    auraRefs.state = hint(runBody, "stopped")
    local runFlow = UI.flow(runBody, { cellHeight = 46, minCellWidth = 130 })
    runFlow.add(UI.button(nil, {
        text = "Start aura", icon = "play", variant = "primary",
        onClick = function()
            if Aura.start() then UI.notify("Aura started.", "ok") end
            auraSync()
        end,
    }))
    runFlow.add(UI.button(nil, {
        text = "Stop aura", icon = "pause", variant = "danger",
        onClick = function()
            Aura.stop()
            auraSync()
        end,
    }))
    auraRefs.hits = stat(runBody, "Hits sent")
    auraRefs.errors = stat(runBody, "Errors")
    autoOrder(runBody)
    pageOrder(page)

    Aura.onStats = auraSync
    Aura.onToggle = function() auraSync() end
    auraSync()
end

-- ==================================================================
-- MOVE
-- ==================================================================
local moveRefs = { locations = nil }

local function renderLocations()
    if not moveRefs.locations then return end
    moveRefs.locations.clear()
    if #Movement.saved == 0 then
        moveRefs.locations.empty("No saved spots yet.")
        return
    end
    for index, spot in ipairs(Movement.saved) do
        moveRefs.locations.row(
            string.format("%d. %s", index, tostring(spot.name)),
            function() Movement.gotoLocation(index) end,
            { height = 44 }
        )
    end
end

local function buildMove()
    local page = UI.page("move")

    local speedCard, speedBody = UI.card(page, "Walk speed", "kept every frame when locked")
    UI.slider(speedBody, {
        text = "Walk speed", min = 16, max = 500, step = 1, value = CONFIG.movement.walkSpeed,
        onChange = function(v) Movement.applySpeed(v) end,
    })
    UI.toggle(speedBody, {
        text = "Keep speed (anti-reset)", icon = "shield", value = CONFIG.guard.lockSpeed,
        onChange = function(v) Guard.setLock("speed", v) end,
    })
    autoOrder(speedBody)

    local jumpCard, jumpBody = UI.card(page, "Jump", "jump power")
    UI.slider(jumpBody, {
        text = "Jump power", min = 50, max = 500, step = 5, value = CONFIG.movement.jumpPower,
        onChange = function(v) Movement.applyJump(v) end,
    })
    UI.toggle(jumpBody, {
        text = "Keep jump (anti-reset)", icon = "shield", value = CONFIG.guard.lockJump,
        onChange = function(v) Guard.setLock("jump", v) end,
    })
    UI.toggle(jumpBody, {
        text = "Infinite jump", icon = "chevron-up", value = CONFIG.movement.infiniteJump,
        onChange = function(v) Movement.setInfiniteJump(v) end,
    })
    autoOrder(jumpBody)

    local flyCard, flyBody = UI.card(page, "Fly", "camera relative")
    UI.toggle(flyBody, {
        text = "Fly on", icon = "zap", value = CONFIG.movement.fly,
        onChange = function(v) Movement.setFly(v) end,
    })
    UI.slider(flyBody, {
        text = "Fly speed", min = 10, max = 200, step = 5, value = CONFIG.movement.flySpeed,
        onChange = function(v) CONFIG.movement.flySpeed = v end,
    })
    local flyFlow = UI.flow(flyBody, { cellHeight = 46, minCellWidth = 130 })
    local upButton = UI.button(nil, { text = "Hold: up", icon = "chevron-up" })
    local downButton = UI.button(nil, { text = "Hold: down", icon = "chevron-down" })
    flyFlow.add(upButton)
    flyFlow.add(downButton)
    local function bindHold(button, value)
        button.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                Movement.vertical = value
            end
        end)
        local function release()
            if Movement.vertical == value then Movement.vertical = 0 end
        end
        button.InputEnded:Connect(release)
        button.MouseLeave:Connect(release)
    end
    bindHold(upButton, 1)
    bindHold(downButton, -1)
    autoOrder(flyBody)

    local clipCard, clipBody = UI.card(page, "Collision and teleport", nil)
    UI.toggle(clipBody, {
        text = "Noclip", icon = "shield", value = CONFIG.movement.noclip,
        onChange = function(v) Movement.setNoclip(v) end,
    })
    local tpFlow = UI.flow(clipBody, { cellHeight = 46, minCellWidth = 150 })
    tpFlow.add(UI.button(nil, {
        text = "Teleport to mouse", icon = "crosshair",
        onClick = function() Movement.teleportToMouse() end,
    }))
    tpFlow.add(UI.button(nil, {
        text = "Save this spot", icon = "download",
        onClick = function() Movement.saveLocation("") renderLocations() end,
    }))
    autoOrder(clipBody)

    local locCard, locBody = UI.card(page, "Saved locations", "tap to go back")
    local nameInput = UI.input(locBody, { placeholder = "Spot name (optional)" })
    moveRefs.locations = UI.list(locBody, 150)
    local locFlow = UI.flow(locBody, { cellHeight = 46, minCellWidth = 130 })
    locFlow.add(UI.button(nil, {
        text = "Save name", icon = "download",
        onClick = function()
            Movement.saveLocation(nameInput.get())
            renderLocations()
        end,
    }))
    locFlow.add(UI.button(nil, {
        text = "Remove last", icon = "minus",
        onClick = function()
            if #Movement.saved > 0 then
                Movement.removeLocation(#Movement.saved)
                renderLocations()
            end
        end,
    }))
    autoOrder(locBody)
    pageOrder(page)

    Movement.onUpdate = function()
        if UI.activeTab == "move" then renderLocations() end
    end
    renderLocations()
end

-- ==================================================================
-- FUZZ
-- ==================================================================
local fuzzRefs = {}
FUZZ_PATH_INPUT = nil

local function buildFuzz()
    local page = UI.page("fuzz")

    local targetCard, targetBody = UI.card(page, "Fuzz target", "one remote at a time")
    fuzzRefs.input = UI.input(targetBody, {
        placeholder = "Remote path",
        value = CONFIG.fuzz.path,
        icon = "terminal",
    })
    FUZZ_PATH_INPUT = fuzzRefs.input
    local fuzzFlow = UI.flow(targetBody, { cellHeight = 46, minCellWidth = 140 })
    fuzzFlow.add(UI.button(nil, {
        text = "Use attack remote", icon = "wrench",
        onClick = function()
            fuzzRefs.input.set(CONFIG.attack.path, true)
            CONFIG.fuzz.path = CONFIG.attack.path
        end,
    }))
    fuzzFlow.add(UI.button(nil, {
        text = "Run payloads", icon = "bug", variant = "primary",
        onClick = function()
            CONFIG.fuzz.path = fuzzRefs.input.get()
            Fuzz.run(CONFIG.fuzz.path, function(results, done)
                fuzzRefs.output.Text = table.concat(results, "\n")
                if done then UI.notify("Fuzz finished. Read the results.", "ok") end
            end)
        end,
    }))
    autoOrder(targetBody)

    local payloadCard, payloadBody = UI.card(page, "Payloads sent", "in order")
    hint(payloadBody, "empty, nil, 0, -1, 999999, \"\", true, false, \"admin\"\n"
        .. "Each one prints ok or fail, with a state probe before and after. "
        .. "Nothing happens if the path is wrong: one clear line, no guess.")
    autoOrder(payloadBody)

    local outCard, outBody = UI.card(page, "Results", "copy this")
    fuzzRefs.output = UI.console(outBody, 190, true)
    local outFlow = UI.flow(outBody, { cellHeight = 46, minCellWidth = 140 })
    outFlow.add(UI.button(nil, {
        text = "Copy results", icon = "copy",
        onClick = function()
            copyText(fuzzRefs.output.Text, "fuzz results")
            UI.notify("Fuzz results copied.", "ok")
        end,
    }))
    autoOrder(outBody)
    pageOrder(page)
end

-- ==================================================================
-- GUARD
-- ==================================================================
local guardRefs = {}

local function renderGuard()
    if not guardRefs.rules then return end
    guardRefs.rules.clear()
    if #CONFIG.guard.block == 0 then guardRefs.rules.empty("No block rules.") end
    for index, pattern in ipairs(CONFIG.guard.block) do
        guardRefs.rules.row(pattern .. "  (tap to remove)", function()
            Guard.removePattern(index)
            renderGuard()
            UI.notify("Rule removed.", "warn")
        end, { mono = true, height = 40, color = T.warn })
    end
    if guardRefs.logList then
        guardRefs.logList.clear()
        if #Guard.log == 0 then guardRefs.logList.empty("Nothing blocked yet.") end
        for _, line in ipairs(Guard.log) do
            guardRefs.logList.row(line, nil, { mono = true, height = 36, textSize = 10 })
        end
    end
end

local function buildGuard()
    local page = UI.page("guard")

    local blockCard, blockBody = UI.card(page, "Block incoming", "path text")
    local input = UI.input(blockBody, { placeholder = "e.g. Reset, Kick, Position", icon = "shield" })
    local blockFlow = UI.flow(blockBody, { cellHeight = 46, minCellWidth = 140 })
    blockFlow.add(UI.button(nil, {
        text = "Add block rule", icon = "minus", variant = "primary",
        onClick = function()
            Guard.addPattern(input.get())
            input.set("", true)
            renderGuard()
        end,
    }))
    blockFlow.add(UI.button(nil, {
        text = "Open console log", icon = "terminal",
        onClick = function()
            print("===== GUARD LOG =====")
            for _, line in ipairs(Guard.log) do print(line) end
        end,
    }))
    hint(blockBody, "Blocking uses getconnections. If this executor has no getconnections, the rule is saved but inert. "
        .. "Blocking stops the game's own handler for that remote, so use it with care.")
    guardRefs.rules = UI.list(blockBody, 110)
    autoOrder(blockBody)

    local lockCard, lockBody = UI.card(page, "Hold values", "every frame")
    UI.toggle(lockBody, {
        text = "Hold WalkSpeed", icon = "gauge", value = CONFIG.guard.lockSpeed,
        onChange = function(v) Guard.setLock("speed", v) end,
    })
    UI.toggle(lockBody, {
        text = "Hold JumpPower", icon = "chevron-up", value = CONFIG.guard.lockJump,
        onChange = function(v) Guard.setLock("jump", v) end,
    })
    UI.toggle(lockBody, {
        text = "Hold position", icon = "crosshair", value = CONFIG.guard.lockPosition,
        onChange = function(v) Guard.setLock("position", v) end,
    })
    autoOrder(lockBody)

    local logCard, logBody = UI.card(page, "Blocked log", "newest first")
    guardRefs.logList = UI.list(logBody, 170)
    autoOrder(logBody)
    pageOrder(page)

    Guard.onUpdate = renderGuard
    renderGuard()
end

-- ==================================================================
-- PROBE
-- ==================================================================
local probeRefs = {}

local function probeBeforeAfter()
    local before = Probe.flatten(Probe.snapshot())
    UI.notify("Snapshot taken. Do the action now, 3 seconds.", "ok")
    task.delay(3, function()
        if Hub.unloaded then return end
        local after = Probe.flatten(Probe.snapshot())
        local lines = { "before:", "" }
        for key, value in pairs(before) do table.insert(lines, key .. " = " .. value) end
        table.insert(lines, "")
        table.insert(lines, "after:")
        for key, value in pairs(after) do table.insert(lines, key .. " = " .. value) end
        table.insert(lines, "")
        table.insert(lines, "changes:")
        local changed = Hub.probeDiff(before, after)
        if #changed == 0 then table.insert(lines, "  (no change)") end
        for _, line in ipairs(changed) do table.insert(lines, "  " .. line) end
        probeRefs.output.Text = table.concat(lines, "\n")
        UI.notify(#changed .. " value change(s).", #changed > 0 and "ok" or "warn")
        for _, line in ipairs(changed) do print("[PROBE] " .. line) end
    end)
end

local function renderWatched()
    if not probeRefs.watched then return end
    probeRefs.watched.clear()
    local items = Probe.refreshWatched()
    for _, item in ipairs(items) do
        probeRefs.watched.row(item.key .. " = " .. tostring(item.value), nil, { mono = true, height = 34, textSize = 10 })
    end
    if #items == 0 then probeRefs.watched.empty("Nothing watched yet. Take a snapshot.") end
end

local function buildProbe()
    local page = UI.page("probe")

    local snapCard, snapBody = UI.card(page, "Player and economy", "before / after")
    local snapFlow = UI.flow(snapBody, { cellHeight = 46, minCellWidth = 140 })
    snapFlow.add(UI.button(nil, {
        text = "Snapshot now", icon = "database", variant = "primary",
        onClick = function()
            local text = Probe.text()
            probeRefs.output.Text = text
            renderWatched()
            UI.notify("Snapshot done.", "ok")
        end,
    }))
    snapFlow.add(UI.button(nil, {
        text = "Compare (3s)", icon = "activity",
        onClick = function() probeBeforeAfter() end,
    }))
    snapFlow.add(UI.button(nil, {
        text = "Copy snapshot", icon = "copy",
        onClick = function()
            copyText(probeRefs.output.Text, "probe")
            UI.notify("Probe copied.", "ok")
        end,
    }))
    autoOrder(snapBody)

    local outCard, outBody = UI.card(page, "Output", "leaderstats, attributes, tools")
    probeRefs.output = UI.console(outBody, 210, true)
    autoOrder(outBody)

    local watchCard, watchBody = UI.card(page, "Watched values", "in every dump")
    probeRefs.watched = UI.list(watchBody, 160)
    autoOrder(watchBody)
    pageOrder(page)
end

-- ==================================================================
-- CONFIG / SETUP
-- ==================================================================
local configRefs = {}

local function renderConfigList()
    if not configRefs.list then return end
    configRefs.list.clear()
    local files = ConfigStore.refreshList()
    configRefs.state.Text = EXEC.writefile
        and ("Files on: " .. CONFIG.config.folder)
        or "No writefile here. Configs live in memory only."
    configRefs.state.TextColor3 = EXEC.writefile and T.ok or T.warn
    if #files == 0 then configRefs.list.empty("No configs saved yet.") end
    for _, name in ipairs(files) do
        configRefs.list.row(name, function()
            ConfigStore.load(name)
            if ConfigStore.onLoad then pcall(ConfigStore.onLoad) end
        end, { height = 42 })
    end
end

local function buildConfig()
    local page = UI.page("config")

    local saveCard, saveBody = UI.card(page, "Configs", "one file per set")
    configRefs.state = hint(saveBody, "checking file access...")
    configRefs.name = UI.input(saveBody, {
        placeholder = "Config name",
        value = CONFIG.config.name,
        icon = "folder",
    })
    local saveFlow = UI.flow(saveBody, { cellHeight = 46, minCellWidth = 120 })
    saveFlow.add(UI.button(nil, {
        text = "Save", icon = "download", variant = "primary",
        onClick = function()
            ConfigStore.save(configRefs.name.get())
            renderConfigList()
        end,
    }))
    saveFlow.add(UI.button(nil, {
        text = "Load", icon = "folder",
        onClick = function()
            if ConfigStore.load(configRefs.name.get()) then
                if ConfigStore.onLoad then pcall(ConfigStore.onLoad) end
            end
            renderConfigList()
        end,
    }))
    saveFlow.add(UI.button(nil, {
        text = "Delete", icon = "x", variant = "danger",
        onClick = function()
            ConfigStore.delete(configRefs.name.get())
            renderConfigList()
        end,
    }))
    configRefs.list = UI.list(saveBody, 130)
    autoOrder(saveBody)

    local iconCard, iconBody = UI.card(page, "Icons", "Lucide v0.468.0")
    hint(iconBody, "Every icon is Lucide's own path data, built into this file. "
        .. "No image host, no downloads at runtime, so the set always matches.")
    autoOrder(iconBody)

    local sessionCard, sessionBody = UI.card(page, "Session", "tools")
    local toolsFlow = UI.flow(sessionBody, { cellHeight = 46, minCellWidth = 140 })
    toolsFlow.add(UI.button(nil, {
        text = "Copy full dump", icon = "copy", variant = "primary",
        onClick = function() Hub.copyDump() end,
    }))
    toolsFlow.add(UI.button(nil, {
        text = "Unload hub", icon = "power", variant = "danger",
        onClick = function() Hub.unload() end,
    }))
    local have, missing = executorReport()
    hint(sessionBody, string.format("Executor has: %s\nMissing: %s",
        #have > 0 and table.concat(have, ", ") or "none",
        #missing > 0 and table.concat(missing, ", ") or "none"))
    autoOrder(sessionBody)
    pageOrder(page)

    ConfigStore.onLoad = function()
        renderConfigList()
        buildRefresh()
        farmSync()
        if UI.homeRefresh then pcall(UI.homeRefresh) end
    end
    renderConfigList()
end

-- ==================================================================
-- BOOT
-- ==================================================================
-- Load the saved set first, so every control is built with real values.
if EXEC.readfile and EXEC.isfile then
    local ok, exists = pcall(EXEC.isfile, CONFIG.config.folder .. "/" .. CONFIG.config.name .. ".json")
    if ok and exists then
        ConfigStore.load(CONFIG.config.name, true)
    end
end

UI.mount()

buildHome()
buildRecon()
buildSpy()
buildBuild()
buildFarm()
buildAura()
buildMove()
buildFuzz()
buildGuard()
buildProbe()
buildConfig()

local startTab = CONFIG.ui.startTab or "home"
if not UI.pages[startTab] then startTab = "home" end
UI.showTab(startTab)
UI.updateStatus()
if UI.homeRefresh then pcall(UI.homeRefresh) end

-- Re-apply saved settings after the UI exists.
if Spy.enabled then
    Spy.start(true)
end
Guard.start()
ConfigStore.refreshList()

Recon.scan()

GENV.UniversalCheatHub = {
    version = CONFIG.version,
    gui = Hub.gui,
    config = CONFIG,
    spy = Spy,
    farm = Farm,
    aura = Aura,
    movement = Movement,
    recon = Recon,
    dump = Hub.copyDump,
    unload = Hub.unload,
    scan = function() Recon.scan() end,
}

print("=====================================================")
print("[UCH] Universal Cheat Hub v" .. CONFIG.version .. " is loaded.")
print("[UCH] 1) Recon: refresh scan. 2) Spy on and act once.")
print("[UCH] 3) Build: tap the captured call, then Use for Farm + Aura.")
print("[UCH] No attack remote? Features stay off and print one line.")
print("[UCH] Dump button copies remotes, scripts, calls and values.")
print("=====================================================")
