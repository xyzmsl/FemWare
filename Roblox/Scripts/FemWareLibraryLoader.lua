--[[
    FemWare UI Library
    A drastic restyle of SkidHubLib — same API, new skin.

    Look:
      - near-black purple background
      - blue -> purple -> pink gradient on every accent
      - ">_ FemWare" monospace terminal title bar, window dots, blinking cursor
      - rounded corners, gradient neon edge-glow, left accent rails, sparkles

    API (unchanged from SkidHub, plus a few extras):
      local lib    = loadstring(...)()
      local win    = lib:Window("Title", accentColor?, closeKeybind?)
      lib:ChangePresetColor(color)         -- flat + gradient re-derived from one colour
      lib:SetGradient(ColorSequence)       -- NEW: full control of the accent gradient
      lib:Notification(title, desc, btn)

      local tab    = win:Tab("Name")
      tab:Button(text, callback)
      tab:Toggle(text, default, callback)        -- callback(state)
      tab:Slider(text, min, max, start, callback)-- callback(value)
      tab:Dropdown(text, list, callback)         -- callback(value)
      tab:Colorpicker(text, preset, callback)    -- callback(Color3)
      tab:Textbox(text, clearOnEnter, callback)  -- callback(text)
      tab:Bind(text, keyEnum, callback)          -- callback()
      local lbl = tab:Label(text)   lbl:Set(newText)   -- NEW: :Set
      tab:Divider(text?)                               -- NEW
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()

local OUT = Enum.EasingDirection.Out
local QUART = Enum.EasingStyle.Quart

------------------------------------------------------------------- THEME
local BG         = Color3.fromRGB(21, 18, 27)    -- window base
local BG_BAR     = Color3.fromRGB(27, 23, 35)    -- title bar
local ROW        = Color3.fromRGB(30, 26, 38)    -- element base
local ROW_HOVER  = Color3.fromRGB(39, 33, 50)    -- element hover
local TRACK      = Color3.fromRGB(46, 40, 58)    -- toggle / slider track
local STROKE     = Color3.fromRGB(123, 100, 181) -- border tint
local TEXT       = Color3.fromRGB(236, 232, 245)
local DIM        = Color3.fromRGB(139, 130, 153)
local WHITE      = Color3.fromRGB(255, 255, 255)

local FONT_TITLE = Enum.Font.Code        -- terminal
local FONT_HEAD  = Enum.Font.Code        -- tab names
local FONT_BODY  = Enum.Font.GothamMedium-- element labels
local FONT_MONO  = Enum.Font.Code        -- values / keybinds

-- Signature FemWare gradient: periwinkle -> purple -> pink
local FEMWARE_SEQ = ColorSequence.new({
    ColorSequenceKeypoint.new(0.00, Color3.fromRGB(143, 168, 240)),
    ColorSequenceKeypoint.new(0.50, Color3.fromRGB(177, 143, 217)),
    ColorSequenceKeypoint.new(1.00, Color3.fromRGB(231, 154, 200)),
})
local FEMWARE_FLAT = Color3.fromRGB(177, 143, 217)

local lib = {RainbowColorValue = 0, HueSelectionPosition = 0}
lib.Flags = {}            -- flag -> {get=fn, set=fn} for config save/load
local ConfigFolder = "FemWare"

-- register a saveable element under a flag (nil flag = not saved)
function lib:RegisterFlag(flag, getter, setter)
    if flag == nil then return end
    lib.Flags[tostring(flag)] = {get = getter, set = setter}
end

function lib:SetConfigFolder(name)
    ConfigFolder = name or "FemWare"
end

------------------------------------------------------------------- ACCENT SYSTEM
local AccentColor = FEMWARE_FLAT
local AccentSequence = FEMWARE_SEQ

local FlatAccentObjects = {} -- { {object, property}, ... }
local GradientObjects = {}   -- UIGradient instances tinting the accent

local function HueShift(color, dh, ds, dv)
    local h, s, v = Color3.toHSV(color)
    return Color3.fromHSV((h + (dh or 0)) % 1, math.clamp(s + (ds or 0), 0, 1), math.clamp(v + (dv or 0), 0, 1))
end

-- Build a cohesive blue->base->pink sweep around any single accent colour.
local function BuildSequence(base)
    return ColorSequence.new({
        ColorSequenceKeypoint.new(0.00, HueShift(base, -0.07, -0.04, 0.06)),
        ColorSequenceKeypoint.new(0.50, base),
        ColorSequenceKeypoint.new(1.00, HueShift(base, 0.08, 0.03, 0.00)),
    })
end

local function RegisterFlat(object, property)
    table.insert(FlatAccentObjects, {object, property})
    object[property] = AccentColor
end

-- Parent a themed UIGradient to `parent` (tints its fill / text / image).
local function NewAccentGradient(parent, rotation)
    local g = Instance.new("UIGradient")
    g.Color = AccentSequence
    g.Rotation = rotation or 0
    g.Parent = parent
    table.insert(GradientObjects, g)
    return g
end

local function ApplyAccent()
    for i = #FlatAccentObjects, 1, -1 do
        local entry = FlatAccentObjects[i]
        if entry[1].Parent then
            entry[1][entry[2]] = AccentColor
        else
            table.remove(FlatAccentObjects, i)
        end
    end
    for i = #GradientObjects, 1, -1 do
        local g = GradientObjects[i]
        if g.Parent then
            g.Color = AccentSequence
        else
            table.remove(GradientObjects, i)
        end
    end
end

function lib:ChangePresetColor(color)
    AccentColor = color
    AccentSequence = BuildSequence(color)
    ApplyAccent()
end

function lib:SetGradient(sequence)
    AccentSequence = sequence
    -- pull a representative flat colour from the middle of the sequence
    local kp = sequence.Keypoints
    AccentColor = kp[math.ceil(#kp / 2)].Value
    ApplyAccent()
end

------------------------------------------------------------------- HELPERS
local function Tween(object, duration, properties)
    local t = TweenService:Create(object, TweenInfo.new(duration, Enum.EasingStyle.Quad, OUT), properties)
    t:Play()
    return t
end

local function IsClick(input)
    return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function Corner(object, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 6)
    c.Parent = object
    return c
end

local function Stroke(object, thickness, color, transparency)
    local s = Instance.new("UIStroke")
    s.Thickness = thickness or 1
    s.Color = color or STROKE
    s.Transparency = transparency == nil and 0.6 or transparency
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = object
    return s
end

-- A thin vertical gradient rail down the left edge of a row.
local function AccentRail(parent, height)
    local rail = Instance.new("Frame")
    rail.Name = "Rail"
    rail.BorderSizePixel = 0
    rail.BackgroundColor3 = WHITE
    rail.Position = UDim2.new(0, 0, 0.5, 0)
    rail.AnchorPoint = Vector2.new(0, 0.5)
    rail.Size = UDim2.new(0, 3, 0, height or 24)
    rail.Parent = parent
    Corner(rail, 2)
    NewAccentGradient(rail, 90)
    return rail
end

local function Sparkle(parent, position, size)
    local s = Instance.new("TextLabel")
    s.Name = "Sparkle"
    s.BackgroundTransparency = 1
    s.Text = "\u{2726}" -- ✦
    s.Font = Enum.Font.GothamBold
    s.TextSize = size or 13
    s.Size = UDim2.new(0, 16, 0, 16)
    s.Position = position
    s.TextColor3 = WHITE
    NewAccentGradient(s, 45)
    s.Parent = parent
    -- gentle twinkle
    task.spawn(function()
        while s.Parent do
            Tween(s, 1.1, {TextTransparency = 0.6})
            task.wait(1.2)
            if not s.Parent then break end
            Tween(s, 1.1, {TextTransparency = 0})
            task.wait(1.2)
        end
    end)
    return s
end

local function AddHover(button)
    button.MouseEnter:Connect(function()
        Tween(button, .25, {BackgroundColor3 = ROW_HOVER})
    end)
    button.MouseLeave:Connect(function()
        Tween(button, .2, {BackgroundColor3 = ROW})
    end)
end

-- CoreGui is only writable from elevated contexts; fall back to PlayerGui.
local function GetGuiParent()
    local ok, cg = pcall(function()
        local c = game:GetService("CoreGui")
        local probe = Instance.new("Folder")
        probe.Parent = c
        probe:Destroy()
        return c
    end)
    if ok and cg then
        return cg
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local ui = Instance.new("ScreenGui")
ui.Name = "FemWare"
ui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ui.ResetOnSpawn = false
ui.Parent = GetGuiParent()

------------------------------------------------------------------- GLOBAL LOOPS
-- Rainbow value (used by the colour picker), time-based so FPS doesn't change its speed.
RunService.Heartbeat:Connect(function(dt)
    lib.RainbowColorValue = (lib.RainbowColorValue + dt / 8.5) % 1
    lib.HueSelectionPosition = (1 - lib.RainbowColorValue) * 80
end)

-- Living shimmer: drift every accent gradient's offset very slightly.
RunService.Heartbeat:Connect(function()
    local ox = math.sin(os.clock() * 0.6) * 0.12
    for i = #GradientObjects, 1, -1 do
        local g = GradientObjects[i]
        if g.Parent then
            g.Offset = Vector2.new(ox, 0)
        else
            table.remove(GradientObjects, i)
        end
    end
end)

------------------------------------------------------------------- DRAGGING
local function MakeDraggable(handle, object)
    local dragging = false
    local dragInput, dragStart, startPos

    local function update(input)
        local delta = input.Position - dragStart
        object.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end

    handle.InputBegan:Connect(function(input)
        if IsClick(input) then
            dragging = true
            dragStart = input.Position
            startPos = object.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    handle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            update(input)
        end
    end)
end

------------------------------------------------------------------- TYPEWRITER
local function Typewrite(label, fullText, perChar)
    label.Text = ""
    for i = 1, #fullText do
        if not label.Parent then return end
        label.Text = string.sub(fullText, 1, i)
        task.wait(perChar or 0.03)
    end
end

------------------------------------------------------------------- LOADING
-- Plays a FemWare "boot" splash and yields until it finishes.
-- Call it before lib:Window, e.g. lib:Loading("FemWare", "booting...", 3)
function lib:Loading(titleText, subtitle, duration)
    titleText = titleText or "FemWare"
    subtitle = subtitle or "initializing..."
    duration = duration or 3

    local Backdrop = Instance.new("TextButton")
    Backdrop.Name = "FemWareLoading"
    Backdrop.Parent = ui
    Backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    Backdrop.BackgroundTransparency = 1
    Backdrop.BorderSizePixel = 0
    Backdrop.Size = UDim2.new(1, 0, 1, 0)
    Backdrop.AutoButtonColor = false
    Backdrop.Modal = true
    Backdrop.Text = ""
    Backdrop.ZIndex = 50

    local Card = Instance.new("Frame")
    Card.Parent = Backdrop
    Card.AnchorPoint = Vector2.new(0.5, 0.5)
    Card.BackgroundColor3 = BG
    Card.BorderSizePixel = 0
    Card.Position = UDim2.new(0.5, 0, 0.5, 0)
    Card.Size = UDim2.new(0, 0, 0, 0)
    Card.ClipsDescendants = true
    Card.ZIndex = 51
    Corner(Card, 12)
    local cStroke = Stroke(Card, 1.6, STROKE, 0.25)
    NewAccentGradient(cStroke, 45)

    local dotColors = {Color3.fromRGB(143, 168, 240), Color3.fromRGB(177, 143, 217), Color3.fromRGB(231, 154, 200)}
    for i = 1, 3 do
        local dot = Instance.new("Frame")
        dot.Parent = Card
        dot.BackgroundColor3 = dotColors[i]
        dot.BorderSizePixel = 0
        dot.Position = UDim2.new(0, 16 + (i - 1) * 16, 0, 16)
        dot.Size = UDim2.new(0, 8, 0, 8)
        Corner(dot, 4)
    end

    local Logo = Instance.new("TextLabel")
    Logo.Parent = Card
    Logo.BackgroundTransparency = 1
    Logo.Position = UDim2.new(0, 24, 0, 42)
    Logo.Size = UDim2.new(1, -48, 0, 34)
    Logo.Font = FONT_TITLE
    Logo.Text = ""
    Logo.TextColor3 = TEXT
    Logo.TextSize = 26
    Logo.TextXAlignment = Enum.TextXAlignment.Left

    local Sub = Instance.new("TextLabel")
    Sub.Parent = Card
    Sub.BackgroundTransparency = 1
    Sub.Position = UDim2.new(0, 24, 0, 82)
    Sub.Size = UDim2.new(1, -90, 0, 18)
    Sub.Font = FONT_MONO
    Sub.Text = ""
    Sub.TextColor3 = DIM
    Sub.TextSize = 13
    Sub.TextXAlignment = Enum.TextXAlignment.Left

    local Pct = Instance.new("TextLabel")
    Pct.Parent = Card
    Pct.BackgroundTransparency = 1
    Pct.AnchorPoint = Vector2.new(1, 1)
    Pct.Position = UDim2.new(1, -24, 1, -34)
    Pct.Size = UDim2.new(0, 60, 0, 16)
    Pct.Font = FONT_MONO
    Pct.Text = "0%"
    Pct.TextColor3 = DIM
    Pct.TextSize = 12
    Pct.TextXAlignment = Enum.TextXAlignment.Right

    local Track = Instance.new("Frame")
    Track.Parent = Card
    Track.BackgroundColor3 = TRACK
    Track.BorderSizePixel = 0
    Track.AnchorPoint = Vector2.new(0, 1)
    Track.Position = UDim2.new(0, 24, 1, -22)
    Track.Size = UDim2.new(1, -48, 0, 6)
    Corner(Track, 3)

    local Fill = Instance.new("Frame")
    Fill.Parent = Track
    Fill.BackgroundColor3 = WHITE
    Fill.BorderSizePixel = 0
    Fill.Size = UDim2.new(0, 0, 1, 0)
    Corner(Fill, 3)
    NewAccentGradient(Fill, 0)

    Sparkle(Card, UDim2.new(1, -36, 0, 12), 13)

    Tween(Backdrop, .3, {BackgroundTransparency = 0.35})
    Card:TweenSize(UDim2.new(0, 340, 0, 150), OUT, QUART, .5, true)
    task.wait(0.35)

    task.spawn(function() Typewrite(Logo, ">_ " .. titleText, 0.04) end)
    task.wait(0.25)
    task.spawn(function() Typewrite(Sub, subtitle, 0.02) end)

    local startClock = os.clock()
    while true do
        local a = math.clamp((os.clock() - startClock) / duration, 0, 1)
        Fill.Size = UDim2.new(a, 0, 1, 0)
        Pct.Text = tostring(math.floor(a * 100)) .. "%"
        if a >= 1 then break end
        task.wait()
    end

    Sub.Text = "ready"
    task.wait(0.25)

    Card:TweenSize(UDim2.new(0, 0, 0, 0), OUT, QUART, .4, true)
    Tween(Backdrop, .35, {BackgroundTransparency = 1})
    task.wait(0.45)
    Backdrop:Destroy()
end

------------------------------------------------------------------- TOASTS
-- Stacking toast notifications in the bottom-right, independent of any window.
local ToastHolder
local function EnsureToastHolder()
    if ToastHolder and ToastHolder.Parent then
        return ToastHolder
    end
    ToastHolder = Instance.new("Frame")
    ToastHolder.Name = "FemWareToasts"
    ToastHolder.Parent = ui
    ToastHolder.BackgroundTransparency = 1
    ToastHolder.AnchorPoint = Vector2.new(1, 1)
    ToastHolder.Position = UDim2.new(1, -16, 1, -16)
    ToastHolder.Size = UDim2.new(0, 270, 1, -32)
    ToastHolder.ZIndex = 60
    local l = Instance.new("UIListLayout")
    l.Parent = ToastHolder
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.HorizontalAlignment = Enum.HorizontalAlignment.Right
    l.VerticalAlignment = Enum.VerticalAlignment.Bottom
    l.Padding = UDim.new(0, 8)
    return ToastHolder
end

local TOAST_TYPES = {
    info    = Color3.fromRGB(143, 168, 240),
    success = Color3.fromRGB(126, 217, 163),
    warn    = Color3.fromRGB(240, 205, 120),
    error   = Color3.fromRGB(231, 120, 140),
}

-- lib:Notify("text")  or  lib:Notify({Title=, Content=, Duration=, Type=})
-- Type is one of: info | success | warn | error. Returns a handle with :Close().
function lib:Notify(opts)
    if type(opts) == "string" then opts = {Title = opts} end
    opts = opts or {}
    local holder = EnsureToastHolder()
    local duration = opts.Duration or 4
    local accent = TOAST_TYPES[string.lower(tostring(opts.Type or "info"))] or TOAST_TYPES.info

    local Slot = Instance.new("Frame")
    Slot.Name = "Toast"
    Slot.Parent = holder
    Slot.BackgroundTransparency = 1
    Slot.Size = UDim2.new(1, 0, 0, 0)
    Slot.AutomaticSize = Enum.AutomaticSize.Y
    Slot.ClipsDescendants = true
    Slot.ZIndex = 61

    local Card = Instance.new("TextButton")
    Card.Name = "Card"
    Card.Parent = Slot
    Card.AutoButtonColor = false
    Card.Text = ""
    Card.BackgroundColor3 = BG_BAR
    Card.BorderSizePixel = 0
    Card.Position = UDim2.new(1.1, 0, 0, 0)
    Card.Size = UDim2.new(1, 0, 0, 0)
    Card.AutomaticSize = Enum.AutomaticSize.Y
    Card.ZIndex = 61
    Corner(Card, 8)
    local cStroke = Stroke(Card, 1.3, STROKE, 0.3)
    NewAccentGradient(cStroke, 45)

    local Rail = Instance.new("Frame")
    Rail.Parent = Card
    Rail.BorderSizePixel = 0
    Rail.BackgroundColor3 = accent
    Rail.Position = UDim2.new(0, 0, 0, 0)
    Rail.Size = UDim2.new(0, 3, 1, 0)
    Rail.ZIndex = 62
    Corner(Rail, 2)

    local hold = Instance.new("Frame")
    hold.Parent = Card
    hold.BackgroundTransparency = 1
    hold.Size = UDim2.new(1, 0, 0, 0)
    hold.AutomaticSize = Enum.AutomaticSize.Y
    local hLayout = Instance.new("UIListLayout")
    hLayout.Parent = hold
    hLayout.SortOrder = Enum.SortOrder.LayoutOrder
    hLayout.Padding = UDim.new(0, 3)
    local hPad = Instance.new("UIPadding")
    hPad.Parent = hold
    hPad.PaddingLeft = UDim.new(0, 16)
    hPad.PaddingRight = UDim.new(0, 12)
    hPad.PaddingTop = UDim.new(0, 10)
    hPad.PaddingBottom = UDim.new(0, 12)

    local Title = Instance.new("TextLabel")
    Title.Parent = hold
    Title.BackgroundTransparency = 1
    Title.Size = UDim2.new(1, 0, 0, 0)
    Title.AutomaticSize = Enum.AutomaticSize.Y
    Title.Font = FONT_TITLE
    Title.Text = ">_ " .. tostring(opts.Title or "FemWare")
    Title.TextColor3 = TEXT
    Title.TextSize = 14
    Title.TextWrapped = true
    Title.TextXAlignment = Enum.TextXAlignment.Left
    Title.ZIndex = 62

    if opts.Content and #tostring(opts.Content) > 0 then
        local Body = Instance.new("TextLabel")
        Body.Parent = hold
        Body.LayoutOrder = 2
        Body.BackgroundTransparency = 1
        Body.Size = UDim2.new(1, 0, 0, 0)
        Body.AutomaticSize = Enum.AutomaticSize.Y
        Body.Font = FONT_BODY
        Body.Text = tostring(opts.Content)
        Body.TextColor3 = DIM
        Body.TextSize = 13
        Body.TextWrapped = true
        Body.TextXAlignment = Enum.TextXAlignment.Left
        Body.ZIndex = 62
    end

    local Prog = Instance.new("Frame")
    Prog.Parent = Card
    Prog.BorderSizePixel = 0
    Prog.BackgroundColor3 = accent
    Prog.AnchorPoint = Vector2.new(0, 1)
    Prog.Position = UDim2.new(0, 0, 1, 0)
    Prog.Size = UDim2.new(1, 0, 0, 2)
    Prog.ZIndex = 62

    local dismissed = false
    local function dismiss()
        if dismissed then return end
        dismissed = true
        Card:TweenPosition(UDim2.new(1.1, 0, 0, 0), OUT, QUART, .3, true)
        task.wait(0.32)
        Slot:Destroy()
    end
    Card.MouseButton1Click:Connect(dismiss)

    Card:TweenPosition(UDim2.new(0, 0, 0, 0), OUT, QUART, .35, true)
    task.spawn(function()
        local t0 = os.clock()
        while not dismissed do
            local a = (os.clock() - t0) / duration
            if a >= 1 then break end
            Prog.Size = UDim2.new(1 - a, 0, 0, 2)
            task.wait()
        end
        dismiss()
    end)

    return {Close = dismiss}
end

------------------------------------------------------------------- CONFIG
-- Executors expose a file API as globals; feature-detect so this degrades
-- gracefully where it's missing (MacSploit, Madium and most others have it).
local function hasFileAPI()
    return type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
end

local function ensureFolder(path)
    if type(isfolder) == "function" and type(makefolder) == "function" then
        if not isfolder(path) then pcall(makefolder, path) end
    end
end

-- make stored values JSON-safe (Color3 isn't, on its own)
local function serialize(v)
    if typeof(v) == "Color3" then
        return {__t = "Color3", r = v.R, g = v.G, b = v.B}
    end
    return v
end
local function deserialize(v)
    if type(v) == "table" and v.__t == "Color3" then
        return Color3.new(v.r, v.g, v.b)
    end
    return v
end

local function configPath(name)
    return ConfigFolder .. "/configs/" .. tostring(name or "default") .. ".json"
end

function lib:SaveConfig(name)
    if not hasFileAPI() then
        lib:Notify({Title = "Config", Content = "This executor has no file API.", Type = "error"})
        return false
    end
    local data = {}
    for flag, entry in pairs(lib.Flags) do
        local ok, v = pcall(entry.get)
        if ok then data[flag] = serialize(v) end
    end
    local ok, json = pcall(function() return HttpService:JSONEncode(data) end)
    if not ok then return false end
    ensureFolder(ConfigFolder)
    ensureFolder(ConfigFolder .. "/configs")
    return (pcall(writefile, configPath(name), json))
end

function lib:LoadConfig(name)
    if not hasFileAPI() then return false end
    local path = configPath(name)
    if not isfile(path) then return false end
    local ok, raw = pcall(readfile, path)
    if not ok then return false end
    local ok2, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not ok2 or type(data) ~= "table" then return false end
    for flag, val in pairs(data) do
        local entry = lib.Flags[flag]
        if entry and entry.set then
            pcall(entry.set, deserialize(val))
        end
    end
    return true
end

function lib:DeleteConfig(name)
    if type(delfile) ~= "function" or not hasFileAPI() then return false end
    local path = configPath(name)
    if not isfile(path) then return false end
    return (pcall(delfile, path))
end

function lib:ListConfigs()
    local out = {}
    if type(listfiles) ~= "function" or type(isfolder) ~= "function" then return out end
    local dir = ConfigFolder .. "/configs"
    if not isfolder(dir) then return out end
    local ok, files = pcall(listfiles, dir)
    if not ok then return out end
    for _, f in ipairs(files) do
        local nm = string.match(f, "([^/\\]+)%.json$")
        if nm then out[#out + 1] = nm end
    end
    return out
end

------------------------------------------------------------------- KEY SYSTEM
-- Gate screen. Yields until the user enters a valid key (returns true) or
-- closes it (returns false). The entered key is only compared locally against
-- the keys you provide / fetch — nothing the user types is sent anywhere.
-- opts = { Enabled=, Title=, Note=, Key="X" or Keys={...}, Url="https://.../key.txt"?, GetKeyLink=? }
-- Toggle it globally with lib:SetKeySystem(false), or per call with opts.Enabled.
-- When disabled it does nothing and returns true, so you can leave the call in.
local KeySystemEnabled = true
function lib:SetKeySystem(state)
    KeySystemEnabled = state and true or false
end

function lib:KeySystem(opts)
    opts = opts or {}
    local enabled = opts.Enabled
    if enabled == nil then enabled = KeySystemEnabled end
    if not enabled then return true end
    local validKeys = {}
    if type(opts.Keys) == "table" then
        for _, k in ipairs(opts.Keys) do validKeys[tostring(k)] = true end
    end
    if opts.Key then validKeys[tostring(opts.Key)] = true end
    if opts.Url then
        local ok, body = pcall(function() return game:HttpGet(opts.Url) end)
        if ok and type(body) == "string" then
            for line in string.gmatch(body, "[^\r\n]+") do
                validKeys[(string.gsub(line, "%s+$", ""))] = true
            end
        end
    end

    local Backdrop = Instance.new("TextButton")
    Backdrop.Name = "FemWareKey"
    Backdrop.Parent = ui
    Backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    Backdrop.BackgroundTransparency = 1
    Backdrop.BorderSizePixel = 0
    Backdrop.Size = UDim2.new(1, 0, 1, 0)
    Backdrop.AutoButtonColor = false
    Backdrop.Modal = true
    Backdrop.Text = ""
    Backdrop.ZIndex = 70

    local Card = Instance.new("Frame")
    Card.Parent = Backdrop
    Card.AnchorPoint = Vector2.new(0.5, 0.5)
    Card.BackgroundColor3 = BG
    Card.BorderSizePixel = 0
    Card.Position = UDim2.new(0.5, 0, 0.5, 0)
    Card.Size = UDim2.new(0, 0, 0, 0)
    Card.ClipsDescendants = true
    Card.ZIndex = 71
    Corner(Card, 12)
    local cStroke = Stroke(Card, 1.6, STROKE, 0.25)
    NewAccentGradient(cStroke, 45)

    local dotColors = {Color3.fromRGB(143, 168, 240), Color3.fromRGB(177, 143, 217), Color3.fromRGB(231, 154, 200)}
    for i = 1, 3 do
        local dot = Instance.new("Frame")
        dot.Parent = Card
        dot.BackgroundColor3 = dotColors[i]
        dot.BorderSizePixel = 0
        dot.Position = UDim2.new(0, 16 + (i - 1) * 16, 0, 16)
        dot.Size = UDim2.new(0, 8, 0, 8)
        dot.ZIndex = 72
        Corner(dot, 4)
    end
    Sparkle(Card, UDim2.new(1, -34, 0, 12), 13)

    local Title = Instance.new("TextLabel")
    Title.Parent = Card
    Title.BackgroundTransparency = 1
    Title.Position = UDim2.new(0, 22, 0, 40)
    Title.Size = UDim2.new(1, -44, 0, 28)
    Title.Font = FONT_TITLE
    Title.Text = ">_ " .. (opts.Title or "FemWare") .. " key"
    Title.TextColor3 = TEXT
    Title.TextSize = 20
    Title.TextXAlignment = Enum.TextXAlignment.Left
    Title.ZIndex = 72

    local Note = Instance.new("TextLabel")
    Note.Parent = Card
    Note.BackgroundTransparency = 1
    Note.Position = UDim2.new(0, 22, 0, 70)
    Note.Size = UDim2.new(1, -44, 0, 18)
    Note.Font = FONT_MONO
    Note.Text = opts.Note or "paste your key to continue"
    Note.TextColor3 = DIM
    Note.TextSize = 12
    Note.TextXAlignment = Enum.TextXAlignment.Left
    Note.ZIndex = 72

    local Field = Instance.new("Frame")
    Field.Parent = Card
    Field.BackgroundColor3 = TRACK
    Field.BorderSizePixel = 0
    Field.Position = UDim2.new(0, 22, 0, 96)
    Field.Size = UDim2.new(1, -44, 0, 34)
    Field.ZIndex = 72
    Corner(Field, 6)
    local fStroke = Stroke(Field, 1, STROKE, 0.5)

    local Box = Instance.new("TextBox")
    Box.Parent = Field
    Box.BackgroundTransparency = 1
    Box.Position = UDim2.new(0, 10, 0, 0)
    Box.Size = UDim2.new(1, -20, 1, 0)
    Box.Font = FONT_MONO
    Box.Text = ""
    Box.PlaceholderText = "key..."
    Box.PlaceholderColor3 = DIM
    Box.TextColor3 = TEXT
    Box.TextSize = 13
    Box.TextXAlignment = Enum.TextXAlignment.Left
    Box.ClearTextOnFocus = false
    Box.ZIndex = 73

    local Status = Instance.new("TextLabel")
    Status.Parent = Card
    Status.BackgroundTransparency = 1
    Status.Position = UDim2.new(0, 22, 1, -30)
    Status.Size = UDim2.new(1, -44, 0, 16)
    Status.Font = FONT_MONO
    Status.Text = ""
    Status.TextColor3 = DIM
    Status.TextSize = 12
    Status.TextXAlignment = Enum.TextXAlignment.Left
    Status.ZIndex = 72

    local function MakeBtn(txt, xScale, wOffset, xOffset)
        local b = Instance.new("TextButton")
        b.Parent = Card
        b.BackgroundColor3 = TRACK
        b.BorderSizePixel = 0
        b.AnchorPoint = Vector2.new(0, 1)
        b.Position = UDim2.new(xScale, xOffset, 1, -40)
        b.Size = UDim2.new(0.5, wOffset, 0, 34)
        b.AutoButtonColor = false
        b.Font = FONT_BODY
        b.Text = txt
        b.TextColor3 = TEXT
        b.TextSize = 13
        b.ZIndex = 72
        Corner(b, 6)
        Stroke(b, 1, STROKE, 0.7)
        b.MouseEnter:Connect(function() Tween(b, .2, {BackgroundColor3 = ROW_HOVER}) end)
        b.MouseLeave:Connect(function() Tween(b, .2, {BackgroundColor3 = TRACK}) end)
        return b
    end

    local hasLink = opts.GetKeyLink ~= nil
    local Check, GetKey
    if hasLink then
        GetKey = MakeBtn("Get Key", 0, -28, 22)
        Check = MakeBtn("Check", 0.5, -28, 6)
    else
        Check = MakeBtn("Check", 0, -44, 22)
        Check.Size = UDim2.new(1, -44, 0, 34)
        Check.Position = UDim2.new(0, 22, 1, -40)
    end
    AccentRail(Check, 18)

    local done, success = false, false

    Check.MouseButton1Click:Connect(function()
        local entered = (string.gsub(Box.Text, "^%s*(.-)%s*$", "%1"))
        if validKeys[entered] then
            success = true
            Status.Text = "key accepted"
            Status.TextColor3 = Color3.fromRGB(126, 217, 163)
            Card:TweenSize(UDim2.new(0, 0, 0, 0), OUT, QUART, .4, true)
            Tween(Backdrop, .35, {BackgroundTransparency = 1})
            task.wait(0.45)
            done = true
        else
            Status.Text = "invalid key"
            Status.TextColor3 = Color3.fromRGB(231, 120, 140)
            Tween(fStroke, .1, {Color = Color3.fromRGB(231, 120, 140), Transparency = 0.1})
            task.delay(0.6, function() Tween(fStroke, .3, {Color = STROKE, Transparency = 0.5}) end)
        end
    end)

    if hasLink then
        GetKey.MouseButton1Click:Connect(function()
            local clip = setclipboard or toclipboard or (syn and syn.write_clipboard)
            if clip then
                pcall(clip, tostring(opts.GetKeyLink))
                Status.Text = "link copied to clipboard"
                Status.TextColor3 = DIM
            else
                Status.Text = "no clipboard access"
            end
        end)
    end

    Tween(Backdrop, .3, {BackgroundTransparency = 0.4})
    Card:TweenSize(UDim2.new(0, 320, 0, 200), OUT, QUART, .5, true)

    repeat task.wait() until done
    Backdrop:Destroy()
    return success
end

------------------------------------------------------------------- WINDOW
-- Window(title, accentColor?, closebind?)                 -- classic
-- Window(title, anything, versionString, subtitleOverride?) -- 3-part title
-- The subtitle under the main title auto-detects the current game's name
-- (pass subtitleOverride to set it manually). A non-Color3 2nd arg is ignored,
-- so Window("FemWare", "placeholder", "v1.1.2") works and the game is detected.
function lib:Window(text, b, c, subtitleOverride)
    local accent = (typeof(b) == "Color3") and b or nil
    local version = (type(c) == "string") and c or nil
    local closebind = (typeof(c) == "EnumItem") and c or Enum.KeyCode.RightControl

    if accent then
        lib:ChangePresetColor(accent)
    else
        AccentColor = FEMWARE_FLAT
        AccentSequence = FEMWARE_SEQ
        ApplyAccent()
    end
    local CloseBind = closebind
    local firstTab = true

    local Main = Instance.new("Frame")
    Main.Name = "Main"
    Main.Parent = ui
    Main.AnchorPoint = Vector2.new(0.5, 0.5)
    Main.BackgroundColor3 = BG
    Main.BorderSizePixel = 0
    Main.Position = UDim2.new(0.5, 0, 0.5, 0)
    Main.Size = UDim2.new(0, 0, 0, 0)
    Main.ClipsDescendants = true
    Corner(Main, 10)

    -- gradient neon edge-glow
    local mainStroke = Stroke(Main, 1.6, STROKE, 0.25)
    NewAccentGradient(mainStroke, 45)

    -- title bar
    local TopBar = Instance.new("Frame")
    TopBar.Name = "TopBar"
    TopBar.Parent = Main
    TopBar.BackgroundColor3 = BG_BAR
    TopBar.BorderSizePixel = 0
    TopBar.Size = UDim2.new(1, 0, 0, 41)
    Corner(TopBar, 10)
    local barFill = Instance.new("Frame")
    barFill.BackgroundColor3 = BG_BAR
    barFill.BorderSizePixel = 0
    barFill.Position = UDim2.new(0, 0, 1, -10)
    barFill.Size = UDim2.new(1, 0, 0, 10)
    barFill.Parent = TopBar

    local underline = Instance.new("Frame")
    underline.Name = "Underline"
    underline.BackgroundColor3 = WHITE
    underline.BorderSizePixel = 0
    underline.Position = UDim2.new(0, 0, 1, 0)
    underline.Size = UDim2.new(1, 0, 0, 1)
    underline.Parent = TopBar
    NewAccentGradient(underline, 0)

    -- window dots (blue / purple / pink), aligned with the main title line
    local dotColors = {Color3.fromRGB(143, 168, 240), Color3.fromRGB(177, 143, 217), Color3.fromRGB(231, 154, 200)}
    for i = 1, 3 do
        local dot = Instance.new("Frame")
        dot.BackgroundColor3 = dotColors[i]
        dot.BorderSizePixel = 0
        dot.Position = UDim2.new(0, 14 + (i - 1) * 16, 0, 10)
        dot.Size = UDim2.new(0, 8, 0, 8)
        dot.Parent = TopBar
        Corner(dot, 4)
    end

    -- part 1: ">_ Title" (main) on line 1
    local Title = Instance.new("TextLabel")
    Title.Name = "Title"
    Title.Parent = TopBar
    Title.BackgroundTransparency = 1
    Title.Position = UDim2.new(0, 72, 0, 3)
    Title.Size = UDim2.new(0, 340, 0, 19)
    Title.Font = FONT_TITLE
    Title.Text = ">_ " .. (text or "FemWare")
    Title.TextColor3 = TEXT
    Title.TextSize = 15
    Title.TextXAlignment = Enum.TextXAlignment.Left

    -- blinking cursor after the main title
    local cursor = Instance.new("Frame")
    cursor.Name = "Cursor"
    cursor.BorderSizePixel = 0
    cursor.AnchorPoint = Vector2.new(0, 0.5)
    cursor.Position = UDim2.new(0, 72 + Title.TextBounds.X + 4, 0, 12)
    cursor.Size = UDim2.new(0, 8, 0, 13)
    cursor.Parent = TopBar
    NewAccentGradient(cursor, 90)
    task.spawn(function()
        while cursor.Parent do
            cursor.Position = UDim2.new(0, 72 + Title.TextBounds.X + 4, 0, 12)
            cursor.Visible = not cursor.Visible
            task.wait(0.5)
        end
    end)

    -- part 2: subtitle (auto-detected game name) on line 2
    local Subtitle = Instance.new("TextLabel")
    Subtitle.Name = "Subtitle"
    Subtitle.Parent = TopBar
    Subtitle.BackgroundTransparency = 1
    Subtitle.Position = UDim2.new(0, 72, 0, 22)
    Subtitle.Size = UDim2.new(0, 320, 0, 14)
    Subtitle.Font = FONT_MONO
    Subtitle.Text = ""
    Subtitle.TextColor3 = DIM
    Subtitle.TextSize = 11
    Subtitle.TextXAlignment = Enum.TextXAlignment.Left

    local function detectGameName()
        local ok, info = pcall(function()
            return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
        end)
        if ok and type(info) == "table" and info.Name then return info.Name end
        return "Unknown game"
    end
    if subtitleOverride and #tostring(subtitleOverride) > 0 then
        Subtitle.Text = tostring(subtitleOverride)
    else
        Subtitle.Text = "detecting game..."
        task.spawn(function()
            local nm = detectGameName()
            if Subtitle and Subtitle.Parent then Subtitle.Text = nm end
        end)
    end

    -- part 3: version tag, top-right (left of the minimize button)
    local Version = Instance.new("TextLabel")
    Version.Name = "Version"
    Version.Parent = TopBar
    Version.BackgroundTransparency = 1
    Version.AnchorPoint = Vector2.new(1, 0)
    Version.Position = UDim2.new(1, -40, 0, 5)
    Version.Size = UDim2.new(0, 84, 0, 16)
    Version.Font = FONT_MONO
    Version.Text = version or ""
    Version.TextColor3 = WHITE
    Version.TextSize = 11
    Version.TextXAlignment = Enum.TextXAlignment.Right
    Version.Visible = version ~= nil
    NewAccentGradient(Version, 0)

    Sparkle(TopBar, UDim2.new(1, -132, 0, 6), 11)

    -- tab column
    local TabHold = Instance.new("Frame")
    TabHold.Name = "TabHold"
    TabHold.Parent = Main
    TabHold.BackgroundTransparency = 1
    TabHold.Position = UDim2.new(0.0339285731, 0, 0.147335425, 0)
    TabHold.Size = UDim2.new(0, 107, 0, 254)
    local TabHoldLayout = Instance.new("UIListLayout")
    TabHoldLayout.Parent = TabHold
    TabHoldLayout.SortOrder = Enum.SortOrder.LayoutOrder
    TabHoldLayout.Padding = UDim.new(0, 8)

    -- faint divider between tab column and content
    local sep = Instance.new("Frame")
    sep.BackgroundColor3 = STROKE
    sep.BackgroundTransparency = 0.8
    sep.BorderSizePixel = 0
    sep.Position = UDim2.new(0.295, 0, 0.147, 0)
    sep.Size = UDim2.new(0, 1, 0, 254)
    sep.Parent = Main

    local TabFolder = Instance.new("Folder")
    TabFolder.Name = "TabFolder"
    TabFolder.Parent = Main

    Main:TweenSize(UDim2.new(0, 560, 0, 319), OUT, QUART, .6, true)
    MakeDraggable(TopBar, Main)

    -- minimize button in the title bar
    local MinBtn = Instance.new("TextButton")
    MinBtn.Name = "Minimize"
    MinBtn.Parent = TopBar
    MinBtn.BackgroundTransparency = 1
    MinBtn.AnchorPoint = Vector2.new(1, 0.5)
    MinBtn.Position = UDim2.new(1, -12, 0.5, 0)
    MinBtn.Size = UDim2.new(0, 24, 0, 24)
    MinBtn.Font = FONT_MONO
    MinBtn.Text = "\u{2013}" -- en dash
    MinBtn.TextColor3 = DIM
    MinBtn.TextSize = 20
    MinBtn.ZIndex = 3
    MinBtn.MouseEnter:Connect(function() Tween(MinBtn, .2, {TextColor3 = TEXT}) end)
    MinBtn.MouseLeave:Connect(function() Tween(MinBtn, .2, {TextColor3 = DIM}) end)

    -- floating restore pill, shown only while hidden
    local restorePill = Instance.new("TextButton")
    restorePill.Name = "FemWarePill"
    restorePill.Parent = ui
    restorePill.BackgroundColor3 = BG_BAR
    restorePill.BorderSizePixel = 0
    restorePill.Position = UDim2.new(0, 16, 0, 16)
    restorePill.Size = UDim2.new(0, 116, 0, 34)
    restorePill.AutoButtonColor = false
    restorePill.Font = FONT_TITLE
    restorePill.Text = ">_ " .. (text or "FemWare")
    restorePill.TextColor3 = TEXT
    restorePill.TextSize = 13
    restorePill.TextTruncate = Enum.TextTruncate.AtEnd
    restorePill.Visible = false
    restorePill.ZIndex = 40
    Corner(restorePill, 8)
    local pillStroke = Stroke(restorePill, 1.4, STROKE, 0.3)
    NewAccentGradient(pillStroke, 45)

    -- hide / show state (shared by the keybind, the minimize button and the pill)
    local hidden = false
    local function Show()
        if not hidden then return end
        hidden = false
        restorePill.Visible = false
        Main.Visible = true
        Main:TweenSize(UDim2.new(0, 560, 0, 319), OUT, QUART, .5, true)
    end
    local function Hide()
        if hidden then return end
        hidden = true
        Main:TweenSize(UDim2.new(0, 0, 0, 0), OUT, QUART, .5, true)
        task.delay(.5, function()
            if hidden then Main.Visible = false end
        end)
        restorePill.Visible = true
    end
    local function ToggleHide()
        if hidden then Show() else Hide() end
    end

    MinBtn.MouseButton1Click:Connect(Hide)
    restorePill.MouseButton1Click:Connect(Show)

    -- toggle keybind (CloseBind can be changed later via win:SetToggleKey)
    UserInputService.InputBegan:Connect(function(io, gameProcessed)
        if gameProcessed or io.KeyCode ~= CloseBind then
            return
        end
        ToggleHide()
    end)

    --------------------------------------------------------------- NOTIFICATION
    function lib:Notification(texttitle, textdesc, textbtn)
        local Hold = Instance.new("TextButton")
        Hold.Name = "NotificationHold"
        Hold.Parent = Main
        Hold.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        Hold.BackgroundTransparency = 1
        Hold.BorderSizePixel = 0
        Hold.Size = UDim2.new(1, 0, 1, 0)
        Hold.ZIndex = 20
        Hold.AutoButtonColor = false
        Hold.Text = ""

        local Frame = Instance.new("Frame")
        Frame.Parent = Hold
        Frame.AnchorPoint = Vector2.new(0.5, 0.5)
        Frame.BackgroundColor3 = BG
        Frame.BorderSizePixel = 0
        Frame.ClipsDescendants = true
        Frame.Position = UDim2.new(0.5, 0, 0.5, 0)
        Frame.Size = UDim2.new(0, 0, 0, 0)
        Frame.ZIndex = 21
        Corner(Frame, 10)
        local fStroke = Stroke(Frame, 1.4, STROKE, 0.3)
        NewAccentGradient(fStroke, 45)

        local NTitle = Instance.new("TextLabel")
        NTitle.Parent = Frame
        NTitle.BackgroundTransparency = 1
        NTitle.Position = UDim2.new(0.07, 0, 0.09, 0)
        NTitle.Size = UDim2.new(0.86, 0, 0, 26)
        NTitle.ZIndex = 22
        NTitle.Font = FONT_TITLE
        NTitle.Text = ">_ " .. (texttitle or "")
        NTitle.TextColor3 = TEXT
        NTitle.TextSize = 16
        NTitle.TextXAlignment = Enum.TextXAlignment.Left

        local NDesc = Instance.new("TextLabel")
        NDesc.Parent = Frame
        NDesc.BackgroundTransparency = 1
        NDesc.Position = UDim2.new(0.07, 0, 0.22, 0)
        NDesc.Size = UDim2.new(0.86, 0, 0, 91)
        NDesc.ZIndex = 22
        NDesc.Font = FONT_BODY
        NDesc.Text = textdesc or ""
        NDesc.TextColor3 = DIM
        NDesc.TextSize = 14
        NDesc.TextWrapped = true
        NDesc.TextXAlignment = Enum.TextXAlignment.Left
        NDesc.TextYAlignment = Enum.TextYAlignment.Top

        local Okay = Instance.new("TextButton")
        Okay.Parent = Frame
        Okay.BackgroundColor3 = ROW
        Okay.BorderSizePixel = 0
        Okay.Position = UDim2.new(0.07, 0, 0.72, 0)
        Okay.Size = UDim2.new(0.86, 0, 0, 40)
        Okay.ZIndex = 22
        Okay.AutoButtonColor = false
        Okay.Font = FONT_BODY
        Okay.Text = textbtn or "Okay"
        Okay.TextColor3 = TEXT
        Okay.TextSize = 14
        Corner(Okay, 6)
        AccentRail(Okay, 24)
        local okStroke = Stroke(Okay, 1, STROKE, 0.8)

        task.spawn(function()
            Tween(Hold, .3, {BackgroundTransparency = 0.6})
            task.wait(0.3)
            Frame:TweenSize(UDim2.new(0, 190, 0, 200), OUT, QUART, .5, true)
        end)

        local closing = false
        Okay.MouseButton1Click:Connect(function()
            if closing then return end
            closing = true
            Frame:TweenSize(UDim2.new(0, 0, 0, 0), OUT, QUART, .5, true)
            task.wait(0.35)
            Tween(Hold, .3, {BackgroundTransparency = 1})
            task.wait(.3)
            Hold:Destroy()
        end)
    end

    --------------------------------------------------------------- TABS
    local tabhold = {}

    -- hide / show controls
    function tabhold:Hide() Hide() end
    function tabhold:Show() Show() end
    function tabhold:Toggle() ToggleHide() end
    function tabhold:IsHidden() return hidden end
    function tabhold:SetToggleKey(key) CloseBind = key end
    function tabhold:Destroy()
        restorePill:Destroy()
        Main:Destroy()
    end

    -- auto-load a config on launch (deferred so your elements exist first)
    function tabhold:AutoLoad(name)
        name = name or "default"
        task.defer(function() lib:LoadConfig(name) end)
    end

    -- auto-save a config when the UI is destroyed or the player leaves
    function tabhold:AutoSave(name)
        name = name or "default"
        Main.Destroying:Connect(function() lib:SaveConfig(name) end)
        pcall(function()
            Players.PlayerRemoving:Connect(function(p)
                if p == LocalPlayer then lib:SaveConfig(name) end
            end)
        end)
    end

    -- convenience: do both with one call
    function tabhold:AutoConfig(name)
        self:AutoLoad(name)
        self:AutoSave(name)
    end

    lib._lastWindow = tabhold

    function tabhold:Tab(text)
        local TabBtn = Instance.new("TextButton")
        TabBtn.Name = "TabBtn"
        TabBtn.Parent = TabHold
        TabBtn.BackgroundTransparency = 1
        TabBtn.Size = UDim2.new(0, 107, 0, 22)
        TabBtn.Text = ""

        local TabTitle = Instance.new("TextLabel")
        TabTitle.Name = "TabTitle"
        TabTitle.Parent = TabBtn
        TabTitle.BackgroundTransparency = 1
        TabTitle.Position = UDim2.new(0, 10, 0, 0)
        TabTitle.Size = UDim2.new(1, -10, 1, 0)
        TabTitle.Font = FONT_HEAD
        TabTitle.Text = text or ""
        TabTitle.TextColor3 = DIM
        TabTitle.TextSize = 13
        TabTitle.TextXAlignment = Enum.TextXAlignment.Left

        local Indicator = Instance.new("Frame")
        Indicator.Name = "TabBtnIndicator"
        Indicator.Parent = TabBtn
        Indicator.AnchorPoint = Vector2.new(0, 0.5)
        Indicator.BorderSizePixel = 0
        Indicator.BackgroundColor3 = WHITE
        Indicator.Position = UDim2.new(0, 0, 0.5, 0)
        Indicator.Size = UDim2.new(0, 0, 0, 3)
        Corner(Indicator, 2)
        NewAccentGradient(Indicator, 0)

        local Tab = Instance.new("ScrollingFrame")
        Tab.Name = "Tab"
        Tab.Parent = TabFolder
        Tab.Active = true
        Tab.BackgroundTransparency = 1
        Tab.BorderSizePixel = 0
        Tab.Position = UDim2.new(0.31400001, 0, 0.147, 0)
        Tab.Size = UDim2.new(0, 373, 0, 254)
        Tab.CanvasSize = UDim2.new(0, 0, 0, 0)
        Tab.ScrollBarThickness = 3
        Tab.ScrollBarImageColor3 = STROKE
        Tab.Visible = false

        local TabLayout = Instance.new("UIListLayout")
        TabLayout.Parent = Tab
        TabLayout.SortOrder = Enum.SortOrder.LayoutOrder
        TabLayout.Padding = UDim.new(0, 6)

        local function UpdateCanvas()
            Tab.CanvasSize = UDim2.new(0, 0, 0, TabLayout.AbsoluteContentSize.Y)
        end
        TabLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(UpdateCanvas)

        if firstTab then
            firstTab = false
            Indicator.Size = UDim2.new(0, 3, 0, 16)
            TabTitle.TextColor3 = WHITE
            Tab.Visible = true
        end

        TabBtn.MouseButton1Click:Connect(function()
            for _, v in ipairs(TabFolder:GetChildren()) do
                if v.Name == "Tab" then v.Visible = false end
            end
            Tab.Visible = true
            for _, v in ipairs(TabHold:GetChildren()) do
                if v.Name == "TabBtn" and v ~= TabBtn then
                    v.TabBtnIndicator:TweenSize(UDim2.new(0, 0, 0, 3), OUT, QUART, .2, true)
                    Tween(v.TabTitle, .25, {TextColor3 = DIM})
                end
            end
            Indicator:TweenSize(UDim2.new(0, 3, 0, 16), OUT, QUART, .2, true)
            Tween(TabTitle, .25, {TextColor3 = WHITE})
        end)

        ----------------------------------------------------------- ELEMENTS
        -- content builder: used for the whole tab, and again for each Section,
        -- so every element method works the same inside a section as in the tab.
        local MakeContent
        MakeContent = function(container)
        local content = {}

        -- shared row scaffold: ROW bg, corner, subtle stroke, left accent rail, title
        local function NewRow(height, titleText, titleWidth)
            local row = Instance.new("TextButton")
            row.BackgroundColor3 = ROW
            row.BorderSizePixel = 0
            row.AutoButtonColor = false
            row.Size = UDim2.new(0, 363, 0, height)
            row.Text = ""
            row.Parent = container
            row:SetAttribute("FemName", string.lower(titleText or ""))
            Corner(row, 6)
            Stroke(row, 1, STROKE, 0.85)
            AccentRail(row, height - 18)
            local title = Instance.new("TextLabel")
            title.BackgroundTransparency = 1
            title.Position = UDim2.new(0, 14, 0, 0)
            title.Size = UDim2.new(0, titleWidth or 200, 0, 42)
            title.Font = FONT_BODY
            title.Text = titleText or ""
            title.TextColor3 = TEXT
            title.TextSize = 14
            title.TextXAlignment = Enum.TextXAlignment.Left
            title.Parent = row
            return row, title
        end

        function content:Button(text, callback)
            local Button = NewRow(42, text)
            AddHover(Button)
            Button.MouseButton1Click:Connect(function()
                Tween(Button, .08, {BackgroundColor3 = ROW_HOVER})
                pcall(callback)
            end)
        end

        function content:Label(text)
            local row, title = NewRow(42, text)
            local label = {}
            function label:Set(newText)
                title.Text = newText
            end
            return label
        end

        function content:Divider(text)
            local Div = Instance.new("Frame")
            Div.BackgroundTransparency = 1
            Div.Size = UDim2.new(0, 363, 0, 22)
            Div.Parent = container
            local line = Instance.new("Frame")
            line.BackgroundColor3 = WHITE
            line.BorderSizePixel = 0
            line.AnchorPoint = Vector2.new(0, 0.5)
            line.Position = UDim2.new(0, 0, 0.5, 0)
            line.Size = UDim2.new(1, 0, 0, 1)
            line.Parent = Div
            NewAccentGradient(line, 0)
            if text and #text > 0 then
                line.Size = UDim2.new(1, 0, 0, 1)
                local lbl = Instance.new("TextLabel")
                lbl.BackgroundColor3 = BG
                lbl.BorderSizePixel = 0
                lbl.AnchorPoint = Vector2.new(0.5, 0.5)
                lbl.Position = UDim2.new(0.5, 0, 0.5, 0)
                lbl.Size = UDim2.new(0, 0, 0, 16)
                lbl.AutomaticSize = Enum.AutomaticSize.X
                lbl.Font = FONT_MONO
                lbl.Text = " " .. text .. " "
                lbl.TextColor3 = DIM
                lbl.TextSize = 12
                lbl.Parent = Div
            end
        end

        -- Toggle(text, callback)  OR  Toggle(text, default, callback, flag)
        function content:Toggle(text, default, callback, flag)
            if type(default) == "function" then
                default, callback, flag = false, default, callback
            end
            local toggled = false
            local Toggle = NewRow(42, text, 230)

            local Track = Instance.new("Frame")
            Track.Name = "Track"
            Track.Parent = Toggle
            Track.BackgroundColor3 = TRACK
            Track.BorderSizePixel = 0
            Track.AnchorPoint = Vector2.new(1, 0.5)
            Track.Position = UDim2.new(1, -16, 0.5, 0)
            Track.Size = UDim2.new(0, 38, 0, 18)
            Corner(Track, 9)

            local Fill = Instance.new("Frame")
            Fill.Name = "Fill"
            Fill.Parent = Track
            Fill.BackgroundColor3 = WHITE
            Fill.BackgroundTransparency = 1
            Fill.BorderSizePixel = 0
            Fill.Size = UDim2.new(1, 0, 1, 0)
            Corner(Fill, 9)
            NewAccentGradient(Fill, 0)

            local Knob = Instance.new("Frame")
            Knob.Name = "Knob"
            Knob.Parent = Track
            Knob.BackgroundColor3 = Color3.fromRGB(210, 205, 220)
            Knob.BorderSizePixel = 0
            Knob.AnchorPoint = Vector2.new(0, 0.5)
            Knob.Position = UDim2.new(0, 2, 0.5, 0)
            Knob.Size = UDim2.new(0, 14, 0, 14)
            Knob.ZIndex = 2
            Corner(Knob, 7)

            local function SetState(state, fire)
                toggled = state
                if state then
                    Tween(Fill, .25, {BackgroundTransparency = 0})
                    Tween(Knob, .2, {BackgroundColor3 = WHITE})
                    Knob:TweenPosition(UDim2.new(1, -16, 0.5, 0), OUT, QUART, .2, true)
                else
                    Tween(Fill, .25, {BackgroundTransparency = 1})
                    Tween(Knob, .2, {BackgroundColor3 = Color3.fromRGB(210, 205, 220)})
                    Knob:TweenPosition(UDim2.new(0, 2, 0.5, 0), OUT, QUART, .2, true)
                end
                if fire then pcall(callback, toggled) end
            end

            Knob.AnchorPoint = Vector2.new(0, 0.5)
            Toggle.MouseButton1Click:Connect(function()
                SetState(not toggled, true)
            end)
            if default == true then
                SetState(true, true)
            end

            lib:RegisterFlag(flag, function() return toggled end, function(v) SetState(v and true or false, true) end)
            local h = {}
            function h:Get() return toggled end
            function h:Set(v) SetState(v and true or false, true) end
            return h
        end

        function content:Slider(text, min, max, start, callback, flag)
            min = min or 0
            max = max or 100
            if max < min then min, max = max, min end
            local range = (max - min)
            if range == 0 then range = 1 end
            start = math.clamp(start or min, min, max)
            local startScale = (start - min) / range

            local Slider = NewRow(58, text, 200)
            Slider.AutomaticSize = Enum.AutomaticSize.None

            local Value = Instance.new("TextLabel")
            Value.Parent = Slider
            Value.BackgroundTransparency = 1
            Value.Position = UDim2.new(1, -60, 0, 0)
            Value.Size = UDim2.new(0, 46, 0, 42)
            Value.Font = FONT_MONO
            Value.Text = tostring(math.floor(start))
            Value.TextColor3 = TEXT
            Value.TextSize = 14
            Value.TextXAlignment = Enum.TextXAlignment.Right

            local Bar = Instance.new("Frame")
            Bar.Parent = Slider
            Bar.BackgroundColor3 = TRACK
            Bar.BorderSizePixel = 0
            Bar.Position = UDim2.new(0, 14, 0, 42)
            Bar.Size = UDim2.new(0, 335, 0, 4)
            Corner(Bar, 2)

            local FillBar = Instance.new("Frame")
            FillBar.Parent = Bar
            FillBar.BackgroundColor3 = WHITE
            FillBar.BorderSizePixel = 0
            FillBar.Size = UDim2.new(startScale, 0, 1, 0)
            Corner(FillBar, 2)
            NewAccentGradient(FillBar, 0)

            local Circle = Instance.new("Frame")
            Circle.Parent = Bar
            Circle.BackgroundColor3 = WHITE
            Circle.BorderSizePixel = 0
            Circle.AnchorPoint = Vector2.new(0.5, 0.5)
            Circle.Position = UDim2.new(startScale, 0, 0.5, 0)
            Circle.Size = UDim2.new(0, 12, 0, 12)
            Circle.ZIndex = 2
            Corner(Circle, 6)
            Stroke(Circle, 2, STROKE, 0)

            local Hitbox = Instance.new("TextButton")
            Hitbox.Parent = Slider
            Hitbox.BackgroundTransparency = 1
            Hitbox.Text = ""
            Hitbox.Position = UDim2.new(0, 14, 0, 34)
            Hitbox.Size = UDim2.new(0, 335, 0, 20)

            local dragging = false
            local lastValue
            local function setScale(scale)
                scale = math.clamp(scale, 0, 1)
                FillBar:TweenSize(UDim2.new(scale, 0, 1, 0), OUT, Enum.EasingStyle.Sine, .08, true)
                Circle:TweenPosition(UDim2.new(scale, 0, 0.5, 0), OUT, Enum.EasingStyle.Sine, .08, true)
                local value = math.floor(scale * range + min)
                if value ~= lastValue then
                    lastValue = value
                    Value.Text = tostring(value)
                    pcall(callback, value)
                end
            end
            local function setValue(v)
                setScale((math.clamp(v, min, max) - min) / range)
            end
            local function move(x)
                setScale((x - Bar.AbsolutePosition.X) / Bar.AbsoluteSize.X)
            end

            Hitbox.InputBegan:Connect(function(input)
                if IsClick(input) then
                    dragging = true
                    move(input.Position.X)
                end
            end)
            UserInputService.InputEnded:Connect(function(input)
                if IsClick(input) then dragging = false end
            end)
            UserInputService.InputChanged:Connect(function(input)
                if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                    move(input.Position.X)
                end
            end)

            lib:RegisterFlag(flag, function() return lastValue or math.floor(start) end, setValue)
            local h = {}
            function h:Get() return lastValue or math.floor(start) end
            function h:Set(v) setValue(v) end
            return h
        end

        function content:Dropdown(text, list, callback, flag)
            list = list or {}
            local open = false
            local framesize = 0
            local shown = 0
            local currentValue = nil

            local Dropdown = Instance.new("Frame")
            Dropdown.BackgroundColor3 = ROW
            Dropdown.BorderSizePixel = 0
            Dropdown.ClipsDescendants = true
            Dropdown.Size = UDim2.new(0, 363, 0, 42)
            Dropdown.Parent = container
            Dropdown:SetAttribute("FemName", string.lower(text or ""))
            Corner(Dropdown, 6)
            Stroke(Dropdown, 1, STROKE, 0.85)
            AccentRail(Dropdown, 24)

            local Btn = Instance.new("TextButton")
            Btn.Parent = Dropdown
            Btn.BackgroundTransparency = 1
            Btn.Size = UDim2.new(1, 0, 0, 42)
            Btn.Text = ""

            local Title = Instance.new("TextLabel")
            Title.Parent = Dropdown
            Title.BackgroundTransparency = 1
            Title.Position = UDim2.new(0, 14, 0, 0)
            Title.Size = UDim2.new(1, -50, 0, 42)
            Title.Font = FONT_BODY
            Title.Text = text or ""
            Title.TextColor3 = TEXT
            Title.TextSize = 14
            Title.TextXAlignment = Enum.TextXAlignment.Left

            local Arrow = Instance.new("TextLabel")
            Arrow.Parent = Dropdown
            Arrow.BackgroundTransparency = 1
            Arrow.AnchorPoint = Vector2.new(1, 0)
            Arrow.Position = UDim2.new(1, -14, 0, 0)
            Arrow.Size = UDim2.new(0, 24, 0, 42)
            Arrow.Font = FONT_MONO
            Arrow.Text = "v"
            Arrow.TextColor3 = DIM
            Arrow.TextSize = 14

            local Holder = Instance.new("ScrollingFrame")
            Holder.Parent = Dropdown
            Holder.Active = true
            Holder.BackgroundTransparency = 1
            Holder.BorderSizePixel = 0
            Holder.Position = UDim2.new(0, 14, 0, 44)
            Holder.Size = UDim2.new(1, -24, 0, 0)
            Holder.CanvasSize = UDim2.new(0, 0, 0, 0)
            Holder.ScrollBarThickness = 3
            Holder.ScrollBarImageColor3 = STROKE
            local HLayout = Instance.new("UIListLayout")
            HLayout.Parent = Holder
            HLayout.SortOrder = Enum.SortOrder.LayoutOrder
            HLayout.Padding = UDim.new(0, 3)
            HLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                Holder.CanvasSize = UDim2.new(0, 0, 0, HLayout.AbsoluteContentSize.Y)
            end)

            local function SetOpen(state)
                open = state
                Dropdown:TweenSize(UDim2.new(0, 363, 0, state and (52 + framesize) or 42), OUT, QUART, .2, true)
                Tween(Arrow, .2, {Rotation = state and 180 or 0})
            end
            Btn.MouseButton1Click:Connect(function() SetOpen(not open) end)

            local function populate(items)
                for _, ch in ipairs(Holder:GetChildren()) do
                    if ch:IsA("TextButton") then ch:Destroy() end
                end
                framesize = 0
                shown = 0
                Holder.Size = UDim2.new(1, -24, 0, 0)
                for _, v in ipairs(items) do
                    shown = shown + 1
                    if shown <= 4 then
                        framesize = framesize + 27
                        Holder.Size = UDim2.new(1, -24, 0, framesize)
                    end
                    local Item = Instance.new("TextButton")
                    Item.BackgroundColor3 = TRACK
                    Item.BorderSizePixel = 0
                    Item.Size = UDim2.new(1, 0, 0, 24)
                    Item.AutoButtonColor = false
                    Item.Font = FONT_BODY
                    Item.Text = tostring(v)
                    Item.TextColor3 = TEXT
                    Item.TextSize = 13
                    Item.Parent = Holder
                    Corner(Item, 4)
                    Item.MouseEnter:Connect(function() Tween(Item, .2, {BackgroundColor3 = ROW_HOVER}) end)
                    Item.MouseLeave:Connect(function() Tween(Item, .2, {BackgroundColor3 = TRACK}) end)
                    Item.MouseButton1Click:Connect(function()
                        currentValue = v
                        Title.Text = (text or "") .. " - " .. tostring(v)
                        pcall(callback, v)
                        SetOpen(false)
                    end)
                end
                if open then
                    Dropdown.Size = UDim2.new(0, 363, 0, 52 + framesize)
                end
            end
            populate(list)

            local function setValue(v)
                currentValue = v
                Title.Text = (text or "") .. " - " .. tostring(v)
                pcall(callback, v)
            end
            lib:RegisterFlag(flag, function() return currentValue end, function(v) if v ~= nil then setValue(v) end end)
            local h = {}
            function h:Get() return currentValue end
            function h:Set(v) setValue(v) end
            function h:Refresh(items) list = items or list; populate(list) end
            return h
        end

        -- Textbox(text, callback)  OR  Textbox(text, clearOnEnter, callback)
        -- Fires live on every keystroke/paste, and never wipes the text on Enter
        -- (clearing is opt-in only, via the old clearOnEnter flag).
        function content:Textbox(text, a, b, c)
            local callback, clearOnEnter, flag
            if type(a) == "function" then
                callback, clearOnEnter, flag = a, false, b
            else
                clearOnEnter, callback, flag = (a == true), b, c
            end

            local Textbox = NewRow(42, text, 180)

            local Field = Instance.new("Frame")
            Field.Parent = Textbox
            Field.BackgroundColor3 = TRACK
            Field.BorderSizePixel = 0
            Field.AnchorPoint = Vector2.new(1, 0.5)
            Field.Position = UDim2.new(1, -16, 0.5, 0)
            Field.Size = UDim2.new(0, 130, 0, 26)
            Corner(Field, 5)
            local fieldStroke = Stroke(Field, 1, STROKE, 0.7)

            local Box = Instance.new("TextBox")
            Box.Parent = Field
            Box.BackgroundTransparency = 1
            Box.Position = UDim2.new(0, 8, 0, 0)
            Box.Size = UDim2.new(1, -16, 1, 0)
            Box.Font = FONT_MONO
            Box.Text = ""
            Box.PlaceholderText = "..."
            Box.PlaceholderColor3 = DIM
            Box.TextColor3 = TEXT
            Box.TextSize = 13
            Box.TextXAlignment = Enum.TextXAlignment.Left
            Box.ClearTextOnFocus = false
            Box.ClipsDescendants = true

            -- live update: runs on every character typed or pasted
            Box:GetPropertyChangedSignal("Text"):Connect(function()
                pcall(callback, Box.Text)
            end)

            -- focus just lights up the field; the text stays put on Enter
            Box.Focused:Connect(function()
                Tween(fieldStroke, .2, {Transparency = 0.2})
            end)
            Box.FocusLost:Connect(function(enterPressed)
                Tween(fieldStroke, .2, {Transparency = 0.7})
                if enterPressed and clearOnEnter then
                    Box.Text = "" -- opt-in; this also fires the live update with ""
                end
            end)

            lib:RegisterFlag(flag, function() return Box.Text end, function(v) Box.Text = tostring(v or "") end)
            local h = {}
            function h:Get() return Box.Text end
            function h:Set(v) Box.Text = tostring(v or "") end
            return h
        end

        function content:Bind(text, keypreset, callback, flag)
            local binding = false
            local Key = keypreset and keypreset.Name or "None"
            local Bind = NewRow(42, text, 200)

            local KeyBox = Instance.new("TextLabel")
            KeyBox.Parent = Bind
            KeyBox.BackgroundColor3 = TRACK
            KeyBox.BorderSizePixel = 0
            KeyBox.AnchorPoint = Vector2.new(1, 0.5)
            KeyBox.Position = UDim2.new(1, -16, 0.5, 0)
            KeyBox.Size = UDim2.new(0, 64, 0, 26)
            KeyBox.Font = FONT_MONO
            KeyBox.Text = Key
            KeyBox.TextColor3 = TEXT
            KeyBox.TextSize = 13
            Corner(KeyBox, 5)
            Stroke(KeyBox, 1, STROKE, 0.7)

            Bind.MouseButton1Click:Connect(function()
                if binding then return end
                binding = true
                KeyBox.Text = "..."
                Tween(KeyBox, .2, {BackgroundColor3 = ROW_HOVER})
                local input
                repeat
                    input = UserInputService.InputBegan:Wait()
                until input.UserInputType == Enum.UserInputType.Keyboard
                    or input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.MouseButton2
                if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
                    Key = input.KeyCode.Name
                end
                KeyBox.Text = Key
                Tween(KeyBox, .2, {BackgroundColor3 = TRACK})
                task.wait()
                binding = false
            end)

            UserInputService.InputBegan:Connect(function(current, gameProcessed)
                if not gameProcessed and not binding and current.KeyCode.Name == Key then
                    pcall(callback)
                end
            end)

            lib:RegisterFlag(flag, function() return Key end, function(v) Key = tostring(v or "None"); KeyBox.Text = Key end)
            local h = {}
            function h:Get() return Key end
            function h:Set(v) Key = tostring(v or "None"); KeyBox.Text = Key end
            return h
        end

        function content:Colorpicker(text, preset, callback, flag)
            preset = preset or Color3.fromRGB(255, 0, 4)
            local Open = false
            local ColorH, ColorS, ColorV = Color3.toHSV(preset)
            local Rainbow = false
            local RainbowThread, ColorConn, HueConn
            local OldToggleColor, OldColor, OldColorPos, OldHuePos = preset, preset, nil, nil

            local Picker = Instance.new("Frame")
            Picker.BackgroundColor3 = ROW
            Picker.BorderSizePixel = 0
            Picker.ClipsDescendants = true
            Picker.Size = UDim2.new(0, 363, 0, 42)
            Picker.Parent = container
            Picker:SetAttribute("FemName", string.lower(text or ""))
            Corner(Picker, 6)
            Stroke(Picker, 1, STROKE, 0.85)
            AccentRail(Picker, 24)

            local Title = Instance.new("TextLabel")
            Title.Parent = Picker
            Title.BackgroundTransparency = 1
            Title.Position = UDim2.new(0, 14, 0, 0)
            Title.Size = UDim2.new(0, 200, 0, 42)
            Title.Font = FONT_BODY
            Title.Text = text or ""
            Title.TextColor3 = TEXT
            Title.TextSize = 14
            Title.TextXAlignment = Enum.TextXAlignment.Left

            local Box = Instance.new("Frame")
            Box.Parent = Picker
            Box.BackgroundColor3 = preset
            Box.BorderSizePixel = 0
            Box.AnchorPoint = Vector2.new(1, 0.5)
            Box.Position = UDim2.new(1, -16, 0, 21)
            Box.Size = UDim2.new(0, 41, 0, 23)
            Corner(Box, 5)
            Stroke(Box, 1, STROKE, 0.6)

            local Open_Btn = Instance.new("TextButton")
            Open_Btn.Parent = Picker
            Open_Btn.BackgroundTransparency = 1
            Open_Btn.Size = UDim2.new(1, 0, 0, 42)
            Open_Btn.Text = ""

            local Color = Instance.new("ImageLabel")
            Color.Parent = Picker
            Color.BackgroundColor3 = Color3.fromHSV(ColorH, 1, 1)
            Color.BorderSizePixel = 0
            Color.Position = UDim2.new(0, 14, 0, 50)
            Color.Size = UDim2.new(0, 194, 0, 70)
            Color.Image = "rbxassetid://4155801252"
            Corner(Color, 4)

            local ColorSel = Instance.new("Frame")
            ColorSel.Parent = Color
            ColorSel.AnchorPoint = Vector2.new(0.5, 0.5)
            ColorSel.BackgroundColor3 = WHITE
            ColorSel.BorderSizePixel = 0
            ColorSel.Position = UDim2.new(ColorS, 0, 1 - ColorV, 0)
            ColorSel.Size = UDim2.new(0, 8, 0, 8)
            Corner(ColorSel, 4)
            Stroke(ColorSel, 1.5, Color3.fromRGB(0, 0, 0), 0.2)

            local Hue = Instance.new("Frame")
            Hue.Parent = Picker
            Hue.BackgroundColor3 = WHITE
            Hue.BorderSizePixel = 0
            Hue.Position = UDim2.new(0, 216, 0, 50)
            Hue.Size = UDim2.new(0, 20, 0, 70)
            Corner(Hue, 4)
            local HueGrad = Instance.new("UIGradient")
            HueGrad.Rotation = 90
            HueGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 0, 4)),
                ColorSequenceKeypoint.new(0.20, Color3.fromRGB(234, 255, 0)),
                ColorSequenceKeypoint.new(0.40, Color3.fromRGB(21, 255, 0)),
                ColorSequenceKeypoint.new(0.60, Color3.fromRGB(0, 255, 255)),
                ColorSequenceKeypoint.new(0.80, Color3.fromRGB(0, 17, 255)),
                ColorSequenceKeypoint.new(0.90, Color3.fromRGB(255, 0, 251)),
                ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 0, 4)),
            })
            HueGrad.Parent = Hue

            local HueSel = Instance.new("Frame")
            HueSel.Parent = Hue
            HueSel.AnchorPoint = Vector2.new(0.5, 0.5)
            HueSel.BackgroundColor3 = WHITE
            HueSel.BorderSizePixel = 0
            HueSel.Position = UDim2.new(0.5, 0, 1 - ColorH, 0)
            HueSel.Size = UDim2.new(1, 4, 0, 4)
            Stroke(HueSel, 1, Color3.fromRGB(0, 0, 0), 0.3)

            local RainbowBtn = Instance.new("TextButton")
            RainbowBtn.Parent = Picker
            RainbowBtn.BackgroundColor3 = TRACK
            RainbowBtn.BorderSizePixel = 0
            RainbowBtn.Position = UDim2.new(0, 244, 0, 50)
            RainbowBtn.Size = UDim2.new(0, 105, 0, 32)
            RainbowBtn.AutoButtonColor = false
            RainbowBtn.Font = FONT_BODY
            RainbowBtn.Text = "Rainbow"
            RainbowBtn.TextColor3 = TEXT
            RainbowBtn.TextSize = 13
            Corner(RainbowBtn, 5)
            local rbStroke = Stroke(RainbowBtn, 1, STROKE, 0.7)

            local Confirm = Instance.new("TextButton")
            Confirm.Parent = Picker
            Confirm.BackgroundColor3 = TRACK
            Confirm.BorderSizePixel = 0
            Confirm.Position = UDim2.new(0, 244, 0, 88)
            Confirm.Size = UDim2.new(0, 105, 0, 32)
            Confirm.AutoButtonColor = false
            Confirm.Font = FONT_BODY
            Confirm.Text = "Confirm"
            Confirm.TextColor3 = TEXT
            Confirm.TextSize = 13
            Corner(Confirm, 5)
            AccentRail(Confirm, 18)
            Stroke(Confirm, 1, STROKE, 0.7)

            local function SetOpen(state)
                Open = state
                Picker:TweenSize(UDim2.new(0, 363, 0, state and 132 or 42), OUT, QUART, .2, true)
            end
            Open_Btn.MouseButton1Click:Connect(function() SetOpen(not Open) end)

            local function Update()
                Box.BackgroundColor3 = Color3.fromHSV(ColorH, ColorS, ColorV)
                Color.BackgroundColor3 = Color3.fromHSV(ColorH, 1, 1)
                pcall(callback, Box.BackgroundColor3)
            end

            local function StopDrags()
                if ColorConn then ColorConn:Disconnect() ColorConn = nil end
                if HueConn then HueConn:Disconnect() HueConn = nil end
            end

            pcall(callback, preset)

            Color.InputBegan:Connect(function(input)
                if not IsClick(input) or Rainbow then return end
                StopDrags()
                ColorConn = RunService.RenderStepped:Connect(function()
                    local x = math.clamp(Mouse.X - Color.AbsolutePosition.X, 0, Color.AbsoluteSize.X) / Color.AbsoluteSize.X
                    local y = math.clamp(Mouse.Y - Color.AbsolutePosition.Y, 0, Color.AbsoluteSize.Y) / Color.AbsoluteSize.Y
                    ColorSel.Position = UDim2.new(x, 0, y, 0)
                    ColorS, ColorV = x, 1 - y
                    Update()
                end)
            end)
            Hue.InputBegan:Connect(function(input)
                if not IsClick(input) or Rainbow then return end
                StopDrags()
                HueConn = RunService.RenderStepped:Connect(function()
                    local y = math.clamp(Mouse.Y - Hue.AbsolutePosition.Y, 0, Hue.AbsoluteSize.Y) / Hue.AbsoluteSize.Y
                    HueSel.Position = UDim2.new(0.5, 0, y, 0)
                    ColorH = 1 - y
                    Update()
                end)
            end)
            UserInputService.InputEnded:Connect(function(input)
                if IsClick(input) then StopDrags() end
            end)

            RainbowBtn.MouseButton1Click:Connect(function()
                Rainbow = not Rainbow
                StopDrags()
                Tween(RainbowBtn, .2, {BackgroundColor3 = Rainbow and ROW_HOVER or TRACK})
                rbStroke.Transparency = Rainbow and 0.2 or 0.7
                if Rainbow then
                    OldToggleColor, OldColor = Box.BackgroundColor3, Color.BackgroundColor3
                    OldColorPos, OldHuePos = ColorSel.Position, HueSel.Position
                    RainbowThread = task.spawn(function()
                        while Rainbow do
                            local c = Color3.fromHSV(lib.RainbowColorValue, 1, 1)
                            Box.BackgroundColor3 = c
                            Color.BackgroundColor3 = c
                            ColorSel.Position = UDim2.new(1, 0, 0, 0)
                            HueSel.Position = UDim2.new(0.5, 0, 1 - lib.RainbowColorValue, 0)
                            pcall(callback, c)
                            task.wait()
                        end
                    end)
                else
                    if RainbowThread then task.cancel(RainbowThread) RainbowThread = nil end
                    Box.BackgroundColor3 = OldToggleColor
                    Color.BackgroundColor3 = OldColor
                    ColorSel.Position = OldColorPos
                    HueSel.Position = OldHuePos
                    pcall(callback, Box.BackgroundColor3)
                end
            end)

            Confirm.MouseButton1Click:Connect(function()
                SetOpen(false)
            end)

            local function setColor(c)
                if typeof(c) ~= "Color3" then return end
                ColorH, ColorS, ColorV = Color3.toHSV(c)
                ColorSel.Position = UDim2.new(ColorS, 0, 1 - ColorV, 0)
                HueSel.Position = UDim2.new(0.5, 0, 1 - ColorH, 0)
                Box.BackgroundColor3 = Color3.fromHSV(ColorH, ColorS, ColorV)
                Color.BackgroundColor3 = Color3.fromHSV(ColorH, 1, 1)
                pcall(callback, Box.BackgroundColor3)
            end
            lib:RegisterFlag(flag, function() return Box.BackgroundColor3 end, setColor)
            local h = {}
            function h:Get() return Box.BackgroundColor3 end
            function h:Set(c) setColor(c) end
            return h
        end

        -- MultiDropdown: checkbox-style multi-select. The callback receives an
        -- array of the picked values (in list order) on every change, and the
        -- dropdown stays open while you pick. Returns a handle with :Get().
        -- MultiDropdown(text, list, callback)  OR  (text, list, defaultsTable, callback)
        function content:MultiDropdown(text, list, a, b, c)
            list = list or {}
            local callback, defaults, flag
            if type(a) == "function" then
                callback, defaults, flag = a, {}, b
            else
                defaults, callback, flag = a or {}, b, c
            end
            local selectedSet = {}
            for _, v in ipairs(defaults) do selectedSet[v] = true end
            local fills = {}

            local open = false
            local framesize = 0
            local shown = 0

            local Dropdown = Instance.new("Frame")
            Dropdown.Name = "MultiDropdown"
            Dropdown.BackgroundColor3 = ROW
            Dropdown.BorderSizePixel = 0
            Dropdown.ClipsDescendants = true
            Dropdown.Size = UDim2.new(0, 363, 0, 42)
            Dropdown.Parent = container
            Dropdown:SetAttribute("FemName", string.lower(text or ""))
            Corner(Dropdown, 6)
            Stroke(Dropdown, 1, STROKE, 0.85)
            AccentRail(Dropdown, 24)

            local Btn = Instance.new("TextButton")
            Btn.Parent = Dropdown
            Btn.BackgroundTransparency = 1
            Btn.Size = UDim2.new(1, 0, 0, 42)
            Btn.Text = ""

            local Title = Instance.new("TextLabel")
            Title.Parent = Dropdown
            Title.BackgroundTransparency = 1
            Title.Position = UDim2.new(0, 14, 0, 0)
            Title.Size = UDim2.new(1, -50, 0, 42)
            Title.Font = FONT_BODY
            Title.Text = text or ""
            Title.TextColor3 = TEXT
            Title.TextSize = 14
            Title.TextTruncate = Enum.TextTruncate.AtEnd
            Title.TextXAlignment = Enum.TextXAlignment.Left

            local Arrow = Instance.new("TextLabel")
            Arrow.Parent = Dropdown
            Arrow.BackgroundTransparency = 1
            Arrow.AnchorPoint = Vector2.new(1, 0)
            Arrow.Position = UDim2.new(1, -14, 0, 0)
            Arrow.Size = UDim2.new(0, 24, 0, 42)
            Arrow.Font = FONT_MONO
            Arrow.Text = "v"
            Arrow.TextColor3 = DIM
            Arrow.TextSize = 14

            local Holder = Instance.new("ScrollingFrame")
            Holder.Parent = Dropdown
            Holder.Active = true
            Holder.BackgroundTransparency = 1
            Holder.BorderSizePixel = 0
            Holder.Position = UDim2.new(0, 14, 0, 44)
            Holder.Size = UDim2.new(1, -24, 0, 0)
            Holder.CanvasSize = UDim2.new(0, 0, 0, 0)
            Holder.ScrollBarThickness = 3
            Holder.ScrollBarImageColor3 = STROKE
            local HLayout = Instance.new("UIListLayout")
            HLayout.Parent = Holder
            HLayout.SortOrder = Enum.SortOrder.LayoutOrder
            HLayout.Padding = UDim.new(0, 3)
            HLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                Holder.CanvasSize = UDim2.new(0, 0, 0, HLayout.AbsoluteContentSize.Y)
            end)

            local function selectedList()
                local out = {}
                for _, v in ipairs(list) do
                    if selectedSet[v] then out[#out + 1] = v end
                end
                return out
            end
            local function refreshTitle()
                local picked = selectedList()
                if #picked == 0 then
                    Title.Text = (text or "") .. ": none"
                elseif #picked <= 2 then
                    Title.Text = (text or "") .. ": " .. table.concat(picked, ", ")
                else
                    Title.Text = (text or "") .. ": " .. #picked .. " selected"
                end
            end

            local function SetOpen(state)
                open = state
                Dropdown:TweenSize(UDim2.new(0, 363, 0, state and (52 + framesize) or 42), OUT, QUART, .2, true)
                Tween(Arrow, .2, {Rotation = state and 180 or 0})
            end
            Btn.MouseButton1Click:Connect(function() SetOpen(not open) end)

            for _, v in ipairs(list) do
                shown = shown + 1
                if shown <= 4 then
                    framesize = framesize + 27
                    Holder.Size = UDim2.new(1, -24, 0, framesize)
                end
                local Item = Instance.new("TextButton")
                Item.BackgroundColor3 = TRACK
                Item.BorderSizePixel = 0
                Item.Size = UDim2.new(1, 0, 0, 24)
                Item.AutoButtonColor = false
                Item.Font = FONT_BODY
                Item.Text = "   " .. tostring(v)
                Item.TextColor3 = TEXT
                Item.TextSize = 13
                Item.TextXAlignment = Enum.TextXAlignment.Left
                Item.Parent = Holder
                Corner(Item, 4)

                local Check = Instance.new("Frame")
                Check.Parent = Item
                Check.BackgroundColor3 = BG
                Check.BorderSizePixel = 0
                Check.AnchorPoint = Vector2.new(1, 0.5)
                Check.Position = UDim2.new(1, -6, 0.5, 0)
                Check.Size = UDim2.new(0, 14, 0, 14)
                Corner(Check, 4)
                Stroke(Check, 1, STROKE, 0.5)

                local CheckFill = Instance.new("Frame")
                CheckFill.Parent = Check
                CheckFill.BackgroundColor3 = WHITE
                CheckFill.BackgroundTransparency = selectedSet[v] and 0 or 1
                CheckFill.BorderSizePixel = 0
                CheckFill.Size = UDim2.new(1, 0, 1, 0)
                Corner(CheckFill, 4)
                NewAccentGradient(CheckFill, 45)
                fills[v] = CheckFill

                Item.MouseEnter:Connect(function() Tween(Item, .2, {BackgroundColor3 = ROW_HOVER}) end)
                Item.MouseLeave:Connect(function() Tween(Item, .2, {BackgroundColor3 = TRACK}) end)
                Item.MouseButton1Click:Connect(function()
                    selectedSet[v] = not selectedSet[v]
                    Tween(CheckFill, .15, {BackgroundTransparency = selectedSet[v] and 0 or 1})
                    refreshTitle()
                    pcall(callback, selectedList())
                end)
            end

            refreshTitle()

            local function setSelected(values)
                selectedSet = {}
                if type(values) == "table" then
                    for _, v in ipairs(values) do selectedSet[v] = true end
                end
                for v, fill in pairs(fills) do
                    fill.BackgroundTransparency = selectedSet[v] and 0 or 1
                end
                refreshTitle()
                pcall(callback, selectedList())
            end
            lib:RegisterFlag(flag, selectedList, setSelected)
            local md = {}
            function md:Get() return selectedList() end
            function md:Set(values) setSelected(values) end
            return md
        end

        -- Search: a live filter box. Hides sibling elements in this container
        -- whose title doesn't contain the query. Put it at the top of a tab or
        -- a section; it filters that container's elements by their label.
        function content:Search(placeholder)
            local Bar = Instance.new("Frame")
            Bar.Name = "Search"
            Bar.BackgroundColor3 = ROW
            Bar.BorderSizePixel = 0
            Bar.Size = UDim2.new(0, 363, 0, 34)
            Bar.Parent = container
            Corner(Bar, 6)
            local barStroke = Stroke(Bar, 1, STROKE, 0.7)

            local Prompt = Instance.new("TextLabel")
            Prompt.Parent = Bar
            Prompt.BackgroundTransparency = 1
            Prompt.Position = UDim2.new(0, 12, 0, 0)
            Prompt.Size = UDim2.new(0, 22, 1, 0)
            Prompt.Font = FONT_TITLE
            Prompt.Text = ">_"
            Prompt.TextColor3 = WHITE
            Prompt.TextSize = 14
            Prompt.TextXAlignment = Enum.TextXAlignment.Left
            NewAccentGradient(Prompt, 0)

            local Box = Instance.new("TextBox")
            Box.Parent = Bar
            Box.BackgroundTransparency = 1
            Box.Position = UDim2.new(0, 38, 0, 0)
            Box.Size = UDim2.new(1, -50, 1, 0)
            Box.Font = FONT_MONO
            Box.Text = ""
            Box.PlaceholderText = placeholder or "search..."
            Box.PlaceholderColor3 = DIM
            Box.TextColor3 = TEXT
            Box.TextSize = 13
            Box.TextXAlignment = Enum.TextXAlignment.Left
            Box.ClearTextOnFocus = false
            Box.ClipsDescendants = true

            local function applyFilter()
                local q = string.lower(Box.Text)
                for _, child in ipairs(container:GetChildren()) do
                    local name = child:GetAttribute("FemName")
                    if name ~= nil then
                        child.Visible = (q == "" or string.find(name, q, 1, true) ~= nil)
                    end
                end
            end
            Box:GetPropertyChangedSignal("Text"):Connect(applyFilter)
            Box.Focused:Connect(function() Tween(barStroke, .2, {Transparency = 0.2}) end)
            Box.FocusLost:Connect(function() Tween(barStroke, .2, {Transparency = 0.7}) end)
        end

        -- Paragraph: a title + wrapped body block, auto-sized to its text.
        function content:Paragraph(titleText, bodyText)
            local Para = Instance.new("Frame")
            Para.Name = "Paragraph"
            Para.Parent = container
            Para.BackgroundColor3 = ROW
            Para.BorderSizePixel = 0
            Para.Size = UDim2.new(0, 363, 0, 0)
            Para.AutomaticSize = Enum.AutomaticSize.Y
            Para:SetAttribute("FemName", string.lower(titleText or ""))
            Corner(Para, 6)
            Stroke(Para, 1, STROKE, 0.85)

            local hold = Instance.new("Frame")
            hold.Parent = Para
            hold.BackgroundTransparency = 1
            hold.Size = UDim2.new(1, 0, 0, 0)
            hold.AutomaticSize = Enum.AutomaticSize.Y
            local hLayout = Instance.new("UIListLayout")
            hLayout.Parent = hold
            hLayout.SortOrder = Enum.SortOrder.LayoutOrder
            hLayout.Padding = UDim.new(0, 4)
            local hPad = Instance.new("UIPadding")
            hPad.Parent = hold
            hPad.PaddingLeft = UDim.new(0, 14)
            hPad.PaddingRight = UDim.new(0, 14)
            hPad.PaddingTop = UDim.new(0, 10)
            hPad.PaddingBottom = UDim.new(0, 12)

            local Title = Instance.new("TextLabel")
            Title.Parent = hold
            Title.BackgroundTransparency = 1
            Title.Size = UDim2.new(1, 0, 0, 0)
            Title.AutomaticSize = Enum.AutomaticSize.Y
            Title.Font = FONT_HEAD
            Title.Text = titleText or ""
            Title.TextColor3 = TEXT
            Title.TextSize = 14
            Title.TextWrapped = true
            Title.TextXAlignment = Enum.TextXAlignment.Left
            NewAccentGradient(Title, 0)

            local Body = Instance.new("TextLabel")
            Body.Parent = hold
            Body.LayoutOrder = 2
            Body.BackgroundTransparency = 1
            Body.Size = UDim2.new(1, 0, 0, 0)
            Body.AutomaticSize = Enum.AutomaticSize.Y
            Body.Font = FONT_BODY
            Body.Text = bodyText or ""
            Body.TextColor3 = DIM
            Body.TextSize = 13
            Body.TextWrapped = true
            Body.TextXAlignment = Enum.TextXAlignment.Left

            local para = {}
            function para:Set(newTitle, newBody)
                if newTitle ~= nil then Title.Text = newTitle end
                if newBody ~= nil then Body.Text = newBody end
            end
            return para
        end

        -- Section: a grouped, auto-growing card with a header. Returns a content
        -- table with the SAME element methods, so elements nest inside it.
        function content:Section(titleText)
            local Section = Instance.new("Frame")
            Section.Name = "Section"
            Section.Parent = container
            Section.BackgroundColor3 = BG_BAR
            Section.BorderSizePixel = 0
            Section.ClipsDescendants = true
            Section.Size = UDim2.new(1, -2, 0, 0)
            Section.AutomaticSize = Enum.AutomaticSize.Y
            Section:SetAttribute("FemName", string.lower(titleText or ""))
            Corner(Section, 8)
            Stroke(Section, 1, STROKE, 0.88)

            local Head = Instance.new("TextLabel")
            Head.Parent = Section
            Head.BackgroundTransparency = 1
            Head.Position = UDim2.new(0, 14, 0, 0)
            Head.Size = UDim2.new(1, -28, 0, 30)
            Head.Font = FONT_HEAD
            Head.Text = titleText or ""
            Head.TextColor3 = TEXT
            Head.TextSize = 13
            Head.TextXAlignment = Enum.TextXAlignment.Left

            local HeadLine = Instance.new("Frame")
            HeadLine.Parent = Section
            HeadLine.BackgroundColor3 = WHITE
            HeadLine.BorderSizePixel = 0
            HeadLine.Position = UDim2.new(0, 14, 0, 29)
            HeadLine.Size = UDim2.new(1, -28, 0, 1)
            NewAccentGradient(HeadLine, 0)

            local Inner = Instance.new("Frame")
            Inner.Name = "Inner"
            Inner.Parent = Section
            Inner.BackgroundTransparency = 1
            Inner.Position = UDim2.new(0, 0, 0, 37)
            Inner.Size = UDim2.new(1, 0, 0, 0)
            Inner.AutomaticSize = Enum.AutomaticSize.Y

            local InnerLayout = Instance.new("UIListLayout")
            InnerLayout.Parent = Inner
            InnerLayout.SortOrder = Enum.SortOrder.LayoutOrder
            InnerLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
            InnerLayout.Padding = UDim.new(0, 6)

            local InnerPad = Instance.new("UIPadding")
            InnerPad.Parent = Inner
            InnerPad.PaddingBottom = UDim.new(0, 10)

            return MakeContent(Inner)
        end

        -- ConfigManager: auto-builds a save / load / list UI into this container.
        -- opts = { Default = "configName" }
        function content:ConfigManager(opts)
            opts = opts or {}
            local name = opts.Default or "default"

            self:Divider("Config")

            local nameBox = self:Textbox("Config name", function(txt)
                if #txt > 0 then name = txt end
            end)
            nameBox:Set(name)

            local listDrop
            listDrop = self:Dropdown("Saved configs", lib:ListConfigs(), function(sel)
                name = sel
                nameBox:Set(sel)
            end)

            self:Button("Save config", function()
                if lib:SaveConfig(name) then
                    lib:Notify({Title = "Config", Content = "Saved '" .. name .. "'", Type = "success"})
                    listDrop:Refresh(lib:ListConfigs())
                else
                    lib:Notify({Title = "Config", Content = "Couldn't save", Type = "error"})
                end
            end)

            self:Button("Load config", function()
                if lib:LoadConfig(name) then
                    lib:Notify({Title = "Config", Content = "Loaded '" .. name .. "'", Type = "success"})
                else
                    lib:Notify({Title = "Config", Content = "No config named '" .. name .. "'", Type = "warn"})
                end
            end)

            self:Button("Refresh list", function()
                listDrop:Refresh(lib:ListConfigs())
                lib:Notify({Title = "Config", Content = "List refreshed", Type = "info"})
            end)

            if type(delfile) == "function" then
                self:Button("Delete config", function()
                    if lib:DeleteConfig(name) then
                        lib:Notify({Title = "Config", Content = "Deleted '" .. name .. "'", Type = "success"})
                        listDrop:Refresh(lib:ListConfigs())
                    else
                        lib:Notify({Title = "Config", Content = "Couldn't delete", Type = "warn"})
                    end
                end)
            end
        end

        return content
        end

        local tabcontent = MakeContent(Tab)
        return tabcontent
    end

    return tabhold
end

-- convenience: FemWareLib:Tab(...) targets the most recently created window,
-- so single-window scripts can call tabs straight off the library.
function lib:Tab(...)
    assert(lib._lastWindow, "lib:Tab called before lib:Window")
    return lib._lastWindow:Tab(...)
end

return lib
