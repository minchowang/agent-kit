---
name: diagram
description: 技术画图与协作画板发布：绘制架构图、流程图、时序图、状态图、泳道图、数据血缘图、ER 图和 C4 图；按统一色板与样式输出 ASCII、Mermaid、PlantUML 或 SVG/PNG，并支持发布为 Lark 可编辑画板与节点校验。用户要求画架构图、画时序图、画泳道图、画血缘图、渲染图、把图写进飞书/Lark 文档画板时使用。
---

# 技术画图与画板发布

<!-- agent-kit:skill -->

## 何时使用

- 需要用图讲清系统架构、调用时序、状态流转、泳道分工、数据血缘或 C4 分层。
- 需要把 Mermaid / SVG 源文件按统一色板渲染为可交付的 `.svg` / `.png`。
- 需要把技术图以可编辑画板的形式发布到 Lark / 飞书文档并做节点与预览核对。

## 何时不用

只需纯文字或一张简单表格就能说清时不用强行画图；需要统计图表或报表大盘时直接走取数/BI 工具。

## 路径定位

下文的 `<kit>` 指本 skill 真实路径往上两级的仓库根目录（`~/.agents/skills/diagram/../..`）：

- 画法、格式选型与统一样式规范：`<kit>/templates/DIAGRAMS.md`
- 统一色板与骨架：`<kit>/templates/diagrams/`（`mermaid.json`、`style.css`、`skeleton.svg`、`whiteboard.json`）
- 渲染脚本：`<kit>/scripts/render-diagram.py`
- 样式与写法检查：`<kit>/scripts/doc-check.py`
- Lark 画板适配与 PlantUML 预检：`<kit>/platforms/lark/diagrams.md`、`<kit>/platforms/lark/check-plantuml.sh`

## 步骤

1. **先读规范**：开工前读 `<kit>/templates/DIAGRAMS.md`，确定采用 ASCII、Mermaid、PlantUML 还是 SVG。
2. **只画已核实的关系**：每条连线对应真实代码、配置、表或接口证据；未实现部分标「计划」。单图只放一个视角，节点超过 15 个拆成多张并用同名节点串起来。
3. **严守统一样式**：
   - Mermaid 不写 `%%{init}%%`，节点分类只用 `DIAGRAMS.md` 规定的 `classDef`。
   - 手写 SVG 从 `<kit>/templates/diagrams/skeleton.svg` 起步，只写几何与类名，不写行内 `style` 或色板外颜色。
4. **渲染与自检**：
   ```bash
   python3 <kit>/scripts/render-diagram.py <图文件或目录>
   python3 <kit>/scripts/doc-check.py --no-external <文档或图目录>
   ```
   导出后检查文字是否截断或重叠、箭头方向与图例是否完整。
5. **发布到 Lark 画板（仅在用户要求时执行）**：
   - 读 `<kit>/platforms/lark/diagrams.md`；发布 PlantUML 前先跑 `bash <kit>/platforms/lark/check-plantuml.sh <file.puml>`。
   - 覆盖已有画板或写入目标文档前先向用户确认；写入后导出节点与预览图核对，确保没有退化成不可编辑图片。

## 可验证输出

1. 源文件与导出产物路径（`.mmd` / `.puml` / `.svg` / `.png`）。
2. 实际执行的渲染与检查命令及结果；缺少本地渲染器（如 `mmdc` / `rsvg-convert`）时明写未验证。
3. 若涉及 Lark 发布，附文档链接与导出核对结果；未发布时写明「未发布到外部文档」。
