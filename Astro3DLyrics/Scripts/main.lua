-- Astro3DLyrics: in-world projected 3D lyrics for Astroneer (UE 4.27 / UE4SS v4.0.0)
-- Reads lyric state from the companion bridge file and renders UMG text anchored above the player,
-- projected through the live game camera so it scales and shifts with perspective.
local MOD_NAME = "Astro3DLyrics"

local function ResolveModDir()
    local ok, info = pcall(debug.getinfo, 1, "S")
    if ok and info and type(info.source) == "string" then
        local src = info.source
        if src:sub(1, 1) == "@" then src = src:sub(2) end
        src = src:gsub("/", "\\")
        local scriptsDir = src:match("^(.*\\)[^\\]+$")
        if scriptsDir then
            local modDir = scriptsDir:match("^(.*\\)[Ss]cripts\\$")
            if modDir then return modDir end
            return scriptsDir
        end
    end
    return "ue4ss\\Mods\\Astro3DLyrics\\"
end

local MOD_DIR = ResolveModDir()
local LOG_PATH = MOD_DIR .. "Astro3DLyrics.log"

local function Log(msg)
    local line = string.format("[%s] [%s] %s", os.date("%Y-%m-%d %H:%M:%S"), MOD_NAME, tostring(msg))
    local ok, f = pcall(io.open, LOG_PATH, "a")
    if ok and f then
        f:write(line, "\n")
        f:close()
    end
    print("[" .. MOD_NAME .. "] " .. tostring(msg) .. "\n")
end

local function Valid(obj)
    if obj == nil then return false end
    local ok, v = pcall(function() return obj:IsValid() end)
    return ok and v == true
end

local function NameOf(obj)
    if obj == nil then return "<nil>" end
    local ok, n = pcall(function() return obj:GetFullName() end)
    if ok and n then return tostring(n) end
    return "<invalid>"
end

local function MakeFText(str)
    if type(FText) == "function" then
        local ok, ft = pcall(FText, tostring(str))
        if ok and ft ~= nil then return ft end
    end
    local ok, ft = pcall(function()
        local lib = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
        return lib:Conv_StringToText(tostring(str))
    end)
    if ok and ft ~= nil then return ft end
    return nil
end

local UEHelpers = nil
do
    local ok, mod = pcall(require, "UEHelpers")
    if ok and mod then UEHelpers = mod end
end

-- ----------------------------- configuration -----------------------------
local bridgeAppData = os.getenv and os.getenv("LOCALAPPDATA")
if not bridgeAppData or bridgeAppData == "" then
    local userProfile = os.getenv and os.getenv("USERPROFILE")
    if userProfile and userProfile ~= "" then
        bridgeAppData = userProfile .. "\\AppData\\Local"
    else
        bridgeAppData = "."
    end
end

local CFG = {
    bridgePath = bridgeAppData .. "\\AstroneerLyric3D\\lyrics_state.txt",
    anchorHeightCm = 300.0,     -- world anchor height above the player root
    nextOffsetRightCm = 55.0,   -- next line visual offset to camera-right (world cm)
    nextOffsetDownCm = 64.0,    -- next line visual offset downward (world cm)
    refDistanceCm = 1020.0,     -- camera distance where scale = 1.0
    currentFont = 27,           -- current line base UMG (design) font size (x1.333 DPI = 36 px)
    nextFont = 16,              -- next line base UMG (design) font size (x1.333 DPI = 21 px)
    baseFontPx = 24.0,          -- companion default fontSizePx=24 maps to the stable 27/16 in-game sizes
    minScale = 0.45,
    maxScale = 1.75,
    followRate = 11.0,          -- smooth anchor follow speed
    pollSec = 0.10,
    staleSec = 8.0,
}

local COLOR = {
    sung = {R=1.00, G=0.80, B=0.24, A=1.0},
    rest = {R=1.00, G=0.97, B=0.88, A=1.0},
    wait = {R=0.80, G=0.92, B=1.00, A=1.0},
    next = {R=0.60, G=0.84, B=1.00, A=0.92},
}

-- Companion writes optional style keys (mainHex/sungHex/nextHex/fontPx) into the bridge file,
-- so desktop lyrics and in-game 3D lyrics share colors and font size. Older bridge files fall back.
local function ParseHexColor(hex, alpha, fallback)
    if type(hex) == "string" and #hex == 6 then
        local n = tonumber(hex, 16)
        if n then
            return {
                R = math.floor(n / 65536) / 255.0,
                G = math.floor((n % 65536) / 256) / 255.0,
                B = (n % 256) / 255.0,
                A = alpha or 1.0,
            }
        end
    end
    return fallback
end

local function ApplyBridgeStyle(bridge)
    if not bridge then return end
    local mainC = ParseHexColor(bridge.mainHex, 1.0, COLOR.rest)
    local sungC = ParseHexColor(bridge.sungHex, 1.0, COLOR.sung)
    local nextC = ParseHexColor(bridge.nextHex, 0.92, COLOR.next)
    COLOR.rest = mainC
    COLOR.wait = {R=mainC.R, G=mainC.G, B=mainC.B, A=1.0}
    COLOR.sung = sungC
    COLOR.next = nextC
end

local function BridgeFonts(bridge)
    local px = bridge and tonumber(bridge.fontPx)
    if not px or px < 16 then px = CFG.baseFontPx end
    if px > 96 then px = 96 end
    local f = px / CFG.baseFontPx
    local cur = math.floor(CFG.currentFont * f + 0.5)
    local nxt = math.floor(CFG.nextFont * f + 0.5)
    if cur < 12 then cur = 12 end
    if nxt < 8 then nxt = 8 end
    return cur, nxt
end

-- ----------------------------- bridge parsing -----------------------------
local function ReadBridge()
    local f = io.open(CFG.bridgePath, "r")
    if not f then return nil end
    local t = {}
    local ok = pcall(function()
        for line in f:lines() do
            local k, v = line:match("^([^=]+)=(.*)$")
            if k then t[k] = v end
        end
    end)
    f:close()
    if not ok or not t.ts then return nil end
    local ts = tonumber(t.ts)
    if ts then t.age = os.time() - ts / 1000.0 end
    return t
end

-- ----------------------------- UI state -----------------------------
local S = {
    handle = nil,
    widget = nil,
    canvas = nil,
    hbox = nil,
    slotH = nil,
    sungText = nil,
    restText = nil,
    nextText = nil,
    slotNext = nil,
    sig = nil,
    anchor = nil,
    lastTick = nil,
    lastBridge = nil,
    logAccum = 0,
    builtCount = 0,
    lastRender = {},
    layoutLogged = false,
    lyricsHidden = false,
    vw = 1920, vh = 1080,
    layoutLib = nil,
    createdWidgets = {},
}

local C = {}

local function ConstructText(tree, fontSize, color, justify, fontObj)
    local ok, text = pcall(StaticConstructObject, C.TextBlock, tree)
    if not ok or not Valid(text) then return nil end
    local f = text.Font
    f.FontObject = fontObj or C.fontObj
    f.Size = fontSize
    text:SetFont(f)
    text:SetColorAndOpacity({SpecifiedColor=color, ColorUseRule=0})
    text.ShadowOffset = {X=2, Y=2}
    text.ShadowColorAndOpacity = {SpecifiedColor={R=0.0,G=0.0,B=0.0,A=0.95}, ColorUseRule=0}
    text:SetVisibility(0)
    pcall(function() text:SetAutoWrapText(false) end)
    pcall(function() text:SetJustification(justify or 0) end)
    return text
end

-- Estimate rendered line width (UMG units) from UTF-8 bytes and font size.
-- Only used to center the HorizontalBox container; seam between gold/white is native layout.
local function EstimateWidth(s, fontPx)
    if not s or s == "" then return 0 end
    local w = 0.0
    local i = 1
    local n = #s
    while i <= n do
        local b = s:byte(i)
        if b < 128 then
            local c = string.char(b)
            local f = 0.56
            if c == " " then f = 0.28
            elseif c == "i" or c == "l" or c == "I" or c == "." or c == "," or c == "'" or c == ":" or c == ";" or c == "!" or c == "|" then f = 0.29
            elseif c == "m" or c == "w" or c == "M" or c == "W" then f = 0.86
            elseif c >= "A" and c <= "Z" then f = 0.68
            elseif c >= "0" and c <= "9" then f = 0.58
            elseif c == "-" or c == "(" or c == ")" or c == "[" or c == "]" then f = 0.36
            end
            w = w + f * fontPx
            i = i + 1
        elseif b >= 0xE0 then
            w = w + 1.28 * fontPx   -- CJK/Hangul glyphs render ~1.28x wider than the nominal font size
            i = i + 3
        elseif b >= 0xC0 then
            w = w + 0.56 * fontPx
            i = i + 2
        else
            i = i + 1
        end
    end
    return w
end

local function SetTextIfChanged(textObj, cacheKey, str)
    local key = cacheKey .. "_text"
    if S.lastRender[key] == str then return end
    S.lastRender[key] = str
    local ft = MakeFText(str or "")
    if ft ~= nil then pcall(function() textObj:SetText(ft) end) end
end

local function SetFontIfChanged(textObj, cacheKey, size)
    size = math.max(8, math.floor(size + 0.5))
    local key = cacheKey .. "_font"
    if S.lastRender[key] == size then return end
    S.lastRender[key] = size
    local okF, f = pcall(function() return textObj.Font end)
    if okF and f ~= nil then
        f.FontObject = C.fontObj
        f.Size = size
        pcall(function() textObj:SetFont(f) end)
    end
end

local function SetColorIfChanged(textObj, cacheKey, color)
    local key = cacheKey .. "_color"
    local sig = string.format("%.2f_%.2f_%.2f_%.2f", color.R, color.G, color.B, color.A or 1)
    if S.lastRender[key] == sig then return end
    S.lastRender[key] = sig
    pcall(function()
        textObj:SetColorAndOpacity({SpecifiedColor={R=color.R,G=color.G,B=color.B,A=color.A or 1.0}, ColorUseRule=0})
    end)
end

local function RemoveWidgetRef(w)
    if w == nil then return end
    local okV, v = pcall(function() return w:IsValid() end)
    pcall(function() w:SetVisibility(1) end)
    local ok1, e1 = pcall(function() w:RemoveFromViewport() end)
    local ok2, e2 = pcall(function() w:RemoveFromParent() end)
    Log(string.format("RemoveWidget valid=%s RemoveFromViewport=%s(%s) RemoveFromParent=%s(%s)",
        tostring(okV and v), tostring(ok1), tostring(ok1 and "ok" or e1), tostring(ok2), tostring(ok2 and "ok" or e2)))
end

local function DestroyWidget()
    if S.widget ~= nil then RemoveWidgetRef(S.widget) end
    for i = 1, #S.createdWidgets do
        if S.createdWidgets[i] ~= S.widget then RemoveWidgetRef(S.createdWidgets[i]) end
    end
    S.createdWidgets = {}
    S.widget = nil; S.canvas = nil; S.hbox = nil; S.slotH = nil
    S.sungText = nil; S.restText = nil; S.nextText = nil; S.slotNext = nil
    S.lastRender = {}
end

local function BuildUI(pc)
    DestroyWidget()
    S.builtCount = S.builtCount + 1
    local tag = "B" .. S.builtCount
    Log(tag .. " BuildUI on " .. NameOf(pc))

    C.UserWidget = StaticFindObject("/Script/UMG.UserWidget")
    C.WidgetTree = StaticFindObject("/Script/UMG.WidgetTree")
    C.CanvasPanel = StaticFindObject("/Script/UMG.CanvasPanel")
    C.HorizontalBox = StaticFindObject("/Script/UMG.HorizontalBox")
    C.TextBlock = StaticFindObject("/Script/UMG.TextBlock")
    C.lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    C.fontObj = StaticFindObject("/Game/UI/fonts/AstroneerFont.AstroneerFont")
    C.fontBold = StaticFindObject("/Game/UI/fonts/NDAstroneer-Bold_0_Font.NDAstroneer-Bold_0_Font")
    C.fontReg = StaticFindObject("/Game/UI/fonts/NDAstroneer-Regular_Font.NDAstroneer-Regular_Font")
    if not (Valid(C.UserWidget) and Valid(C.WidgetTree) and Valid(C.CanvasPanel) and Valid(C.HorizontalBox) and Valid(C.TextBlock) and Valid(C.lib) and Valid(C.fontObj)) then
        Log(tag .. " MISSING CLASS/FONT")
        return false
    end
    if not S.fontLogged then
        S.fontLogged = true
        Log("fontObj=" .. NameOf(C.fontObj))
        pcall(function()
            local list = FindAllOf("Font")
            if type(list) == "table" then
                local seen, parts = {}, {}
                for i = 1, #list do
                    local nm = NameOf(list[i])
                    if nm ~= "" and not seen[nm] then seen[nm] = true; table.insert(parts, nm) end
                end
                Log("loadedFonts(" .. #parts .. ")=" .. table.concat(parts, " | "))
            end
        end)
    end

    -- Use a null owning player so the widget lives on the GameViewport instead of a PlayerController.
    -- That lets it survive map transitions as one valid UObject (no stale ghost copies in the viewport).
    local okW, widget = pcall(function() return C.lib:Create(pc, C.UserWidget, nil) end)
    if not okW or not Valid(widget) then
        Log(tag .. " Create(null owner) failed: " .. tostring(widget) .. "; retrying with pc owner")
        local okW2, w2 = pcall(function() return C.lib:Create(pc, C.UserWidget, pc) end)
        okW, widget = okW2, w2
    end
    if not okW or not Valid(widget) then Log(tag .. " Create FAIL: " .. tostring(widget)); return false end
    Log(tag .. " widget created " .. NameOf(widget))
    local okRoot, errRoot = pcall(function() widget:AddToRoot() end)
    Log(tag .. " AddToRoot ok=" .. tostring(okRoot) .. " err=" .. tostring(errRoot))
    local okT, tree = pcall(StaticConstructObject, C.WidgetTree, widget)
    if not okT or not Valid(tree) then Log(tag .. " Tree FAIL"); return false end
    widget.WidgetTree = tree
    local okC, canvas = pcall(StaticConstructObject, C.CanvasPanel, tree)
    if not okC or not Valid(canvas) then Log(tag .. " Canvas FAIL"); return false end
    tree.RootWidget = canvas

    -- Current line container: HorizontalBox with two text blocks (sung gold + unsung light).
    local okH, hbox = pcall(StaticConstructObject, C.HorizontalBox, tree)
    if not okH or not Valid(hbox) then Log(tag .. " HBox FAIL"); return false end
    local okSH, slotH = pcall(function() return canvas:AddChildToCanvas(hbox) end)
    if not okSH or slotH == nil then Log(tag .. " HBox slot FAIL: " .. tostring(slotH)); return false end
    pcall(function() slotH:SetAnchors({Minimum={X=0,Y=0}, Maximum={X=0,Y=0}}) end)
    pcall(function() slotH:SetAlignment({X=0,Y=0.5}) end)
    pcall(function() slotH:SetAutoSize(false) end)
    pcall(function() slotH:SetSize({X=1200,Y=160}) end)
    pcall(function() slotH:SetPosition({X=960,Y=360}) end)
    pcall(function() hbox:SetVisibility(0) end)

    local curFontObj = (Valid(C.fontBold) and C.fontBold) or C.fontObj
    local nxtFontObj = curFontObj   -- same official Astroneer Bold face, smaller + light blue for next line
    Log(tag .. " fonts: current=" .. NameOf(curFontObj) .. " next=" .. NameOf(nxtFontObj))
    local sung = ConstructText(tree, CFG.currentFont, COLOR.sung, 0, curFontObj)
    local rest = ConstructText(tree, CFG.currentFont, COLOR.rest, 0, curFontObj)
    if sung == nil or rest == nil then Log(tag .. " current texts FAIL"); return false end
    local okA1, hbSlot1 = pcall(function() return hbox:AddChild(sung) end)
    local okA2, hbSlot2 = pcall(function() return hbox:AddChild(rest) end)
    Log(tag .. " HBox add children ok=" .. tostring(okA1) .. "/" .. tostring(okA2) .. " slots=" .. tostring(hbSlot1) .. "/" .. tostring(hbSlot2))

    local nextT = ConstructText(tree, CFG.nextFont, COLOR.next, 0, nxtFontObj)
    if nextT == nil then Log(tag .. " next text FAIL"); return false end
    local okSN, slotNext = pcall(function() return canvas:AddChildToCanvas(nextT) end)
    if not okSN or slotNext == nil then Log(tag .. " next slot FAIL: " .. tostring(slotNext)); return false end
    pcall(function() slotNext:SetAnchors({Minimum={X=0,Y=0}, Maximum={X=0,Y=0}}) end)
    pcall(function() slotNext:SetAlignment({X=0,Y=0}) end)
    pcall(function() slotNext:SetAutoSize(false) end)
    pcall(function() slotNext:SetSize({X=600,Y=60}) end)
    pcall(function() slotNext:SetPosition({X=960,Y=420}) end)

    pcall(function() widget:SetVisibility(4) end)
    pcall(function() widget:SetRenderOpacity(1.0) end)
    local okVP, vp = pcall(function() widget:AddToViewport(50) return widget:IsInViewport() end)
    Log(tag .. " AddToViewport ok=" .. tostring(okVP) .. " inViewport=" .. tostring(vp))
    local okOP, op = pcall(function() return widget:GetOwningPlayer() end)
    S.owner = (okOP and op) or nil
    Log(tag .. " owningPlayer=" .. tostring(okOP and NameOf(op) or op))

    S.widget = widget; S.canvas = canvas; S.hbox = hbox; S.slotH = slotH
    S.sungText = sung; S.restText = rest; S.nextText = nextT; S.slotNext = slotNext
    table.insert(S.createdWidgets, widget)
    S.lastRender = {}
    S.anchor = nil
    S.lastBridge = nil
    S.logAccum = 0
    return true
end

-- ----------------------------- vector / projection -----------------------------
local function Basis(rot)
    local p, y, r = math.rad(rot.Pitch or 0), math.rad(rot.Yaw or 0), math.rad(rot.Roll or 0)
    local cp, sp, cy, sy, cr, sr = math.cos(p), math.sin(p), math.cos(y), math.sin(y), math.cos(r), math.sin(r)
    local Fx, Fy, Fz = cp * cy, cp * sy, sp
    local R0x, R0y, R0z = -sy, cy, 0
    local U0x, U0y, U0z = -sp * cy, -sp * sy, cp
    -- UE FRotationMatrix signs: positive Roll rotates Right toward -Up and Up toward +Right.
    local Rx, Ry, Rz = R0x * cr - U0x * sr, R0y * cr - U0y * sr, R0z * cr - U0z * sr
    local Ux, Uy, Uz = R0x * sr + U0x * cr, R0y * sr + U0y * cr, R0z * sr + U0z * cr
    return {Fx=Fx,Fy=Fy,Fz=Fz}, {Rx=Rx,Ry=Ry,Rz=Rz}, {Ux=Ux,Uy=Uy,Uz=Uz}
end

local function WorldToScreen(wx, wy, wz, camLoc, camRot, fov, vw, vh)
    local F, R, U = Basis(camRot)
    local dx, dy, dz = wx - camLoc.X, wy - camLoc.Y, wz - camLoc.Z
    local depth = dx * F.Fx + dy * F.Fy + dz * F.Fz
    if depth <= 35 then return nil end
    local right = dx * R.Rx + dy * R.Ry + dz * R.Rz
    local up = dx * U.Ux + dy * U.Uy + dz * U.Uz
    local tanHalf = math.tan(math.rad(fov) * 0.5)
    if tanHalf < 0.05 then tanHalf = 0.05 end
    local focal = (vw * 0.5) / tanHalf
    local sx = vw * 0.5 + (right / depth) * focal
    local sy = vh * 0.5 - (up / depth) * focal
    return sx, sy, depth, R, U
end

local function GetViewportSize(pc)
    if S.layoutLib == nil then
        S.layoutLib = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
        Log("layoutLib=" .. NameOf(S.layoutLib))
    end
    if Valid(S.layoutLib) then
        local ok, size = pcall(function() return S.layoutLib:GetViewportSize(pc) end)
        if ok and size ~= nil then
            local x = tonumber(size.X) or 0
            local y = tonumber(size.Y) or 0
            if x > 100 and y > 100 then return x, y end
        elseif S.logAccum == 0 then
            Log("GetViewportSize ERR: " .. tostring(size))
        end
    end
    return 1920, 1080
end

local function Lerp(a, b, t) return a + (b - a) * t end

local function Render(pc, dt, now)
    if not (Valid(S.widget) and Valid(S.sungText) and Valid(S.restText) and Valid(S.nextText)) then return end

    local okCam, cam = pcall(function() return pc.PlayerCameraManager end)
    local okPawn, pawn = pcall(function() return pc.Pawn end)
    if not okCam or not Valid(cam) or not okPawn or not Valid(pawn) then return end
    local okLoc, camLoc = pcall(function() return cam:GetCameraLocation() end)
    local okRot, camRot = pcall(function() return cam:GetCameraRotation() end)
    local okFov, fov = pcall(function() return cam:GetFOVAngle() end)
    local okPL, pLoc = pcall(function() return pawn:K2_GetActorLocation() end)
    if not (okLoc and okRot and okFov and okPL and camLoc and camRot and pLoc and fov) then return end

    local vw, vh = GetViewportSize(pc)
    -- UMG canvas coordinates/fonts are in DPI-scaled design units (1920x1080 on a 2560x1440 screen -> scale 1.3333),
    -- while camera projection is in real pixels. Convert projection to design units so the widget lands on the
    -- true projected world position instead of being shifted right/down by the DPI factor.
    local dpi = 0
    if S.layoutLib and Valid(S.layoutLib) then
        local okD, d = pcall(function() return S.layoutLib:GetViewportScale(pc) end)
        if okD and tonumber(d) and tonumber(d) > 0.1 then dpi = tonumber(d) end
    end
    if dpi <= 0.1 then dpi = vw / 1920.0 end
    if dpi < 0.25 then dpi = 0.25 end
    if dpi > 4.0 then dpi = 4.0 end
    S.dpi = dpi
    local dw, dh = vw / dpi, vh / dpi
    S.vw, S.vh = dw, dh

    local b = ReadBridge()
    if b then S.lastBridge = b end
    local bridge = S.lastBridge
    ApplyBridgeStyle(bridge)
    local baseCurFont, baseNextFont = BridgeFonts(bridge)
    local current = bridge and bridge.current or ""
    local nextLine = bridge and bridge.next or ""
    local sung = bridge and bridge.sung or ""
    local rest = bridge and bridge.rest or ""
    local karaoke = bridge and tonumber(bridge.karaoke) or -1
    local stale = (not bridge) or (bridge.age and bridge.age > CFG.staleSec)

    -- Target world anchor: above the player's head along CAMERA-UP. The pawn's own up vector can lean
    -- sideways, while camera-up keeps the line centered over the character while still being a world point
    -- that scales with distance / follows the player.
    local _, _, camU0 = Basis(camRot)
    local upX, upY, upZ = camU0.Ux, camU0.Uy, camU0.Uz
    S.upVec = {X=upX, Y=upY, Z=upZ}
    local tx, ty, tz = pLoc.X + upX * CFG.anchorHeightCm, pLoc.Y + upY * CFG.anchorHeightCm, pLoc.Z + upZ * CFG.anchorHeightCm
    if S.anchor == nil then
        S.anchor = {X=tx, Y=ty, Z=tz}
    else
        local ddx, ddy, ddz = tx - S.anchor.X, ty - S.anchor.Y, tz - S.anchor.Z
        if (ddx*ddx + ddy*ddy + ddz*ddz) > 1200*1200 then
            S.anchor.X, S.anchor.Y, S.anchor.Z = tx, ty, tz
        else
            local alpha = 1.0 - math.exp(-CFG.followRate * 0.1)
            S.anchor.X = Lerp(S.anchor.X, tx, alpha)
            S.anchor.Y = Lerp(S.anchor.Y, ty, alpha)
            S.anchor.Z = Lerp(S.anchor.Z, tz, alpha)
        end
    end

    local visible = (not stale) and current ~= "" and bridge ~= nil
    if not visible then
        pcall(function() S.slotH:SetPosition({X=-4000, Y=-4000}) end)
        pcall(function() S.slotNext:SetPosition({X=-4000, Y=-4000}) end)
        return
    end

    local sx, sy, depth, camRight, camUp = WorldToScreen(S.anchor.X, S.anchor.Y, S.anchor.Z, camLoc, camRot, fov, dw, dh)
    if sx == nil then
        pcall(function() S.slotH:SetPosition({X=-4000, Y=-4000}) end)
        pcall(function() S.slotNext:SetPosition({X=-4000, Y=-4000}) end)
        return
    end

    local scale = CFG.refDistanceCm / depth
    if scale < CFG.minScale then scale = CFG.minScale end
    if scale > CFG.maxScale then scale = CFG.maxScale end
    local curFont = math.floor(baseCurFont * scale + 0.5)
    local nxtFont = math.floor(baseNextFont * scale + 0.5)

    -- Current line text: split karaoke into gold prefix + light suffix.
    if karaoke < 0 then
        -- Waiting dots / no karaoke: show whole current line in wait color.
        SetTextIfChanged(S.sungText, "sung", "")
        SetTextIfChanged(S.restText, "rest", current)
        SetColorIfChanged(S.restText, "rest", COLOR.wait)
    else
        SetTextIfChanged(S.sungText, "sung", sung)
        SetTextIfChanged(S.restText, "rest", rest)
        SetColorIfChanged(S.sungText, "sung", COLOR.sung)
        SetColorIfChanged(S.restText, "rest", COLOR.rest)
    end
    SetColorIfChanged(S.sungText, "sung", COLOR.sung)
    SetFontIfChanged(S.sungText, "sung", curFont)
    SetFontIfChanged(S.restText, "rest", curFont)
    -- Keep the HBox container wide enough (fixed size; AutoSize would cache tiny waiting-dot width),
    -- left-anchored at estimated line start so the native HBox layout keeps gold/white seamless.
    local leftStr = (karaoke < 0) and "" or sung
    local rightStr = (karaoke < 0) and current or rest
    local estW = EstimateWidth(leftStr, curFont) + EstimateWidth(rightStr, curFont)
    local boxW = math.max(400, estW * 1.3 + 120)
    local boxH = curFont * 1.9 + 24
    pcall(function() S.slotH:SetSize({X=boxW, Y=boxH}) end)
    pcall(function() S.slotH:SetPosition({X=sx - estW * 0.5, Y=sy}) end)

    -- Next line: offset to camera-right/down in world space, smaller font.
    if nextLine ~= "" then
        local nx, ny, nz = S.anchor.X, S.anchor.Y, S.anchor.Z
        -- Offset in CAMERA space (right / down), not world Z: Astroneer is played on spherical planets,
        -- so world axes are not screen-aligned (world Z can even be horizontal at the player's location).
        if camRight then
            nx = nx + camRight.Rx * CFG.nextOffsetRightCm
            ny = ny + camRight.Ry * CFG.nextOffsetRightCm
            nz = nz + camRight.Rz * CFG.nextOffsetRightCm
        end
        if camUp then
            nx = nx - camUp.Ux * CFG.nextOffsetDownCm
            ny = ny - camUp.Uy * CFG.nextOffsetDownCm
            nz = nz - camUp.Uz * CFG.nextOffsetDownCm
        end
        local nsx, nsy = WorldToScreen(nx, ny, nz, camLoc, camRot, fov, dw, dh)
        if nsx ~= nil then
            SetTextIfChanged(S.nextText, "next", nextLine)
            SetColorIfChanged(S.nextText, "next", COLOR.next)
            SetFontIfChanged(S.nextText, "next", nxtFont)
            local estNW = EstimateWidth(nextLine, nxtFont)
            pcall(function() S.slotNext:SetSize({X=math.max(200, estNW * 1.3 + 60), Y=nxtFont * 2 + 16}) end)
            pcall(function() S.slotNext:SetPosition({X=nsx - estNW * 0.5, Y=nsy - nxtFont * 0.8}) end)
            S.nextScreen = {nsx, nsy}
        else
            pcall(function() S.slotNext:SetPosition({X=-4000, Y=-4000}) end)
            S.nextScreen = nil
        end
    else
        pcall(function() S.slotNext:SetPosition({X=-4000, Y=-4000}) end)
    end

    if not S.layoutLogged then
        S.layoutLogged = true
        local pxs, pys = WorldToScreen(pLoc.X, pLoc.Y, pLoc.Z, camLoc, camRot, fov, dw, dh)
        Log(string.format("layout vw=%s vh=%s dpi=%.3f design=%.0fx%.0f pawnScreen=(%.0f,%.0f) anchor=(%.0f,%.0f,%.0f) depth=%.0f fov=%.1f scale=%.2f screen=(%.0f,%.0f) font=%d/%d",
            tostring(vw), tostring(vh), dpi, dw, dh, pxs or -1, pys or -1, S.anchor.X, S.anchor.Y, S.anchor.Z,
            depth, fov, scale, sx, sy, curFont, nxtFont))
    end

    -- Periodic diagnostic log (every ~5s)
    S.logAccum = S.logAccum + dt
    if S.logAccum >= 5.0 then
        S.logAccum = 0
        local nsp = S.nextScreen or {0,0}
        Log(string.format("render | depth=%.0f scale=%.2f screen=(%.0f,%.0f) nextScreen=(%.0f,%.0f) font=%d/%d | cur=%s | sung=%s | rest=%s | next=%s | memKB=%.1f",
            depth, scale, sx, sy, nsp[1], nsp[2], curFont, nxtFont, tostring(current), tostring(sung), tostring(rest), tostring(nextLine), collectgarbage("count")))
    end
end

local function RemoveOurWidget(reason)
    if S.widget == nil then return end
    local ok1, e1 = pcall(function() S.widget:SetVisibility(1) end)
    local ok2, e2 = pcall(function() S.widget:RemoveFromViewport() end)
    local ok3, e3 = pcall(function() S.widget:RemoveFromParent() end)
    Log("RemoveOurWidget(" .. tostring(reason) .. ") valid=" .. tostring(Valid(S.widget)) .. " ok=" .. tostring(ok1) .. "/" .. tostring(ok2) .. "/" .. tostring(ok3) .. " err=" .. tostring(e2) .. "/" .. tostring(e3))
    S.widget = nil; S.owner = nil; S.canvas = nil; S.hbox = nil; S.slotH = nil
    S.sungText = nil; S.restText = nil; S.nextText = nil; S.slotNext = nil
    S.lastRender = {}
    S.anchor = nil
end

local function ActiveWidgetSummary()
    if type(FindAllOf) ~= "function" then return "FindAllOf missing" end
    local okFA, list = pcall(FindAllOf, "UserWidget")
    if not okFA or type(list) ~= "table" then return "FindAllOf fail" end
    local counts, order, total = {}, {}, 0
    for i = 1, #list do
        local o = list[i]
        local inv = false
        pcall(function() inv = (o:IsInViewport() == true) end)
        if inv then
            total = total + 1
            local cname = "?"
            pcall(function() cname = NameOf(o:GetClass()) end)
            local short = cname:match("([^%./]+)$") or cname
            short = short:gsub("_C$", "")
            if counts[short] == nil then counts[short] = 0; table.insert(order, short) end
            counts[short] = counts[short] + 1
        end
    end
    local parts = {}
    for i = 1, #order do table.insert(parts, order[i] .. "x" .. counts[order[i]]) end
    return "n=" .. total .. " " .. table.concat(parts, ",")
end

local function Tick()
    local dt = CFG.pollSec
    local now = os.time()

    if not UEHelpers or not UEHelpers.GetPlayerController then return false end
    local okPc, pc = pcall(UEHelpers.GetPlayerController)
    if not okPc or not Valid(pc) then
        return false
    end
    local okPawn, pawn = pcall(function() return pc.Pawn end)
    local pawnName = (okPawn and Valid(pawn)) and NameOf(pawn) or "<no-pawn>"
    local worldName = ""
    local okW, world = pcall(function() return pc:GetWorld() end)
    if okW and Valid(world) then worldName = NameOf(world) end
    if worldName:find("EmptyLobby", 1, true) then return false end
    local sig = NameOf(pc) .. "|" .. pawnName .. "|" .. worldName
    if sig ~= S.sig then
        Log("PC/world now: " .. sig)
        S.sig = sig
        S.escMenu = false
        S.escSnap = nil
        S.stableTicks = 0
        -- If a pause flag was active across a controller/save change, make sure the widget is visible again.
        if S.widget ~= nil and Valid(S.widget) then pcall(function() S.widget:SetVisibility(S.lyricsHidden and 1 or 4) end) end
    end

    -- Pause/exit menu: the Esc keybind has already removed our widget while it was still valid.
    -- Do not rebuild until the pause menu is closed (Esc again, or Resume clicked -> camera/pawn moves).
    if S.escMenu then
        local closed = false
        local snap = S.escSnap
        if snap ~= nil then
            local okCam, cam = pcall(function() return pc.PlayerCameraManager end)
            local okPawn, pawn = pcall(function() return pc.Pawn end)
            if okCam and Valid(cam) and okPawn and Valid(pawn) then
                local okLoc, cl = pcall(function() return cam:GetCameraLocation() end)
                local okRot, cr = pcall(function() return cam:GetCameraRotation() end)
                local okPL, pl = pcall(function() return pawn:K2_GetActorLocation() end)
                if okLoc and okRot and okPL and cl and cr and pl then
                    local dx, dy, dz = cl.X - snap.cx, cl.Y - snap.cy, cl.Z - snap.cz
                    local px, py, pz = pl.X - snap.px, pl.Y - snap.py, pl.Z - snap.pz
                    local rot = math.abs((cr.Yaw or 0) - snap.yaw) + math.abs((cr.Pitch or 0) - snap.pitch)
                    if (dx*dx + dy*dy + dz*dz) > 9 or (px*px + py*py + pz*pz) > 9 or rot > 3 then closed = true end
                end
            end
        end
        if not closed then return false end
        S.escMenu = false; S.escSnap = nil
        if S.widget ~= nil and Valid(S.widget) then
            pcall(function() S.widget:SetVisibility(S.lyricsHidden and 1 or 4) end)
        end
        Log("escMenu cleared: camera/pawn moved (resumed via button) -> widget shown")
    end

    -- F8 hotkey toggled 3D lyrics off: keep the widget alive but collapsed, skip rendering/rebuilding.
    if S.lyricsHidden then
        if S.widget ~= nil and Valid(S.widget) then
            pcall(function() S.widget:SetVisibility(1) end)
        end
        return false
    end

    if S.widget == nil or not Valid(S.widget) then
        -- Only create once the player is actually in gameplay: the title screen shares the same map and
        -- PlayerController class, but its orbit camera sits thousands of cm away / off-screen.
        local canBuild = false
        local okCam, cam = pcall(function() return pc.PlayerCameraManager end)
        local okPawn, pawn = pcall(function() return pc.Pawn end)
        if okCam and Valid(cam) and okPawn and Valid(pawn) then
            local okLoc, camLoc = pcall(function() return cam:GetCameraLocation() end)
            local okRot, camRot = pcall(function() return cam:GetCameraRotation() end)
            local okFov, fov = pcall(function() return cam:GetFOVAngle() end)
            local okPL, pLoc = pcall(function() return pawn:K2_GetActorLocation() end)
            if okLoc and okRot and okFov and okPL and camLoc and camRot and pLoc and fov then
                local vw, vh = GetViewportSize(pc)
                local sx, sy, depth = WorldToScreen(pLoc.X, pLoc.Y, pLoc.Z + CFG.anchorHeightCm, camLoc, camRot, fov, vw, vh)
                -- Title screen camera sits ~850cm (transient) and then ~10300cm (orbit), while in-play camera is ~1220cm.
                -- Requiring depth >= 1000 keeps the widget from ever being created on the title screen.
                if sx ~= nil and depth >= 1000 and depth <= 4000 and sx >= 50 and sx <= vw - 50 and sy >= 120 and sy <= vh - 120 then
                    if S.builtSig == sig then
                        canBuild = true
                    else
                        S.stableTicks = (S.stableTicks or 0) + 1
                        if S.stableTicks >= 25 then canBuild = true end
                    end
                else
                    S.stableTicks = 0
                    local gateKey = sx and string.format("off depth=%.0f screen=(%.0f,%.0f)", depth, sx, sy) or "behind"
                    if S.lastGate ~= gateKey then S.lastGate = gateKey; Log("gate skip: " .. gateKey) end
                end
            end
        end
        if canBuild then
            S.layoutLogged = false
            local okB, resB = pcall(BuildUI, pc)
            if not okB then Log("BuildUI ERR: " .. tostring(resB)) end
            local ok = okB and resB
            if ok then S.builtSig = sig else S.widget = nil end
        end
    end
    if S.widget ~= nil then
        local okR, errR = pcall(Render, pc, dt, now)
        if not okR then
            S.errCount = (S.errCount or 0) + 1
            if S.errCount <= 5 or S.errCount % 50 == 0 then
                Log("Render ERR #" .. S.errCount .. ": " .. tostring(errR))
            end
        end
    end
    return false
end

-- Remove the UMG widget the moment the pause/exit menu is opened with Esc, while it is still valid.
do
    local okK, errK = pcall(function()
        RegisterKeyBind(Key.ESCAPE, function()
            if S.escMenu then
                -- Closing the pause menu: DO NOT rebuild/remove the UMG widget (recreating it repeatedly caused a crash
                -- on the next Esc). Just show the same widget again.
                S.escMenu = false; S.escSnap = nil
                if S.widget ~= nil and Valid(S.widget) then
                    if not S.lyricsHidden then pcall(function() S.widget:SetVisibility(4) end) end
                    Log("Esc resume -> widget shown again (same widget, no rebuild)")
                else
                    Log("Esc resume -> no valid widget, rebuild allowed")
                end
            else
                if not (S.widget ~= nil and Valid(S.widget)) then
                    -- Main menu / not yet in gameplay: don't arm the pause flag, otherwise the widget would never build.
                    Log("Esc ignored (no active lyric widget)")
                    return
                end
                S.escMenu = true
                local snap = nil
                local okP, pc = pcall(UEHelpers.GetPlayerController)
                if okP and Valid(pc) then
                    snap = {}
                    pcall(function()
                        local cam = pc.PlayerCameraManager
                        local cl = cam:GetCameraLocation()
                        local cr = cam:GetCameraRotation()
                        local pl = pc.Pawn:K2_GetActorLocation()
                        snap.cx, snap.cy, snap.cz = cl.X, cl.Y, cl.Z
                        snap.yaw, snap.pitch = cr.Yaw or 0, cr.Pitch or 0
                        snap.px, snap.py, snap.pz = pl.X, pl.Y, pl.Z
                    end)
                end
                S.escSnap = snap
                -- Only collapse (hide) the widget for the pause menu. Never RemoveFromViewport/RemoveFromParent here:
                -- the widget stays alive and the next Esc shows it again instantly without allocating a new UUserWidget.
                local okHide, errHide = pcall(function() S.widget:SetVisibility(1) end)
                Log("Esc pause -> widget collapsed (snapshot=" .. tostring(snap ~= nil) .. ", ok=" .. tostring(okHide) .. ", err=" .. tostring(errHide) .. ")")
            end
        end)
    end)
    Log("RegisterKeyBind ESC ok=" .. tostring(okK) .. " err=" .. tostring(errK))
end

-- F8: show / hide 3D lyrics (user-requested hotkey; does not change lyric timing offset).
do
    local okV, errV = pcall(function()
        RegisterKeyBind(Key.F8, function()
            if S.escMenu then
                Log("F8 ignored while Esc pause menu is active")
                return
            end
            if not (S.widget ~= nil and Valid(S.widget)) then
                Log("F8 ignored (no active lyric widget)")
                return
            end
            S.lyricsHidden = not S.lyricsHidden
            local okSet, errSet = pcall(function() S.widget:SetVisibility(S.lyricsHidden and 1 or 4) end)
            Log("F8 toggle 3D lyrics -> hidden=" .. tostring(S.lyricsHidden) .. " ok=" .. tostring(okSet) .. " err=" .. tostring(errSet))
        end)
    end)
    Log("RegisterKeyBind F8 ok=" .. tostring(okV) .. " err=" .. tostring(errV))
end

if LoopInGameThreadWithDelay then
    S.handle = LoopInGameThreadWithDelay(100, Tick)
    Log("loaded; version=1.5.8; bridge=" .. CFG.bridgePath .. "; handle=" .. tostring(S.handle))
else
    LoopAsync(100, Tick)
    Log("loaded; version=1.5.8 (LoopAsync); bridge=" .. CFG.bridgePath)
end
