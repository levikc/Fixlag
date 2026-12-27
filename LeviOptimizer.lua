--[[
    LEVI OPTIMIZER - Blox Fruits (chỉ thay đổi hình ảnh trên máy bạn)

    * Không Destroy thứ gì, chỉ ẩn/tắt, nên khôi phục được.
    * Chỉ sửa part nằm trong workspace.Map.
    * Giữ nguyên Temple of Time, Trial V4, Mirage, NPC, hoa (V2), bụi berry.
    * Không đụng Sky (cần nhìn trăng tròn để làm V4).
    * Không có vòng lặp nền: chỉ xử lý khi có vật thể mới.

    Khôi phục:  getgenv().LeviOptimizer.Restore()
]]

local CONFIG = {
    HideTrees = true, -- ẩn cây, bụi, lá
    FlatMap   = true, -- tắt bóng, vật liệu, decal, sóng nước
    NoEffects = true, -- tắt particle, trail, khói, lửa, đèn
    BudgetMs  = 3,    -- thời gian xử lý tối đa mỗi khung hình
}

local env = (getgenv and getgenv()) or _G
if env.LeviOptimizer then
    env.LeviOptimizer.Check() -- đã chạy rồi: chỉ kiểm tra lại
    return
end

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")

-- Trong Map, tên chứa một trong các từ này thì giữ nguyên
local KEEP = {
    "temple", "trial", "race", "ancient", "gear", "mirage", "mystic",
    "greattree", "npc", "quest", "chest", "berry", "fruit", "flower",
}
-- Chỉ ẩn khi tên đúng bằng (sau khi bỏ số, dấu cách, ký hiệu)
local TREES = {
    tree = true, trees = true, palmtree = true, palmtrees = true,
    pinetree = true, bush = true, bushes = true, shrub = true,
    leaf = true, leaves = true, foliage = true,
}
local EFFECTS = {
    ParticleEmitter = true, Trail = true, Beam = true, Smoke = true,
    Fire = true, Sparkles = true, Explosion = true,
    PointLight = true, SpotLight = true, SurfaceLight = true,
}
local POST = {
    BloomEffect = true, BlurEffect = true, SunRaysEffect = true,
    ColorCorrectionEffect = true, DepthOfFieldEffect = true,
}
local TEMPLE_POS = Vector3.new(28286, 14895, 103) -- vùng an toàn
local TEMPLE_RADIUS = 3000
local BIG_PART = 150 -- part lớn hơn mức này (vd Đại Thụ) không bị ẩn

local active, connections = true, {}
local queue, head, busy = {}, 1, false
local zones = setmetatable({}, { __mode = "k" })

-- Đổi thuộc tính, lưu giá trị gốc vào Attribute để khôi phục
local function set(obj, prop, value)
    local old = obj[prop]
    if old == value then return end
    local key = "Levi_" .. prop
    if obj:GetAttribute(key) == nil then
        obj:SetAttribute(key, typeof(old) == "EnumItem" and old.Name or old)
    end
    obj[prop] = value
end

local function undo(obj)
    for key, value in pairs(obj:GetAttributes()) do
        local prop = string.match(key, "^Levi_(.+)$")
        if prop then
            if prop == "Material" then value = Enum.Material[value] end
            pcall(function() obj[prop] = value end)
            obj:SetAttribute(key, nil)
        end
    end
end

local function norm(name)
    return (string.gsub(string.lower(name), "[%s%d%p]", ""))
end

local function isKeep(obj, name)
    for _, word in ipairs(KEEP) do
        if string.find(name, word, 1, true) then return true end
    end
    if CollectionService:HasTag(obj, "BerryBush") then return true end
    return obj:IsA("Model") and obj:FindFirstChildOfClass("Humanoid") ~= nil
end

-- "out" = ngoài Map, "map", "tree", "keep" (không đụng tới)
local function zoneOf(obj)
    if obj == nil or obj == workspace or obj == game then return "out" end
    local zone = zones[obj]
    if zone then return zone end
    if obj.Name == "Map" and obj.Parent == workspace then
        zone = "map"
    else
        zone = zoneOf(obj.Parent)
        if zone == "map" or zone == "tree" then
            local name = norm(obj.Name)
            if isKeep(obj, name) then
                zone = "keep"
            elseif TREES[name] then
                zone = "tree"
            end
        end
    end
    zones[obj] = zone
    return zone
end

local function process(obj)
    local class = obj.ClassName
    if POST[class] then
        set(obj, "Enabled", false)
        return
    end

    local zone = zoneOf(obj)
    if zone == "keep" then return end

    if EFFECTS[class] then
        if not CONFIG.NoEffects then return end
        if class == "Explosion" then
            set(obj, "Visible", false)
        else
            set(obj, "Enabled", false)
            if class == "ParticleEmitter" then
                set(obj, "Lifetime", NumberRange.new(0)) -- chặn cả :Emit()
            end
        end
    elseif zone == "out" then
        return -- nhân vật, skill, item ngoài Map: không sửa part
    elseif obj:IsA("Decal") then
        if CONFIG.FlatMap then set(obj, "Transparency", 1) end
    elseif (obj.Position - TEMPLE_POS).Magnitude > TEMPLE_RADIUS then
        if CONFIG.HideTrees and zone == "tree" and obj.Size.Magnitude < BIG_PART then
            set(obj, "Transparency", 1) -- giữ va chạm để không rơi xuyên map
        end
        if CONFIG.FlatMap then
            set(obj, "CastShadow", false)
            set(obj, "Reflectance", 0)
            set(obj, "Material", Enum.Material.SmoothPlastic)
        end
    end
end

-- Hàng đợi: chia việc theo khung hình, hết việc thì dừng hẳn
local function work()
    while active and head <= #queue do
        local start = os.clock()
        while head <= #queue and os.clock() - start < CONFIG.BudgetMs / 1000 do
            pcall(process, queue[head])
            queue[head] = false
            head = head + 1
        end
        task.wait()
    end
    table.clear(queue)
    head, busy = 1, false
end

local function push(obj)
    table.insert(queue, obj)
    if not busy then
        busy = true
        task.defer(work)
    end
end

local function onAdded(obj)
    if EFFECTS[obj.ClassName] or POST[obj.ClassName] then
        pcall(process, obj) -- hiệu ứng: tắt ngay
    elseif obj:IsA("BasePart") or obj:IsA("Decal") then
        push(obj)           -- part: xử lý dần, tránh đứng hình
    end
end

local function check()
    if CONFIG.FlatMap then
        set(Lighting, "GlobalShadows", false)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            set(terrain, "WaterWaveSize", 0)
            set(terrain, "WaterWaveSpeed", 0)
            set(terrain, "WaterReflectance", 0)
        end
    end
    for _, obj in ipairs(Lighting:GetDescendants()) do
        if POST[obj.ClassName] then set(obj, "Enabled", false) end
    end
    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
    end)
end

local oldQuality
pcall(function() oldQuality = settings().Rendering.QualityLevel end)

local function restore()
    active = false
    for _, c in ipairs(connections) do c:Disconnect() end
    local count = 0
    for _, root in ipairs({ workspace, Lighting, ReplicatedStorage }) do
        undo(root)
        for _, obj in ipairs(root:GetDescendants()) do
            undo(obj)
            count = count + 1
            if count % 3000 == 0 then task.wait() end
        end
    end
    pcall(function() settings().Rendering.QualityLevel = oldQuality end)
    env.LeviOptimizer = nil
end

env.LeviOptimizer = { Check = check, Restore = restore }

local function connect(signal, fn)
    table.insert(connections, signal:Connect(fn))
end

connect(workspace.DescendantAdded, onAdded)
connect(Lighting.DescendantAdded, onAdded)
connect(Lighting:GetPropertyChangedSignal("GlobalShadows"), function()
    if CONFIG.FlatMap and Lighting.GlobalShadows then
        Lighting.GlobalShadows = false
    end
end)
connect(UserInputService.WindowFocused, check) -- quay lại app: kiểm tra lại

check()
for _, obj in ipairs(workspace:GetDescendants()) do
    if EFFECTS[obj.ClassName] or POST[obj.ClassName]
        or obj:IsA("BasePart") or obj:IsA("Decal") then
        push(obj)
    end
end

pcall(function()
    game:GetService("StarterGui"):SetCore("SendNotification", {
        Title = "LEVI OPTIMIZER", Text = "Đã bật fix lag", Duration = 3,
    })
end)
