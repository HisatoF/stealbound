# STEALBOUND 素材・ライブラリ台帳

新規素材は、まず共通台帳 `~/workspace/godot-shared/ASSET-REGISTRY.md` を引き、
ライセンス・再配布・商用可否の共通事実を確認する。未登録なら公式配布元と
同梱ライセンス、Godot 4対応を確認し、結果を共通台帳へ追記してから、
本台帳でSTEALBOUNDの世界観への採用可否を判定する。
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

## 第21回調査候補（未採用・適用前に同梱ライセンス目視必須）

| 素材 | 用途 | ライセンス表記 | 状態・注意 |
|---|---|---|---|
| Phantom Camera 0.12.1.1 | カメラ追従／ロックオン／奪取寄り | MIT（Asset Library表記） | 候補。pre-1.0のため版固定＋自前CameraRigファサード経由。Web Compatibility書き出し確認後に判断 |
| Godot State Charts v0.22.5 | プレイヤー／ボス状態機械 | MIT（Asset Store表記） | 候補。まずボス1体で試行し、イベント名レジストリで標準化 |
| Quaternius Universal Animation Library 2 Standard | 戦闘クリップ追加 | CC0 | 候補。既存UAL1と同一リグ。必要クリップだけ標準名へ改名して取り込む |
| Poly Haven / ambientCG | 石・金属・布PBR、デカール | CC0 | 候補。生使いせず紺寄せ再塗装、normal/roughness/AO中心、1K〜2K上限 |
| Kenney Input Prompts | パッド／キー表示 | CC0 | 候補。表示だけ差し替え、入力集約は `input_setup.gd` を維持 |
| GUT 9.6.1 | ロジックテスト標準化 | MIT | 候補。固定構図撮影＋画素統計は置き換えず併存 |
| LimboAI / Beehave | 敵AI | MIT | 将来候補。同一アクターへ二重導入しない |
| Darkplates / Oathfall 無料素材 | ダークファンタジーモデル | 再共有禁止 | 不採用。見た目が合っても公開リポジトリ運用と衝突 |
| LaFAN1 / Bandai Namco Motion Dataset | モーション | CC BY-NC系 | 不採用。商用不可 |
| GPL/AGPLアドオン・シェーダー | 各種 | GPL/AGPL | 不採用。Steam商用＋公開リポジトリと両立しない |

標準化ゲート: 版固定、公式配布元URL、同梱LICENSE目視、ハッシュ、対応Godot版、Windows Forward+とWeb Compatibility両方の書き出しスモークを台帳へ記録してから採用する。シルエット改善は外部完成モデルの丸ごと採用ではなく、標準骨格＋自前識別子シェル（`scripts/silhouette_kit.gd`）を本線とする。

## 造形水準ゲート（2026-12-06）

様式化した中密度造形が基準。主人公30k〜60k tris、ボス50k〜100k、
雑魚5k〜15k、LOD2段。テクスチャは主人公／ボス2K、雑魚1K、
環境タイル2K、法線必須。厚塗りダークファンタジーの色面・属性色
発光・強いシルエット優先。フリーアセットはライセンスに加え、
この水準に合うか／リトポ・再テクスチャで合わせられるかで判定し、
ローポリそのまま・写実そのままは採用しない。

## 第22回

新規フリー素材の採用なし。BGM・環境音はコード合成、最終ボスと造形密度追加は自前識別子キット。共通台帳 `~/workspace/godot-shared/ASSET-REGISTRY.md` の判定（公式配布元・同梱ライセンス・再配布・商用・様式化中密度への適合）を維持する。
