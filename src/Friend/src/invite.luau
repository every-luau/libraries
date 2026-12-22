--!strict

const HttpService = game:GetService("HttpService")
const RunService = game:GetService("RunService")
const SocialService = game:GetService("SocialService")

const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)

type Future<T...> = Future.Future<T...>
type Person = Person.Person

export type FriendInvite = {
	set_friend: (self: FriendInvite, friend: Person) -> FriendInvite,
	set_message: (self: FriendInvite, message: string) -> FriendInvite,
	set_data: (self: FriendInvite, data: any) -> FriendInvite,
	set_notification: (self: FriendInvite, asset_id: string) -> FriendInvite,
	set_preview: (self: FriendInvite, title: string, description: string?, image_id: number?) -> FriendInvite,
	set_expiration: (self: FriendInvite, seconds: number) -> FriendInvite,
	prompt: (self: FriendInvite, player: Player) -> Future<boolean>,
	share: (self: FriendInvite, player: Player) -> Future<string>,
}

type Self = {
	_friend: Person?,
	_message: string?,
	_data: string?,
	_notification: string?,
	_title: string?,
	_description: string?,
	_image: number?,
	_expiration: number?,
}

const MAX_DATA = 200

const FriendInvite = {}
FriendInvite.__index = FriendInvite

--[=[
	@class FriendInvite

	an invite to set up, from [Friend.invite], then to show to a player with
	[FriendInvite:prompt] or [FriendInvite:share]

	```lua
	Friend.invite()
		:set_message("play with your friends for a coin boost!")
		:set_data({ room = "castle" })
		:prompt(player)
	```
]=]

const function check_text(value: any, said: string)
	if type(value) ~= "string" or value == "" then
		error(`[Friend] {said} needs a text, got {if value == "" then "an empty one" else typeof(value)}`, 3)
	end
end

const function check_player(value: any, said: string)
	if typeof(value) ~= "Instance" or not (value :: any):IsA("Player") then
		error(`[Friend] {said} needs a Player, got {typeof(value)}`, 3)
	end
end

--[=[
	@within FriendInvite
	@method set_friend
	@param friend Person
	@return FriendInvite
	@error "set_friend needs a Player, a User or a UserId"

	invites this friend only, instead of letting the player pick
]=]
function FriendInvite.set_friend(self: Self, friend: Person): any
	Person.check(friend, "set_friend", 3)
	self._friend = friend

	return self
end

--[=[
	@within FriendInvite
	@method set_message
	@param message string
	@return FriendInvite
	@error "set_message needs a text"

	sets the text over the prompt, for the player who invites
]=]
function FriendInvite.set_message(self: Self, message: string): any
	check_text(message, "set_message")
	self._message = message

	return self
end

--[=[
	@within FriendInvite
	@method set_data
	@param data any -- what JSON can hold, up to 200 characters once written
	@return FriendInvite
	@error "set_data needs a value JSON can hold"
	@error "characters, Roblox takes 200 at most"

	sets what the friend joins with, read with [Friend.get_invite_data]: a
	room, a mode, a level. never a reward, since the friend could change it
]=]
function FriendInvite.set_data(self: Self, data: any): any
	const ok, encoded = pcall(HttpService.JSONEncode, HttpService, data)
	if not ok then
		error(`[Friend] set_data needs a value JSON can hold: {encoded}`, 2)
	elseif #encoded > MAX_DATA then
		error(`[Friend] set_data got {#encoded} characters, Roblox takes {MAX_DATA} at most`, 2)
	end

	self._data = encoded
	return self
end

--[=[
	@within FriendInvite
	@method set_notification
	@param asset_id string
	@return FriendInvite
	@error "set_notification needs a text"

	sets the notification the friend gets, the id of a Notification asset made
	in the Creator Hub. for [FriendInvite:prompt] only
]=]
function FriendInvite.set_notification(self: Self, asset_id: string): any
	check_text(asset_id, "set_notification")
	self._notification = asset_id

	return self
end

--[=[
	@within FriendInvite
	@method set_preview
	@param title string
	@param description string?
	@param image_id number?
	@return FriendInvite
	@error "set_preview needs a text"

	sets how a link looks where it is sent. for [FriendInvite:share] only
]=]
function FriendInvite.set_preview(self: Self, title: string, description: string?, image_id: number?): any
	check_text(title, "set_preview")

	self._title = title
	self._description = description
	self._image = image_id

	return self
end

--[=[
	@within FriendInvite
	@method set_expiration
	@param seconds number -- a day by default
	@return FriendInvite
	@error "set_expiration needs a number of seconds above 0"

	sets how long a link works. for [FriendInvite:share] only
]=]
function FriendInvite.set_expiration(self: Self, seconds: number): any
	if type(seconds) ~= "number" or not (seconds > 0) then
		error(`[Friend] set_expiration needs a number of seconds above 0, got {tostring(seconds)}`, 2)
	end

	self._expiration = seconds
	return self
end

--[=[
	@within FriendInvite
	@method prompt
	@param player Player
	@return Future<boolean>
	@yields
	@error "prompt needs a Player"

	opens the invite prompt of Roblox for `player`, and returns a `Future` that
	resolves with true once they close it, or with false when they cannot send
	invites, because of their age or their device. Roblox does not say who was
	invited: reward the player when the friend joins, with [Friend.joined]
]=]
function FriendInvite.prompt(self: Self, player: Player): Future<boolean>
	check_player(player, "prompt")

	return Future.new(function(pass: (boolean) -> (), fail: (any) -> ())
		const friend = self._friend
		const ok, allowed = pcall(function(): boolean
			if friend then
				return SocialService:CanSendGameInviteAsync(player, Person.for_engine(friend) :: any)
			end

			return SocialService:CanSendGameInviteAsync(player)
		end)

		if not ok then
			fail(`[Friend] could not check if {player.Name} can send invites: {allowed}`)
			return
		elseif not allowed or not player.Parent then
			pass(false)
			return
		end

		const options = Instance.new("ExperienceInviteOptions")

		if self._message then
			options.PromptMessage = self._message
		end

		if self._data then
			options.LaunchData = self._data
		end

		if self._notification then
			options.InviteMessageId = self._notification
		end

		if friend then
			options.InviteUser = Person.for_engine(friend) :: any
		end

		const thread = coroutine.running()
		local done = false
		const closed = SocialService.GameInvitePromptClosed:Connect(function(who: any)
			if who == player and not done then
				done = true
				task.spawn(thread)
			end
		end)

		const left = player.AncestryChanged:Connect(function()
			if not player.Parent and not done then
				done = true
				task.spawn(thread)
			end
		end)

		const shown, err = pcall(function()
			SocialService:PromptGameInvite(player, options)
		end)

		if shown and not done then
			coroutine.yield()
		end

		done = true
		closed:Disconnect()
		left:Disconnect()

		if shown then
			pass(true)
		else
			fail(`[Friend] could not show the invite prompt to {player.Name}: {err}`)
		end
	end) :: any
end

--[=[
	@within FriendInvite
	@method share
	@server
	@param player Player
	@return Future<string>
	@yields
	@error "share runs on the server only" -- called on a client
	@error "share needs a Player"

	makes a link to this experience and opens the share sheet of the device of
	`player`, or copies the link where there is none. the `Future` resolves
	with the name of the `Enum.PromptLinkSharingResult` Roblox gave
]=]
function FriendInvite.share(self: Self, player: Player): Future<string>
	if not RunService:IsServer() then
		error("[Friend] share runs on the server only", 2)
	end

	check_player(player, "share")

	return Future.new(function(pass: (string) -> (), fail: (any) -> ())
		const ok, result = pcall(function(): any
			return (SocialService :: any):PromptLinkSharingAsync(player, {
				LaunchData = self._data,
				ExpirationSeconds = self._expiration,
				PreviewTitle = self._title,
				PreviewDescription = self._description,
				PreviewAssetId = self._image,
			})
		end)

		if ok then
			pass(if typeof(result) == "EnumItem" then result.Name else tostring(result))
		else
			fail(`[Friend] could not share a link with {player.Name}: {result}`)
		end
	end) :: any
end

const function new(): FriendInvite
	return setmetatable({}, FriendInvite) :: any
end

const function data_of(player: Player): any
	const ok, data = pcall(function(): any
		return player:GetJoinData().LaunchData
	end)

	if not ok or type(data) ~= "string" or data == "" then
		return nil
	end

	const read, value = pcall(HttpService.JSONDecode, HttpService, data)
	return if read then value else nil
end

return table.freeze({
	new = new,
	data_of = data_of,
})
