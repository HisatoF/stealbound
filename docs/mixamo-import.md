# Mixamo 取り込み口（iteration17・将来用）

Mixamo のアニメーションを将来 STEALBOUND に取り込むための**入り口だけ**を先に用意したもの。
現時点でゲーム本体はこれらのファイルを一切読み込まない。実 Mixamo 素材での検証もまだ行っていない
（検証は自作フィクスチャのみ。後述）。

## ライセンスと置き場所（最重要）

- Mixamo 素材はゲームへの組み込み自体は認められているが、**生ファイルの再配布は不可**。
  本プロジェクトでは安全側に倒し、**ダウンロードした生ファイルも、変換済み GLB もローカル限定**とする。
- したがって Mixamo 由来のファイル（生・変換済みとも）を
  **公開 GitHub リポジトリにも、Web ミラー（`docs/` の Pages 配信）にも絶対に入れない**。
  Steam 向けビルドへ組み込むかどうかは、実際に組み込む iteration で別途判断する
  （その際もダウンロード時点の Mixamo 利用規約を再確認すること）。
- 投入先は gitignore 済みの `assets/mixamo_incoming/` のみ。追跡されるのは空の `.gitkeep` だけ。
- 変換スクリプトは、出力先が `assets/mixamo_incoming/` 配下か `/tmp` でない場合に
  エラーで止まる（`--allow-any-output` で明示的に上書き可能だが、通常使わない）。
- 素材の取得は自分の Adobe アカウントから公式にダウンロードすること。
  無許可ミラー等からの取得はしない。

```
assets/mixamo_incoming/          # gitignore 済み（.gitkeep のみ追跡）
  slash.fbx                      # ← ダウンロードした生ファイルをここへ
  converted/
    slash.glb                    # ← 変換結果（これもローカル限定）
```

## ダウンロード時の推奨設定（未検証・一般的な前提）

- 形式: FBX Binary（または glTF）。フレームレート 30 fps。
- スキン: アニメーションだけ欲しい場合は「Without Skin」。
  キャラクター付き（With Skin）でも変換は通る想定だが、指ボーンを既定で落とすため
  手のウェイトが欠ける。スキン付きを使う場合は `--keep-fingers` を検討すること。
- 「In Place」チェックはどちらでもよい。変換時にルートモーションを除去する（後述）。
- ファイル名はスロット名に合わせておくと管理しやすい（例: `slash.fbx`）。

## クリップスロット一覧

1 スロット = 1 ソースファイル。変換結果の GLB 内アニメーション名はスロット名そのものになる
（Blender に再 import すると `walk_Armature` のように表示されるが、それは Blender importer の
表示名で、GLB 内の名前は `walk`。フィクスチャで確認済み）。
1 ファイルに複数テイクが入っていた場合は `<slot>`、`<slot>_2`、`<slot>_3` … になる。

| スロット | 想定用途（仮） |
|---|---|
| `idle` | 待機 |
| `hover` | 浮遊待機 |
| `walk` | 歩行 |
| `run` | 走行 |
| `slash` | 斬撃 |
| `sweep` | 薙ぎ払い |
| `thrust` | 突き |
| `slam` | 叩きつけ |
| `bash` | 盾殴り等 |
| `shove` | 押し出し |
| `cast` | 詠唱 |
| `throw` | 投擲 |
| `charge_windup` | 突進の予備動作 |
| `charge` | 突進 |
| `leap` | 跳躍 |
| `hit` | 被弾（小） |
| `stagger` | よろけ |
| `down` | ダウン |
| `getup` | 起き上がり |
| `roar` | 咆哮 |
| `death` | 死亡 |

スロットを増やす場合は `tools/blender/import_mixamo.py` の `SLOTS` とこの表の両方に追加する。

## 骨格対応表（mixamorig:\* → STEALBOUND 標準骨格 22 本）

| Mixamo（`mixamorig:` 接頭辞を除く） | 標準骨格 |
|---|---|
| （なし。変換時に追加） | `Root` |
| `Hips` | `Hips` |
| `Spine` | `Spine` |
| `Spine1` | —（`Chest` に統合。下記） |
| `Spine2` | `Chest` |
| `Neck` | `Neck` |
| `Head` | `Head` |
| `LeftShoulder` / `RightShoulder` | `LeftShoulder` / `RightShoulder` |
| `LeftArm` / `RightArm` | `LeftUpperArm` / `RightUpperArm` |
| `LeftForeArm` / `RightForeArm` | `LeftLowerArm` / `RightLowerArm` |
| `LeftHand` / `RightHand` | `LeftHand` / `RightHand` |
| `LeftUpLeg` / `RightUpLeg` | `LeftUpperLeg` / `RightUpperLeg` |
| `LeftLeg` / `RightLeg` | `LeftLowerLeg` / `RightLowerLeg` |
| `LeftFoot` / `RightFoot` | `LeftFoot` / `RightFoot` |
| `LeftToeBase` / `RightToeBase` | `LeftToes` / `RightToes` |

- 標準骨格は `Root, Hips, Spine, Chest, Neck, Head` ＋ 左右それぞれ
  `Shoulder, UpperArm, LowerArm, Hand, UpperLeg, LowerLeg, Foot, Toes` の計 22 本。
- Mixamo は背骨が `Spine / Spine1 / Spine2` の 3 本、標準骨格は `Spine / Chest` の 2 本。
  `Spine1` は削除するが、その動きはベイク（下記）によって `Chest` の姿勢に折り込まれるため失われない。
  `Spine2` が無いリグでは `Spine1` がそのまま `Chest` になる。
- 指ボーン（`LeftHandThumb1` 等）と末端ボーン（`HeadTop_End`、`Toe_End`、FBX の leaf `*_end`）は
  既定で削除する。指は `--keep-fingers` で残せる（接頭辞を外した名前になる）。
- 対応表に無い未知のボーンは、接頭辞を外して残す（スキン付き小道具等を壊さないため）。
  `--prune-extra` で落とすこともできる。
- `mixamorig:Hips` のようにコロン付きでも、`mixamorigHips` のようにコロン無しでも受ける。
- スキンメッシュが付いていれば一緒に変換し、頂点グループ名も同じ対応で改名する。
  `--no-mesh` で骨格＋アニメーションのみにできる。

## 変換の仕組みとルートモーション除去

`tools/blender/import_mixamo.py` は、入力の全アクションをフレーム単位でサンプリングし、
骨格を標準名に組み替えたうえで、サンプリングした姿勢を新しいアクションとしてベイクし直す。
fcurve の単純な改名ではなくベイク方式なのは、上記の `Spine1` 統合と指・末端ボーン削除を
「子のワールド姿勢を保ったまま」行うため。

ルートモーション除去（既定 `--root-motion strip`）:

- `Hips` の水平位置（ワールド XY）を初フレームの位置に固定する。垂直（Z）はそのまま残す
  （上下動・しゃがみ・ダウン時の高さは保持）。`--pin-origin` で原点固定にもできる。
- ソースに `Root` ボーンがあって動いている場合は、その平行移動も rest 位置に固定する。
- `--root-motion keep` で除去せずそのまま残せる。
- 注意: `charge` / `leap` のような「移動そのものが技」のクリップも水平移動は消える。
  実際の移動距離・速度はゲーム側（カプセル移動）で再現する前提。垂直成分だけがクリップに残る。
- glTF/GLB 入力は秒単位の時間を 30 fps でサンプリングする（Blender 既定 24 fps で
  取り込むと 30 fps クリップが粗くなるため、import 前に 30 fps へ寄せている）。
  FBX 入力はファイル内の fps に従う。

## 使い方

Blender はこの VM では `~/workspace/tools/blender/blender`（4.2.3 LTS）。

```sh
cd ~/workspace/stealbound
B=~/workspace/tools/blender/blender

# 変換（出力は assets/mixamo_incoming/converted/slash.glb）
$B --background --python tools/blender/import_mixamo.py -- \
    --input assets/mixamo_incoming/slash.fbx --slot slash

# 変換せずに中身を確認（骨一覧・アクション・Hips の移動範囲）
$B --background --python tools/blender/import_mixamo.py -- \
    --inspect assets/mixamo_incoming/converted/slash.glb
```

主なオプション: `--output`、`--root-motion strip|keep`、`--pin-origin`、
`--keep-fingers`、`--prune-extra`、`--no-mesh`、`--allow-any-output`。
詳細は `--help`（`--` の後ろに付ける）。

## フィクスチャによる検証（実 Mixamo 素材は不使用）

`tools/blender/make_mixamo_fixture.py` は、Mixamo の**骨名だけ**を借りた自作の棒骨格＋
歩行風クリップ（Hips が水平に 1.5 m 移動し、上下動と `Spine1` の捻りを含む）を生成する。
Adobe/Mixamo の素材は一切含まない。生成物もバイナリなので gitignore 先か `/tmp` に置く。

```sh
$B --background --python tools/blender/make_mixamo_fixture.py            # FBX 版
$B --background --python tools/blender/make_mixamo_fixture.py -- --format glb
$B --background --python tools/blender/import_mixamo.py -- \
    --input assets/mixamo_incoming/fixture_walk.fbx --slot walk
$B --background --python tools/blender/import_mixamo.py -- \
    --inspect assets/mixamo_incoming/converted/walk.glb
```

2026-12-06 に実施した検証結果（Blender 4.2.3）:

- FBX フィクスチャ（34 骨、leaf ボーン込み）→ `converted/walk.glb`:
  骨は標準 22 本ちょうど、`mixamorig:` 残りなし、標準骨の欠けなし。
  `Spine1` は `Chest` に統合、指・末端 12 骨を削除、`Root` を追加。
- ルートモーション: Hips の水平移動 1.500 m を除去し、変換後 GLB を再 import して
  Hips ワールド X/Y が全フレーム 0.0000（固定）であることを確認。
  垂直は Z 0.950〜1.050 m の上下動が保持された。
- `Spine1` 統合: フィクスチャでは `Spine`/`Spine2` を静止させ `Spine1` だけ捻った（振幅 0.35 rad）。
  変換後 `Chest` のワールド回転の振れは 0.348 rad で、捻りが折り込まれていることを確認。
- GLB フィクスチャ経路も同様に変換でき、31 フレーム・1.000 秒・水平移動 1.500 m 除去を確認。
- 頂点グループ改名（`mixamorig:LeftArm` → `LeftUpperArm`）を確認。
- ガード: 未知スロットはエラー、`models/` への出力は拒否されることを確認。
- `--keep-fingers --root-motion keep` で指 4 骨が残り、水平移動が保持されることを確認。

## 未検証点（実 Mixamo 素材が無いため）

- 実 Mixamo FBX の軸・スケール（cm 単位、Y-up 等）のバリエーション。フィクスチャ FBX は
  Blender 自身の書き出しなので、Adobe 側 FBX と細部が異なる可能性がある。
- With Skin（キャラクター付き）ダウンロード時のメッシュ・ウェイトの扱い
  （指ウェイト欠落の見た目、テクスチャの同梱可否など）。
- 複数テイク入りファイルでのアクション命名（`<slot>_2` 等）の実挙動。
- 変換済み GLB を Godot に取り込んだ際の向き・スケール・ループ設定、
  および敵リグへのリターゲット方法（ゲーム側の組み込みは未着手）。
- `charge` / `leap` / `down` / `death` 等、水平移動や接地が意味を持つクリップで
  「水平固定＋垂直保持」が見た目として妥当かどうか。
- Mixamo 側の骨名バリエーション（キャラクターによっては追加骨がある等）。

## 将来の組み込み方針（案・未実装）

- Vefects パックと同じく「ローカルにファイルがあれば使い、無ければ従来動作」の
  existence-guarded な読み込みにし、公開 repo / Web ミラーでは従来のアニメーションで
  動く形が無難。組み込み時に改めて判断する。
