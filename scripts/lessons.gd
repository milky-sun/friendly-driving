extends RefCounted
## M5 lessons + scoring (docs/M5.md).
## Scoring basis: Japanese licence skill test (仮免/修了検定): 100 points,
## deduction method, 70+ pass. Item values follow the published standard
## where the sim can observe them: contact (small) 20, safety-check
## omission 10, indicator omission 5, stop-position 5, derail/off-course
## (small) 5. Exam-abort items (red-light running, stop-sign failure) are
## recorded as major deductions instead of ending the lesson, because the
## design purpose is retry/review, not test simulation (DESIGN.md).

const PASS_SCORE: int = 70

# Deduction catalogue: key -> [points, label]. Every key must be
# triggerable; self-test fires each once and checks the review list.
const DEDUCTIONS: Dictionary = {
	"contact": [20, "接触（小）"],
	"safety_check": [10, "安全不確認"],
	"indicator": [5, "合図不履行"],
	"stop_position": [5, "停止位置不適"],
	"off_course": [5, "脱輪（小）／コース外"],
	"speed": [5, "速度超過"],
	"signal": [20, "信号無視（本試験では中止）"],
	"stop_sign": [20, "一時停止不履行（本試験では中止）"],
	"parking_position": [5, "駐車位置不適"],
	"crosswalk": [10, "横断歩道での徐行・確認不足"],
	"wrong_way": [10, "逆行・指示と違う進路"],
}

# Lesson definitions. heading: 0=north(-z), +90=west, -90=east, 180=south.
# goal: {kind, ...} interpreted by main.gd lesson update.
static func definitions() -> Array:
	return [
		{"id": 1, "name": "発進と停止", "start": Vector2(-81.75, 40), "heading": 0.0,
			"instruction": "安全確認して発進し、信号の手前（停止目標）で止まってください",
			"goal": {"kind": "stop_near", "pos": Vector2(-81.75, 12), "radius": 6.0},
			"speed_limit_kmh": 30.0, "check_start": true},
		{"id": 2, "name": "車幅ゲート", "start": Vector2(-32, 0), "heading": 0.0,
			"instruction": "コーンの間（幅2.2m）を車体の中心で通過してください",
			"goal": {"kind": "reach", "pos": Vector2(-30, -30), "radius": 5.0},
			"speed_limit_kmh": 15.0},
		{"id": 3, "name": "左寄せ停止", "start": Vector2(9, 35), "heading": 0.0,
			"instruction": "左側のラインに寄せて、交差点の手前で止まってください",
			"goal": {"kind": "stop_near", "pos": Vector2(9, 11), "radius": 5.0},
			"speed_limit_kmh": 20.0, "left_edge_x": 8.0},
		{"id": 4, "name": "バック駐車", "start": Vector2(90, 15), "heading": 180.0,
			"instruction": "後退で左側の駐車枠（空き枠）に入れてください",
			"goal": {"kind": "park", "pos": Vector2(85.2, 22.5), "radius": 1.6,
				"heading": -90.0, "heading_tol": 25.0},
			"speed_limit_kmh": 10.0, "check_reverse": true},
		{"id": 5, "name": "縦列駐車", "start": Vector2(-46, 36.8), "heading": 90.0,
			"instruction": "ポールの間の縦列駐車枠（2.2×7.5m）に後退で入れてください",
			"goal": {"kind": "park", "pos": Vector2(-58.25, 41.3), "radius": 1.8,
				"heading": 90.0, "heading_tol": 20.0},
			"speed_limit_kmh": 10.0, "check_reverse": true},
		{"id": 6, "name": "狭路のすれ違い", "start": Vector2(9, 42), "heading": 0.0,
			"instruction": "狭い生活道路（幅4m）を北端まで。対向車が来たら止まって譲ってください",
			"goal": {"kind": "reach", "pos": Vector2(9, -42), "radius": 5.0},
			"speed_limit_kmh": 20.0},
		{"id": 7, "name": "左折", "start": Vector2(-81.75, 28), "heading": 0.0,
			"instruction": "信号を左折してください。合図は30m手前、左後方の巻き込み確認を忘れずに",
			"goal": {"kind": "reach", "pos": Vector2(-102, -1.75), "radius": 6.0},
			"speed_limit_kmh": 30.0, "turn": 1, "signal_z": 7.1},
		{"id": 8, "name": "右折と横断歩道", "start": Vector2(-81.75, 28), "heading": 0.0,
			"instruction": "信号を右折してください。対向車と横断歩道の歩行者に注意",
			"goal": {"kind": "reach", "pos": Vector2(-58, 1.75), "radius": 6.0},
			"speed_limit_kmh": 30.0, "turn": -1, "signal_z": 7.1, "crosswalk": true},
	]

var lesson: Dictionary = {}
var events: Array = []        # {key, points, reason, t}
var assists_used: Array = []  # names, in first-use order
var elapsed_s: float = 0.0
var finished: bool = false
var _once: Dictionary = {}

func start(def: Dictionary) -> void:
	lesson = def
	events.clear()
	assists_used.clear()
	_once.clear()
	elapsed_s = 0.0
	finished = false

func deduct(key: String, reason: String, once_key: String = "") -> bool:
	if finished or not DEDUCTIONS.has(key):
		return false
	if once_key != "":
		if _once.has(once_key):
			return false
		_once[once_key] = true
	var spec: Array = DEDUCTIONS[key]
	events.append({"key": key, "points": int(spec[0]),
		"reason": "%s：%s" % [spec[1], reason], "t": elapsed_s})
	return true

func note_assist(name: String) -> void:
	if not assists_used.has(name):
		assists_used.append(name)

func score() -> int:
	var total: int = 100
	for e in events:
		total -= int(e["points"])
	return maxi(total, 0)

func passed() -> bool:
	return score() >= PASS_SCORE

func review_text() -> String:
	var lines: Array[String] = []
	lines.append("課題%d「%s」 結果：%d点（%s） 所要%.0f秒" % [
		int(lesson.get("id", 0)), String(lesson.get("name", "")),
		score(), "合格水準" if passed() else "もう一度練習", elapsed_s])
	if events.is_empty():
		lines.append("減点なし。よくできました。")
	for e in events:
		lines.append("−%d点 %s（%.0f秒）" % [int(e["points"]), String(e["reason"]), float(e["t"])])
	lines.append("使った補助：%s" % (", ".join(assists_used) if not assists_used.is_empty() else "なし"))
	lines.append("Enter：同じ課題をやり直す　Tab：メニュー")
	return "\n".join(lines)
