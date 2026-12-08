# life 组

默认不安装，也不计入研发目录的 Codex 预算。生活、效率、个人事务一类 skill 放在这里，避免和编码 skill 抢同一份自动选择目录。

## 怎么加一个 skill

在本目录下新建 `groups/life/<skill 名>/`，至少包含：

- `SKILL.md`：frontmatter 里的 `name` 与目录名一致，并写短 `description`
- `agents/openai.yaml`：Codex 需要这份策略文件

很少需要被模型自动选中的 skill，在 `SKILL.md` 里写 `disable-model-invocation: true`，并在 `agents/openai.yaml` 里写 `allow_implicit_invocation: false`。这样它不会进入默认的 Codex 目录预算。

加入前先跑 `python3 scripts/check-skills.py`。同名 skill 不能和内置 skill、外部源或本组其他 skill 重名。需要把本组算进预算时加 `--include-group life`。

## 怎么安装

```bash
./scripts/setup-project.sh --project /path/to/project --group life
./scripts/setup-project.sh --global --group life
```

不带 `--group life` 的安装不会链接本组。本组目前没有 skill，只有这份说明。
