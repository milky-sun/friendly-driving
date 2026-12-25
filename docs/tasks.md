# Task ledger

> **The source of truth for the state and dependencies of tasks.** Todos in a conversation disappear with the session.
> Finished tasks move to [`tasks-archive.md`](tasks-archive.md).

## Format

- id-width: 6
- Fields, states and rules: [`ledger-format.md`](ledger-format.md). Use `python3 tools/ledger.py`.

---

## Active tasks

### T-000003 この repo で commit するときの名前・メール・署名を決めて設定する

- status: `done`
- blockedBy: `—`
- order: 10
- origin: `found`
- body: この機械では、この repo の commit の名前とメールが設定されていない。`run-tasks` などが commit すると、止まるか、機械のログイン名とホスト名から作った名前が入る。repo は公開なので、入った名前はそのまま公開される。雛形を合わせたときは、直前の commit（98aaf62）と同じ値を commit の命令ごとに渡した。もう 1 つ、この機械の全体の設定で署名が有効なので、手元の commit には GPG 署名が付く（以前の commit には無い）
- acceptance: ①問いの答えが本タスクに書かれている ②`git config user.name` と `git config user.email` が、決めた値を返す（値は file や報告に書かない） ③設定の後の commit 1 つで、名前・メール・署名の有無が決めた通りになっている
- SoT: `.git/config`（git には入らない）
- progress 2026-12-25: どの名前とメールを設定するか、署名を付けるか
- note 2026-12-26: 現状の確認（設定は変えていない）: この repo の .git/config に名前とメールがあり、直前の commit と同じ値。commit.gpgsign は .git/config で false。fca6998 以降の commit 8 つは署名なし。署名しない・名前は repo ごとに置く、は ~/ClaudeWork/CLAUDE.md の user 指示（2026-12-25）にある。受け入れ条件②③は満たしている見込み。閉じてよいかを user に確かめる
- note 2026-12-26: 裁定（user、2026-12-26）: 名前・メールは設定済み、署名は off なので、閉じてよい。理由: 選択肢 1 と「署名しない」の形で既に動いていて、以前の commit と名前がそろい、公開の repo に署名鍵の番号も出ない
- progress 2026-12-26: 名前・メールは設定済み、署名なしで、閉じてよい
- result 2026-12-26: 問いの答えを上に記録した。git config user.name・user.email は値を返し、直近の commit 10 件の作者と同じ。commit.gpgsign は false。設定の後の commit（50d2155 など）は名前・メールが一致し、署名なし。その後、同じ日に名前とメールを変えた: それまでのメールは GitHub が push を拒んだ（非公開のメールの保護）ため、user が ~/ClaudeWork/CLAUDE.md に書いた、この tree のアカウントと noreply のメールにした。台帳に裁定を記録した commit から新しい値で、それより前の push 済みの commit は元のまま

### T-000004 この先のコードを誰がどこで書くかを決める

- status: `done`
- blockedBy: `—`
- order: 20
- origin: `design`
- body: `DESIGN.md`「未決定」の 1。担当 Agent が主担当で作るか、外部の Agent に頼むかが、2026-12-12 から user の決定待ちのまま。担当 Agent は別の環境から GitHub へ直接 push しており、手元で `run-tasks` を動かすと、同じ main と同じ台帳を 2 か所から変えることになる
- acceptance: ①誰がどこで実装し、台帳をどちらが変えるかの答えが本タスクに書かれている ②`CLAUDE.md` の「Rules of this project only」にその分担が書かれている
- SoT: `CLAUDE.md`
- progress 2026-12-25: 実装の担当と、台帳を変える環境
- note 2026-12-26: 裁定（user、2026-12-26）: 選択肢 1。M3 以降は、担当 Agent が別の環境で続けて実装し、台帳も担当 Agent が変える。手元は、実機の確認と、user が頼んだ作業だけ。理由: M1・M2 と同じ、実績のある形で、同じものを 2 か所から変えることが起きない。担当 Agent が始める前にすること: clone した folder で python3 tools/setup.py を実行する
- progress 2026-12-26: 選択肢 1: 担当 Agent が別の環境で実装し、台帳も変える
- result 2026-12-26: 分担を上の裁定と CLAUDE.md の Rules of this project only に書いた。DESIGN.md は「未決定」から外し、「決まっていること」に移した

### T-000006 display_calibration.json に個人の画面の値が入り、差分が出続けるのを無くす

- status: `open`
- blockedBy: `—`
- order: 40
- origin: `user`
- body: `data/display_calibration.json` は git で追跡していて、sim が個人の画面に合わせた値（画面の高さ、目までの距離、視野モード、シートの位置、ミラーの角度と大きさ）をここに保存する。`scripts/main.gd` では `_ready()` が `load_json("res://data/display_calibration.json")` で読み、`_save_display_cfg()` が同じ file に全体を書き戻す。書き戻しは G・I/K・U/J・B・ミラーの角度・校正パネルの操作のたびに起きる。そのため、sim を使うだけで差分が出続け、気付かずに commit すると個人の値が公開の repo に入る。担当 Agent からの引き継ぎ: commit の対象にするか判断してほしい。直すには `scripts/main.gd` の変更が要る。それまで、この file は commit も戻しもしない
- acceptance: ①問いの答えが本タスクに書かれている ②sim で G・I・ミラーの角度・校正パネルを 1 回ずつ操作して終えた後、`git status --short` に `data/` の行が出ない ③起動し直すと、操作した値が残っている ④個人の値の file が無い clone で起動すると、追跡している既定値で動く ⑤`--self-test` が PASS ⑥手元にある user の今の値が、新しい置き場所に移っている
- SoT: `scripts/main.gd`、`docs/vision.md`
- progress 2026-12-25: 個人の値を git に入れるか、どこに保存するか
- note 2026-12-26: 裁定（user、2026-12-26）: 選択肢 1。追跡する data/display_calibration.json は既定値だけにし、個人の値は git に入らない data/display_calibration.local.json に保存する。起動時は既定値を読み、個人の file があれば上書きする。理由: 差分が出続けることと、個人の値の公開の両方が無くなり、変える所が最も少ない。次にすること: 担当 Agent が実装する（scripts/main.gd の読み書き、.gitignore、docs/vision.md・README.md の説明、受け入れ条件②〜⑤）。手元では始めない（T-000004 の裁定）
- note 2026-12-26: 受け入れ条件⑥の前提が変わった: 手元の data/display_calibration.json は今 HEAD と同じで、移す差分は無い。2026-12-25 に origin を取り込む前に stash へ退避した差分が、作業 folder に戻っていない。既定値と違っていたのは視野モードの選択だけ。実装の後、user が手元の sim で G を押して選び直し、起動し直しても残ることを見れば⑥とする
- progress 2026-12-26: 選択肢 1: 個人の値は git に入らない .local.json に分ける

### T-000007 車体の外装 assets/sienta_class.glb の置き場所と、再生成の手順を決める

- status: `blocked`
- blockedBy: `env`
- order: 50
- origin: `user`
- body: `assets/sienta_class.glb` は手元に無く、git の履歴にも無い（追跡しているのは元の `sienta_class.sculta`、それを作る `gen_sienta_class.py`、`sienta_class.glb.import`）。担当 Agent からの引き継ぎ: バイナリで、接続経由では push できなかった。 再生成の手順は `assets/README.md` にある。ただし Sculta（この repo の外の道具）を build した実行 file が前提で、どこから取るか・どの版かは書かれていない。手元には Sculta が無い。 GLB が無いとき（`scripts/main.gd` の `_attach_sculta_exterior()` を読んだ範囲。動かして確かめてはいない）: `load()` が null を返し、「sienta_class.glb failed to load; keeping box body」の警告を出して、以前の箱の車体のまま動く。`--no-glb` を付けたときと同じ見た目で、挙動・衝突・室内には関わらない。Godot 自身のエラーの行も出る見込み。 ついでに確かめること: `assets/README.md` は `sienta_class.glb.import` を「git に入らない」と書いているが、実際は追跡されている
- acceptance: ①置き場所の答えが本タスクに書かれている ②新しい clone から、`assets/README.md` の手順だけで `assets/sienta_class.glb` が用意できる（道具の入手先と版を含む） ③その clone で起動すると「Sculta exterior attached: …」の行が出て、上の警告が出ない ④GLB を外した clone で `--self-test` が PASS
- SoT: `assets/README.md`
- progress 2026-12-25: GLB の置き場所と、GLB・Sculta の受け取り方
- note 2026-12-26: 裁定（user、2026-12-26）: 選択肢 1。GLB を持っている環境から受け取り、手元から普通の file として commit する。理由: 作る道具（Sculta）が repo の外にあるので、出来上がりも持つほうが確実に動く。次にすること: ①担当 Agent が sienta_class.glb を user に渡し、Sculta の入手先と版（commit）を assets/README.md に書く ②user が file を手元の assets/ に置く ③手元の Agent が大きさを見て（数十 MB を超えるなら commit せず、Release に置く案を user に聞き直す）、commit し、受け入れ条件②〜④を確かめる
- progress 2026-12-26: 選択肢 1: GLB を受け取り、手元から commit する
- progress 2026-12-26: 手元に GLB の file が無い。持っている環境から user が受け取るのを待つ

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
- note 2026-12-26: user（2026-12-26）: 運転の感触は「また今度作業者に伝えます」。答えはまだ無いので、問いの file を残して待つ

### T-000010 M3: ほかの車・歩行者・自転車・踏切の列車を入れる

- status: `open`
- blockedBy: `—`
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
- body: `DESIGN.md` の「教習モード」と「最初の完成範囲」。課題は 8 つ（発進と停止、車幅ゲート、左寄せ停止、バック駐車、縦列駐車、狭路のすれ違い、左折、右折と横断歩道）。減点の項目と配点、指示の出し方、振り返りの形は、`DESIGN.md`「未決定」の「課題と採点の細部」で、まだ決まっていない
- acceptance: ①採点の細部の答えが `DESIGN.md` に書かれている ②課題 8 つがそれぞれ始められ、最後まで走ると結果が出る ③減点の項目ごとに、それを 1 回起こすと理由と点が一覧に載ることを確かめる self-test があり、PASS ④使った補助表示が結果に載る ⑤同じ課題をすぐやり直せる
- SoT: `DESIGN.md`、`docs/M5.md`（新しく作る）
- progress 2026-12-25: M4 の後に作る。採点の細部の決め方は user の答えを待つ
- note 2026-12-26: user（2026-12-26）: 採点の細部は「また今度作業者に伝えます」。答えはまだ無いので、問いの file を残して待つ

### T-000013 ABS作動をHUDに表示する

- status: `done`
- blockedBy: `—`
- order: 65
- origin: `found`
- body: vehicle_model.gdのabs_activeは実装済みだがmain.gd未配線。ABS作動中にHUDへ表示する
- acceptance: ①湿路面で急踏+BASするとABS表示が出る ②乾路面通常制動では出ない ③--self-test PASS
- SoT: scripts/main.gd
- result 2026-12-26: HUD のギア表示の右に「ABS作動」を追加（model.abs_active で点灯、消灯時も枠は同じ大きさ）。Godot 4.3 headless: self-test PASS（新しい確認: アスファルト湿・急ブレーキ 60 km/h で 258 フレーム中 221 点灯、乾・通常で 153 中 0、停止後は消灯）、drive-test PASS（接触 0）、cargo 12 passed、verify.py FAILURES none。画面は --abs-indicator（QA 用）の点灯と通常の消灯をスクリーンショットで確認。人が運転しての確認はしていない

### T-000014 雨天の水深water_depth_mmを天候側から設定する

- status: `blocked`
- blockedBy: `T-000011`
- order: 95
- origin: `found`
- body: physics.mdのwater_depth_mmは用意済み（既定0.5mm）。M4天候実装時に雨の強さから設定する配線
- acceptance: ①雨選択でwater_depth_mmが0.5mm超になる ②drive-test 40km/h制動距離が晴れより長い ③--self-test PASS
- SoT: docs/physics.md
- progress 2026-12-26: 雨を選ぶ仕組み（M4）が無いと、受け入れ条件①「雨選択で」を確かめられない。M4 の中で配線する

### T-000015 タイヤ温度tire_temp_cの冷間スタートを課題化する

- status: `blocked`
- blockedBy: `user`
- pending: `T-000015-1.md`
- order: 66
- origin: `found`
- body: tire_temp_c実装済み（初期40°C予熱）。冷間スタート時のμ低下を体験できる設定/課題にするか検討
- acceptance: ①冷間（5°C以下）開始で制動距離が予熱時より長いことをdrive-testで確認 ②READMEに記載
- SoT: docs/physics.md
- progress 2026-12-26: 入れるか、どう選ばせるか、どの条件で違いが出ればよいか。今のモデルでは乾いた路面の 5°C で制動距離が変わらない（実測は問いの file）
- note 2026-12-26: user（2026-12-26）: 冷えたタイヤの扱いは「また今度作業者に伝えます」。答えはまだ無いので、問いの file を残して待つ

### T-000016 docs/review-profile.md の 6 項目を記入する（user の作業）

- status: `blocked`
- blockedBy: `user`
- pending: `T-000016-1.md`
- order: 30
- origin: `user`
- body: `docs/review-profile.md` は、作ったものを別の Agent がレビューするとき（`round-review`）の前提を書く file で、表の Value の欄 6 つが空のまま。空の間はレビューを始められない決まりなので、M1・M2 も今後の M3 も、別の Agent のレビューを受けていない。することは、下の案を読み、そのまま、または直して、同じ順で Value の欄に書くこと（表なので、1 項目を 1 行で書く）。自分で書かずに「案のとおり」「3 だけこう直す」と Agent に答えてもよく、その場合は Agent が書き写す。以下は Agent の案で、user の決定ではない
  1. Premises（誰が・どの機械で使い、何が起きないか）の案: 使うのは user 1 人。Mac（Apple Silicon）の Godot 4.3 で、手元で起動する。通信・アカウント・複数人の同時利用は無く、アプリの配布もまだしない。branch は main だけで、担当 Agent が別の環境から直接 push する。repo は公開で、誰でも読める
  2. Kinds of harm that count（害と数えるもの）の案: ①実車と違う感覚や手順を覚えさせる誤り（寸法・視角・ミラー・曲がり方・制動・信号や標識や交通ルール） ②Godot 側と `verification/` の計算、または `data/cars/` の値との食い違い ③起動しない、途中で止まる、操作が効かない ④接触・信号などの判定の誤り（起きたのに出ない、起きていないのに出る） ⑤個人の値・名前・秘密情報が公開の repo に入る ⑥テストが、壊れているのに PASS する
  3. Things that do not count（数えないもの）の案: 文言・書式・命名の好み、文書の日本語と英語の混在、見た目の粗さ（箱の建物、車体の形の細部）、推定と明記してある値が推定であること、`DESIGN.md` の「やらないこと」と、まだ作っていない段階（M3〜M5）の機能が無いこと、遊びにくさ（実車どおりの難しさ）
  4. How to run the tests（テストの動かし方）の案: `verification/` で `cargo test`。project の folder で `python3 verification/python/verify.py`、`godot --headless --path . -- --self-test`、`godot --headless --path . -- --drive-test`。この Mac では `godot` の代わりに `/Applications/Godot.app/Contents/MacOS/Godot` と打つ
  5. What a review cannot see here（ここでは見えないもの）の案: 人が運転した感触（ハンドル・ブレーキ・坂道）、実際の画面での見え方と酔いやすさ、実車との比較。GLB の車体（T-000007 が終わるまで手元に無い）
  6. Language of the findings（指摘の言語）の案: 日本語
- acceptance: ①`docs/review-profile.md` の表の 6 項目すべての Value の欄が埋まっている（当てはまるものが無い項目は `none`） ②値は user が決めたもの（案をそのまま使うと答えた場合を含む）で、そのことが本タスクに書かれている ③commit して `origin/main` へ push されている
- SoT: docs/review-profile.md
- progress 2026-12-26: 6 項目の値。案は本文にある

## Finished (swept to tasks-archive.md at the start of the next session)
