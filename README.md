# Desktop Pet（Godot 4）

一个开源的 **3D 桌面陪伴宠物**：透明置顶窗、拖拽移动、点击互动、系统托盘、鼠标穿透、LLM 对话气泡。

- 代码：**MIT**（见 `LICENSE`）
- 默认角色：[KayKit Adventurers — Knight](https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0)，**CC0** 公有领域（见 `assets/character/ATTRIBUTION.md`）

## 功能

- 无边框透明窗口，始终置顶，可拖到桌面任意位置
- 点击角色触发欢呼动画；空闲一段时间会坐下打盹，鼠标靠近自动起身
- 角色跟随鼠标视线转头
- 可选鼠标点击穿透：只有角色区域可点，空白处穿透到桌面
- 系统托盘菜单：显示/隐藏、置顶、穿透、对话、设置、退出
- 内置 OpenAI 兼容 LLM 客户端（Ollama / LM Studio / 云端 API），回复显示在角色头顶气泡

## 环境

- [Godot 4.x](https://godotengine.org/)（4.7 验证通过），无需其他依赖

## 运行

```powershell
git clone <本仓库>
cd desktop-pet
godot --path .
```

首次启动会自动导入资源。

## 操作

| 操作 | 效果 |
|------|------|
| 左键单击角色 | 欢呼（react 动画） |
| 左键拖拽 | 移动窗口 |
| 右键 / Esc | 藏到系统托盘 |
| 右键托盘图标 | 打开菜单 |
| 空闲约 25 秒 | 坐下打盹，鼠标靠近或点击起身 |

## LLM 对话（可选）

托盘 → **LLM 设置…**，选择预设并保存：

| 预设 | Base URL | 说明 |
|------|----------|------|
| Ollama | `http://127.0.0.1:11434/v1` | 本地，无需 Key |
| LM Studio | `http://127.0.0.1:1234/v1` | 本地，需开启 Local Server |
| OpenAI | `https://api.openai.com/v1` | 需 API Key |

兼容任何 OpenAI Chat Completions 端点（DeepSeek、vLLM、OneAPI 等）。
配置保存在项目根目录 `llm_config.cfg`（已加入 `.gitignore`，不会提交 API Key）。

配置好后：托盘 → **对话…** → 输入并发送，回复出现在角色上方气泡。

## 目录结构

```
desktop-pet/
├── project.godot
├── LICENSE                  # MIT（代码）
├── scenes/
│   ├── main.tscn            # 主场景：相机、灯光、宠物
│   ├── chat_overlay.tscn    # 气泡 + 输入框
│   └── llm_settings_panel.tscn
├── scripts/
│   ├── main.gd              # 窗口、托盘、穿透、拖拽
│   ├── pet.gd               # 角色加载、动画状态、看鼠标
│   ├── pet_llm.gd           # Autoload：LLM 请求与历史
│   ├── llm_config.gd        # 配置读写
│   ├── llm_settings_panel.gd
│   └── chat_overlay.gd
├── addons/kaykit_adventurers/  # CC0 角色模型
└── assets/character/           # 换角入口 + 许可声明
```

## 更换角色

把带动画的 `pet.glb` 放入 `assets/character/`（并移除 `character.tscn`），或自建 `character.tscn`。

动画名支持别名匹配：

| 用途 | 识别的动画名 |
|------|--------------|
| 待机 | `idle` `Idle` `Unarmed_Idle` |
| 点击反馈 | `react` `Cheer` `Interact` `Jump_Full_Short` |
| 打盹（可选） | `Sit_Floor_Down` / `Sit_Floor_Idle` / `Sit_Floor_StandUp`、`Lie_*` |

没有匹配动画时使用内置弹跳作为点击反馈。详见 `assets/character/README.md`。

## 已知限制

- 托盘与穿透基于 Godot `StatusIndicator` / `window_set_mouse_passthrough`，仅在 **Windows / macOS** 可用
- 多显示器且缩放比例不同的 Windows 系统上，托盘菜单位置可能偏移（上游已知问题）

## 许可

- 代码：MIT
- Knight 模型：CC0 1.0（Kay Lousberg）
- 请勿向本仓库提交任何未授权的商业游戏资源
