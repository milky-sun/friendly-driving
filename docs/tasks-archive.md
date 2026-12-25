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
