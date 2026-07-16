# 自定义角色

本目录控制宠物外观，启动时按优先级加载：

1. `character.tscn` — Godot 场景（当前默认：KayKit Knight）
2. `pet.glb` / `pet.gltf` — 带动画的 glTF

都不存在时使用内置占位小人。

## 动画命名

脚本按别名自动匹配（见 `scripts/pet.gd` 顶部常量）：

- **待机**：`idle` / `Idle` / `Unarmed_Idle`
- **点击反馈**：`react` / `Cheer` / `Interact` / `Jump_Full_Short`
- **打盹**（可选）：`Sit_Floor_Down` → `Sit_Floor_Idle` → `Sit_Floor_StandUp`（或 `Lie_*`）

只要有待机动画即可正常工作，其余缺省时自动降级（点击反馈退化为弹跳）。

## 尺寸建议

- 角色高约 **1.2～1.8** 单位，脚底在原点 `(0,0,0)`，面向 +Z
- 偏大/偏小时在 `character.tscn` 外层 Node3D 调整 `scale`

## 许可要求

- 只放入你拥有或已获授权的素材
- 推荐 CC0 资源：[KayKit](https://kaylousberg.itch.io/) / [Kenney](https://kenney.nl/) / [Quaternius](https://quaternius.com/)
- 默认 Knight 模型的许可信息见 `ATTRIBUTION.md`
