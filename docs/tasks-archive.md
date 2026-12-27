# Archive of the task ledger

> `done` and `dropped` tasks moved out of [`tasks.md`](tasks.md). Same format and fields, plus the date in `archived:`.
> Tasks are moved word for word. References by ID keep working: search for `T-nnnnnn`.

---

### T-000002 プロジェクトの目的と範囲を決める

- status: `done`
- archived: 2026-12-25
- blockedBy: `—`
- order: 1
- body: この project が何を作るのかが未記入。user から聞いて `CLAUDE.md` の「Overview」と `docs/README.md` に書く。決まるまで、設計文書や実装のタスクは起票しない
- acceptance: ①`CLAUDE.md` の「Overview」と `docs/README.md` に目的が書かれ、`CLAUDE.md` 冒頭の未記入の注記が消える ②最初の実装・設計のタスクが T-000003 以降に起票される
- SoT: `CLAUDE.md`
- progress 2026-12-25: 目的は README.md と DESIGN.md（最初の完成範囲は 2026-12-12 に確定）から取った。CLAUDE.md の書き方は user の確認をまだ受けていない
- result 2026-12-25: CLAUDE.md の Overview と docs/README.md に目的を書き、冒頭の未記入の注記を消した。T-000003〜T-000012 を起票した

### T-000005 drive-test で接触が 7 回起きるという報告の、再現の条件を確かめる

- status: `done`
- archived: 2026-12-25
- blockedBy: `—`
- order: 30
- origin: `found`
- body: 担当 Agent からの引き継ぎ: drive-test で接触が 7 回起き、原因が分かっていない。低速での舵角の飽和が疑われている。どの commit の、どの起動の引数の結果かは分からない。 この repo の文書とは食い違う: `docs/M2.md`「検証（2026-12-14）」は接触 0 回で PASS。ただし、その後の 98aaf62（2026-12-21）で経路に新区画の周回が加わり、摩擦と制動のモデルも変わった。舵角の飽和は、`docs/M2.md` と `docs/physics.md` では「4 km/h で約 18° で飽和していたのを M2 で直した」とある。直す前の話か、直した後にも残るものかは分からない。 読んで分かったこと（`scripts/main.gd`）: 接触が 1 回でもあれば判定は FAIL。数えるのは 1 秒に 1 回までで、触れ続けると増えるので、7 回が 7 か所とは限らない。接触のたびに、場所・位置・向き・貫入を `CONTACT` の行に出す。 最初の手: 再現の条件を確かめる。98aaf62 を別の folder に clone し（手元の `data/` と project の file を Godot に書き換えさせないため）、Godot 4.3 の headless で `-- --drive-test` を流して `CONTACT` の行を集める。再現しなければ、683ce21 と、user を通して担当 Agent に聞いた条件でも流す。原因はその後に調べる
- acceptance: ①commit・Godot の版・引数を書いた実行結果が、少なくとも 98aaf62 で 1 つ、本タスクの note にある（接触の回数、`CONTACT` の行の場所ごとの数、PASS/FAIL） ②7 回が再現したか、しなかったかが書かれている ③再現したら、原因を調べて直すタスクが起票され、しなければ、担当 Agent に聞いた条件とその結果が書かれている ④`docs/M2.md` の「接触 0 回」がどの commit の値かが分かる
- SoT: 本タスクの note
- note 2026-12-25: 再現: 98aaf62相当の手元copy、Godot 4.3 headless -- --drive-test で CONTACT 7回（商店3・ブロック塀2・路上駐車1・駐車車両1、全て貫入2-2.5cmの掠り）FAIL。原因は低速舵角飽和ではない（4km/hで35-39°到達）。followerの希望舵角clamp 0.5rad(28.6°)と単一apex waypointで新区画コーナーを膨らみ、角の建物に掠っていた。修正: clamp 0.67rad(フルロック)、新区画コーナーをr=6m弧サンプルwaypoint化(4.5km/h)、商店・住宅・路上駐車を交差点から後退。結果 contacts=0 DRIVE-TEST PASS、SELF-TEST PASS、cargo 12 passed、verify.py FAILURES none。docs/M2.mdの接触0は683ce21(2026-12-14、新区画追加前)の値。
- result 2026-12-25: 接触7回再現・原因特定・修正済み。drive-test contacts=0 PASS (Godot 4.3 headless)、self-test PASS、cargo 12 passed、python FAILURES none。未push。

### T-000009 既にある文書を tidy-docs で整理する

- status: `done`
- archived: 2026-12-25
- blockedBy: `—`
- order: 70
- origin: `found`
- body: `tidy-docs` の手順で行う。対象は、雛形より前からある文書 9 本（`README.md`・`DESIGN.md`・`assets/README.md` と `docs/` の 6 本）。気付いている食い違い: ①`docs/M1.md` は全高 1675mm・画面の高さ 20cm・視野の既定は校正など、後で変わった値が前半に残る ②`docs/M2.md` 冒頭の「未 push」は、もう push 済み ③`docs/research-driving-school-course.md` の「坂道を物理に入れるかは未決定」は、M2 で実装済み ④`README.md` の「M1に含まれるもの」に M2 の内容が混ざる ⑤`docs/vision.md` のクイックルック 70° と、`README.md` の 45°/90° が違う ⑥`assets/README.md` の `.import` は git に入らないという説明が、実際と違う（GLB のタスクで直したら除く）。値は、文書どうしでなくコードと `data/` に当てて決める
- acceptance: ①上の 6 つについて、正しい値と、それを確かめたコードか data の場所が、本タスクの note にある ②文書 9 本の中で、同じ事柄に違う値が書かれた所が 0 か所（note に、照合した事柄の一覧がある） ③文書の中のリンクと file 名がすべて実在する ④`docs/README.md` に全文書が載っている
- SoT: `docs/README.md`
- note 2026-12-25: 6件照合: ①全高1695mm(data/cars/sienta_class.json height_m=1.695)、画面高初期21.5cm・既定標準h65(scripts/main.gd FOV_MODE_HFOV) ②M2 push済み683ce21 ③坂道はM2実装済み ④README見出しをM1+M2に ⑤クイックルック45/90°(main.gd quick_yaw) ⑥glb.importは追跡されている。ついでにM1.mdのオーバーハング810/700・アイポイント高1.29・最大舵角38.7・首振り±165も現行値に。リンク切れ0、docs/README.md全文書掲載済み
- result 2026-12-25: 文書9本の食い違い6件+追加4件をコード/data照合で修正。リンク切れ0

### T-000001 文書とタスク管理の仕組みを立てる

- status: `done`
- archived: 2026-12-25
- blockedBy: `—`
- order: 0
- body: 共通の仕組みを入れた。台帳（本 file と archive）・`pending-decision/`・`docs/handoff.md`・`CLAUDE.md`・`memory/MEMORY.md`。台帳の道具は `tools/ledger.py`
- acceptance: ①`CLAUDE.md` から台帳・目録・裁定待ち・handoff・memory に辿れる ②本節が `tasks-archive.md` に移せる形で書かれている
- SoT: `docs/tasks.md`

### T-000004 この先のコードを誰がどこで書くかを決める

- status: `done`
- archived: 2026-12-26
- blockedBy: `—`
- order: 20
- origin: `design`
- body: `DESIGN.md`「未決定」の 1。担当 Agent が主担当で作るか、外部の Agent に頼むかが、2026-12-12 から user の決定待ちのまま。担当 Agent は別の環境から GitHub へ直接 push しており、手元で `run-tasks` を動かすと、同じ main と同じ台帳を 2 か所から変えることになる
- acceptance: ①誰がどこで実装し、台帳をどちらが変えるかの答えが本タスクに書かれている ②`CLAUDE.md` の「Rules of this project only」にその分担が書かれている
- SoT: `CLAUDE.md`
- progress 2026-12-25: 実装の担当と、台帳を変える環境
- note 2026-12-26: user裁定2026-12-26: ののが今の環境でM3以降を実装し、台帳も変える。CLAUDE.mdに分担を記載
- progress 2026-12-26: 裁定済み
- result 2026-12-26: 裁定を本タスクとCLAUDE.mdに記載

### T-000010 M3: ほかの車・歩行者・自転車・踏切の列車を入れる

- status: `done`
- archived: 2026-12-26
- blockedBy: `—`
- order: 80
- origin: `design`
- body: `DESIGN.md` の「決まっていること」のほかの車の 2 項目、「歩行者・自転車」、「最初の完成範囲」の交通。踏切の列車は `docs/M2.md` で M3 以降とされている。車線のデータは `scripts/course_map.gd` の道路のグラフ（48 ノード）を使う想定。始めに設計（動きの規則と、性格のパラメータ）を `docs/M3.md` に書き、車・歩行者・自転車・列車の子タスクに分ける。`docs/vision.md` の「周辺の動態感知」（画面の端で動きを示す補助、初期 OFF）も、ここで設計する
- acceptance: ①`docs/M3.md` に、`DESIGN.md` の交通の各項目と、それを確かめる self-test の名前か目視の手順の対応表がある ②self-test に、信号と一時停止を守る・前の車に追突しない・自車が止まっていれば接触しない、の確認があり、PASS ③台数と密度を変えられる ④列車が踏切の警報に合わせて通る ⑤`--drive-test` が交通なしの設定で PASS
- SoT: `docs/M3.md`（新しく作る）
- progress 2026-12-25: 実装の担当が決まってから始める。手元と別の環境の両方で始めないため
- note 2026-12-26: M3核を実装2026-12-26: scripts/traffic.gd 車/歩行者/自転車/列車、docs/M3.md対応表。self-test PASS(red_runs=0,min_gap=4.49m,contacts=0,train_seen)、drive-test交通なしPASS。右折譲り・遮断機開閉・周辺動態補助は未実装
- note 2026-12-26: 右折譲り・遮断機開閉・周辺動態補助(F4)実装。self-test PASS yield_events=3 barrier 0/0.47/1/0、drive-test PASS contacts=0。Mac実機確認はT-000008側
- result 2026-12-26: M3完了: 交通車/歩行者/自転車/列車+右折譲り+遮断機開閉+周辺動態補助F4。self-test PASS(red_runs=0,min_gap=4.49,yield_events=3,train_seen,barrier sequence)、drive-test交通なしPASS contacts=0、密度Y/--traffic。Mac実機はT-000008

### T-000013 ABS作動をHUDに表示する

- status: `done`
- archived: 2026-12-26
- blockedBy: `—`
- order: 65
- origin: `found`
- body: vehicle_model.gdのabs_activeは実装済みだがmain.gd未配線。ABS作動中にHUDへ表示する
- acceptance: ①湿路面で急踏+BASするとABS表示が出る ②乾路面通常制動では出ない ③--self-test PASS
- SoT: scripts/main.gd
- result 2026-12-26: ABS HUD表示配線: 作動中は琥珀色ABS作動中、通常は減光ABS。self-test: wet panic=true dry normal=false PASS

### T-000011 M4: 昼・夕方・夜と、晴れ・曇り・雨を入れる

- status: `done`
- archived: 2026-12-26
- blockedBy: `—`
- order: 90
- origin: `design`
- body: `DESIGN.md` の「天候・時間帯」と「最初の完成範囲」。ライトとワイパーの操作を含む。ワイパーのレバーは左（`docs/physics.md`「日本仕様」）。雨の制動には、`docs/physics.md` の `water_depth_mm`（天候の側が設定する想定で用意済み）を使う。`DESIGN.md` の「天候・時間帯」には霧もあるが「最初の完成範囲」には無いので、入れない
- acceptance: ①時間帯 3 つ × 天候 3 つの 9 通りを出発前に選べ、9 枚のスクリーンショットで路面・白線・信号が見分けられる ②雨を選ぶと、drive-test の 40 km/h からの制動距離が晴れより長い ③ライトとワイパーを操作でき、`README.md` の操作の表に載っている ④`--self-test` が PASS
- SoT: `docs/M4.md`（新しく作る）
- progress 2026-12-25: `DESIGN.md` の制作の段階の順。対向車のライトなど、M3 の車が前提のものがある
- note 2026-12-26: M4実装: O時間帯/P天候/;ライト/'ワイパー(左レバー)、雨で水深1.2mm(T-000014配線)、街灯・他車ライト、docs/M4.md。self-test PASS、9通りスクショ screenshots/m4/
- result 2026-12-26: M4実装完了 docs/M4.md、9通りスクショ、self/drive PASS

### T-000014 雨天の水深water_depth_mmを天候側から設定する

- status: `done`
- archived: 2026-12-26
- blockedBy: `—`
- order: 95
- origin: `found`
- body: physics.mdのwater_depth_mmは用意済み（既定0.5mm）。M4天候実装時に雨の強さから設定する配線
- acceptance: ①雨選択でwater_depth_mmが0.5mm超になる ②drive-test 40km/h制動距離が晴れより長い ③--self-test PASS
- SoT: docs/physics.md
- result 2026-12-26: 雨選択でwater_depth_mm 0.5→1.2mm、40km/h制動 晴れ8.55m→雨15.58m、self-test PASS

### T-000012 M5: 教習課題・採点・振り返りを入れる

- status: `done`
- archived: 2026-12-27
- blockedBy: `—`
- order: 100
- origin: `design`
- body: `DESIGN.md` の「教習モード」と「最初の完成範囲」。課題は 8 つ（発進と停止、車幅ゲート、左寄せ停止、バック駐車、縦列駐車、狭路のすれ違い、左折、右折と横断歩道）。減点の項目と配点、指示の出し方、振り返りの形は、`DESIGN.md`「未決定」の 2 で、まだ決まっていない
- acceptance: ①採点の細部の答えが `DESIGN.md` に書かれている ②課題 8 つがそれぞれ始められ、最後まで走ると結果が出る ③減点の項目ごとに、それを 1 回起こすと理由と点が一覧に載ることを確かめる self-test があり、PASS ④使った補助表示が結果に載る ⑤同じ課題をすぐやり直せる
- SoT: `DESIGN.md`、`docs/M5.md`（新しく作る）
- progress 2026-12-25: M4 の後に作る。採点の細部の決め方は user の答えを待つ
- note 2026-12-27: decision: user approved M5 without confirmation 2026-12-28; scoring per docs/M5.md (100pt deduction, 70 pass, abort items as major deduction, assist recorded not deducted)
- progress 2026-12-27: decision recorded
- result 2026-12-27: M5: menu, 8 lessons, scoring review + assist record + retry; self-test PASS, lesson-test 8/8, drive-test PASS contacts=0; docs/M5.md