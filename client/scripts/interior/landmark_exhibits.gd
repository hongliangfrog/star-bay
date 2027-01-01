extends RefCounted
## v29 静态地标的展品讲解：按 [地标类型][家具类型] 给出一段讲解词（展台按展签 text 进一步细分）+ 玩家动作。
## 不访问服务器，不影响经济；参观记录写 user://landmark_visits.json 供"城市探索"进度用。

const PATH := "user://landmark_visits.json"

const TEXT := {
	"castle": {
		"table": ["宴会长桌", "当年开镇庆典在这里摆了三天流水席——据说连灯塔守夜人都下山来喝了一杯。"],
		"stage": ["王座台", "星湾没有过国王。这把椅子是话剧《潮汐王冠》的道具，演完就留在了城堡里。"],
		"armchair": ["王座", "坐上去拍张照吧，每个游客都这么干。"],
		"exhibit_pedestal": ["城堡展品", ""],
	},
	"museum": {
		"reception": ["服务台", "欢迎来到星湾博物馆。今天的特展是《2056 人机共生》，在最里面的机器人厅。"],
		"display_case": ["自然史展柜", "星湾外海的鹦鹉螺壳、海胆化石和深海热泉边的硫化矿石。"],
		"whiteboard": ["星湾老照片墙", "1998 年的渔港、2012 年的第一条地铁、2031 年的跨海大桥合龙……一个小镇长大的样子。"],
		"exhibit_pedestal": ["展品", ""],
	},
	"university": {
		"stage": ["讲台", "今天的公开课：《机器会不会有好奇心？》——主讲人是一位人类教授和一台伴学机器人。"],
		"holo_table": ["全息工作台", "研究生正在调试一个城市交通的多智能体模型，全息沙盘上的小车在自己找路。"],
		"control_desk": ["实验控制台", "屏幕上滚动着机械臂的力反馈曲线——人机协作最难的是'轻一点'。"],
		"bookshelf": ["图书分馆", "借阅榜第一：《人类简史》；第二：《机器人学导论》；第三：《星湾菜谱》。"],
		"notice_board": ["布告栏", "社团招新：帆船社、机器人足球队、海洋保护协会、夜跑团。"],
	},
	"gallery": {
		"exhibit_pedestal": ["艺术品", ""],
		"smart_panel": ["光影投影墙", "挥挥手，墙上的浪花会跟着你的动作翻涌——这件作品由观众和算法共同完成。"],
		"counter": ["美术馆咖啡角", "招牌是'莫奈拿铁'，拉花是一朵睡莲。"],
	},
	"expo": {
		"holo_table": ["城市沙盘", "从 1998 年的渔村到 2056 年的海湾城市：点击年份，城市在你眼前生长。"],
		"exhibit_pedestal": ["展品", ""],
		"smart_panel": ["AI 伙伴问答亭", "问它：'机器人会取代我的工作吗？'它答：'我会接手重复的部分，把需要你的部分留给你。'"],
		"whiteboard": ["星湾发展年表", "1998 开港 · 2012 地铁 · 2031 大桥 · 2044 第一台家庭陪伴机器人 · 2056 人机共生城市"],
		"reactor_core": ["聚变能源模型", "星湾的电来自海上的小型聚变站——机器人能 24 小时工作，靠的就是它。"],
	},
}
## 按展签关键字细分的讲解（展台）
const PEDESTAL := {
	"家庭陪伴": "它会记住奶奶爱喝的茶、提醒孩子写作业，但从不替家人做决定。很多家庭给它起了名字。",
	"产业协作": "人类工程师设计工艺，它负责重复的焊接与搬运。靠近时它会亮起安全光幕，放慢动作。",
	"医疗看护": "精密到 0.1 毫米的机械臂，能协助手术定位、看护慢性病人——但签字的永远是医生。",
	"城市服务": "四条腿能爬楼梯、跨马路牙子。蓝灯是巡逻中，绿灯是任务完成，黄灯是'请让一让'。",
	"教育伴学": "它陪你刷题、答疑、复盘错题，却坚持'重要的课，必须有人类站在讲台上'。",
	"探索应急": "六足底盘能在废墟里穿行。2049 年星湾台风，它从倒塌的仓库里找到了三位被困的工人。",
	"巨齿鲨": "上新世的顶级掠食者，体长可达 16 米。这具骨架复原自星湾外海出水的一颗牙齿化石。",
	"矿石": "深海热泉边生长的硫化矿石，含铜、锌和一点点金。",
	"沙盘": "按下年份按钮，渔港、地铁、大桥、未来大道依次亮起。",
	"骑士": "一整套 15 世纪米兰式板甲的复刻品，重 28 公斤。",
	"纪功剑": "开镇那年，镇长用它剪了彩——其实是把道具剑。",
	"吊桥": "城堡吊桥的 1:10 模型，齿轮可以手摇。",
	"潮汐之环": "三个环分别代表潮起、潮落与平潮，转速按今天的真实潮汐表设定。",
	"风的形状": "艺术家在星湾海边录了一年的风，把风速曲线铸成了这块铜。",
	"共生": "一只人手和一只机械手，指尖之间留着一厘米的空隙——作者说，那是'尊重'。",
	"星湾往事": "三百张居民捐赠的老照片拼成的一艘渔船。",
	"磁悬浮": "星湾到省城 18 分钟。",
	"无人机": "每天 1.2 万件包裹在头顶飞过，最快 8 分钟送达。",
	"喷泉": "毕业那天，学生们会往池子里扔一枚硬币。",
}
## 家具 → 玩家动作
const ANIM := {"table": "sit", "stage": "cheer", "armchair": "sit", "holo_table": "type", "control_desk": "type", "bookshelf": "read",
	"notice_board": "idle", "smart_panel": "cheer", "counter": "drink", "whiteboard": "idle", "display_case": "idle", "exhibit_pedestal": "idle",
	"reactor_core": "idle", "reception": "talk"}


static func describe(kind: String, fk: String, label_text: String) -> Array:
	var t: Dictionary = TEXT.get(kind, {})
	var e: Array = t.get(fk, [fk, ""])
	var title := str(e[0])
	var body := str(e[1])
	if fk == "exhibit_pedestal" and label_text != "":
		title = label_text
		for key in PEDESTAL:
			if label_text.find(key) >= 0:
				body = PEDESTAL[key]
				break
		if body == "":
			body = "展签：" + label_text
	return [title, body, str(ANIM.get(fk, "idle"))]


static func record(bid: String, item: String) -> int:
	var data := {}
	if FileAccess.file_exists(PATH):
		var j = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if j is Dictionary:
			data = j
	# 同一件展品只算一次；展台用展签文字区分，普通家具用标题
	var arr: Array = data.get(bid, [])
	if not arr.has(item):
		arr.append(item)
	data[bid] = arr
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
	return arr.size()
