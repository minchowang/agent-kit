"""doc-check 的回归样例：每个样例写一份最小文档，断言该报的报、不该报的不报。"""
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHECK = os.path.join(ROOT, "skills", "report", "scripts", "doc-check.py")
FENCE = "```"

HEAD = """# 退款

支持部分退款。

## 背景

只能整单退款。

## 目标

- 退一件商品。

验收标准：

- 当退一件商品时，应该生成一条退款，判定方式是接口返回，由联调验证。

"""
DIAGRAM = FENCE + "mermaid\nsequenceDiagram\n  W->>O: POST /orders/{id}/refunds【增】\n" + FENCE + "\n"


def design(body, head=HEAD):
    return head + "## 方案设计\n\n" + body


def run(text, name="DESIGN.md", files=None):
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "doc", name)
        os.makedirs(os.path.dirname(path))
        for rel, content in (files or {}).items():
            full = os.path.join(tmp, rel)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            open(full, "w", encoding="utf-8").write(content)
        open(path, "w", encoding="utf-8").write(text)
        out = subprocess.run([sys.executable, CHECK, "--strict", "--no-external", path], capture_output=True, text=True)
        return out.returncode, out.stdout + out.stderr


REPO = "### 各仓库改动\n\n#### order-api\n\n- `POST /orders/{id}/refunds`【增】：发起退款。\n\n" + FENCE + "bash\ncurl -X POST 'https://x.example/orders/o1/refunds'\n" + FENCE + "\n"

CASES = [
    ("基线通过", design(DIAGRAM + REPO), [], ["["]),
    ("空围栏不算示例", design(DIAGRAM + REPO.replace("curl -X POST 'https://x.example/orders/o1/refunds'", "  ")), ["[仓库缺示例] order-api"], []),
    ("单抄请求路由不算示例", design(DIAGRAM + REPO.replace("curl -X POST 'https://x.example/orders/o1/refunds'", "POST /orders/{id}/refunds")), ["[仓库缺示例] order-api"], []),
    ("带实际返回的示例通过", design(DIAGRAM + REPO.replace("curl -X POST 'https://x.example/orders/o1/refunds'", 'POST /orders/o1/refunds\n{"remaining": 50}')), [], ["[仓库缺示例]"]),
    ("没有验收标准", design(DIAGRAM + REPO, HEAD.split("验收标准：")[0]), ["[缺验收]"], []),
    ("代码块里的 disable 不生效", design(DIAGRAM + REPO + "\n" + FENCE + "markdown\n<!-- doc-check-disable -->\n" + FENCE + "\n\n本地提交已验证。\n"), ["[进展]"], []),
    ("注释掉的图不算", design("<!-- ![架构](a.svg) -->\n\n" + REPO), ["[方案缺图]"], []),
    ("只有 mermaid 不算示例", design(DIAGRAM + "### 各仓库改动\n\n#### order-api\n\n- `POST /orders/{id}/refunds`【增】：发起退款。\n\n" + DIAGRAM), ["[仓库缺示例] order-api"], []),
    ("标题里的反引号保留仓库名", design(DIAGRAM + "### 各仓库改动\n\n#### `order-api`\n\n- `POST /orders/{id}/refunds`【增】：发起退款。\n"), ["[仓库缺示例] order-api"], []),
    ("接口按全名对照", design(FENCE + "mermaid\nsequenceDiagram\n  W->>O: POST /orders【增】\n  W->>O: GET /orders/{id}【复用】\n" + FENCE + "\n" + REPO), ["POST /orders 图上标了增", "POST /orders/{id}/refunds 在仓库那一节标了增，时序图上没有"], ["GET /orders/{id} 图上是"]),
    ("总览里的声明不算", design(DIAGRAM + "### 总览\n\n- `POST /orders/{id}/refunds`【增】：发起退款。\n"), ["[缺接口]"], []),
    ("裸链接不计字数", design(DIAGRAM + REPO + "\n" + "这" * 100 + " 详见 https://example.com/" + "a" * 120 + "\n"), [], ["[文字过长]"]),
    ("进展节里的状态行放行", design(DIAGRAM + REPO) + "\n## 开发进展\n\n状态：已验证。\n", [], ["[状态行]", "[进展]"]),
    ("斜杠连写的编号", "# 编号\n\n复核 R1/R2。\n", ["[编号标签] R1", "[编号标签] R2"], []),
    ("常见术语不算编号", "# 术语\n\n加密用 AES-128 和 AES-256，GPU 选 A100 和 A800，模型对比 GPT-4 与 GPT-5。\n\n- H5 页面改版\n", [], ["[编号标签]"]),
    ("摸底阶段可以没有方案设计", HEAD + "## 开发进展\n\n阶段：摸底完成。下一步：写方案。\n", [], ["[缺少章节]"]),
    ("缺必选章节", HEAD.replace("## 背景", "## 现状") + "## 方案设计\n\n" + DIAGRAM + REPO, ["[缺少章节] 背景"], []),
]


def main():
    failed = 0
    for title, text, want, unwanted in CASES:
        code, out = run(text)
        miss = [w for w in want if w not in out]
        extra = [u for u in unwanted if u in out]
        if title == "基线通过" and code != 0:
            miss.append("exit=0")
        if miss or extra:
            failed += 1
            print(f"FAIL: {title}：缺 {miss}，多 {extra}\n{out}")
    code, out = run("# 词表\n\n正文 R1。\n", files={".doc-check/accept.txt": "R[\n"})
    if code != 2 or "正则无效" not in out:
        failed += 1
        print(f"FAIL: 词表正则写错应退出 2 并指出位置\n{out}")
    if failed:
        sys.exit(1)
    print(f"OK: doc-check 回归样例 {len(CASES) + 1} 个")


if __name__ == "__main__":
    main()
