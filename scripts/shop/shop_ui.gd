class_name ShopUI
extends ModalUI
## Merchant overlay. Buy tab: every item with description, price, owned count, Buy 1 / Buy 5
## (disabled when unaffordable). Sell tab: owned items at Economy.SELL_RATE, Sell 1.

enum Tab { BUY, SELL }

var _tab: Tab = Tab.BUY
var _tokens_label: Label
var _status_label: Label
var _list: VBoxContainer
var _buy_tab: Button
var _sell_tab: Button


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.14, 0.09, 0.06, 0.98))
	center.add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	root.custom_minimum_size = Vector2(700.0, 0.0)
	panel.add_child(root)

	root.add_child(UIKit.make_label("THE MERCHANT", 30, UIKit.COLOR_GOLD, true))
	_tokens_label = UIKit.make_label("", 20, Color.WHITE, true)
	root.add_child(_tokens_label)

	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 10)
	root.add_child(tabs)
	_buy_tab = UIKit.make_button("Buy", Vector2(150.0, 40.0))
	_buy_tab.toggle_mode = true
	_buy_tab.pressed.connect(show_tab.bind(Tab.BUY))
	tabs.add_child(_buy_tab)
	_sell_tab = UIKit.make_button("Sell (%d%%)" % roundi(Economy.SELL_RATE * 100.0), Vector2(150.0, 40.0))
	_sell_tab.toggle_mode = true
	_sell_tab.pressed.connect(show_tab.bind(Tab.SELL))
	tabs.add_child(_sell_tab)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 380.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

	_status_label = UIKit.make_label("", 16, Color.WHITE, true)
	root.add_child(_status_label)
	var close_btn := UIKit.make_button("Close (Esc)", Vector2(160.0, 42.0))
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(close)
	root.add_child(close_btn)

	GameManager.tokens_changed.connect(func(_t: int) -> void: _refresh())
	GameManager.inventory_changed.connect(_refresh)


func _on_opened() -> void:
	_status_label.text = "Orbs for catching, potions for the road."
	show_tab(Tab.BUY)
	GameManager.emit_event(&"shop_opened")


func show_tab(tab: Tab) -> void:
	_tab = tab
	_refresh()


## Buys `count` of an item (also used by the tests). Returns false if unaffordable.
func buy(item_id: StringName, count: int) -> bool:
	var item := CreatureDB.get_item(item_id)
	if GameManager.buy_item(item_id, count):
		_status_label.text = "Bought %d %s for %d tokens." % [count, item.display_name, item.price * count]
		return true
	_status_label.text = "Not enough tokens for %d %s." % [count, item.display_name if item else "?"]
	return false


## Sells one owned item for half price. Returns false at 0 owned.
func sell(item_id: StringName) -> bool:
	var item := CreatureDB.get_item(item_id)
	if GameManager.sell_item(item_id):
		_status_label.text = "Sold 1 %s for %d tokens." % [item.display_name, Economy.sell_price(item)]
		return true
	_status_label.text = "You have none to sell."
	return false


func _refresh() -> void:
	if not is_inside_tree() or _list == null:
		return
	_tokens_label.text = "Tokens: %d" % GameManager.get_tokens()
	_buy_tab.button_pressed = _tab == Tab.BUY
	_sell_tab.button_pressed = _tab == Tab.SELL
	UIKit.clear_children(_list)
	var shown: int = 0
	for item: ItemData in CreatureDB.get_items():
		var owned: int = GameManager.get_item_count(item.id)
		if item.kind == ItemData.Kind.QUEST or (_tab == Tab.SELL and owned == 0):
			continue
		_list.add_child(_make_row(item, owned))
		shown += 1
	if shown == 0:
		_list.add_child(UIKit.make_label("Nothing to sell yet.", 16, Color(0.75, 0.75, 0.8), true))


func _make_row(item: ItemData, owned: int) -> Control:
	var row := HBoxContainer.new()
	row.name = String(item.id)
	row.add_theme_constant_override("separation", 10)
	var swatch := ColorRect.new()
	swatch.color = item.tier_color
	swatch.custom_minimum_size = Vector2(10.0, 44.0)
	row.add_child(swatch)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 0)
	text.add_child(UIKit.make_label("%s   (owned %d)" % [item.display_name, owned], 18, item.tier_color))
	var desc := UIKit.make_label(item.description, 13, Color(0.8, 0.8, 0.82))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(desc)
	row.add_child(text)
	if _tab == Tab.BUY:
		row.add_child(UIKit.make_label("%d" % item.price, 18, UIKit.COLOR_GOLD))
		for count: int in [1, 5]:
			var btn := UIKit.make_button("Buy %d" % count, Vector2(84.0, 40.0))
			btn.name = "Buy%d" % count
			btn.disabled = not GameManager.can_afford(item.price * count)
			btn.pressed.connect(buy.bind(item.id, count))
			row.add_child(btn)
	else:
		row.add_child(UIKit.make_label("+%d" % Economy.sell_price(item), 18, UIKit.COLOR_GOLD))
		var sell_btn := UIKit.make_button("Sell 1", Vector2(84.0, 40.0))
		sell_btn.name = "Sell1"
		sell_btn.disabled = owned <= 0
		sell_btn.pressed.connect(sell.bind(item.id))
		row.add_child(sell_btn)
	return row
