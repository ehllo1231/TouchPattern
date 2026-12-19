extends SceneTree

const Store = preload("res://scripts/store/rinner_store.gd")
const Code = BillingClient.BillingResponseCode
const State = BillingClient.PurchaseState

# Drive the same signals and dictionaries as the Android plugin. All responses
# are deliberately supplied by the test, independently of the PC preview path.
class FakePlay extends BillingClient:
	var requests := 0
	var checkouts := 0
	var acknowledged := PackedStringArray()
	var launch_code := 0
	var last_option := ""

	func start_connection() -> void:
		connected.emit()

	func is_ready() -> bool:
		return true

	func query_product_details(ids: PackedStringArray, kind: ProductType) -> void:
		assert(ids == PackedStringArray(["rinner_full"]) and kind == ProductType.INAPP)

	func query_purchases(kind: ProductType, include_suspended_subs := false) -> void:
		assert(kind == ProductType.INAPP and not include_suspended_subs)
		requests += 1

	func purchase(id: String, option := "", offer := "", personalized := false) -> Dictionary:
		assert(id == "rinner_full" and not personalized and offer.is_empty())
		checkouts += 1
		last_option = option
		return {"response_code": launch_code}

	func acknowledge_purchase(token: String) -> void:
		acknowledged.append(token)

	func inventory(purchases: Array, show_price := true) -> void:
		var offers := [
			{"rental_details": {}, "formatted_price": "BAD"},
			{"offer_id": "coupon", "formatted_price": "BAD"},
			{"purchase_option_id": "unavailable", "formatted_price": null},
			{"purchase_option_id": "permanent", "offer_id": null, "rental_details": null, "formatted_price": "₩10,000"}
		]
		var details := [{"product_id": "rinner_full", "product_type": "inapp",
				"one_time_purchase_offer_details_list": offers}]
		query_product_details_response.emit({"response_code": 0, "product_details": details if show_price else []})
		query_purchases_response.emit({"response_code": 0, "purchases": purchases})


var checks := 0
var failures := 0


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var app: Control = load("res://scenes/app.tscn").instantiate()
	app.selection_path = ""
	root.add_child(app)
	var front := app.current_view as FrontMenu
	var free := 0
	var locked := -1
	for index in front.tracks.size():
		var song := front.tracks[index]
		var allowed: bool = song.title in Store.LITE.data
		if allowed:
			free += 1
		else:
			locked = index
		for chart in song.charts:
			check(front.store.can_play(chart.path) == allowed, chart.path)
		check(bool(front.dial._locked[index]) != allowed, "Lock and playback agree on " + song.title)
	check(free == 6 and Store.LITE.data.size() == 6, "Six unique free song folders must exist")
	check(locked >= 0 and not front.store.can_play("res://Songs/Future/new.json"), "New songs require full")
	front.show_library(false)
	front.dial.select_index(locked, false)
	var path: String = front.tracks[locked].charts[0].path
	app._play_song(path)
	check(app.current_view == front, "App checks access independently")
	front._play_track(locked)
	check(front.upgrade.visible and not front.store.full, "Selecting a locked song does not buy it")
	app._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not front.upgrade.visible and front.screen == "songs", "Back closes the sheet first")
	front._android_back_until = Time.get_ticks_msec() + 280
	app._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not front._switching, "A repeated Android Back during dismissal stays on song select")
	front._android_back_until = 0
	front._play_track(locked)
	front.store.refresh(true)
	check(not front.store.message.is_empty(), "Empty test restore gives feedback")
	front.upgrade.dismiss()
	front._play_track(locked)
	check(front.store.message.is_empty(), "Reopening clears old restore feedback")
	front.store.purchase()
	check(front.store.full and not front.dial._locked.has(1), "Test upgrade unlocks every chart")
	front.upgrade._tap = Vector2(270, 632)
	front.upgrade.dismiss(true)
	var point: Vector2 = front.dial.get_global_transform_with_canvas().affine_inverse() * Vector2(270, 632)
	for tap in 2:
		front.dial._begin_pointer(0, point)
		check(front.dial._repeat_return_press, "Guard every repeated tap during the return")
		front.dial._end_pointer(0, point, false)
	front.dial._begin_pointer(0, point + Vector2(0, 80))
	check(not front.dial._repeat_return_press, "A new target remains available")
	front.dial._end_pointer(0, point + Vector2(0, 80), true)
	app.free()

	var client := FakePlay.new()
	var store := Store.new()
	store.preview = false
	store.client = client
	root.add_child(store)
	check(not store.full and store.busy and client.requests == 1, "Cold start queries Play")
	client.inventory([], false)
	store.purchase()
	check(store.price.is_empty() and client.checkouts == 0, "No price means no purchase")
	store.refresh(true)
	client.inventory([])
	check(not store.full and not store.message.is_empty(), "Empty restore")
	check(store.price == "₩10,000", "Price is the actual, non-rental base offer")
	store.purchase()
	store.purchase()
	check(client.checkouts == 1 and client.last_option == "permanent", "Single launch with matching option")
	client.on_purchase_updated.emit({"response_code": Code.USER_CANCELED})
	check(not store.full and not store.busy, "Cancellation exits checkout")
	client.launch_code = Code.ITEM_ALREADY_OWNED
	store.purchase()
	check(store.busy and client.requests == 3, "Already owned rechecks inventory")
	var receipt := {"product_ids": PackedStringArray(["rinner_full"]), "package_name": "com.rinner.game",
			"purchase_state": State.PURCHASED, "purchase_token": "test", "is_acknowledged": false}
	var wrong := receipt.duplicate()
	wrong.product_ids = ["music_pack_001"]
	var wrong_app := receipt.duplicate()
	wrong_app.package_name = "com.other"
	var blank := receipt.duplicate()
	blank.purchase_token = ""
	var missing := receipt.duplicate()
	missing.purchase_token = null
	client.inventory([wrong, wrong_app, blank, missing])
	check(not store.full and client.acknowledged.is_empty(), "Mismatched and incomplete purchases are ignored")
	client.launch_code = Code.OK
	store.purchase()
	client.on_purchase_updated.emit({"response_code": Code.OK, "purchases": [receipt]})
	check(not store.full and store.busy, "A successful callback alone cannot grant access")
	var waiting := receipt.duplicate()
	waiting.purchase_state = State.PENDING
	client.inventory([waiting])
	store.purchase()
	check(store.pending and not store.full and client.acknowledged.is_empty() and client.checkouts == 3, "Pending blocks duplicate payment")
	store._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	client.inventory([receipt])
	check(store.full and not store.pending and client.acknowledged.size() == 1, "Resume grants and acknowledges")
	store.refresh()
	client.inventory([receipt])
	check(client.acknowledged.size() == 1, "Duplicate inventory does not send an in-flight acknowledgement twice")
	client.acknowledge_purchase_response.emit({"token": "test", "response_code": Code.NETWORK_ERROR})
	check(not store._retry.is_stopped(), "An acknowledgement error schedules a retry")
	store.refresh()
	client.inventory([receipt])
	check(client.acknowledged.size() == 2, "Unacknowledged purchase retries")
	client.acknowledge_purchase_response.emit({"token": "test", "response_code": Code.OK})
	store.refresh()
	client.query_purchases_response.emit({"response_code": Code.NETWORK_ERROR})
	check(store.full and not store.busy, "A transport failure cannot revoke access")
	client.inventory([])
	check(store.full and store.price.is_empty(), "Late replies after a failure do not change access or price")
	store.refresh()
	client.inventory([])
	check(not store.full and not store.can_play(path), "Refund / account change removes access")
	store.refresh(true)
	receipt.is_acknowledged = true
	client.inventory([receipt], false)
	check(store.full and store.can_play(path) and client.acknowledged.size() == 2, "Restore works without a current offer")
	store.free()
	print("RINNER store: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
