--!strict

const THICKNESS = 8
const LENGTH = 200
const HANDLE = 20

const TRACK_COLOR = Color3.fromRGB(60, 60, 66)
const FILL_COLOR = Color3.fromRGB(80, 160, 255)
const HANDLE_COLOR = Color3.fromRGB(255, 255, 255)

const plain = {}

const function frame(name: string, color: Color3): Frame
	const made = Instance.new("Frame")
	made.Name = name
	made.BackgroundColor3 = color
	made.BorderSizePixel = 0

	const corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = made

	return made
end

function plain.new(vertical: boolean): { track: GuiObject, fill: GuiObject, handle: GuiObject }
	const track = frame("Slider", TRACK_COLOR)
	track.Size = if vertical then UDim2.fromOffset(THICKNESS, LENGTH) else UDim2.fromOffset(LENGTH, THICKNESS)

	const fill = frame("Fill", FILL_COLOR)
	fill.Size = UDim2.fromScale(1, 1)

	if vertical then
		fill.AnchorPoint = Vector2.new(0, 1)
		fill.Position = UDim2.fromScale(0, 1)
	end

	fill.Parent = track

	const handle = frame("Handle", HANDLE_COLOR)
	handle.AnchorPoint = Vector2.new(0.5, 0.5)
	handle.Position = UDim2.fromScale(0.5, 0.5)
	handle.Size = UDim2.fromOffset(HANDLE, HANDLE)
	handle.ZIndex = 2
	handle.Parent = track

	return { track = track, fill = fill, handle = handle }
end

return plain
