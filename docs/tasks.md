# Task ledger

> **The source of truth for the state and dependencies of tasks.** Todos in a conversation disappear with the session.
> Finished tasks move to [`tasks-archive.md`](tasks-archive.md).

## Format

- id-width: 6
- Fields, states and rules: [`ledger-format.md`](ledger-format.md). Use `python3 tools/ledger.py`.

---

## Active tasks

### T-000002 プロジェクトの目的と範囲を決める

- status: `done`
- blockedBy: `—`
- order: 1
- body: この project が何を作るのかが未記入。user から聞いて `CLAUDE.md` の「Overview」と `docs/README.md` に書く。決まるまで、設計文書や実装のタスクは起票しない
- acceptance: ①`CLAUDE.md` の「Overview」と `docs/README.md` に目的が書かれ、`CLAUDE.md` 冒頭の未記入の注記が消える ②最初の実装・設計のタスクが T-000003 以降に起票される
- SoT: `CLAUDE.md`
- progress 2026-12-25: 目的は README.md と DESIGN.md（最初の完成範囲は 2026-12-12 に確定）から取った。CLAUDE.md の書き方は user の確認をまだ受けていない
- result 2026-12-25: CLAUDE.md の Overview と docs/README.md に目的を書き、冒頭の未記入の注記を消した。T-000003〜T-000012 を起票した

### T-000003 この repo で commit するときの名前・メール・署名を決めて設定する

- status: `blocked`
- blockedBy: `user`
- pending: `T-000003-1.md`
- order: 10
- origin: `found`
- body: この機械では、この repo の commit の名前とメールが設定されていない。`run-tasks` などが commit すると、止まるか、機械のログイン名とホスト名から作った名前が入る。repo は公開なので、入った名前はそのまま公開される。雛形を合わせたときは、直前の commit（98aaf62）と同じ値を commit の命令ごとに渡した。もう 1 つ、この機械の全体の設定で署名が有効なので、手元の commit には GPG 署名が付く（以前の commit には無い）
- acceptance: ①問いの答えが本タスクに書かれている ②`git config user.name` と `git config user.email` が、決めた値を返す（値は file や報告に書かない） ③設定の後の commit 1 つで、名前・メール・署名の有無が決めた通りになっている
- SoT: `.git/config`（git には入らない）
- progress 2026-12-25: どの名前とメールを設定するか、署名を付けるか

### T-000004 この先のコードを誰がどこで書くかを決める

- status: `blocked`
- blockedBy: `user`
- pending: `T-000004-1.md`
- order: 20
- origin: `design`
- body: `DESIGN.md`「未決定」の 1。担当 Agent が主担当で作るか、外部の Agent に頼むかが、2026-12-12 から user の決定待ちのまま。担当 Agent は別の環境から GitHub へ直接 push しており、手元で `run-tasks` を動かすと、同じ main と同じ台帳を 2 か所から変えることになる
- acceptance: ①誰がどこで実装し、台帳をどちらが変えるかの答えが本タスクに書かれている ②`CLAUDE.md` の「Rules of this project only」にその分担が書かれている
- SoT: `CLAUDE.md`
- progress 2026-12-25: 実装の担当と、台帳を変える環境

### T-000005 drive-test で接触が 7 回起きるという報告の、再現の条件を確かめる

- status: `done`
- blockedBy: `—`
- order: 30
- origin: `found`
- body: 担当 Agent からの引き継ぎ: drive-test で接触が 7 回起き、原因が分かっていない。低速での舵角の飽和が疑われている。どの commit の、どの起動の引数の結果かは分からない。 この repo の文書とは食い違う: `docs/M2.md`「検証（2026-12-14）」は接触 0 回で PASS。ただし、その後の 98aaf62（2026-12-21）で経路に新区画の周回が加わり、摩擦と制動のモデルも変わった。舵角の飽和は、`docs/M2.md` と `docs/physics.md` では「4 km/h で約 18° で飽和していたのを M2 で直した」とある。直す前の話か、直した後にも残るものかは分からない。 読んで分かったこと（`scripts/main.gd`）: 接触が 1 回でもあれば判定は FAIL。数えるのは 1 秒に 1 回までで、触れ続けると増えるので、7 回が 7 か所とは限らない。接触のたびに、場所・位置・向き・貫入を `CONTACT` の行に出す。 最初の手: 再現の条件を確かめる。98aaf62 を別の folder に clone し（手元の `data/` と project の file を Godot に書き換えさせないため）、Godot 4.3 の headless で `-- --drive-test` を流して `CONTACT` の行を集める。再現しなければ、683ce21 と、user を通して担当 Agent に聞いた条件でも流す。原因はその後に調べる
- acceptance: ①commit・Godot の版・引数を書いた実行結果が、少なくとも 98aaf62 で 1 つ、本タスクの note にある（接触の回数、`CONTACT` の行の場所ごとの数、PASS/FAIL） ②7 回が再現したか、しなかったかが書かれている ③再現したら、原因を調べて直すタスクが起票され、しなければ、担当 Agent に聞いた条件とその結果が書かれている ④`docs/M2.md` の「接触 0 回」がどの commit の値かが分かる
- SoT: 本タスクの note
- note 2026-12-25: 再現: 98aaf62相当の手元copy、Godot 4.3 headless -- --drive-test で CONTACT 7回（商店3・ブロック塀2・路上駐車1・駐車車両1、全て貫入2-2.5cmの掠り）FAIL。原因は低速舵角飽和ではない（4km/hで35-39°到達）。followerの希望舵角clamp 0.5rad(28.6°)と単一apex waypointで新区画コーナーを膨らみ、角の建物に掠っていた。修正: clamp 0.67rad(フルロック)、新区画コーナーをr=6m弧サンプルwaypoint化(4.5km/h)、商店・住宅・路上駐車を交差点から後退。結果 contacts=0 DRIVE-TEST PASS、SELF-TEST PASS、cargo 12 passed、verify.py FAILURES none。docs/M2.mdの接触0は683ce21(2026-12-14、新区画追加前)の値。
- result 2026-12-25: 接触7回再現・原因特定・修正済み。drive-test contacts=0 PASS (Godot 4.3 headless)、self-test PASS、cargo 12 passed、python FAILURES none。未push。

### T-000006 display_calibration.json に個人の画面の値が入り、差分が出続けるのを無くす

- status: `blocked`
- blockedBy: `user`
- pending: `T-000006-1.md`
- order: 40
- origin: `user`
- body: `data/display_calibration.json` は git で追跡していて、sim が個人の画面に合わせた値（画面の高さ、目までの距離、視野モード、シートの位置、ミラーの角度と大きさ）をここに保存する。`scripts/main.gd` では `_ready()` が `load_json("res://data/display_calibration.json")` で読み、`_save_display_cfg()` が同じ file に全体を書き戻す。書き戻しは G・I/K・U/J・B・ミラーの角度・校正パネルの操作のたびに起きる。そのため、sim を使うだけで差分が出続け、気付かずに commit すると個人の値が公開の repo に入る。担当 Agent からの引き継ぎ: commit の対象にするか判断してほしい。直すには `scripts/main.gd` の変更が要る。それまで、この file は commit も戻しもしない
- acceptance: ①問いの答えが本タスクに書かれている ②sim で G・I・ミラーの角度・校正パネルを 1 回ずつ操作して終えた後、`git status --short` に `data/` の行が出ない ③起動し直すと、操作した値が残っている ④個人の値の file が無い clone で起動すると、追跡している既定値で動く ⑤`--self-test` が PASS ⑥手元にある user の今の値が、新しい置き場所に移っている
- SoT: `scripts/main.gd`、`docs/vision.md`
- progress 2026-12-25: 個人の値を git に入れるか、どこに保存するか

### T-000007 車体の外装 assets/sienta_class.glb の置き場所と、再生成の手順を決める

- status: `blocked`
- blockedBy: `user`
- pending: `T-000007-1.md`
- order: 50
- origin: `user`
- body: `assets/sienta_class.glb` は手元に無く、git の履歴にも無い（追跡しているのは元の `sienta_class.sculta`、それを作る `gen_sienta_class.py`、`sienta_class.glb.import`）。担当 Agent からの引き継ぎ: バイナリで、接続経由では push できなかった。 再生成の手順は `assets/README.md` にある。ただし Sculta（この repo の外の道具）を build した実行 file が前提で、どこから取るか・どの版かは書かれていない。手元には Sculta が無い。 GLB が無いとき（`scripts/main.gd` の `_attach_sculta_exterior()` を読んだ範囲。動かして確かめてはいない）: `load()` が null を返し、「sienta_class.glb failed to load; keeping box body」の警告を出して、以前の箱の車体のまま動く。`--no-glb` を付けたときと同じ見た目で、挙動・衝突・室内には関わらない。Godot 自身のエラーの行も出る見込み。 ついでに確かめること: `assets/README.md` は `sienta_class.glb.import` を「git に入らない」と書いているが、実際は追跡されている
- acceptance: ①置き場所の答えが本タスクに書かれている ②新しい clone から、`assets/README.md` の手順だけで `assets/sienta_class.glb` が用意できる（道具の入手先と版を含む） ③その clone で起動すると「Sculta exterior attached: …」の行が出て、上の警告が出ない ④GLB を外した clone で `--self-test` が PASS
- SoT: `assets/README.md`
- progress 2026-12-25: GLB の置き場所と、GLB・Sculta の受け取り方

### T-000008 M2 と新区画を、user が Mac の実機で確かめる

- status: `blocked`
- blockedBy: `user`
- pending: `T-000008-1.md`
- order: 60
- origin: `design`
- body: `docs/M2.md`「制限・粗さ」にある確認待ち: クランクへの進入と坂道発進の操作感、路面と敷地の色。スクリプト運転で通れることは確かめてあるが、人が運転した感触は確かめていない。2026-12-21 に加わった新区画（商店街・住宅街・路地）と、変わったブレーキも、実機で見た記録が無い
- acceptance: 問いの file の確認項目 6 つすべてに、user の答え（よい、または気になった点）が本タスクに書かれ、気になった点は 1 つずつ別のタスクになっている
- SoT: `docs/M2.md`
- progress 2026-12-25: Mac で運転した感触（確認項目 6 つ）

### T-000009 既にある文書を tidy-docs で整理する

- status: `open`
- blockedBy: `—`
- order: 70
- origin: `found`
- body: `tidy-docs` の手順で行う。対象は、雛形より前からある文書 9 本（`README.md`・`DESIGN.md`・`assets/README.md` と `docs/` の 6 本）。気付いている食い違い: ①`docs/M1.md` は全高 1675mm・画面の高さ 20cm・視野の既定は校正など、後で変わった値が前半に残る ②`docs/M2.md` 冒頭の「未 push」は、もう push 済み ③`docs/research-driving-school-course.md` の「坂道を物理に入れるかは未決定」は、M2 で実装済み ④`README.md` の「M1に含まれるもの」に M2 の内容が混ざる ⑤`docs/vision.md` のクイックルック 70° と、`README.md` の 45°/90° が違う ⑥`assets/README.md` の `.import` は git に入らないという説明が、実際と違う（GLB のタスクで直したら除く）。値は、文書どうしでなくコードと `data/` に当てて決める
- acceptance: ①上の 6 つについて、正しい値と、それを確かめたコードか data の場所が、本タスクの note にある ②文書 9 本の中で、同じ事柄に違う値が書かれた所が 0 か所（note に、照合した事柄の一覧がある） ③文書の中のリンクと file 名がすべて実在する ④`docs/README.md` に全文書が載っている
- SoT: `docs/README.md`

### T-000010 M3: ほかの車・歩行者・自転車・踏切の列車を入れる

- status: `blocked`
- blockedBy: `T-000004`
- order: 80
- origin: `design`
- body: `DESIGN.md` の「決まっていること」のほかの車の 2 項目、「歩行者・自転車」、「最初の完成範囲」の交通。踏切の列車は `docs/M2.md` で M3 以降とされている。車線のデータは `scripts/course_map.gd` の道路のグラフ（48 ノード）を使う想定。始めに設計（動きの規則と、性格のパラメータ）を `docs/M3.md` に書き、車・歩行者・自転車・列車の子タスクに分ける。`docs/vision.md` の「周辺の動態感知」（画面の端で動きを示す補助、初期 OFF）も、ここで設計する
- acceptance: ①`docs/M3.md` に、`DESIGN.md` の交通の各項目と、それを確かめる self-test の名前か目視の手順の対応表がある ②self-test に、信号と一時停止を守る・前の車に追突しない・自車が止まっていれば接触しない、の確認があり、PASS ③台数と密度を変えられる ④列車が踏切の警報に合わせて通る ⑤`--drive-test` が交通なしの設定で PASS
- SoT: `docs/M3.md`（新しく作る）
- progress 2026-12-25: 実装の担当が決まってから始める。手元と別の環境の両方で始めないため

### T-000011 M4: 昼・夕方・夜と、晴れ・曇り・雨を入れる

- status: `blocked`
- blockedBy: `T-000010`
- order: 90
- origin: `design`
- body: `DESIGN.md` の「天候・時間帯」と「最初の完成範囲」。ライトとワイパーの操作を含む。ワイパーのレバーは左（`docs/physics.md`「日本仕様」）。雨の制動には、`docs/physics.md` の `water_depth_mm`（天候の側が設定する想定で用意済み）を使う。`DESIGN.md` の「天候・時間帯」には霧もあるが「最初の完成範囲」には無いので、入れない
- acceptance: ①時間帯 3 つ × 天候 3 つの 9 通りを出発前に選べ、9 枚のスクリーンショットで路面・白線・信号が見分けられる ②雨を選ぶと、drive-test の 40 km/h からの制動距離が晴れより長い ③ライトとワイパーを操作でき、`README.md` の操作の表に載っている ④`--self-test` が PASS
- SoT: `docs/M4.md`（新しく作る）
- progress 2026-12-25: `DESIGN.md` の制作の段階の順。対向車のライトなど、M3 の車が前提のものがある

### T-000012 M5: 教習課題・採点・振り返りを入れる

- status: `blocked`
- blockedBy: `T-000011` `user`
- pending: `T-000012-1.md`
- order: 100
- origin: `design`
- body: `DESIGN.md` の「教習モード」と「最初の完成範囲」。課題は 8 つ（発進と停止、車幅ゲート、左寄せ停止、バック駐車、縦列駐車、狭路のすれ違い、左折、右折と横断歩道）。減点の項目と配点、指示の出し方、振り返りの形は、`DESIGN.md`「未決定」の 2 で、まだ決まっていない
- acceptance: ①採点の細部の答えが `DESIGN.md` に書かれている ②課題 8 つがそれぞれ始められ、最後まで走ると結果が出る ③減点の項目ごとに、それを 1 回起こすと理由と点が一覧に載ることを確かめる self-test があり、PASS ④使った補助表示が結果に載る ⑤同じ課題をすぐやり直せる
- SoT: `DESIGN.md`、`docs/M5.md`（新しく作る）
- progress 2026-12-25: M4 の後に作る。採点の細部の決め方は user の答えを待つ

## Finished (swept to tasks-archive.md at the start of the next session)

### T-000001 文書とタスク管理の仕組みを立てる

- status: `done`
- blockedBy: `—`
- order: 0
- body: 共通の仕組みを入れた。台帳（本 file と archive）・`pending-decision/`・`docs/handoff.md`・`CLAUDE.md`・`memory/MEMORY.md`。台帳の道具は `tools/ledger.py`
- acceptance: ①`CLAUDE.md` から台帳・目録・裁定待ち・handoff・memory に辿れる ②本節が `tasks-archive.md` に移せる形で書かれている
- SoT: `docs/tasks.md`
