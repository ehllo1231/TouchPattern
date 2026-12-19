extends Node
## One owner for the lifetime of the app, including while the player replaces the menu.
signal changed

const LITE = preload("res://assets/charts/lite_songs.json")
const PRODUCT := "rinner_full"
const PACKAGE := "com.rinner.game"
const Code = BillingClient.BillingResponseCode
const INAPP := BillingClient.ProductType.INAPP

var preview := OS.is_debug_build() and not OS.has_feature("play_store") and (
		OS.has_feature("editor") or OS.has_feature("billing_preview"))
var full := false
var pending := false
var price := ""
var message := ""
var busy := false
var client: BillingClient
var _option := ""
var _querying := false
var _loading_price := false
var _buying := false
var _restoring := false
var _query_again := false
var _acknowledging := ""
var _timeout := Timer.new()
var _retry := Timer.new()


func can_play(path: String) -> bool:
	return full or path.get_base_dir().get_file() in LITE.data


func clear_feedback() -> void:
	if not busy and not pending and not price.is_empty():
		message = ""


func _ready() -> void:
	for timer in [_timeout, _retry]:
		timer.one_shot = true
		add_child(timer)
	_timeout.timeout.connect(_failed)
	_retry.timeout.connect(refresh)
	if preview:
		price = "₩1,000"
		return
	if not client:
		if not Engine.has_singleton("GodotGooglePlayBilling"):
			_failed()
			return
		client = BillingClient.new()
	add_child(client)
	client.connected.connect(_query)
	client.disconnected.connect(_failed)
	client.connect_error.connect(_failed.unbind(2))
	client.query_product_details_response.connect(_products)
	client.query_purchases_response.connect(_purchases)
	client.on_purchase_updated.connect(_updated)
	client.acknowledge_purchase_response.connect(_acknowledged)
	refresh()


func _exit_tree() -> void:
	if client:
		client.end_connection()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready():
		refresh()


func refresh(restore := false) -> void:
	if preview:
		if restore:
			message = "테스트 구매 내역이 없어요." if not full else ""
			changed.emit()
		return
	if not client:
		_failed()
		return
	if _querying or _loading_price:
		_query_again = true
		return
	_restoring = restore
	_retry.stop()
	_wait("구매 내역을 확인하고 있어요.")
	if client.is_ready():
		_query()
	elif client.get_connection_state() != BillingClient.ConnectionState.CONNECTING:
		client.start_connection()


func _query() -> void:
	_querying = true
	_loading_price = true
	client.query_purchases(INAPP)
	client.query_product_details([PRODUCT], INAPP)


func _products(result: Dictionary) -> void:
	if not _loading_price:
		return
	_loading_price = false
	price = ""
	if result.get("response_code") == Code.OK:
		for item: Dictionary in result.get("product_details", []):
			if item.get("product_id") != PRODUCT or item.get("product_type") != "inapp":
				continue
			var offers = item.get("one_time_purchase_offer_details_list")
			if not offers is Array:
				continue
			# Offer the permanent base purchase only. Never show a rental or a different offer's price.
			for offer: Dictionary in offers:
				# The native plugin includes rental_details = null on permanent offers.
				if offer.get("rental_details") != null or offer.get("offer_id"):
					continue
				if not offer.get("formatted_price") is String or offer.formatted_price.is_empty():
					continue
				_option = str(offer.purchase_option_id) if offer.get("purchase_option_id") else ""
				price = offer.formatted_price
				break
	_finish_query()


func purchase() -> void:
	if busy or full or pending or price.is_empty():
		return
	if preview:
		full = true
		message = ""
		changed.emit()
		return
	if not client or not client.is_ready():
		refresh()
		return
	_buying = true
	_wait("Google Play 결제를 기다리고 있어요.", 120.0)
	var result := client.purchase(PRODUCT, _option)
	if result.get("response_code") != Code.OK:
		_updated(result)


func _updated(result: Dictionary) -> void:
	_buying = false
	match result.get("response_code"):
		Code.OK, Code.ITEM_ALREADY_OWNED:
			# A checkout callback is not an inventory. Ask Play for current ownership,
			# including after a delayed payment or an already-owned response.
			refresh()
		Code.USER_CANCELED:
			_settle("구매를 취소했어요.")
		_:
			_failed()


func _purchases(result: Dictionary) -> void:
	if not _querying:
		return
	_querying = false
	# Only a successful, complete inventory may revoke a previously confirmed right.
	if result.get("response_code") != Code.OK or not result.get("purchases") is Array:
		_failed()
		return
	var owned := false
	var waiting := false
	var acknowledge := ""
	for receipt: Dictionary in result.purchases:
		if receipt.get("package_name") != PACKAGE or PRODUCT not in receipt.get("product_ids", []):
			continue
		if not receipt.get("purchase_token") is String:
			continue
		var token: String = receipt.purchase_token
		if token.is_empty() or receipt.get("is_suspended", false):
			continue
		match receipt.get("purchase_state"):
			BillingClient.PurchaseState.PENDING:
				waiting = true
			BillingClient.PurchaseState.PURCHASED:
				owned = true
				if not receipt.get("is_acknowledged", false):
					acknowledge = token
	full = owned
	pending = waiting and not owned
	if full or pending:
		_buying = false
	if not acknowledge.is_empty() and _acknowledging != acknowledge:
		_acknowledging = acknowledge
		client.acknowledge_purchase(acknowledge)
	_finish_query()


func _acknowledged(result: Dictionary) -> void:
	if _acknowledging.is_empty() or result.get("token") != _acknowledging:
		return
	_acknowledging = ""
	if result.get("response_code") != Code.OK:
		_retry.start(10.0)


func _finish_query() -> void:
	if _querying or _loading_price:
		return
	if _query_again:
		_query_again = false
		refresh(_restoring)
		return
	if _buying:
		_wait("Google Play 결제를 기다리고 있어요.", 120.0)
	elif full:
		_settle("")
	elif pending:
		_settle("결제 대기 중이에요. 승인 후 자동으로 열려요.")
	elif price.is_empty():
		_settle("상품을 불러오지 못했어요. 다시 시도해 주세요.")
	elif _restoring:
		_settle("이 계정에 복원할 구매 내역이 없어요.")
	else:
		_settle("")


func _wait(text: String, seconds := 15.0) -> void:
	busy = true
	message = text
	_timeout.start(seconds)
	changed.emit()


func _failed() -> void:
	_buying = false
	_querying = false
	_loading_price = false
	_query_again = false
	_acknowledging = ""
	price = ""
	_settle("Google Play에 연결할 수 없어요.")
	if client:
		_retry.start(30.0)


func _settle(text: String) -> void:
	_timeout.stop()
	busy = false
	_restoring = false
	message = text
	changed.emit()
