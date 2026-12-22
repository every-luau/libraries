const Observable = require(script.Parent.Parent.Observable)

return function<T>(list: () -> { T }, added: RBXScriptSignal, removed: RBXScriptSignal): Observable.Observable<T>
	return Observable.new(function(emit: (T, boolean) -> (), void: Observable.Void)
		void:add(added:Connect(function(item: T)
			emit(item, true)
		end))

		void:add(removed:Connect(function(item: T)
			emit(item, false)
		end))

		for _, item in list() do
			emit(item, true)
		end
	end)
end
