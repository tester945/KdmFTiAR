--!optimize 2

if game.GameId == 10797063724 then

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
while not Players.LocalPlayer do task.wait(.1) end
local LocalPlayer = Players.LocalPlayer

if _G.KnifeHelperStop then _G.KnifeHelperStop() end
local runId = os.clock()
_G.KnifeHelperRunId = runId

local function Running()
    return _G.KnifeHelperRunId == runId
end

local selectRadius = 300
local aimTolerance = math.cos(math.rad(12))
local missingLimit = 3
local clickHold = .03

local bEnabled = false
local hitRange = 7.5
local aimRange = 8
local aimSpeed = .35
local clickInterval = .72
local hitDelay = .27
local velocityWindow = .15
local maxTrackedSpeed = 60
local predictionTime = .15
local bShowPrediction = true
local bShowSelf = true
local bHoldClick = false
local releaseDelay = .1
local bHolding = false
local holdWantedAt = 0
local pressedAt
local gravity = 196.2
local floors = {}
local knownVersions = {["version-dad5a61e875c45b3"] = true, ["version-52ce6b53b208434f"] = true}
local offsets = if knownVersions[tostring(getrbxversion())] then {Primitive = 376, Position = 212, Velocity = 224, JumpPower = 412} else nil
local maxAimShift = .5
local minAimDistance = 1.5
local verticalWeight = .5
local maxTurnSpeed = math.rad(600)

local target
local lastClick = 0
local candidate
local selecting = false
local roster = {}
local nextRoster = 0
local bodyParts = {"Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg"}
local selectStyle = {Color = Color3.fromRGB(255, 150, 30), Fill = .35, Outline = .95}
local targetStyle = {Color = Color3.fromRGB(70, 140, 255), Fill = .15, Outline = .5}
local predictionStyle = {Color = Color3.fromRGB(255, 255, 255), Fill = 0, Outline = .8}
local predictionHitStyle = {Color = Color3.fromRGB(90, 255, 120), Fill = 0, Outline = .8}
local selfStyle = {Color = Color3.fromRGB(255, 225, 70), Fill = 0, Outline = .8}
local maxHealth = 130
local outlineThickness = 1.5
local outlinePadding = 1.25
local mouseWasDown = false
local mouse = LocalPlayer:GetMouse()

local drawings = {}
local function NewDrawing(kind)
    local object = Drawing.new(kind)
    object.Visible = false
    drawings[#drawings + 1] = object
    return object
end

local label = NewDrawing("Text")
if Drawing.Fonts and Drawing.Fonts.SystemBold then label.Font = Drawing.Fonts.SystemBold end
label.Size = 22
label.Center = true
label.Outline = true
label.ZIndex = 10

local lines, triangles = {}, {}
for index = 1, 240 do
    local object = NewDrawing("Line")
    object.Thickness = outlineThickness
    lines[index] = {Object = object}
end
for index = 1, 72 do
    local object = NewDrawing("Triangle")
    object.Filled = true
    triangles[index] = {Object = object}
end

local renderConnection
_G.KnifeHelperStop = function()
    if not Running() then return end
    _G.KnifeHelperRunId = nil
    if pressedAt or bHolding then mouse1release() end
    if renderConnection then renderConnection:Disconnect() end
    for _, object in ipairs(drawings) do object:Remove() end
end

local function ReadModel(character)
    if not character or not character.Parent then return nil end
    local root = character:FindFirstChild("HumanoidRootPart")
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not root or not humanoid then return nil end
    return character, root, humanoid
end

local function ReadCharacter(player)
    return ReadModel(player.Character)
end

local function NewBody(character)
    local body = {Character = character, Parts = {}}
    for _, name in ipairs(bodyParts) do
        local part = character:FindFirstChild(name)
        local size = part and part.Size
        if size then table.insert(body.Parts, {Part = part, X = size.X / 2, Y = size.Y / 2, Z = size.Z / 2}) end
    end
    return body
end

local function ClearTarget()
    target = nil
end

local function RefreshRoster()
    roster = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player.Name ~= LocalPlayer.Name then
            local character, root, humanoid = ReadCharacter(player)
            if character and (humanoid.Health or 0) > 0 then
                table.insert(roster, {Player = player, Name = player.Name, Character = character, Root = root})
            end
        end
    end
    for _, child in ipairs(workspace:GetChildren()) do
        if child.Name == "Dummy" and child.ClassName == "Model" then
            local character, root, humanoid = ReadModel(child)
            if character and (humanoid.Health or 0) > 0 then
                table.insert(roster, {Name = "Dummy", Character = character, Root = root})
            end
        end
    end
end

local function UpdateCandidate(now)
    if now >= nextRoster then
        nextRoster = now + 1
        RefreshRoster()
    end
    local cursorX, cursorY = mouse.X, mouse.Y
    local best, bestDistance
    for _, entry in ipairs(roster) do
        local position = entry.Root.Position
        if position then
            local point, onScreen = WorldToScreen(position)
            if onScreen then
                local distance = math.sqrt((point.X - cursorX) ^ 2 + (point.Y - cursorY) ^ 2)
                if distance <= selectRadius and (not bestDistance or distance < bestDistance) then
                    best, bestDistance = entry, distance
                end
            end
        end
    end
    if best and not best.Body then best.Body = NewBody(best.Character) end
    candidate = best
end

local function FinishSelecting(now)
    local chosen = candidate
    candidate = nil
    nextRoster = 0
    if not chosen then
        ClearTarget()
        return
    end
    if target and target.Character == chosen.Character then
        ClearTarget()
        return
    end
    target = {Player = chosen.Player, Name = chosen.Name, Character = chosen.Character, Body = chosen.Body, SeenAt = now}
end

local ownHistory = {}
local own = {}

local function TrackVelocity(history, position, now)
    local newest = history[#history]
    if newest and now - newest.Time > .3 then table.clear(history) end
    table.insert(history, {Time = now, Position = position})
    while #history > 2 and now - history[2].Time >= velocityWindow do table.remove(history, 1) end
    local oldest = history[1]
    local elapsed = now - oldest.Time
    if elapsed < .05 then return Vector3.new(0, 0, 0) end
    local moved = position - oldest.Position
    local velocity = Vector3.new(moved.X / elapsed, 0, moved.Z / elapsed)
    if velocity.Magnitude > maxTrackedSpeed then return Vector3.new(0, 0, 0) end
    return velocity
end

local function PrimitiveAddress(root, position)
    if not offsets then return nil end
    local primitive = memory_read("uintptr_t", root.Address + offsets.Primitive)
    if primitive < 0x10000 then return nil end
    local x, z = memory_read("float", primitive + offsets.Position), memory_read("float", primitive + offsets.Position + 8)
    if not (math.abs(x - position.X) < 4 and math.abs(z - position.Z) < 4) then return nil end
    return primitive
end

local function AddFloor(height, now)
    for index = #floors, 1, -1 do
        local floor = floors[index]
        if math.abs(floor.Height - height) <= .4 then
            floor.SeenAt = now
            return
        end
        if now - floor.SeenAt > 30 then table.remove(floors, index) end
    end
    table.insert(floors, {Height = height, SeenAt = now})
end

local function UpdateVertical(vertical, height, speed, jumpPower, now)
    local elapsed = now - (vertical.At or now)
    if not vertical.Speed or elapsed > .3 then vertical.Still, vertical.Speed, elapsed = .03, nil, 0 end
    local lastSpeed = vertical.Speed or speed
    vertical.Still = if math.abs(speed) < 1.5 then vertical.Still + elapsed else 0
    vertical.At, vertical.Height, vertical.Speed = now, height, speed
    if vertical.Still >= .1 then AddFloor(height, now) end
    if speed < -3 then
        vertical.Stood = false
    elseif vertical.Still >= .05 then
        vertical.Stood = true
    end

    local floor
    for _, known in ipairs(floors) do
        if known.Height <= height + .75 and (not floor or known.Height > floor) then floor = known.Height end
    end
    vertical.Floor = floor
    vertical.Grounded = math.abs(speed) < 3 and vertical.Still >= .03
    vertical.Landing = speed < -3 and speed > lastSpeed + 1
    vertical.Launch = speed
    local above = if floor then math.max(height - floor, 0) else nil
    if above and above < 2.5 and speed >= lastSpeed and speed > (if vertical.Stood then 3 else 12) then
        vertical.Launch = math.max(speed, math.sqrt(math.max(jumpPower * jumpPower - 2 * gravity * above, 0)))
    end
end

local function VerticalShift(vertical, lead)
    if not vertical.Speed or vertical.Grounded then return 0 end
    local height, floor = vertical.Height, vertical.Floor
    if vertical.Landing then return if floor then floor - height else 0 end
    local predicted = height + vertical.Launch * lead - gravity / 2 * lead * lead
    return math.max(predicted, floor or height - 3) - height
end

local function TrackVertical(vertical, root, humanoid, position, now)
    local primitive = PrimitiveAddress(root, position)
    if not primitive then
        vertical.Speed = nil
        return
    end
    local jumpPower = memory_read("float", humanoid.Address + offsets.JumpPower)
    if not (jumpPower >= 20 and jumpPower <= 120) then jumpPower = 44 end
    UpdateVertical(vertical, position.Y, memory_read("float", primitive + offsets.Velocity + 4), jumpPower, now)
end

local function UpdateTarget(now)
    local character, root, humanoid = ReadModel(if target.Player then target.Player.Character else target.Character)
    if character and character ~= target.Character then
        ClearTarget()
        return nil
    end
    local position = root and root.Position
    local health = humanoid and humanoid.Health
    if not position or not health then
        target.Health = nil
        if now - target.SeenAt > missingLimit then ClearTarget() end
        return nil
    end
    target.SeenAt = now
    if health <= 0 then
        ClearTarget()
        return nil
    end
    target.Health = health
    return position, root, humanoid
end

local view = {}
local usedLines, usedTriangles = 0, 0

local function UpdateView()
    local camera = workspace.CurrentCamera
    local cframe = camera and camera.CFrame
    local viewport = camera and camera.ViewportSize
    if not cframe or not viewport then return false end
    view.Position, view.Look, view.Right, view.Up = cframe.Position, cframe.LookVector, cframe.RightVector, cframe.UpVector
    view.HalfWidth, view.HalfHeight = viewport.X / 2, viewport.Y / 2
    view.Focal = view.HalfHeight / math.tan(math.rad(camera.FieldOfView) / 2)
    return true
end

local function Project(position)
    local offset = position - view.Position
    local depth = offset:Dot(view.Look)
    if depth < .1 then return nil end
    local point, onScreen = WorldToScreen(position)
    if onScreen then return point.X, point.Y end
    local scale = view.Focal / depth
    return view.HalfWidth + offset:Dot(view.Right) * scale, view.HalfHeight - offset:Dot(view.Up) * scale
end

local function Show(entry, style, opacity)
    if entry.Color ~= style.Color then
        entry.Color = style.Color
        entry.Object.Color = style.Color
    end
    if entry.Opacity ~= opacity then
        entry.Opacity = opacity
        entry.Object.Transparency = opacity
    end
    if not entry.Visible then
        entry.Visible = true
        entry.Object.Visible = true
    end
end

local function DrawLine(x1, y1, x2, y2, style)
    usedLines = usedLines + 1
    local entry = lines[usedLines]
    if not entry then return end
    entry.Object.From = Vector2.new(x1, y1)
    entry.Object.To = Vector2.new(x2, y2)
    Show(entry, style, style.Outline)
end

local function DrawTriangle(a, b, c, style)
    usedTriangles = usedTriangles + 1
    local entry = triangles[usedTriangles]
    if not entry then return end
    entry.Object.PointA = Vector2.new(a.X, a.Y)
    entry.Object.PointB = Vector2.new(b.X, b.Y)
    entry.Object.PointC = Vector2.new(c.X, c.Y)
    Show(entry, style, style.Fill)
end

local function HideRest(pool, used)
    for index = used + 1, #pool do
        local entry = pool[index]
        if entry.Visible then
            entry.Visible = false
            entry.Object.Visible = false
        end
    end
end

local function Cross(o, a, b)
    return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
end

local function PartPolygon(info, offset)
    local cframe = info.Part.CFrame
    if not cframe then return nil end
    local center = cframe.Position
    if offset then center = center + offset end
    local right, up, look = cframe.RightVector * info.X, cframe.UpVector * info.Y, cframe.LookVector * info.Z
    local points = {}
    for x = -1, 1, 2 do
        for y = -1, 1, 2 do
            for z = -1, 1, 2 do
                local screenX, screenY = Project(center + right * x + up * y + look * z)
                if not screenX then return nil end
                points[#points + 1] = {X = screenX, Y = screenY}
            end
        end
    end
    table.sort(points, function(a, b) return a.X < b.X or (a.X == b.X and a.Y < b.Y) end)
    local hull = {}
    for index = 1, #points do
        while #hull >= 2 and Cross(hull[#hull - 1], hull[#hull], points[index]) <= 0 do table.remove(hull) end
        hull[#hull + 1] = points[index]
    end
    local lower = #hull + 1
    for index = #points - 1, 1, -1 do
        while #hull >= lower and Cross(hull[#hull - 1], hull[#hull], points[index]) <= 0 do table.remove(hull) end
        hull[#hull + 1] = points[index]
    end
    table.remove(hull)
    if #hull < 3 then return nil end
    local middleX, middleY = 0, 0
    for _, point in ipairs(hull) do middleX, middleY = middleX + point.X / #hull, middleY + point.Y / #hull end
    for _, point in ipairs(hull) do
        local x, y = point.X - middleX, point.Y - middleY
        local length = math.sqrt(x * x + y * y)
        if length > 0 then
            point.X, point.Y = point.X + x / length * outlinePadding, point.Y + y / length * outlinePadding
        end
    end
    return hull
end

local function InsideRange(a, b, polygon)
    local first, last = 0, 1
    for index = 1, #polygon do
        local from, to = polygon[index], polygon[index % #polygon + 1]
        local atStart, atEnd = Cross(from, to, a), Cross(from, to, b)
        if atStart < 0 and atEnd < 0 then return nil end
        if atStart < 0 then
            first = math.max(first, atStart / (atStart - atEnd))
        elseif atEnd < 0 then
            last = math.min(last, atStart / (atStart - atEnd))
        end
    end
    if last <= first then return nil end
    return first, last
end

local function DrawSegment(a, b, first, last, style)
    if last - first < .001 then return end
    local x, y = b.X - a.X, b.Y - a.Y
    DrawLine(a.X + x * first, a.Y + y * first, a.X + x * last, a.Y + y * last, style)
end

local function DrawBody(body, style, offset)
    local polygons = {}
    for _, info in ipairs(body.Parts) do
        local polygon = PartPolygon(info, offset)
        if polygon then polygons[#polygons + 1] = polygon end
    end
    for owner, polygon in ipairs(polygons) do
        if style.Fill > 0 then
            for index = 2, #polygon - 1 do DrawTriangle(polygon[1], polygon[index], polygon[index + 1], style) end
        end
        for index = 1, #polygon do
            local a, b = polygon[index], polygon[index % #polygon + 1]
            local covered = {}
            for other, otherPolygon in ipairs(polygons) do
                if other ~= owner then
                    local first, last = InsideRange(a, b, otherPolygon)
                    if first then covered[#covered + 1] = {First = first, Last = last} end
                end
            end
            table.sort(covered, function(left, right) return left.First < right.First end)
            local position = 0
            for _, range in ipairs(covered) do
                DrawSegment(a, b, position, range.First, style)
                position = math.max(position, range.Last)
            end
            DrawSegment(a, b, position, 1, style)
        end
    end
end

local labelHealth
local function DrawHealth(body, health)
    local head = body.Parts[1]
    local position = head and head.Part.Position
    local x, y
    if position then x, y = Project(position + Vector3.new(0, 1.6, 0)) end
    if not x then return false end
    local shown = math.ceil(health)
    if shown ~= labelHealth then
        labelHealth = shown
        label.Text = tostring(shown)
        label.Color = Color3.fromHSV(math.clamp(shown / maxHealth, 0, 1) / 3, 1, 1)
    end
    label.Position = Vector2.new(x, y)
    return true
end

local function Render()
    usedLines, usedTriangles = 0, 0
    local hovered, selected = candidate, target
    local bLabel = false
    if (hovered or selected) and UpdateView() then
        if hovered then DrawBody(hovered.Body, selectStyle) end
        if selected and selected.Health then
            if not hovered or hovered.Character ~= selected.Character then DrawBody(selected.Body, targetStyle) end
            if bShowPrediction and selected.Offset then
                DrawBody(selected.Body, if selected.InRange then predictionHitStyle else predictionStyle, selected.Offset)
            end
            bLabel = DrawHealth(selected.Body, selected.Health)
        end
    end
    if bShowSelf and selected and own.Body and own.Offset and view.Position then
        DrawBody(own.Body, selfStyle, own.Offset)
    end
    HideRest(lines, usedLines)
    HideRest(triangles, usedTriangles)
    if label.Visible ~= bLabel then label.Visible = bLabel end
end

local function WrapAngle(angle)
    return (angle + math.pi) % (math.pi * 2) - math.pi
end

local function WantedAngles(origin, position, shift)
    local gapX, gapZ = position.X - origin.X, position.Z - origin.Z
    local distance = math.sqrt(gapX * gapX + gapZ * gapZ)
    if distance < minAimDistance then return nil end
    local length = math.sqrt(shift.X * shift.X + shift.Z * shift.Z)
    local limit = distance * maxAimShift
    local scale = if length > limit then limit / length else 1
    gapX, gapZ = gapX + shift.X * scale, gapZ + shift.Z * scale
    return math.atan2(-gapX, -gapZ), math.atan2(position.Y - origin.Y, math.sqrt(gapX * gapX + gapZ * gapZ))
end

local lastAim = 0
local function AimAt(character, position, shift, now)
    local camera = workspace.CurrentCamera
    local cframe = camera and camera.CFrame
    if not cframe then return false end
    local head = character:FindFirstChild("Head")
    local headPosition = head and head.Position
    if not headPosition then return false end
    local look = cframe.LookVector
    local wantedYaw, wantedPitch = WantedAngles(headPosition, position, shift)
    if not wantedYaw then return true end
    local yaw = math.atan2(-look.X, -look.Z)
    local pitch = math.asin(math.clamp(look.Y, -1, 1))
    local yawError, pitchError = WrapAngle(wantedYaw - yaw), wantedPitch - pitch
    local elapsed = math.clamp(now - lastAim, 1 / 240, 1 / 20)
    lastAim = now
    local alpha = 1 - (1 - math.min(aimSpeed, 1)) ^ (elapsed * 60)
    if math.abs(yawError) > .002 or math.abs(pitchError) > .002 then
        local maxTurn = maxTurnSpeed * elapsed
        yaw, pitch = yaw + math.clamp(yawError * alpha, -maxTurn, maxTurn), math.clamp(pitch + pitchError * alpha, -1.4, 1.4)
        local flat = math.cos(pitch)
        camera.lookAt(cframe.Position, cframe.Position + Vector3.new(-math.sin(yaw) * flat, math.sin(pitch), -math.cos(yaw) * flat))
    end
    return math.cos(yawError) >= aimTolerance
end

local function Click(now)
    lastClick, pressedAt = now, now
    mouse1press()
end

local function UpdateHold(now)
    if bHolding and now - holdWantedAt > releaseDelay then
        bHolding = false
        mouse1release()
        mouseWasDown = true
    elseif not bHolding and not pressedAt and holdWantedAt == now then
        bHolding = true
        mouse1press()
    end
end

local uiSource = httpget("https://raw.githubusercontent.com/tester945/KdmFTiAR/refs/heads/main/UIlib.lua")
if uiSource ~= "" then loadstring(uiSource)() end
if not _G.MatchaUILib and isfile("MatchaUI.lua") then loadstring(readfile("MatchaUI.lua"))() end
local UILib = _G.MatchaUILib
if not UILib then
    print("[KnifeHelper] UI library failed to load")
    _G.KnifeHelperStop()
    return
end

local window = UILib.new({Title = "Andris", Subtitle = "Knife helper", Version = "1.0", Folder = "AndrisMatchaKnifeHelper", Footer = "Matcha"})
window.OnUnload = function()
    if Running() then _G.KnifeHelperStop() end
end

do
    local section = window:tab("Main"):section("Knife helper")
    section:toggle({Name = "Knife helper", Flag = "kh_enabled", Default = true, Callback = function(value)
        bEnabled = value == true
    end})
    section:keybind({Name = "Select 1v1 target (hold)", Flag = "kh_select", Default = 0x54})
    section:label({Label = function()
        return "Target: " .. (target and target.Name or "none")
    end})
    section:button({Name = "Clear target", Callback = function()
        ClearTarget()
    end})
    section:slider({Name = "Hit range (studs)", Flag = "kh_hit_range", Min = 3, Max = 12, Float = true, Step = .1, Format = "%.1f", Default = hitRange, Callback = function(value)
        hitRange = tonumber(value) or 7.5
    end})
    section:slider({Name = "Aim range (studs)", Flag = "kh_aim_range", Min = 3, Max = 40, Default = aimRange, Callback = function(value)
        aimRange = tonumber(value) or 8
    end})
    section:slider({Name = "Aim speed", Flag = "kh_aim_speed", Min = .05, Max = 1, Float = true, Step = .05, Format = "%.2f", Default = aimSpeed, Callback = function(value)
        aimSpeed = tonumber(value) or .35
    end})
    section:toggle({Name = "Hold left click (off = timed clicks)", Flag = "kh_hold_click", Default = true, Callback = function(value)
        bHoldClick = value == true
    end})
    local prediction = window.CurrentTab:section("Prediction")
    prediction:slider({Name = "Prediction (s)", Flag = "kh_prediction", Min = 0, Max = .6, Float = true, Step = .01, Format = "%.2f", Default = .15, Callback = function(value)
        predictionTime = tonumber(value) or .15
    end})
    prediction:toggle({Name = "Visualize player prediction", Flag = "kh_show_prediction", Default = true, Callback = function(value)
        bShowPrediction = value == true
    end})
    prediction:toggle({Name = "Visualize self prediction", Flag = "kh_show_self", Default = true, Callback = function(value)
        bShowSelf = value == true
    end})
end

window:start()

local function RangeDistance(gap)
    return Vector3.new(gap.X, gap.Y * verticalWeight, gap.Z).Magnitude
end

local function Step(now)
    if pressedAt and now - pressedAt >= clickHold then
        pressedAt = nil
        mouse1release()
        mouseWasDown = true
    end
    local selectDown = window:keyHeld("kh_select")
    if selectDown then
        selecting = true
        UpdateCandidate(now)
    elseif selecting then
        selecting = false
        FinishSelecting(now)
    end

    local mouseDown = ismouse1pressed()
    if mouseDown and not mouseWasDown and not pressedAt and not bHolding then lastClick = now end
    mouseWasDown = mouseDown

    if not target then return end
    local position, targetRoot, targetHumanoid = UpdateTarget(now)
    if not position then return end

    target.History, target.Vertical = target.History or {}, target.Vertical or {}
    TrackVertical(target.Vertical, targetRoot, targetHumanoid, position, now)
    local velocity = TrackVelocity(target.History, position, now)
    local character, root, humanoid = ReadCharacter(LocalPlayer)
    local ownPosition = root and root.Position
    if not ownPosition then
        target.Offset, target.InRange, own.Offset = nil, false, nil
        return
    end
    local ownVelocity = TrackVelocity(ownHistory, ownPosition, now)
    if own.Character ~= character then own.Character, own.Body, own.Vertical = character, NewBody(character), {} end
    TrackVertical(own.Vertical, root, humanoid, ownPosition, now)
    local sinceClick = now - lastClick
    local remaining = if not bHoldClick and sinceClick < hitDelay then 1 - sinceClick / hitDelay else 1
    local ping = math.clamp((GetPingValue() or 0) / 1000, 0, .4)
    local lead = predictionTime * remaining
    local playerShift = velocity * lead + Vector3.new(0, VerticalShift(target.Vertical, lead), 0)
    local selfShift = ownVelocity * lead + Vector3.new(0, VerticalShift(own.Vertical, lead), 0)
    target.Offset, own.Offset = playerShift, selfShift
    local serverShift = velocity * (lead + ping) + Vector3.new(0, VerticalShift(target.Vertical, lead + ping), 0)
    local ownGap = position - ownPosition - selfShift
    local distance = math.max(RangeDistance(ownGap + playerShift), RangeDistance(ownGap + serverShift))
    target.InRange = distance <= hitRange

    if selecting or not bEnabled or window.Visible or not isrbxactive() then return end
    if (humanoid.Health or 0) <= 0 or not character:FindFirstChild("HeldItem") then return end
    local current = RangeDistance(position - ownPosition)
    if math.min(current, distance) > math.max(aimRange, hitRange) then return end
    if not target.Torso then target.Torso = target.Character:FindFirstChild("Torso") end
    local torsoPosition = target.Torso and target.Torso.Position
    local bAimed = AimAt(character, torsoPosition or position, playerShift, now)
    if not bAimed or not target.InRange then return end
    if bHoldClick then
        holdWantedAt = now
    elseif not mouseDown and not pressedAt and not bHolding and sinceClick >= clickInterval then
        Click(now)
    end
end

renderConnection = RunService.RenderStepped:Connect(Render)

task.spawn(function()
    while Running() do
        local now = os.clock()
        Step(now)
        UpdateHold(now)
        task.wait(1 / 60)
    end
end)

print("[KnifeHelper] loaded")

else
    print("Not in the knife game")
end
