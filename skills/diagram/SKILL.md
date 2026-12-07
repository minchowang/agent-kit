---
name: diagram
description: 飞书/Lark 可编辑画板适配与统一色板出图：将 Mermaid、PlantUML 或画板 DSL 发布为 Lark 可编辑画板并做节点/预览校验，或按统一色板渲染 SVG/PNG（泳道图、血缘图、架构图）。纯本地 Markdown 的通用 Mermaid 绘图优先交由社区 mermaid-diagram skill。
license: MIT
metadata:
  version: "1.0.0"
---

# 技术画图与画板发布

<!-- agent-kit:skill -->

## 何时使用

- 需要把 Mermaid、PlantUML 或画板 DSL 发布为 **Lark / 飞书文档的可编辑画板**，并做 PlantUML 预检、节点回读与预览核对。
- 需要按统一色板把 `.mmd` / `.svg` 渲染为可交付的 `.svg` / `.png`（如正式泳道图、数据血缘图、架构图）。

## 何时不用

只需在本地 Markdown 文档里画通用 Mermaid 图时，直接用社区的 `mermaid-diagram` skill；只需文字或简单表格就能说清时不用画图；统计报表走取数/BI 工具。

## 包内资源（100% 自包含）

所有路径相对于本 skill 目录（`SKILL_ROOT`）：

- `references/guide.md`：格式选型、画法、统一样式类、泳道图与血缘图规范
- `references/lark.md`：Lark 可编辑画板写入、节点回读与预览核对
- `scripts/render.py`：按统一色板渲染 `.mmd` / `.svg` 为 `.svg` 与 `.png`
- `scripts/check-plantuml.sh`：Lark 发布前 PlantUML 语法与字体预检
- `assets/`：`mermaid.json`、`style.css`、`skeleton.svg`、`whiteboard.json`

## 步骤

1. **先读规范**：读 `references/guide.md`，确定采用 ASCII、Mermaid、PlantUML 还是 SVG。
2. **只画已核实的关系**：每条连线对应真实代码、配置、表或接口证据；未实现部分标「计划」。单图只放一个视角，节点超过 15 个拆成多张并用同名节点串起来。
3. **严守统一样式**：
   - Mermaid 不写 `%%{init}%%`，节点分类只用 `references/guide.md` 规定的 `classDef`。
   - 手写 SVG 从 `assets/skeleton.svg` 起步，只写几何与类名，不写行内 `style` 或色板外颜色。
4. **渲染与自检**：
   ```bash
   python3 <SKILL_ROOT>/scripts/render.py <图文件或目录>
   ```
   导出后检查文字是否截断或重叠、箭头方向与图例是否完整。
5. **发布到 Lark 画板（仅在用户要求时执行）**：
   - 读 `references/lark.md`；发布 PlantUML 前先跑 `bash <SKILL_ROOT>/scripts/check-plantuml.sh <file.puml>`。
   - 覆盖已有画板或写入目标文档前先向用户确认；写入后导出节点与预览图核对，确保没有退化成不可编辑图片。

## 可验证输出

1. 源文件与导出产物路径（`.mmd` / `.puml` / `.svg` / `.png`）。
2. 实际执行的渲染与检查命令及结果；缺少本地渲染器（如 `mmdc` / `rsvg-convert`）时明写未验证。
3. 若涉及 Lark 发布，附文档链接与导出核对结果；未发布时写明「未发布到外部文档」。
