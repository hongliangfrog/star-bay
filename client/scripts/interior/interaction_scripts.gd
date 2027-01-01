extends Node
## v82：室内多步骤交互脚本数据（§4.3）。与 content/interior/scenes_v82.yaml 内容一致，以本 .gd 为准。
## 每个脚本：kind（适用建筑类型数组）/ label（热点文字）/ server（服务器 interact 的 id，"" = 纯表现）/ steps（顺序执行）。
## step 的 do 由 interaction_runner.gd 解释：walk/anim/choose/wait/hold/sit/lie/server/npc。
## walk.spot 必须是 interior_life.spots 里真实的点位键：
##   front_counter / front_cashier / staff_counter / make / shelf / books / seat / table / desk / gear / bed / chair_svc / utility / podium / door
## server 字段必须是该建筑 interactions_at(bid) 返回的 id（已核对 content/facilities/*.yaml）：
##   cafe:coffee  restaurant:eat  supermarket:groceries/snack  clinic:doctor  bank:deposit/withdraw
##   gym:workout  library:read/study  home:cook/sleep/shower

const SCRIPTS := {
	# ------------------------------------------------------------ 咖啡馆 ----
	"cafe_order": {"kind": ["cafe"], "label": "☕ 点一杯咖啡", "server": "coffee", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 1.5, "say": "一杯燕麦拿铁，谢谢"},
		{"do": "choose", "title": "选饮品", "options": ["美式", "拿铁", "生椰拿铁", "热可可"]},
		{"do": "wait", "t": 4.0, "text": "咖啡师正在做……", "progress": true},
		{"do": "hold", "item": "cup"},
		{"do": "walk", "spot": "seat"},
		{"do": "sit", "t": 8.0, "anim": "drink", "progress": true},
		{"do": "server"},
		{"do": "hold", "item": ""},
	]},
	"cafe_read": {"kind": ["cafe"], "label": "📖 窗边看书", "server": "", "steps": [
		{"do": "walk", "spot": "seat"},
		{"do": "hold", "item": "book"},
		{"do": "sit", "t": 15.0, "anim": "read", "progress": true},
		{"do": "hold", "item": ""},
	]},
	"cafe_chat": {"kind": ["cafe"], "label": "💬 和咖啡师聊聊", "server": "", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "npc", "role": "staff", "anim": "talk", "say": "今天想喝点什么？刚到的埃塞俄比亚豆子很香哦。"},
		{"do": "anim", "anim": "talk", "t": 3.0},
	]},

	# ------------------------------------------------------------ 餐馆 ----
	"rest_order": {"kind": ["restaurant"], "label": "🍜 点餐吃饭", "server": "eat", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 1.5, "say": "来一份招牌套餐"},
		{"do": "choose", "title": "选菜品", "options": ["红烧鱼", "宫保鸡丁", "素三鲜", "海鲜汤"]},
		{"do": "wait", "t": 4.0, "text": "后厨正在炒……", "progress": true},
		{"do": "walk", "spot": "seat"},
		{"do": "sit", "t": 12.0, "anim": "eat", "progress": true},
		{"do": "server"},
	]},
	"rest_takeout": {"kind": ["restaurant"], "label": "🥡 打包外带", "server": "eat", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 1.5, "say": "打包一份，谢谢"},
		{"do": "wait", "t": 3.0, "text": "装盒中……", "progress": true},
		{"do": "hold", "item": "bag"},
		{"do": "server"},
		{"do": "hold", "item": ""},
	]},
	"rest_praise": {"kind": ["restaurant"], "label": "👍 给厨师点赞", "server": "", "steps": [
		{"do": "walk", "spot": "make"},
		{"do": "npc", "role": "staff", "anim": "talk", "say": "谢谢捧场！这道菜火候刚好。"},
		{"do": "anim", "anim": "cheer", "t": 2.0},
	]},

	# ------------------------------------------------------------ 超市 ----
	"sup_shop": {"kind": ["supermarket"], "label": "🛒 推车购物", "server": "groceries", "steps": [
		{"do": "hold", "item": "basket"},
		{"do": "walk", "spot": "shelf"},
		{"do": "anim", "anim": "idle", "t": 2.0, "say": "拿点新鲜的"},
		{"do": "walk", "spot": "shelf"},
		{"do": "walk", "spot": "front_cashier"},
		{"do": "anim", "anim": "talk", "t": 1.5, "say": "结账，谢谢"},
		{"do": "server"},
		{"do": "hold", "item": ""},
	]},
	"sup_taste": {"kind": ["supermarket"], "label": "🍓 试吃", "server": "", "steps": [
		{"do": "walk", "spot": "shelf"},
		{"do": "anim", "anim": "eat", "t": 2.5, "say": "嗯，还挺甜"},
	]},
	"sup_self": {"kind": ["supermarket"], "label": "📟 自助结账", "server": "snack", "steps": [
		{"do": "walk", "spot": "front_cashier"},
		{"do": "anim", "anim": "type", "t": 3.0, "say": "扫码中……"},
		{"do": "server"},
	]},

	# ------------------------------------------------------------ 诊所 ----
	"clinic_reg": {"kind": ["clinic", "hospital"], "label": "📋 挂号", "server": "", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 2.0, "say": "你好，我挂个号"},
		{"do": "wait", "t": 3.0, "text": "登记中……", "progress": true},
	]},
	"clinic_wait": {"kind": ["clinic", "hospital"], "label": "🪑 候诊", "server": "", "steps": [
		{"do": "walk", "spot": "seat"},
		{"do": "sit", "t": 6.0, "anim": "sit", "progress": true},
	]},
	"clinic_visit": {"kind": ["clinic", "hospital"], "label": "🩺 看诊", "server": "doctor", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 2.0, "say": "最近有点不舒服"},
		{"do": "lie", "t": 6.0, "anim": "sleep", "progress": true},
		{"do": "server"},
	]},

	# ------------------------------------------------------------ 银行 ----
	"bank_queue": {"kind": ["bank"], "label": "🎫 取号排队", "server": "", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "wait", "t": 6.0, "text": "前面还有 2 位，请稍候……", "progress": true},
	]},
	"bank_deposit": {"kind": ["bank"], "label": "💰 柜台存款", "server": "deposit", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 1.5, "say": "我要存一笔钱"},
		{"do": "choose", "title": "存款金额", "options": ["100", "500", "全部"]},
		{"do": "server"},
	]},
	"bank_atm": {"kind": ["bank"], "label": "🏧 ATM 取款", "server": "withdraw", "steps": [
		{"do": "walk", "spot": "utility"},
		{"do": "anim", "anim": "type", "t": 3.0, "say": "输入取款金额……"},
		{"do": "server"},
	]},

	# ------------------------------------------------------------ 健身房 ----
	"gym_run": {"kind": ["gym"], "label": "🏃 跑步机", "server": "workout", "steps": [
		{"do": "walk", "spot": "gear"},
		{"do": "anim", "anim": "jog", "t": 10.0},
		{"do": "server"},
	]},
	"gym_iron": {"kind": ["gym"], "label": "🏋 举铁", "server": "", "steps": [
		{"do": "walk", "spot": "gear"},
		{"do": "anim", "anim": "workout", "t": 8.0},
		{"do": "wait", "t": 0.5, "text": "💪 力量 +1", "progress": false},
	]},
	"gym_stretch": {"kind": ["gym"], "label": "🧘 拉伸", "server": "", "steps": [
		{"do": "walk", "spot": "gear"},
		{"do": "anim", "anim": "workout", "t": 6.0, "say": "呼——舒展一下"},
	]},

	# ------------------------------------------------------------ 图书馆 ----
	"lib_borrow": {"kind": ["library"], "label": "📚 借一本书", "server": "read", "steps": [
		{"do": "walk", "spot": "books"},
		{"do": "anim", "anim": "idle", "t": 2.0, "say": "这本不错"},
		{"do": "hold", "item": "book"},
		{"do": "walk", "spot": "front_counter"},
		{"do": "server"},
	]},
	"lib_study": {"kind": ["library"], "label": "✍ 自习", "server": "study", "steps": [
		{"do": "walk", "spot": "desk"},
		{"do": "sit", "t": 15.0, "anim": "read", "progress": true},
		{"do": "server"},
	]},
	"lib_return": {"kind": ["library"], "label": "📥 还书", "server": "", "steps": [
		{"do": "walk", "spot": "front_counter"},
		{"do": "anim", "anim": "talk", "t": 1.5, "say": "这本书还给你，很好看"},
		{"do": "hold", "item": ""},
	]},

	# ------------------------------------------------------------ 自己家 ----
	"home_cook": {"kind": ["apartment", "house", "villa"], "label": "🍳 做饭", "server": "cook", "steps": [
		{"do": "walk", "spot": "make"},
		{"do": "anim", "anim": "work", "t": 8.0, "say": "先热锅……"},
		{"do": "server"},
	]},
	"home_sleep": {"kind": ["apartment", "house", "villa"], "label": "🛏 睡觉", "server": "sleep", "steps": [
		{"do": "lie", "t": 6.0, "anim": "sleep", "progress": true},
		{"do": "server"},
	]},
	"home_wash": {"kind": ["apartment", "house", "villa"], "label": "🚿 洗漱", "server": "shower", "steps": [
		{"do": "walk", "spot": "make"},
		{"do": "anim", "anim": "idle", "t": 3.0, "say": "洗把脸清醒一下"},
		{"do": "server"},
	]},
}


## 按建筑类型取适用的脚本 id 列表（§4.3 入口：为当前建筑类型的每个脚本生成热点）
static func for_kind(k: String) -> Array:
	var out: Array = []
	if k == "":
		return out
	for sid in SCRIPTS:
		var sc: Dictionary = SCRIPTS[sid]
		var kinds: Array = sc.get("kind", [])
		if k in kinds:
			out.append(sid)
	return out


## 取脚本第一步 walk 的点位名（供热点摆放；没有 walk 步返回 ""）
static func first_walk_spot(script_id: String) -> String:
	var sc: Dictionary = SCRIPTS.get(script_id, {})
	for st in sc.get("steps", []):
		if st is Dictionary and str(st.get("do", "")) == "walk":
			return str(st.get("spot", ""))
	return ""
