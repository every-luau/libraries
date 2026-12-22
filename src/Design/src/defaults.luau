--!strict

const DEFAULTS: { [string]: { [string]: any } } = {
	ScreenGui = { ResetOnSpawn = false, ZIndexBehavior = "Sibling" },
	BillboardGui = { ResetOnSpawn = false, ZIndexBehavior = "Sibling" },
	SurfaceGui = { ResetOnSpawn = false, ZIndexBehavior = "Sibling" },
	Frame = { BorderSizePixel = 0 },
	ScrollingFrame = { BorderSizePixel = 0, ScrollBarThickness = 6 },
	CanvasGroup = { BorderSizePixel = 0 },
	TextLabel = { BorderSizePixel = 0, BackgroundTransparency = 1 },
	TextButton = { BorderSizePixel = 0, AutoButtonColor = false },
	TextBox = { BorderSizePixel = 0, ClearTextOnFocus = false },
	ImageLabel = { BorderSizePixel = 0, BackgroundTransparency = 1 },
	ImageButton = { BorderSizePixel = 0, AutoButtonColor = false },
	ViewportFrame = { BorderSizePixel = 0 },
}

const current: { [string]: { [string]: any } } = {}
for class_name, props in DEFAULTS do
	current[class_name] = table.clone(props)
end

const function resolve(name: string, value: any): any
	if name == "ZIndexBehavior" and type(value) == "string" then
		return (Enum.ZIndexBehavior :: any)[value]
	end

	return value
end

const function apply(instance: Instance, class_name: string)
	const props = current[class_name]
	if not props then
		return
	end

	const target = instance :: any
	for name, value in props do
		target[name] = resolve(name, value)
	end
end

const function set(class_name: string, props: { [string]: any }?)
	if type(class_name) ~= "string" then
		error(`[Design] Design.set_defaults needs a class name, got {typeof(class_name)}`, 0)
	elseif props ~= nil and type(props) ~= "table" then
		error(`[Design] Design.set_defaults needs a table of properties or nil, got {typeof(props)}`, 0)
	end

	current[class_name] = if props then table.clone(props) else nil
end

const function get(class_name: string): { [string]: any }?
	const props = current[class_name]
	return if props then table.clone(props) else nil
end

return table.freeze({
	apply = apply,
	set = set,
	get = get,
})
