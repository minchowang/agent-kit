# 画图

各 skill 要画图时读这一份，不复制到项目。先按 `WRITING.md` 的「图文优先」判断要不要画，再按下表选格式。颜色、字体和线型由 `templates/diagrams/` 决定，换模型画出来也是同一套样式。

## 选格式

| 场景 | 格式 | 落地 |
| --- | --- | --- |
| 正文里三五个节点的流程、状态或局部关系 | ASCII | 正文代码块 |
| 流程、时序、状态、ER | Mermaid | `diagrams/*.mmd`，用 `scripts/render-diagram.py` 出 SVG 和 PNG |
| 正式的架构图、数据链路图、泳道图和血缘图 | SVG | 从 `templates/diagrams/skeleton.svg` 开始写，只用样式类，用 `scripts/render-diagram.py` 套样式并导出 PNG |
| 发到飞书文档 | Mermaid、PlantUML，兜底用画板 DSL | 见下面的「发到飞书」，源码同时留在 `diagrams/` |
| UML、BPMN、C4、ArchiMate 这类标准建模 | PlantUML；C4 也可以用 Mermaid 的 C4 图 | 本机没有渲染器时导入画板出图 |
| 数据 | 先用表格；要看趋势或分布时画柱状图或折线图 | 画板的图表场景，或本机约定的工具 |

## 统一样式

- Mermaid 不在图里写 `%%{init}%%` 改主题，主题统一来自 `templates/diagrams/mermaid.json`。节点要分角色或标改动时，照抄下面的 `classDef`，不自己配色：

```text
classDef entry fill:#ece9f7,stroke:#7c6bc4
classDef process fill:#e3f1ef,stroke:#3f8f85
classDef control fill:#f9e6df,stroke:#d0694a
classDef store fill:#efeeea,stroke:#8a8880
classDef new stroke:#3a8a55,stroke-width:2.5px
classDef changed stroke:#c08a1e,stroke-width:2.5px
classDef untouched fill:#faf9f5,stroke:#b4b2a9,color:#73726c
```

- SVG 只写几何和类名，不写颜色、字体和 `style` 属性。可用的类：

| 类 | 用在哪里 |
| --- | --- |
| `node` 加 `entry`、`process`、`control`、`store` | 节点和它的角色：入口、处理、调度、存储 |
| `new`、`changed`、`untouched` | 方案里的改动状态：新增、改动、不涉及；只联调的节点不加 |
| `flow`、`ctrl`、`read`、`leader` | 连线：数据流、控制流、读取、注释引线 |
| `lane`、`lane-alt`、`lane-title`、`stage`、`group` | 泳道、交替底色、泳道名、阶段框、分组框 |
| `title`、`subtitle`、`label`、`note`、`strong` | 图名、副标题、连线标签、注释、加粗 |
| `bg`、`arrowhead` | 画布底色和箭头，骨架里已经用好，不用改 |

- doc-check 会拦下图里改主题、写 `style` 属性和用了色板以外的颜色。色板只在 `templates/diagrams/` 里改，改完所有图重新跑一次 `render-diagram.py`。

## 画法

- 一张图只放一个视角。C4 按上下文、容器、组件三层，一张图只画一层。
- 节点超过十五个就拆成几张，用同一套节点名串起来。
- 节点名和正文、各仓库改动的标题、接口名一致。同一份文档里，图名写法、编号、颜色含义、数值单位都保持一致。
- 每张图带图例，只列图里用到的类。去掉颜色后，靠标签和线型仍然能分清路径。
- 只交付静态图，不附送动画、交互 HTML 或多套主题，用户明确要求时除外。
- Mermaid 里带标签的虚线写成 `A -.->|标签| B`。
- 连线上写接口名、Topic 或表名。每条连线都要能对应到代码、配置或调用证据，不为了好看补关系，没实现的部分标「计划」。

## 泳道图和血缘图

- 泳道图：横向按执行阶段排，纵向一条泳道是一个系统或参与方，泳道左侧写系统名和职责。动作框写一个动词加一个对象，没有动作的格子留空。分叉点和分叉条件画在图上，分叉前共用的步骤只画一次，分叉后对应步骤对齐。
- 血缘图：按「输入表、加工或同步任务、产出表、读取方」逐段接。写入和同步用 `flow`，读取用 `read`。表名写真实名字并加粗，一张表供多个任务用时从这张表分叉，每条线写各自的用途。证据有缺口时只画已核实的直接关系。
- 要解释字段读写时，在对应阶段放一张小表：字段、怎么筛或存什么，读和写分开标。

## 出图和校验

- 源文件和导出图放在一起，改图只改源文件再重新导出。
- 导出后打开图片看一遍：先看全图，再放大文字最密的地方。沿主线和每条分支走到结果，核对箭头方向、表名和字段，文字没有重叠或被截断。

## 发到飞书

飞书文档里的图都写成画板，不上传图片。图片在飞书里改不了，评审者想挪一个节点也得找作者重画。

| 图 | 写法 | 写进文档 |
| --- | --- | --- |
| 流程图、架构图、数据流图 | Mermaid，`diagrams/*.mmd` | `<whiteboard type="mermaid" path="@./diagrams/x.mmd">` |
| 时序图 | PlantUML，`diagrams/*.puml` | `<whiteboard type="plantuml" path="@./diagrams/x.puml">` |
| Mermaid 排不好的泳道图、血缘图 | 画板 DSL，`diagrams/*.board.json` | 先插入空白画板，再用 whiteboard-cli 转成 OpenAPI 格式写入 |

三种写法写进去都是画板的原生节点，节点可以拖动；Mermaid 和 PlantUML 还能在画板里打开代码改。几处飞书和本地渲染不一样的地方：

- Mermaid 的 `classDef` 填充色和边框色会保留，`opacity` 不生效，所以「不涉及」用上面的灰底类，不用半透明。连线一律是飞书默认的黑色。
- PlantUML 不写字体设置，`skinparam defaultFontName` 会让整张图解析失败。块状的 `skinparam xxx { }` 和大部分配色不生效，参与方的颜色直接写在那一行，例如 `participant "存储服务" as S #efeeea`。
- 画板 DSL 只用 `dagre` 自动布局，只声明节点之间怎么连，不手写坐标和途经点；手算的坐标在文字变长后会让箭头悬空。颜色按 `templates/diagrams/whiteboard.json` 的角色取值，不用画板自带的色板。

写进去之后逐张核对：`whiteboard +export --output-type raw` 导出节点结构，出现图片节点说明有一部分没转成可编辑节点，改写法重写；再导出预览图，看箭头是否连到正确的节点、文字有没有被截断。覆盖已有画板之前先问用户。

C4 的分层改写自 Simon Brown 的 C4 模型：<https://c4model.com>。
