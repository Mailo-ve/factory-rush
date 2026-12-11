-- SignPlate.lua
-- Owns: the look of in-world display signs (dark plate, accent border,
--       scaled text) used by the Machine Museum and the Statue Hall
-- Exposes: plate, label, writeSign, writePlacard, and the shared colors
-- Display only. The halls' geometry comes from tools/generators; the
-- services that own each hall decide what the signs say.

local SignPlate = {}

SignPlate.FONT_TITLE  = Enum.Font.Oswald
SignPlate.FONT_BODY   = Enum.Font.GothamMedium
SignPlate.PLATE_COLOR = Color3.fromRGB(24, 24, 28)
SignPlate.TEXT_COLOR  = Color3.fromRGB(235, 228, 210)
SignPlate.SUB_COLOR   = Color3.fromRGB(170, 165, 150)

local GUI_NAME = "SignText"
local PIXELS_PER_STUD = 60

-- A TextLabel filling a horizontal band of the parent (y and height are scale 0-1)
function SignPlate.label(parent : Instance, name : string, text : string, font : Enum.Font,
    color : Color3, y : number, height : number, maxSize : number) : TextLabel
    local l = Instance.new("TextLabel")
    l.Name = name
    l.BackgroundTransparency = 1
    l.Position = UDim2.fromScale(0, y)
    l.Size = UDim2.fromScale(1, height)
    l.Font = font
    l.Text = text
    l.TextColor3 = color
    l.TextScaled = true
    l.TextWrapped = true
    l.Parent = parent
    -- TextScaled, but never larger than maxSize, so short lines don't balloon
    local cap = Instance.new("UITextSizeConstraint")
    cap.MaxTextSize = maxSize
    cap.Parent = l
    return l
end

-- A dark plate on the part's face, with an accent border. Replaces an older
-- plate on the same part, so services can rewrite signs safely.
-- LightInfluence 0 keeps it readable in the dusk fog (same as the lobby signs).
-- Face Back is the part's +Z side; the generators turn that side toward visitors.
function SignPlate.plate(part : BasePart, accent : Color3) : Frame
    local old = part:FindFirstChild(GUI_NAME)
    if old then old:Destroy() end

    local gui = Instance.new("SurfaceGui")
    gui.Name = GUI_NAME
    gui.Face = Enum.NormalId.Back
    gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    gui.PixelsPerStud = PIXELS_PER_STUD
    gui.LightInfluence = 0
    gui.Brightness = 1.3
    gui.Parent = part

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromScale(1, 1)
    frame.BackgroundColor3 = SignPlate.PLATE_COLOR
    frame.BorderSizePixel = 0
    frame.Parent = gui

    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Color = accent
    stroke.Thickness = 6
    stroke.Parent = frame

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft, pad.PaddingRight = UDim.new(0.05, 0), UDim.new(0.05, 0)
    pad.PaddingTop, pad.PaddingBottom = UDim.new(0.07, 0), UDim.new(0.07, 0)
    pad.Parent = frame
    return frame
end

-- t = { title, tag, body, footer, accent }
function SignPlate.writePlacard(part : BasePart, t)
    local f = SignPlate.plate(part, t.accent)
    SignPlate.label(f, "Title",  t.title,  SignPlate.FONT_TITLE, t.accent,             0.00, 0.26, 60)
    SignPlate.label(f, "Tag",    t.tag,    SignPlate.FONT_BODY,  SignPlate.SUB_COLOR,  0.27, 0.13, 22)
    SignPlate.label(f, "Body",   t.body,   SignPlate.FONT_BODY,  SignPlate.TEXT_COLOR, 0.43, 0.38, 26)
    SignPlate.label(f, "Footer", t.footer, SignPlate.FONT_BODY,  SignPlate.SUB_COLOR,  0.84, 0.16, 18)
end

function SignPlate.writeSign(part : BasePart, title : string, subtitle : string, accent : Color3)
    local f = SignPlate.plate(part, accent)
    SignPlate.label(f, "Title",    title,    SignPlate.FONT_TITLE, accent,              0.00, 0.62, 90)
    SignPlate.label(f, "Subtitle", subtitle, SignPlate.FONT_BODY,  SignPlate.SUB_COLOR, 0.66, 0.34, 30)
end

return SignPlate
