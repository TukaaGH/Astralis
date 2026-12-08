local cloneref = cloneref or clonereference or function(x) return x end
local compareinstances = compareinstances or rawequal

local function getService(name)
    return cloneref(game:GetService(name))
end

local Players = getService("Players")
local RunService = getService("RunService")
local UserInputService = getService("UserInputService")
local Workspace = getService("Workspace")
local CoreGui = getService("CoreGui")

local CurrentCamera = Workspace.CurrentCamera and cloneref(Workspace.CurrentCamera) or nil

local function getHighlightParent()
    local hui = gethui or get_hidden_gui
    if hui then
        local ok, root = pcall(hui)
        if ok and root then
            return cloneref(root)
        end
    end
    return CoreGui
end

local function detectFontDefaults()
    local gFont = _G and rawget(_G, "GLOBAL_FONT")
    local gSize = _G and rawget(_G, "GLOBAL_SIZE")
    if type(gFont) == "number" and type(gSize) == "number" then
        return gFont, gSize
    end
    local exec = ""
    if identifyexecutor then
        local ok, name = pcall(identifyexecutor)
        if ok and type(name) == "string" then
            exec = name
        end
    end
    local font = (exec == "AWP" and 0) or (exec == "Zenith" and 3) or (exec == "Volt" and 2) or 1
    local size = (exec == "AWP" and 16) or (exec == "Zenith" and 15) or (exec == "Volt" and 15) or 13
    return font, size
end

local GLOBAL_FONT, GLOBAL_SIZE = detectFontDefaults()
local BASE_ZINDEX = 1

local function createDrawing(kind, properties, ...)
    local drawing = Drawing.new(kind)
    for k, v in pairs(properties) do
        drawing[k] = v
    end
    for _, list in ipairs({ ... }) do
        table.insert(list, drawing)
    end
    return drawing
end

local function safeDestroyDrawing(d)
    if not d then return end
    pcall(function()
        d.Visible = false
        if d.Remove then
            d:Remove()
        elseif d.Destroy then
            d:Destroy()
        end
    end)
end

local function isInstance(v)
    return typeof(v) == "Instance"
end

local function isAliveInstance(inst)
    if not isInstance(inst) then return false end
    local ok, parent = pcall(function() return inst.Parent end)
    return ok and parent ~= nil
end

local function worldToViewport(pos)
    if not CurrentCamera then
        CurrentCamera = Workspace.CurrentCamera and cloneref(Workspace.CurrentCamera) or nil
        if not CurrentCamera then
            return Vector2.zero, false, 0
        end
    end
    local v, onScreen = CurrentCamera:WorldToViewportPoint(pos)
    return Vector2.new(v.X, v.Y), onScreen and v.Z > 0, v.Z
end

local function getCameraPosition()
    if not CurrentCamera then
        CurrentCamera = Workspace.CurrentCamera and cloneref(Workspace.CurrentCamera) or nil
    end
    return CurrentCamera and CurrentCamera.CFrame.Position or Vector3.zero
end

local function getViewportSize()
    if not CurrentCamera then
        CurrentCamera = Workspace.CurrentCamera and cloneref(Workspace.CurrentCamera) or nil
    end
    return CurrentCamera and CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
end

local function readValueFromTarget(target, preferKind)
    if target == nil then return nil end
    if isInstance(target) then
        if target:IsA("ValueBase") then
            local ok, val = pcall(function() return target.Value end)
            if ok then
                if preferKind == "string" and isInstance(val) then
                    return val.Name
                end
                return val
            end
            return nil
        end
        if preferKind == "number" and target:IsA("Humanoid") then
            return target.Health
        end
        if preferKind == "string" then
            return target.Name
        end
        return target
    end
    return target
end

local function resolveSinglePath(root, pathSpec, entry, preferKind)
    if pathSpec == nil then return nil end

    if type(pathSpec) == "function" then
        local ok, a, b = pcall(pathSpec, root, entry)
        if ok then return a, b end
        return nil
    end

    if isInstance(pathSpec) then
        return readValueFromTarget(pathSpec, preferKind)
    end

    if type(pathSpec) ~= "string" or pathSpec == "" then
        return nil
    end

    if root == nil then return nil end

    local attrName
    local childPath = pathSpec
    local atPos = string.find(pathSpec, "@", 1, true)
    if atPos then
        childPath = string.sub(pathSpec, 1, atPos - 1)
        attrName = string.sub(pathSpec, atPos + 1)
    end

    local current = root
    if childPath ~= "" then
        for segment in string.gmatch(childPath, "[^%./\\]+") do
            if current == nil then return nil end
            if type(current) == "table" then
                current = rawget(current, segment) or current[segment]
            elseif isInstance(current) then
                local child = current:FindFirstChild(segment)
                if child ~= nil then
                    current = child
                else
                    local ok, prop = pcall(function() return current[segment] end)
                    if ok and prop ~= nil then
                        current = prop
                    else
                        return nil
                    end
                end
            else
                return nil
            end
        end
    end

    if attrName and attrName ~= "" then
        if isInstance(current) then
            local ok, attr = pcall(function() return current:GetAttribute(attrName) end)
            return ok and attr or nil
        elseif type(current) == "table" then
            return rawget(current, attrName) or current[attrName]
        end
        return nil
    end

    return readValueFromTarget(current, preferKind)
end

local function resolvePath(root, pathSpec, entry, preferKind)
    if pathSpec == nil then return nil end
    if type(pathSpec) == "table" and not isInstance(pathSpec) then
        for i = 1, #pathSpec do
            local a, b = resolveSinglePath(root, pathSpec[i], entry, preferKind)
            if a ~= nil then
                return a, b
            end
        end
        return nil
    end
    return resolveSinglePath(root, pathSpec, entry, preferKind)
end

local function resolveContainerSource(source)
    if source == nil then return nil end
    if isInstance(source) then return source end
    if type(source) == "string" then
        local clean = source:gsub("^game[%.%/]", "")
        local first = clean:match("^([^%.%/\\]+)")
        local current = game
        if first and (string.lower(first) == "workspace") then
            current = Workspace
            clean = clean:gsub("^[^%.%/\\]+[%.%/\\]?", "", 1)
        elseif first and string.lower(first) == "players" then
            current = Players
            clean = clean:gsub("^[^%.%/\\]+[%.%/\\]?", "", 1)
        end
        if clean == "" then return current end
        return resolveSinglePath(current, clean, nil, nil)
    end
    return source
end

local function computeBoundingBox(target, humanoid, clampPlayerSize)
    if not isAliveInstance(target) then
        return nil, nil
    end

    if humanoid and isAliveInstance(humanoid) and humanoid:IsA("Humanoid") then
        local okRig, rigType = pcall(function() return humanoid.RigType end)
        if okRig and rigType == Enum.HumanoidRigType.R15 then
            local ok, cf, size = pcall(function()
                return humanoid:ComputeR15BodyBoundingBox()
            end)
            if ok and typeof(cf) == "CFrame" and typeof(size) == "Vector3" and size.Magnitude > 0.05 then
                return cf, size
            end
        end
    end

    if target:IsA("BasePart") then
        return target.CFrame, target.Size
    end

    if target:IsA("Model") then
        local ok, cf, size = pcall(function()
            return target:GetBoundingBox()
        end)
        if ok and typeof(cf) == "CFrame" and typeof(size) == "Vector3" and size.Magnitude > 0.01 then
            if clampPlayerSize then
                size = Vector3.new(
                    math.min(size.X, 5.5),
                    math.min(size.Y, 7.0),
                    math.min(size.Z, 5.5)
                )
            end
            return cf, size
        end
        local okP, pivot = pcall(function() return target:GetPivot() end)
        if okP and typeof(pivot) == "CFrame" then
            return pivot, Vector3.new(4, 5.5, 2)
        end
    end

    return nil, nil
end

local function findDefaultRootPart(model)
    if not isAliveInstance(model) then return nil end
    if model:IsA("BasePart") then return model end
    if model:IsA("Model") then
        return model:FindFirstChild("HumanoidRootPart")
            or model.PrimaryPart
            or model:FindFirstChild("UpperTorso")
            or model:FindFirstChild("Torso")
            or model:FindFirstChild("Head")
            or model:FindFirstChildWhichIsA("BasePart")
    end
    return model:FindFirstChildWhichIsA("BasePart", true)
end

local function findDefaultToolName(model, entry)
    if not isAliveInstance(model) then return nil end
    local tool = model:FindFirstChildOfClass("Tool")
    if tool then return tool.Name end
    if entry and isInstance(entry) and entry:IsA("Player") then
        return nil
    end
    return nil
end

local function makeSettings(overrides)
    local base = {
        Enabled = true,
        Box = true,
        BoxOutline = true,
        BoxFill = false,
        BoxFillTransparency = 0.18,
        Name = true,
        Distance = true,
        DistanceUnit = "",
        HealthBar = true,
        HealthText = false,
        Tool = true,
        ShowNoneTool = false,
        Tracer = false,
        TracerOrigin = "Bottom",
        Chams = false,
        ChamsAlwaysOnTop = true,
        ChamsFillTransparency = 0.65,
        ChamsOutlineTransparency = 0.1,
        TeamCheck = false,
        UseTeamColor = false,
        MaxDistance = 2500,

        Color = Color3.fromRGB(255, 255, 255),
        BoxColor = nil,
        BoxFillColor = nil,
        NameColor = nil,
        DistanceColor = nil,
        ToolColor = nil,
        TracerColor = nil,
        ChamsColor = nil,
        ChamsOutlineColor = Color3.fromRGB(255, 255, 255),
        HealthBarLowColor = Color3.fromRGB(255, 48, 48),
        HealthBarHighColor = Color3.fromRGB(64, 235, 96),

        Font = GLOBAL_FONT,
        TextSize = GLOBAL_SIZE,
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides) do
            base[k] = v
        end
    end
    return base
end

local function flag(settings, pascal, lower)
    local v = settings[pascal]
    if v ~= nil then return v end
    if lower then return settings[lower] end
    return nil
end

local VisualObject = {}
VisualObject.__index = VisualObject

local DrawingPool = {}

local function acquireDrawings(font, textSize)
    local pooled = table.remove(DrawingPool)
    if pooled then
        for _, d in ipairs(pooled.all) do
            d.Visible = false
        end
        pooled.name.Font = font or GLOBAL_FONT
        pooled.name.Size = textSize or GLOBAL_SIZE
        pooled.distance.Font = font or GLOBAL_FONT
        pooled.distance.Size = textSize or GLOBAL_SIZE
        pooled.weapon.Font = font or GLOBAL_FONT
        pooled.weapon.Size = textSize or GLOBAL_SIZE
        pooled.healthText.Font = font or GLOBAL_FONT
        pooled.healthText.Size = math.max(10, (textSize or GLOBAL_SIZE) - 1)
        return pooled
    end

    local all = {}
    local d = {
        boxFill = createDrawing("Square", {
            Visible = false,
            Filled = true,
            Thickness = 1,
            Transparency = 0.18,
            Color = Color3.new(1, 1, 1),
            ZIndex = BASE_ZINDEX - 1,
        }, all),
        boxOutline = createDrawing("Square", {
            Visible = false,
            Filled = false,
            Thickness = 3,
            Color = Color3.new(0, 0, 0),
            ZIndex = BASE_ZINDEX,
        }, all),
        box = createDrawing("Square", {
            Visible = false,
            Filled = false,
            Thickness = 1,
            Color = Color3.new(1, 1, 1),
            ZIndex = BASE_ZINDEX + 1,
        }, all),
        healthBackground = createDrawing("Square", {
            Visible = false,
            Filled = true,
            Thickness = 1,
            Color = Color3.fromRGB(24, 24, 24),
            Transparency = 0.75,
            ZIndex = BASE_ZINDEX,
        }, all),
        healthBar = createDrawing("Square", {
            Visible = false,
            Filled = true,
            Thickness = 1,
            Color = Color3.fromRGB(64, 235, 96),
            ZIndex = BASE_ZINDEX + 1,
        }, all),
        healthText = createDrawing("Text", {
            Visible = false,
            Center = false,
            Outline = true,
            OutlineColor = Color3.new(0, 0, 0),
            Color = Color3.new(1, 1, 1),
            Transparency = 1,
            Size = math.max(10, (textSize or GLOBAL_SIZE) - 1),
            Font = font or GLOBAL_FONT,
            ZIndex = BASE_ZINDEX + 2,
        }, all),
        name = createDrawing("Text", {
            Visible = false,
            Center = true,
            Outline = true,
            OutlineColor = Color3.new(0, 0, 0),
            Color = Color3.new(1, 1, 1),
            Transparency = 1,
            Size = textSize or GLOBAL_SIZE,
            Font = font or GLOBAL_FONT,
            ZIndex = BASE_ZINDEX + 2,
        }, all),
        weapon = createDrawing("Text", {
            Visible = false,
            Center = true,
            Outline = true,
            OutlineColor = Color3.new(0, 0, 0),
            Color = Color3.new(1, 1, 1),
            Transparency = 1,
            Size = textSize or GLOBAL_SIZE,
            Font = font or GLOBAL_FONT,
            ZIndex = BASE_ZINDEX + 2,
        }, all),
        distance = createDrawing("Text", {
            Visible = false,
            Center = true,
            Outline = true,
            OutlineColor = Color3.new(0, 0, 0),
            Color = Color3.new(1, 1, 1),
            Transparency = 1,
            Size = textSize or GLOBAL_SIZE,
            Font = font or GLOBAL_FONT,
            ZIndex = BASE_ZINDEX + 2,
        }, all),
        tracer = createDrawing("Line", {
            Visible = false,
            Thickness = 1,
            Color = Color3.new(1, 1, 1),
            Transparency = 1,
            ZIndex = BASE_ZINDEX,
        }, all),
    }
    d.all = all
    return d
end

local function releaseDrawings(d)
    if not d then return end
    for _, obj in ipairs(d.all) do
        pcall(function() obj.Visible = false end)
    end
    table.insert(DrawingPool, d)
end

function VisualObject.new(entry, kind, config, ownerTable)
    local self = setmetatable({
        entry = entry,
        kind = kind,
        config = config or {},
        ownerTable = ownerTable,
        drawings = acquireDrawings(config and config.Font, config and config.TextSize),
        highlight = nil,
        hidden = true,
        destroyed = false,
        connections = {},
        customColor = config and config.Color or nil,
        displayName = config and config.DisplayName or nil,
        current = {
            active = true,
            character = nil,
            humanoid = nil,
            rootPart = nil,
            health = nil,
            maxHealth = nil,
            healthPercentage = 1,
            weapon = nil,
        },
    }, VisualObject)
    self.allDrawings = self.drawings.all
    return self
end

function VisualObject:hideDrawings()
    if not self.hidden then
        self.hidden = true
        for i = 1, #self.allDrawings do
            self.allDrawings[i].Visible = false
        end
    end
    if self.highlight then
        pcall(function() self.highlight.Enabled = false end)
    end
end

function VisualObject:_ensureHighlight(adornee)
    if not isAliveInstance(adornee) then return nil end
    if not self.highlight or not isAliveInstance(self.highlight) then
        local ok, hl = pcall(function()
            local h = Instance.new("Highlight")
            h.Name = "AstralisVisualHighlight"
            h.Enabled = false
            h.Parent = getHighlightParent()
            return h
        end)
        if not ok then return nil end
        self.highlight = hl
    end
    if self.highlight.Adornee ~= adornee then
        self.highlight.Adornee = adornee
    end
    return self.highlight
end

function VisualObject:resolveModel()
    local cfg = self.config
    local entry = self.entry

    if cfg.ModelPath or cfg.GetModel then
        local m = resolvePath(entry, cfg.ModelPath or cfg.GetModel, entry, nil)
        if isAliveInstance(m) then return m end
    end

    if isInstance(entry) then
        if entry:IsA("Player") then
            return entry.Character
        end
        return isAliveInstance(entry) and entry or nil
    elseif type(entry) == "table" then
        local m = rawget(entry, "model") or rawget(entry, "Model") or rawget(entry, "character") or rawget(entry, "Character") or rawget(entry, "instance") or rawget(entry, "Instance")
        if isAliveInstance(m) then return m end
    end
    return nil
end

function VisualObject:resolveRoot(model)
    local cfg = self.config
    if cfg.RootPath or cfg.GetRoot then
        local r = resolvePath(model, cfg.RootPath or cfg.GetRoot, self.entry, nil)
        if isAliveInstance(r) and r:IsA("BasePart") then return r end
    end
    return findDefaultRootPart(model)
end

function VisualObject:resolveHealth(model)
    local cfg = self.config
    local hp, maxHp

    if cfg.HealthPath or cfg.GetHealth then
        hp, maxHp = resolvePath(model, cfg.HealthPath or cfg.GetHealth, self.entry, "number")
        if hp == nil and self.entry ~= model then
            hp, maxHp = resolvePath(self.entry, cfg.HealthPath or cfg.GetHealth, self.entry, "number")
        end
    end

    if maxHp == nil and (cfg.MaxHealthPath or cfg.GetMaxHealth) then
        maxHp = resolvePath(model, cfg.MaxHealthPath or cfg.GetMaxHealth, self.entry, "number")
        if maxHp == nil and self.entry ~= model then
            maxHp = resolvePath(self.entry, cfg.MaxHealthPath or cfg.GetMaxHealth, self.entry, "number")
        end
    end

    local hum = isAliveInstance(model) and model:FindFirstChildOfClass("Humanoid") or nil
    if hp == nil and hum then
        hp = hum.Health
        maxHp = maxHp or hum.MaxHealth
    end

    hp = tonumber(hp)
    maxHp = tonumber(maxHp)
    if hp ~= nil then
        if not maxHp or maxHp <= 0 then
            maxHp = math.max(100, hp)
        end
    end
    return hp, maxHp, hum
end

function VisualObject:resolveTool(model)
    local cfg = self.config
    if cfg.ToolPath or cfg.WeaponPath or cfg.GetTool or cfg.GetWeapon then
        local spec = cfg.ToolPath or cfg.WeaponPath or cfg.GetTool or cfg.GetWeapon
        local v = resolvePath(model, spec, self.entry, "string")
        if v == nil and self.entry ~= model then
            v = resolvePath(self.entry, spec, self.entry, "string")
        end
        if isInstance(v) then return v.Name end
        if type(v) == "string" and v ~= "" then return v end
        if type(v) == "number" then return tostring(v) end
        return nil
    end

    if self.current.weapon ~= nil then
        if isInstance(self.current.weapon) then return self.current.weapon.Name end
        return tostring(self.current.weapon)
    end

    return findDefaultToolName(model, self.entry)
end

function VisualObject:resolveName(model)
    local cfg = self.config
    if cfg.NamePath or cfg.GetName then
        local n = resolvePath(model, cfg.NamePath or cfg.GetName, self.entry, "string")
        if n == nil and self.entry ~= model then
            n = resolvePath(self.entry, cfg.NamePath or cfg.GetName, self.entry, "string")
        end
        if n ~= nil and tostring(n) ~= "" then return tostring(n) end
    end
    if self.displayName then return self.displayName end
    if isInstance(self.entry) then
        if self.entry:IsA("Player") then
            return self.entry.DisplayName ~= "" and self.entry.DisplayName or self.entry.Name
        end
        return self.entry.Name
    end
    if isAliveInstance(model) then return model.Name end
    return self.kind
end

function VisualObject:resolveTeam(model)
    local cfg = self.config
    if cfg.TeamPath or cfg.GetTeam then
        local t = resolvePath(model, cfg.TeamPath or cfg.GetTeam, self.entry, nil)
        if t == nil and self.entry ~= model then
            t = resolvePath(self.entry, cfg.TeamPath or cfg.GetTeam, self.entry, nil)
        end
        return t
    end
    if isInstance(self.entry) and self.entry:IsA("Player") then
        return self.entry.Team
    end
    return nil
end

function VisualObject:render(settings, localTeam)
    if self.destroyed then return end
    if not settings or settings.Enabled == false then
        return self:hideDrawings()
    end

    local model = self:resolveModel()
    if not isAliveInstance(model) then
        self.current.active = false
        return self:hideDrawings()
    end

    local rootPart = self:resolveRoot(model)
    local hp, maxHp, hum = self:resolveHealth(model)

    if (self.kind == "Player" or self.kind == "NPC") and hp ~= nil and hp <= 0 and not settings.ShowDead then
        self.current.active = false
        return self:hideDrawings()
    end

    if settings.TeamCheck and localTeam ~= nil then
        local team = self:resolveTeam(model)
        if team ~= nil and team == localTeam then
            return self:hideDrawings()
        end
    end

    local cf, bboxSize = computeBoundingBox(model, hum, self.kind == "Player")
    local worldPos
    if rootPart then
        worldPos = self.current.rebuiltPos or rootPart.Position
    elseif cf then
        worldPos = cf.Position
    else
        local ok, piv = pcall(function() return model:GetPivot().Position end)
        if not ok then return self:hideDrawings() end
        worldPos = piv
    end

    if not bboxSize then
        bboxSize = Vector3.new(2, 2, 2)
    end

    local camPos = getCameraPosition()
    local dist = (camPos - worldPos).Magnitude
    local maxDist = settings.MaxDistance or math.huge
    if dist > maxDist then
        return self:hideDrawings()
    end

    local chamsEnabled = flag(settings, "Chams", "chams") == true
    if chamsEnabled then
        local hl = self:_ensureHighlight(model)
        if hl then
            local baseCol = self.customColor or settings.Color or Color3.new(1, 1, 1)
            hl.FillColor = settings.ChamsColor or baseCol
            hl.OutlineColor = settings.ChamsOutlineColor or Color3.new(1, 1, 1)
            hl.FillTransparency = settings.ChamsFillTransparency or 0.65
            hl.OutlineTransparency = settings.ChamsOutlineTransparency or 0.1
            hl.DepthMode = (settings.ChamsAlwaysOnTop ~= false) and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
            hl.Enabled = true
        end
    elseif self.highlight then
        pcall(function() self.highlight.Enabled = false end)
    end

    local center2D, onScreen = worldToViewport(worldPos)
    if not onScreen then
        if not self.hidden then
            self.hidden = true
            for i = 1, #self.allDrawings do
                self.allDrawings[i].Visible = false
            end
        end
        return
    end
    self.hidden = false

    self.current.active = true
    self.current.character = model
    self.current.humanoid = hum
    self.current.rootPart = rootPart
    self.current.health = hp
    self.current.maxHealth = maxHp
    local hpPct = (hp ~= nil and maxHp and maxHp > 0) and math.clamp(hp / maxHp, 0, 1) or nil
    self.current.healthPercentage = hpPct or 1

    local lookCF = CFrame.new(worldPos, camPos)
    local hx, hy = -bboxSize.X * 0.5, bboxSize.Y * 0.5
    local topRight = worldToViewport((lookCF * CFrame.new(hx, hy, 0)).Position)
    local bottomRight = worldToViewport((lookCF * CFrame.new(hx, -hy, 0)).Position)

    local offset = Vector2.new(
        math.max(math.abs(topRight.X - center2D.X), math.abs(bottomRight.X - center2D.X), 4),
        math.max(math.abs(center2D.Y - topRight.Y), math.abs(bottomRight.Y - center2D.Y), 4)
    )

    local baseColor = self.customColor or settings.Color or Color3.new(1, 1, 1)
    if settings.UseTeamColor and isInstance(self.entry) and self.entry:IsA("Player") and self.entry.TeamColor then
        baseColor = self.entry.TeamColor.Color
    end

    local d = self.drawings
    local topLeft = center2D - offset
    local boxSize = offset * 2
    local font = settings.Font or GLOBAL_FONT
    local textSize = settings.TextSize or GLOBAL_SIZE

    local showBox = flag(settings, "Box", "box") == true
    local showFill = flag(settings, "BoxFill", "boxFill") == true
    if showFill then
        d.boxFill.Visible = true
        d.boxFill.Position = topLeft
        d.boxFill.Size = boxSize
        d.boxFill.Color = settings.BoxFillColor or settings.BoxColor or baseColor
        d.boxFill.Transparency = settings.BoxFillTransparency or 0.18
    else
        d.boxFill.Visible = false
    end

    if showBox then
        d.box.Visible = true
        d.box.Position = topLeft
        d.box.Size = boxSize
        d.box.Color = settings.BoxColor or baseColor

        if settings.BoxOutline ~= false then
            d.boxOutline.Visible = true
            d.boxOutline.Position = topLeft
            d.boxOutline.Size = boxSize
        else
            d.boxOutline.Visible = false
        end
    else
        d.box.Visible = false
        d.boxOutline.Visible = false
    end

    local showName = flag(settings, "Name", "name") == true
    if showName then
        d.name.Visible = true
        d.name.Font = font
        d.name.Size = textSize
        d.name.Color = settings.NameColor or baseColor
        d.name.Text = self:resolveName(model)
        d.name.Position = Vector2.new(center2D.X, topLeft.Y - textSize - 2)
    else
        d.name.Visible = false
    end

    local showHealth = flag(settings, "HealthBar", "healthbar") == true and hpPct ~= nil
    if showHealth then
        local lowCol = settings.HealthBarLowColor or Color3.fromRGB(255, 48, 48)
        local highCol = settings.HealthBarHighColor or Color3.fromRGB(64, 235, 96)
        local barBasePos = Vector2.new(topLeft.X - 6, topLeft.Y)
        local barBaseSize = Vector2.new(4, boxSize.Y)
        local fillLen = math.max((barBaseSize.Y - 2) * hpPct, 0)

        d.healthBackground.Visible = true
        d.healthBackground.Position = barBasePos
        d.healthBackground.Size = barBaseSize

        d.healthBar.Visible = fillLen > 0
        d.healthBar.Color = lowCol:Lerp(highCol, hpPct)
        d.healthBar.Position = Vector2.new(barBasePos.X + 1, barBasePos.Y + 1 + (barBaseSize.Y - 2 - fillLen))
        d.healthBar.Size = Vector2.new(2, fillLen)

        if settings.HealthText then
            d.healthText.Visible = true
            d.healthText.Font = font
            d.healthText.Size = math.max(10, textSize - 1)
            d.healthText.Color = d.healthBar.Color
            d.healthText.Text = tostring(math.round(hp))
            d.healthText.Position = Vector2.new(barBasePos.X - d.healthText.TextBounds.X - 3, d.healthBar.Position.Y - 4)
        else
            d.healthText.Visible = false
        end
    else
        d.healthBar.Visible = false
        d.healthBackground.Visible = false
        d.healthText.Visible = false
    end

    local bottomY = topLeft.Y + boxSize.Y + 2
    local showTool = flag(settings, "Tool", "weapon") == true
    if showTool then
        local toolName = self:resolveTool(model)
        if toolName and toolName ~= "" then
            d.weapon.Visible = true
            d.weapon.Font = font
            d.weapon.Size = textSize
            d.weapon.Color = settings.ToolColor or baseColor
            d.weapon.Text = toolName
            d.weapon.Position = Vector2.new(center2D.X, bottomY)
            bottomY += textSize + 1
        elseif settings.ShowNoneTool then
            d.weapon.Visible = true
            d.weapon.Font = font
            d.weapon.Size = textSize
            d.weapon.Color = settings.ToolColor or baseColor
            d.weapon.Text = "none"
            d.weapon.Position = Vector2.new(center2D.X, bottomY)
            bottomY += textSize + 1
        else
            d.weapon.Visible = false
        end
    else
        d.weapon.Visible = false
    end

    local showDist = flag(settings, "Distance", "distance") == true
    if showDist then
        local unit = settings.DistanceUnit or ""
        d.distance.Visible = true
        d.distance.Font = font
        d.distance.Size = textSize
        d.distance.Color = settings.DistanceColor or baseColor
        d.distance.Text = string.format("[%d%s]", math.round(dist), unit)
        d.distance.Position = Vector2.new(center2D.X, bottomY)
    else
        d.distance.Visible = false
    end

    local showTracer = flag(settings, "Tracer", "tracer") == true
    if showTracer then
        local vp = getViewportSize()
        local originMode = settings.TracerOrigin or "Bottom"
        local fromPos
        if originMode == "Top" then
            fromPos = Vector2.new(vp.X * 0.5, 0)
        elseif originMode == "Center" then
            fromPos = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
        elseif originMode == "Mouse" then
            fromPos = UserInputService:GetMouseLocation()
        else
            fromPos = Vector2.new(vp.X * 0.5, vp.Y)
        end
        d.tracer.Visible = true
        d.tracer.From = fromPos
        d.tracer.To = Vector2.new(center2D.X, topLeft.Y + boxSize.Y)
        d.tracer.Color = settings.TracerColor or baseColor
    else
        d.tracer.Visible = false
    end
end

function VisualObject:remove()
    if self.destroyed then return end
    self.destroyed = true
    self:hideDrawings()
    for i = 1, #self.connections do
        pcall(function() self.connections[i]:Disconnect() end)
    end
    table.clear(self.connections)
    if self.highlight then
        pcall(function() self.highlight:Destroy() end)
        self.highlight = nil
    end
    releaseDrawings(self.drawings)
    self.drawings = nil
    self.allDrawings = nil
    if self.ownerTable then
        self.ownerTable[self.entry] = nil
    end
end

local Visuals = {
    Version = "2.0.0",
    Enabled = true,
    Running = false,

    PlayerConfig = {
        Source = Players,
        Recursive = false,
        IncludeLocalPlayer = false,
        IsLocalPlayer = nil,
        Filter = nil,
        ModelPath = nil,
        RootPath = nil,
        HealthPath = nil,
        MaxHealthPath = nil,
        ToolPath = nil,
        NamePath = nil,
        TeamPath = nil,
        LocalTeamPath = nil,
        ProviderRefreshRate = 0.25,
    },
    PlayerSettings = makeSettings({
        Enabled = true,
        Box = true,
        Name = true,
        Distance = true,
        HealthBar = true,
        Tool = true,
        ShowNoneTool = false,
        Tracer = false,
        Chams = false,
        Color = Color3.fromRGB(255, 255, 255),
    }),

    Players = {},
    EntityGroups = {},

    _connections = {},
    _playerSourceConnections = {},
    _renderConn = nil,
    _lastProviderScan = 0,
    _drawingAddedHooks = {},
}

function Visuals:_isLocalEntry(entry)
    if self.PlayerConfig.IncludeLocalPlayer then return false end
    local lp = Players.LocalPlayer
    if lp then
        if isInstance(entry) then
            if compareinstances(entry, lp) then return true end
            if lp.Character and compareinstances(entry, lp.Character) then return true end
        elseif type(entry) == "table" then
            local m = rawget(entry, "model") or rawget(entry, "Model") or rawget(entry, "character") or rawget(entry, "Character")
            if m and lp.Character and isInstance(m) and compareinstances(m, lp.Character) then return true end
        end
    end
    if type(self.PlayerConfig.IsLocalPlayer) == "function" then
        local ok, res = pcall(self.PlayerConfig.IsLocalPlayer, entry)
        if ok and res == true then return true end
    end
    return false
end

function Visuals:_getLocalTeam()
    local cfg = self.PlayerConfig
    if cfg.LocalTeamPath then
        local t = resolvePath(Players.LocalPlayer, cfg.LocalTeamPath, Players.LocalPlayer, nil)
        if t ~= nil then return t end
    end
    local lp = Players.LocalPlayer
    if lp then
        if cfg.TeamPath and lp.Character then
            local t = resolvePath(lp.Character, cfg.TeamPath, lp, nil)
            if t ~= nil then return t end
        end
        return lp.Team
    end
    return nil
end

function Visuals:_trackPlayerEntry(entry)
    if entry == nil or self.Players[entry] then return self.Players[entry] end
    if self:_isLocalEntry(entry) then return nil end

    if type(self.PlayerConfig.Filter) == "function" then
        local ok, allow = pcall(self.PlayerConfig.Filter, entry)
        if not ok or not allow then return nil end
    end

    local obj = VisualObject.new(entry, "Player", self.PlayerConfig, self.Players)
    self.Players[entry] = obj

    if isInstance(entry) and not entry:IsA("Player") then
        table.insert(obj.connections, entry.AncestryChanged:Connect(function(_, parent)
            if parent == nil then
                obj:remove()
            end
        end))
    end

    for _, hook in ipairs(self._drawingAddedHooks) do
        pcall(hook, obj)
    end
    return obj
end

function Visuals:_untrackPlayerEntry(entry)
    local obj = self.Players[entry]
    if obj then
        obj:remove()
    end
end

function Visuals:_clearPlayerSource()
    for _, c in ipairs(self._playerSourceConnections) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(self._playerSourceConnections)
    for _, obj in pairs(self.Players) do
        obj:remove()
    end
    table.clear(self.Players)
end

function Visuals:_bindPlayerSource()
    self:_clearPlayerSource()

    local src = resolveContainerSource(self.PlayerConfig.Source)
    if src == nil then return end

    if isInstance(src) then
        if src:IsA("Players") then
            for _, plr in ipairs(src:GetPlayers()) do
                self:_trackPlayerEntry(plr)
            end
            table.insert(self._playerSourceConnections, src.PlayerAdded:Connect(function(plr)
                self:_trackPlayerEntry(plr)
            end))
            table.insert(self._playerSourceConnections, src.PlayerRemoving:Connect(function(plr)
                self:_untrackPlayerEntry(plr)
            end))
        else
            local existing = self.PlayerConfig.Recursive and src:GetDescendants() or src:GetChildren()
            for _, child in ipairs(existing) do
                self:_trackPlayerEntry(child)
            end
            local addSig = self.PlayerConfig.Recursive and src.DescendantAdded or src.ChildAdded
            local remSig = self.PlayerConfig.Recursive and src.DescendantRemoving or src.ChildRemoved
            table.insert(self._playerSourceConnections, addSig:Connect(function(child)
                self:_trackPlayerEntry(child)
            end))
            table.insert(self._playerSourceConnections, remSig:Connect(function(child)
                self:_untrackPlayerEntry(child)
            end))
        end
    elseif type(src) == "function" or type(src) == "table" then
        self:_syncProviderPlayers()
    end
end

function Visuals:_syncProviderPlayers()
    local src = self.PlayerConfig.Source
    local list
    if type(src) == "function" then
        local ok, res = pcall(src)
        if not ok or type(res) ~= "table" then return end
        list = res
    elseif type(src) == "table" then
        list = src
    else
        return
    end

    local seen = {}
    for _, entry in pairs(list) do
        if entry ~= nil then
            seen[entry] = true
            if not self.Players[entry] then
                self:_trackPlayerEntry(entry)
            end
        end
    end
    for entry, obj in pairs(self.Players) do
        if not seen[entry] then
            obj:remove()
        end
    end
end

function Visuals:ConfigurePlayers(config)
    assert(type(config) == "table", "ConfigurePlayers expects a configuration table")
    local sourceChanged = config.Source ~= nil or config.Recursive ~= nil or config.IncludeLocalPlayer ~= nil
    for k, v in pairs(config) do
        if k == "Settings" and type(v) == "table" then
            for sk, sv in pairs(v) do
                self.PlayerSettings[sk] = sv
            end
        else
            self.PlayerConfig[k] = v
        end
    end
    if config.WeaponPath ~= nil then self.PlayerConfig.ToolPath = config.WeaponPath end
    if config.GetWeapon ~= nil then self.PlayerConfig.GetTool = config.GetWeapon end

    if sourceChanged or next(self.Players) == nil then
        self:_bindPlayerSource()
    end
    return self
end

function Visuals:SetPlayerSource(source, opts)
    local cfg = type(opts) == "table" and table.clone(opts) or {}
    cfg.Source = source
    return self:ConfigurePlayers(cfg)
end

function Visuals:SetHealthPath(healthPath, maxHealthPath)
    self.PlayerConfig.HealthPath = healthPath
    if maxHealthPath ~= nil then
        self.PlayerConfig.MaxHealthPath = maxHealthPath
    end
    return self
end

function Visuals:SetMaxHealthPath(maxHealthPath)
    self.PlayerConfig.MaxHealthPath = maxHealthPath
    return self
end

function Visuals:SetToolPath(toolPath)
    self.PlayerConfig.ToolPath = toolPath
    return self
end
Visuals.SetWeaponPath = Visuals.SetToolPath

function Visuals:SetRootPath(rootPath)
    self.PlayerConfig.RootPath = rootPath
    return self
end

function Visuals:SetNamePath(namePath)
    self.PlayerConfig.NamePath = namePath
    return self
end

function Visuals:SetTeamPath(teamPath, localTeamPath)
    self.PlayerConfig.TeamPath = teamPath
    if localTeamPath ~= nil then
        self.PlayerConfig.LocalTeamPath = localTeamPath
    end
    return self
end

function Visuals:SetModelPath(modelPath)
    self.PlayerConfig.ModelPath = modelPath
    return self
end

function Visuals:RefreshPlayers()
    self:_bindPlayerSource()
    return self
end

function Visuals:_trackEntityInGroup(group, entry, overrides)
    if entry == nil or group.Entities[entry] then return group.Entities[entry] end
    if type(group.Config.Filter) == "function" then
        local ok, allow = pcall(group.Config.Filter, entry)
        if not ok or not allow then return nil end
    end

    local cfg = group.Config
    if type(overrides) == "table" then
        cfg = table.clone(group.Config)
        for k, v in pairs(overrides) do cfg[k] = v end
    end

    local kind = cfg.IsNPC and "NPC" or "Entity"
    local obj = VisualObject.new(entry, kind, cfg, group.Entities)
    group.Entities[entry] = obj

    if isInstance(entry) then
        table.insert(obj.connections, entry.AncestryChanged:Connect(function(_, parent)
            if parent == nil then
                obj:remove()
            end
        end))
    end

    for _, hook in ipairs(self._drawingAddedHooks) do
        pcall(hook, obj)
    end
    return obj
end

function Visuals:_bindEntityGroupSource(group)
    for _, c in ipairs(group.Connections) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(group.Connections)
    for _, obj in pairs(group.Entities) do
        obj:remove()
    end
    table.clear(group.Entities)

    local src = resolveContainerSource(group.Config.Source)
    if src == nil then return end

    if isInstance(src) then
        local existing = group.Config.Recursive and src:GetDescendants() or src:GetChildren()
        for _, child in ipairs(existing) do
            self:_trackEntityInGroup(group, child)
        end
        local addSig = group.Config.Recursive and src.DescendantAdded or src.ChildAdded
        local remSig = group.Config.Recursive and src.DescendantRemoving or src.ChildRemoved
        table.insert(group.Connections, addSig:Connect(function(child)
            self:_trackEntityInGroup(group, child)
        end))
        table.insert(group.Connections, remSig:Connect(function(child)
            local obj = group.Entities[child]
            if obj then obj:remove() end
        end))
    elseif type(src) == "function" or type(src) == "table" then
        self:_syncProviderEntities(group)
    end
end

function Visuals:_syncProviderEntities(group)
    local src = group.Config.Source
    local list
    if type(src) == "function" then
        local ok, res = pcall(src)
        if not ok or type(res) ~= "table" then return end
        list = res
    elseif type(src) == "table" then
        list = src
    else
        return
    end

    local seen = {}
    for _, entry in pairs(list) do
        if entry ~= nil then
            seen[entry] = true
            if not group.Entities[entry] then
                self:_trackEntityInGroup(group, entry)
            end
        end
    end
    for entry, obj in pairs(group.Entities) do
        if not seen[entry] then
            obj:remove()
        end
    end
end

function Visuals:AddEntityGroup(groupName, config)
    assert(type(groupName) == "string" and groupName ~= "", "AddEntityGroup requires a non-empty groupName")
    config = config or {}

    if self.EntityGroups[groupName] then
        self:RemoveEntityGroup(groupName)
    end

    local settings = makeSettings({
        Enabled = true,
        Box = true,
        Name = true,
        Distance = true,
        HealthBar = config.HealthPath ~= nil or config.GetHealth ~= nil or config.IsNPC == true,
        Tool = config.ToolPath ~= nil or config.WeaponPath ~= nil or config.GetTool ~= nil,
        Tracer = false,
        Chams = false,
        Color = config.Color or Color3.fromRGB(255, 200, 90),
    })
    if type(config.Settings) == "table" then
        for k, v in pairs(config.Settings) do
            settings[k] = v
        end
    end

    local group = {
        Name = groupName,
        Config = {
            Source = config.Source,
            Recursive = config.Recursive == true,
            Filter = config.Filter,
            DisplayName = config.DisplayName,
            Color = config.Color,
            IsNPC = config.IsNPC == true,
            ModelPath = config.ModelPath or config.GetModel,
            RootPath = config.RootPath or config.GetRoot,
            HealthPath = config.HealthPath or config.GetHealth,
            MaxHealthPath = config.MaxHealthPath or config.GetMaxHealth,
            ToolPath = config.ToolPath or config.WeaponPath or config.GetTool or config.GetWeapon,
            NamePath = config.NamePath or config.GetName,
            TeamPath = config.TeamPath or config.GetTeam,
        },
        Settings = settings,
        Entities = {},
        Connections = {},
    }

    function group:Add(instanceOrEntry, opts)
        return Visuals:_trackEntityInGroup(self, instanceOrEntry, opts)
    end
    function group:Remove(instanceOrEntry)
        local obj = self.Entities[instanceOrEntry]
        if obj then obj:remove() end
    end
    function group:SetSource(source, recursive)
        self.Config.Source = source
        if recursive ~= nil then self.Config.Recursive = recursive == true end
        Visuals:_bindEntityGroupSource(self)
        return self
    end
    function group:Refresh()
        Visuals:_bindEntityGroupSource(self)
        return self
    end
    function group:Destroy()
        Visuals:RemoveEntityGroup(self.Name)
    end

    self.EntityGroups[groupName] = group
    if group.Config.Source ~= nil then
        self:_bindEntityGroupSource(group)
    end
    return group
end

function Visuals:GetEntityGroup(groupName)
    return self.EntityGroups[groupName]
end

function Visuals:RemoveEntityGroup(groupName)
    local group = self.EntityGroups[groupName]
    if not group then return end
    for _, c in ipairs(group.Connections) do
        pcall(function() c:Disconnect() end)
    end
    for _, obj in pairs(group.Entities) do
        obj:remove()
    end
    self.EntityGroups[groupName] = nil
end

function Visuals:TrackEntity(instanceOrEntry, groupName, opts)
    groupName = groupName or "Default"
    local group = self.EntityGroups[groupName] or self:AddEntityGroup(groupName, opts)
    return group:Add(instanceOrEntry, opts)
end

function Visuals:UntrackEntity(instanceOrEntry, groupName)
    if groupName and self.EntityGroups[groupName] then
        self.EntityGroups[groupName]:Remove(instanceOrEntry)
        return
    end
    for _, group in pairs(self.EntityGroups) do
        group:Remove(instanceOrEntry)
    end
end

function Visuals:OnDrawingAdded(fn)
    assert(type(fn) == "function")
    table.insert(self._drawingAddedHooks, fn)
    return self
end

function Visuals:_step()
    if not self.Enabled then
        for _, obj in pairs(self.Players) do obj:hideDrawings() end
        for _, group in pairs(self.EntityGroups) do
            for _, obj in pairs(group.Entities) do obj:hideDrawings() end
        end
        return
    end

    local now = os.clock()
    local refreshRate = self.PlayerConfig.ProviderRefreshRate or 0.25
    if now - self._lastProviderScan >= refreshRate then
        self._lastProviderScan = now
        if type(self.PlayerConfig.Source) == "function" or type(self.PlayerConfig.Source) == "table" then
            self:_syncProviderPlayers()
        end
        for _, group in pairs(self.EntityGroups) do
            if type(group.Config.Source) == "function" or type(group.Config.Source) == "table" then
                self:_syncProviderEntities(group)
            end
        end
    end

    local localTeam = self.PlayerSettings.TeamCheck and self:_getLocalTeam() or nil
    for _, obj in pairs(self.Players) do
        obj:render(self.PlayerSettings, localTeam)
    end

    for _, group in pairs(self.EntityGroups) do
        local gSettings = group.Settings
        for _, obj in pairs(group.Entities) do
            obj:render(gSettings, localTeam)
        end
    end
end

function Visuals:Start()
    if self.Running then return self end
    self.Running = true

    if next(self._playerSourceConnections) == nil and next(self.Players) == nil then
        self:_bindPlayerSource()
    end

    table.insert(self._connections, Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        CurrentCamera = Workspace.CurrentCamera and cloneref(Workspace.CurrentCamera) or nil
    end))

    local stepEvent = RunService.PreRender or RunService.RenderStepped
    self._renderConn = stepEvent:Connect(function()
        self:_step()
    end)
    return self
end

function Visuals:Stop()
    if not self.Running then return self end
    self.Running = false
    if self._renderConn then
        self._renderConn:Disconnect()
        self._renderConn = nil
    end
    for _, obj in pairs(self.Players) do obj:hideDrawings() end
    for _, group in pairs(self.EntityGroups) do
        for _, obj in pairs(group.Entities) do obj:hideDrawings() end
    end
    return self
end

function Visuals:SetEnabled(enabled)
    self.Enabled = enabled == true
    if not self.Enabled then
        for _, obj in pairs(self.Players) do obj:hideDrawings() end
        for _, group in pairs(self.EntityGroups) do
            for _, obj in pairs(group.Entities) do obj:hideDrawings() end
        end
    end
    return self
end

function Visuals:Destroy()
    self:Stop()
    self:_clearPlayerSource()
    for name in pairs(self.EntityGroups) do
        self:RemoveEntityGroup(name)
    end
    for _, c in ipairs(self._connections) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(self._connections)
    for i = #DrawingPool, 1, -1 do
        local bundle = table.remove(DrawingPool, i)
        if bundle and bundle.all then
            for _, d in ipairs(bundle.all) do
                safeDestroyDrawing(d)
            end
        end
    end
end
Visuals.Unload = Visuals.Destroy

Visuals.playerESP = {
    playerCache = Visuals.Players,
    onDrawingAdded = function(fn) Visuals:OnDrawingAdded(fn) end,
    new = function(player, config)
        if config then
            local obj = VisualObject.new(player, "Player", config, Visuals.Players)
            Visuals.Players[player] = obj
            return obj
        end
        return Visuals:_trackPlayerEntry(player)
    end,
    remove = function(player)
        Visuals:_untrackPlayerEntry(player)
    end,
}

Visuals.entityESP = {
    entityCache = {},
    onDrawingAdded = function(fn) Visuals:OnDrawingAdded(fn) end,
    new = function(entity, settingName, name, colour)
        local group = Visuals.EntityGroups[settingName or "Entities"]
            or Visuals:AddEntityGroup(settingName or "Entities")
        local obj = group:Add(entity, { DisplayName = name, Color = colour })
        if obj then
            Visuals.entityESP.entityCache[entity] = obj
        end
        return obj
    end,
}

Visuals.npcESP = {
    npcCache = {},
    onDrawingAdded = function(fn) Visuals:OnDrawingAdded(fn) end,
    new = function(entity, settingName, name, colour)
        local group = Visuals.EntityGroups[settingName or "NPCs"]
            or Visuals:AddEntityGroup(settingName or "NPCs", { IsNPC = true })
        local obj = group:Add(entity, { DisplayName = name, Color = colour, IsNPC = true })
        if obj then
            Visuals.npcESP.npcCache[entity] = obj
        end
        return obj
    end,
}

return Visuals
