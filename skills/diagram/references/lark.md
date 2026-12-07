# 发布飞书画板

> 前置外部工具：将画板写入飞书/Lark 文档及导出核对依赖本机已安装的外部画板 CLI（如 `whiteboard-cli` 或飞书官方 CLI），不属于本 skill 包内自带脚本；仅本地渲染 SVG/PNG 无需安装。

飞书文档里的图都写成画板，不上传图片。图片在飞书里改不了，评审者想挪一个节点也得找作者重画。

| 图 | 写法 | 写进文档 |
| --- | --- | --- |
| 流程图、架构图、数据流图 | Mermaid，`diagrams/*.mmd` | `<whiteboard type="mermaid" path="@./diagrams/x.mmd">` |
| 时序图 | PlantUML，`diagrams/*.puml` | `<whiteboard type="plantuml" path="@./diagrams/x.puml">` |
| Mermaid 排不好的泳道图、血缘图 | 画板 DSL，`diagrams/*.board.json` | 先插入空白画板，再用 whiteboard-cli 转成 OpenAPI 格式写入 |

三种写法写进去都是画板的原生节点，节点可以拖动；Mermaid 和 PlantUML 还能在画板里打开代码改。几处飞书和本地渲染不一样的地方：

- Mermaid 的 `classDef` 填充色和边框色会保留，`opacity` 不生效，所以「不涉及」用上面的灰底类，不用半透明。连线一律是飞书默认的黑色。
- PlantUML 不写字体设置，`skinparam defaultFontName` 会让整张图解析失败。块状的 `skinparam xxx { }` 和大部分配色不生效，参与方的颜色直接写在那一行，例如 `participant "存储服务" as S #efeeea`。
- 画板 DSL 只用 `dagre` 自动布局，只声明节点之间怎么连，不手写坐标和途经点；手算的坐标在文字变长后会让箭头悬空。颜色按 `assets/whiteboard.json` 的角色取值，不用画板自带的色板。

发布 PlantUML 图前，运行包内提供的检查，例如 `bash <SKILL_ROOT>/scripts/check-plantuml.sh diagrams/sequence.puml`。

写进去之后逐张核对：`whiteboard +export --output-type raw` 导出节点结构，出现图片节点说明有一部分没转成可编辑节点，改写法重写；再导出预览图，看箭头是否连到正确的节点、文字有没有被截断。覆盖已有画板之前先问用户。
