--!strict

const text = {}

function text.escape(value: string): string
	return (string.gsub(value, "[<>&\"\39]", {
		["<"] = "&lt;",
		[">"] = "&gt;",
		["&"] = "&amp;",
		["\""] = "&quot;",
		["\39"] = "&apos;",
	}))
end

function text.paint(value: string, color: Color3?): string
	if color == nil then
		return value
	end

	return `<font color="#{color:ToHex()}">{value}</font>`
end

function text.is_name(value: any, max: number): boolean
	return type(value) == "string" and #value > 0 and #value <= max and string.find(value, ",", 1, true) == nil
end

return text
