## 卡牌系统：管理抽牌堆、手牌、消耗堆三个区域，以及卡牌的抽取、打出、消耗等操作。
## 无弃牌堆模型：打出的牌直接回抽牌堆底部，不经过弃牌堆。
## Godot 特色：
## - Array 的 .shuffle() 是内置洗牌方法
## - .pop_front() / .pop_back() / .push_front() 操作数组头尾（类似 Python 的 deque）
## - .pick_random() 随机选取一个元素
class_name CardSystem

## 时点总线（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用）
## 牌堆时点（draw/shuffle/discard/recycle）拿不到 battle_controller 的 hook_chain，所以直接发总线
const TimingBusScript := preload("res://scripts/effects/timing_bus.gd")

## 手牌上限（默认 10，可被卡牌效果/被动修改）
var max_hand_size: int = 10


var draw_pile: Array = []     ## 抽牌堆（牌库）
var hand: Array = []          ## 手牌（当前可用的卡牌）
var _in_play: Dictionary = {} ## 已离手，等待撤销或回收的实例；槽号、目标由战斗规划持有
var discard_pile: Array = []  ## 弃牌堆（使用后进入此处）
var exhaust_pile: Array = []  ## 消耗堆（本场战斗不再使用）

## 卡牌相关信号
## [未连接] 抽到卡牌通知。若已连接接收方，请删除此标记注释。
signal card_drawn(card: CardData)                               ## 抽到卡牌
signal card_played(card: CardData, target)                      ## 卡牌被打出
## [未连接] 卡牌弃置通知。若已连接接收方，请删除此标记注释。
signal card_discarded(card: CardData)                           ## 卡牌被弃置
## [未连接] 卡牌消耗通知。若已连接接收方，请删除此标记注释。
signal card_exhausted(card: CardData)                           ## 卡牌被消耗
signal hand_changed(hand_array: Array)                          ## 手牌发生变化
signal deck_count_changed(draw_count: int, discard_count: int)  ## 抽牌堆/弃牌堆数量变化
## [未连接] 卡牌加入手牌通知。若已连接接收方，请删除此标记注释。
signal card_added_to_hand(card: CardData)                       ## 卡牌被加入手牌（不经过抽牌流程）
signal deck_exhausted()                                         ## 牌库已空

func _init():
	pass

## 用初始牌组初始化所有牌堆，并将抽牌堆洗牌
func initialize_deck(deck: Array) -> void:
	draw_pile.clear()
	hand.clear()
	_in_play.clear()
	discard_pile.clear()
	exhaust_pile.clear()
	
	# 深拷贝卡牌到抽牌堆，避免外部修改影响内部数据
	for card in deck:
		draw_pile.append(card.duplicate())
	
	shuffle_draw_pile()
	_emit_deck_count()

## 洗牌（随机打乱抽牌堆顺序）
## 用 BattleRules.rng 手写 Fisher-Yates：RandomNumberGenerator 没有 shuffle()，
## 且必须走玩法随机流（全局 RNG 被表现层逐帧占用，无法固定 seed 复现）。
func shuffle_draw_pile() -> void:
	# 时点 shuffle.pre：洗牌之前（§6.1 牌堆时点；main 留空，见 §6.5）
	TimingBusScript.emit(HookRegistry.TIMING_SHUFFLE_PRE, {"pile_size": draw_pile.size()})
	for i in range(draw_pile.size() - 1, 0, -1):
		var j: int = BattleRules.rng.randi_range(0, i)
		var tmp = draw_pile[i]
		draw_pile[i] = draw_pile[j]
		draw_pile[j] = tmp
	# 时点 shuffle.post：洗牌之后
	TimingBusScript.emit(HookRegistry.TIMING_SHUFFLE_POST, {"pile_size": draw_pile.size()})

## 从抽牌堆抽取指定数量的卡牌到手牌
func draw_cards(count: int) -> Array:
	var drawn_cards: Array = []
	# 时点 draw.pre：开始抽之前（§6.1 牌堆时点）
	TimingBusScript.emit(HookRegistry.TIMING_DRAW_PRE, {"count": count, "hand_size": hand.size()})

	for i in count:
		if draw_pile.is_empty():
			deck_exhausted.emit()
			break
		
		var card = draw_pile.pop_front()
		hand.append(card)
		drawn_cards.append(card)
		card_drawn.emit(card)
	
	if drawn_cards.size() > 0:
		hand_changed.emit(hand)
		_emit_deck_count()
	# 时点 draw.post：抽完之后（含"想抽 N 张只抽到 M 张"的情况）
	TimingBusScript.emit(HookRegistry.TIMING_DRAW_POST, {
		"count": drawn_cards.size(), "requested": count, "hand_size": hand.size()})
	
	return drawn_cards

func is_in_play(card: CardData) -> bool:
	return _in_play.has(card)

func can_take_for_play(card: CardData) -> bool:
	return card != null and hand.has(card) and not is_in_play(card)

## 装槽与即时打出都先离手，不能被手牌效果选中或被自己的检索抽到。
func take_for_play(card: CardData) -> bool:
	if not _take_hand_card(card):
		return false
	hand_changed.emit(hand)
	return true

func _take_hand_card(card: CardData) -> bool:
	if not can_take_for_play(card):
		return false
	hand.erase(card)
	_in_play[card] = true
	return true

## 撤销不是一次抽牌、生成或打出。
func return_to_hand(card: CardData) -> bool:
	if not _in_play.erase(card):
		return false
	hand.append(card)
	hand_changed.emit(hand)
	return true

## 敌人意图在手牌中保留到结算，回收后再通知手牌变化。
func play_card(card: CardData, target = null) -> bool:
	if not _take_hand_card(card):
		return false
	recycle_played_card(card, target)
	hand_changed.emit(hand)
	return true

func recycle_played_card(card: CardData, target = null) -> void:
	# 广播前消费凭据，回调重入也不能把同一张牌回收两次。
	if not _in_play.erase(card):
		push_error("CardSystem: 不能回收未离手或已回收的卡牌")
		return
	# 时点 recycle.pre：打出的牌回牌堆之前（§6.1 牌堆时点；main 留空）
	TimingBusScript.emit(HookRegistry.TIMING_RECYCLE_PRE, {"card": card, "target": target})
	if card.has_tag("Exhaust"):
		exhaust_pile.append(card)
		card_exhausted.emit(card)
	else:
		draw_pile.append(card)
	card_played.emit(card, target)
	_emit_deck_count()
	# 时点 recycle.post：回收之后
	TimingBusScript.emit(HookRegistry.TIMING_RECYCLE_POST, {"card": card, "target": target})


## 直接将一张卡牌加入手牌（不从抽牌堆抽取，是卡牌效果产生的）
func add_to_hand(card: CardData) -> void:
	if card == null or hand.has(card) or is_in_play(card) or draw_pile.has(card) or exhaust_pile.has(card):
		push_error("CardSystem: 加入手牌需要新的卡牌实例")
		return
	hand.append(card)
	card_added_to_hand.emit(card)
	card_drawn.emit(card)
	hand_changed.emit(hand)


## 将手牌中的一张牌移回抽牌堆（用于"回到牌库"类效果）
func move_hand_to_draw_pile(card: CardData, to_top: bool = false) -> void:
	if hand.has(card):
		hand.erase(card)
		if to_top:
			draw_pile.push_front(card)
		else:
			draw_pile.append(card)
		hand_changed.emit(hand)
		_emit_deck_count()

## 在抽牌堆中按 id 搜索卡牌（不取出）
func search_draw_pile(card_id: String) -> CardData:
	for i in draw_pile.size():
		if draw_pile[i].id == card_id:
			return draw_pile[i]
	return null

## 从抽牌堆搜索并抽取指定 id 的卡牌到手牌
func search_and_draw(card_id: String) -> CardData:
	var card = search_draw_pile(card_id)
	if card != null:
		draw_selected([card])
	return card

## 从牌堆取指定实例，不等于新生成一张同名牌。
func draw_selected(cards: Array, notify_added: bool = false) -> void:
	if cards.is_empty():
		return
	var seen := {}
	for card in cards:
		if not draw_pile.has(card) or seen.has(card):
			push_error("CardSystem: 选中的卡牌不在抽牌堆或重复")
			return
		seen[card] = true
	for card in cards:
		draw_pile.erase(card)
		hand.append(card)
		if notify_added:
			card_added_to_hand.emit(card)
		card_drawn.emit(card)
	hand_changed.emit(hand)
	_emit_deck_count()


## 获取手牌副本（防止外部直接修改内部数组）
func get_hand() -> Array:
	return hand.duplicate()

func get_draw_pile_count() -> int:
	return draw_pile.size()

func get_discard_pile_count() -> int:
	return 0

## 发送抽牌堆/弃牌堆数量变化信号
func _emit_deck_count() -> void:
	deck_count_changed.emit(draw_pile.size(), discard_pile.size())

## 在抽牌堆中按标签搜索卡牌
func search_draw_by_tag(tag: String) -> CardData:
	for i in draw_pile.size():
		if draw_pile[i].has_tag(tag):
			return draw_pile[i]
	return null

## 从抽牌堆按标签搜索并抽取卡牌到手牌
func search_and_draw_by_tag(tag: String) -> CardData:
	var card = search_draw_by_tag(tag)
	if card != null:
		draw_selected([card])
	return card


## 随机消耗一张手牌
func exhaust_random_hand_card() -> CardData:
	if hand.is_empty():
		return null
	var card = _pick_random_hand_card()
	hand.erase(card)
	exhaust_pile.append(card)
	card_exhausted.emit(card)
	hand_changed.emit(hand)
	_emit_deck_count()
	return card

## 随机弃置一张手牌（回牌库底部）
func discard_random_hand_card() -> CardData:
	if hand.is_empty():
		return null
	# 时点 discard.pre：弃牌之前（§6.1 牌堆时点；main 留空）
	TimingBusScript.emit(HookRegistry.TIMING_DISCARD_PRE, {"hand_size": hand.size()})
	var card = _pick_random_hand_card()
	hand.erase(card)
	draw_pile.append(card)
	card_discarded.emit(card)
	hand_changed.emit(hand)
	_emit_deck_count()
	# 时点 discard.post：弃牌之后
	TimingBusScript.emit(HookRegistry.TIMING_DISCARD_POST, {
		"card_id": str(card.id) if card != null else "", "hand_size": hand.size()})
	return card

## 从手牌随机取一张（走玩法随机流，替代 Array.pick_random）
func _pick_random_hand_card() -> CardData:
	if hand.is_empty():
		return null
	return hand[BattleRules.rng.randi_range(0, hand.size() - 1)]


## 手动将弃牌堆洗回抽牌堆（无弃牌堆模型，此操作无需执行）
func manual_shuffle_discard_to_draw() -> void:
	pass
