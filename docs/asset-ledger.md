# STEALBOUND 素材・ライブラリ台帳

新規素材は、公式配布元と同梱ライセンス、再配布可否、商用利用、Godot 4対応を確認してから適用する。
「無料」だけでは採用しない。確認できない素材は未採用として記録し、公開リポジトリ／Webミラーへ入れない。

| 素材 | 用途 | ライセンス | 再配布 | 商用 | 状態・注意 |
|---|---|---|---|---|---|
| Sky3D（TokisanGames） | 嵐の夜空・月光 | MIT（`addons/sky_3d/LICENSE.txt`同梱） | 可 | 可 | 採用済み。第三者テクスチャのライセンスも同梱確認済み |
| Explosive LLC RPG Animations GLB FREE | 主人公・敵の骨格／アニメーション基盤 | MIT | 可 | 可 | 採用済み。標準骨格の基盤 |
| Quaternius Universal Animation Library | 剣・魔法クリップ | CC0 | 可 | 可 | 採用済み。クレジット保持 |
| SimpleDungeon（Ascaron50） | 道中の壁・扉・柱・松明の原形 | ストア表記MIT、同梱ライセンスファイル無し（`assets/simple_dungeon/LICENSE.txt`に出所・ハッシュ記録） | 要再確認 | 要再確認 | 採用中だがSteam前に配布条件を再確認する |
| game-icons.net | 技・条件・ボスアイコン | CC BY 3.0 | 可（表示必須） | 可 | 採用済み。Lorc / Delapouite / Skoll / sbed / DarkZaitzev + game-icons.net をゲーム内・README・Steamで表示 |
| Vefects Zap / Free Fire VFX | 雷・炎VFXアクセント | Vefects Free EULA | 不可 | 可 | PC Forward+限定。公開リポジトリ／Webミラーから除外（Webプリセットのexclude_filterでも除外） |
| Mixamo | 将来のアニメーション取り込み口 | Adobe規約 | 生ファイル不可 | 可 | 実素材未取得。ローカル取り込み口のみ、公開物へ入れない |
| KayKit（CC0候補） | 敵モデル候補 | CC0表記 | 可 | 可 | 取得が実行リスク検査で停止。迂回しない |
| Quaternius Ultimate Monsters | 敵モデル候補 | CC0 | 可 | 可 | 明るく様式化され現行アートディレクションに合わず未適用 |

## 標準形（量産・差し替えのため）

- 入力: `scripts/input_setup.gd` に集約。実入力（キー／マウス／タッチ）で検証する。
- 敵データ: `EnemyData` の素体×スキル核×行動パターン×ランク補正。新しい敵は、既存と違う動詞か違う見た目の格のどちらかを必ず持つ。
- 状態機械・アニメーション名: 標準骨格（SkeletonProfileHumanoid互換30骨）と共有クリップ名で統一し、モデル差し替えでアニメーションを再利用する。
- VFX: テレグラフ／レーンは `MeshKit.telegraph_mat` / `lane_mat` の共通シェーダー言語。平坦な色面の円盤・板は新規に作らない。
- UI: アイコン＋ピップ中心、文字は最小限。条件の事前開示と詳細トグルは維持する。
- テスト: `tests/run_tests.gd`。件数は品質根拠にしない。固定構図撮影と画素統計（暗部比率・暖色ウォッシュ・属性色・白飛び）で絵を判定する。
- クレジット: 本台帳とREADME、ゲーム内表示を一致させる。
