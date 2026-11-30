# shellcheck shell=bash
# 被 install.sh source。v2 的流程包说明、手动技能、技能备份和用户级 Stop hook。
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  printf '%s\n' "请运行 scripts/install.sh" >&2
  exit 1
fi

VENDORED_SKILL_NAMES='reframe interrogate unslop correct create-verification-skill'
FETCHED_SKILL_NAME='doc-coauthoring'

v2_manifest() {
  printf '%s\n' "$REPO_ROOT/vendor/manifest.json"
}

v2_field() {
  local name=$1
  local field=$2
  python3 - "$name" "$field" "$(v2_manifest)" <<'PY'
import json
import sys

name, field, path = sys.argv[1:]
data = json.load(open(path, encoding="utf-8"))
if name == "unrig":
    item = data["unrig"]
else:
    item = next(row for row in data["fetch"] if row["name"] == name)
sys.stdout.write(str(item[field]))
PY
}

v2_print_superpowers() {
  cat <<'EOF'

Superpowers 是唯一会自动触发的编码流程。插件安装是交互的，本脚本不代为执行。
关闭可选遥测：把 SUPERPOWERS_DISABLE_TELEMETRY 设成任意真值。它也认 DISABLE_TELEMETRY 和 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC。
来源：https://github.com/obra/superpowers （MIT，核对到的提交 22f0b463e7a5e579904dd6211a520321035526f7）

Claude Code，在会话里执行：
  /plugin install superpowers@claude-plugins-official

Codex，在会话里打开 /plugins，搜索 superpowers，选 Install Plugin。
也可以在 Codex 应用的 Plugins 侧栏安装。

Cursor，在 Agent 对话里执行：
  /add-plugin superpowers
也可以在插件市场搜索 superpowers。

装好后新开一次会话。编码任务直接描述即可，由它做 brainstorm、计划和 TDD。
EOF
}

v2_fetched_dir() {
  printf '%s\n' "$HOME/.agent-kit/fetched/$FETCHED_SKILL_NAME"
}

v2_fetch_manual() {
  local dest repo commit path
  dest=$(v2_fetched_dir)
  if [ "${AGENT_KIT_OFFLINE:-}" = "1" ]; then
    if [ -f "$dest/SKILL.md" ]; then
      info "离线模式，沿用已有的 $dest"
      return 0
    fi
    warn "离线模式，跳过获取 doc-coauthoring。有网络时重新运行安装脚本。"
    return 0
  fi
  repo=$(v2_field doc-coauthoring repo)
  commit=$(v2_field doc-coauthoring commit)
  path=$(v2_field doc-coauthoring path)
  "$SCRIPT_DIR/fetch-pinned.sh" \
    --dest "$dest" \
    --repo "$repo" \
    --commit "$commit" \
    --path "$path" \
    --marker SKILL.md \
    --manual-only
}

v2_fetch_ready() {
  local dest
  dest=$(v2_fetched_dir)
  [ -f "$dest/SKILL.md" ] && [ -f "$dest/agents/openai.yaml" ]
}

v2_plan_fetched_skill() {
  local dest
  dest=$(v2_fetched_dir)
  if v2_fetch_ready || [ "${AGENT_KIT_OFFLINE:-}" != "1" ]; then
    if [ "${AGENT_KIT_OFFLINE:-}" != "1" ]; then
      plan_line "按固定提交获取 doc-coauthoring 到 $dest"
    fi
    preflight_link "claude-fetched" "$CLAUDE_SKILLS/$FETCHED_SKILL_NAME" "$dest" skill
    preflight_link "codex-fetched" "$CODEX_SKILLS/$FETCHED_SKILL_NAME" "$dest" skill
    if [ "$DO_LEGACY" -eq 1 ]; then
      preflight_link "legacy-fetched" "$LEGACY_SKILLS/$FETCHED_SKILL_NAME" "$dest" skill
    fi
    if [ "$DO_CURSOR" -eq 1 ]; then
      preflight_link "cursor-fetched" "$CURSOR_SKILLS/$FETCHED_SKILL_NAME" "$dest" skill
    fi
  fi
}

v2_install_unrig() {
  local dest repo commit
  [ "$DO_UNRIG" -eq 1 ] || return 0
  dest=$HOME/.agent-kit/unrig-src
  repo=$(v2_field unrig repo)
  commit=$(v2_field unrig commit)
  if [ "$DRY" -eq 1 ]; then
    return 0
  fi
  if [ "${AGENT_KIT_OFFLINE:-}" = "1" ]; then
    die "已指定 --with-unrig，但当前是离线模式"
  fi
  "$SCRIPT_DIR/fetch-pinned.sh" \
    --dest "$dest" \
    --repo "$repo" \
    --commit "$commit" \
    --path . \
    --marker pyproject.toml
  python3 -m pip install --user --disable-pip-version-check "$dest"
  info "已从提交 $commit 安装 Unrig。卸载本工具不会卸载这个 pip 包。"
}

v2_replacing_skills_root() {
  local dest=$1
  local root
  [ -s "${WORK:-}/moved-roots" ] || return 1
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    case $dest in
      "$root"|"$root"/*) return 0 ;;
    esac
  done < "$WORK/moved-roots"
  return 1
}

v2_plan_backups() {
  : > "$WORK/moved-roots"
  : > "$WORK/backup-plan"
  [ "$DO_BACKUP_LOCAL" -eq 1 ] || return 0
  BACKUP_STAMP=$HOME/.agent-kit/skill-backups/$(date +%Y%m%d%H%M%S).$$
  plan_line "技能备份目录：$BACKUP_STAMP"
  v2_consider_move "$CLAUDE_SKILLS" claude-skills
  v2_consider_move "$CODEX_SKILLS" agents-skills
  if [ -e "$LEGACY_SKILLS" ] || [ -L "$LEGACY_SKILLS" ]; then
    v2_consider_move "$LEGACY_SKILLS" codex-skills
  fi
  if [ -e "$CURSOR_SKILLS" ] || [ -L "$CURSOR_SKILLS" ]; then
    v2_consider_move "$CURSOR_SKILLS" cursor-skills
  fi
}

v2_consider_move() {
  local src=$1
  local label=$2
  local parent
  if [ ! -e "$src" ] && [ ! -L "$src" ]; then
    return 0
  fi
  if [ -s "$WORK/moved-roots" ] && grep -F -x -q "$src" "$WORK/moved-roots"; then
    return 0
  fi
  parent=$(dirname "$src")
  if [ -L "$parent" ]; then
    add_conflict "技能目录的上级是符号链接，不移动：$src"
    return 0
  fi
  if [ "$(basename "$src")" != "skills" ]; then
    add_conflict "拒绝移动名字不是 skills 的路径：$src"
    return 0
  fi
  case $src in
    "$HOME"/*|"$CODEX_HOME_DIR"/*|"$CLAUDE_DIR"/*) ;;
    *)
      add_conflict "拒绝移动家目录之外的技能目录：$src"
      return 0
      ;;
  esac
  printf '%s\n' "$src" >> "$WORK/moved-roots"
  printf '%s\t%s\n' "$label" "$src" >> "$WORK/backup-plan"
  plan_line "移动技能目录：$src -> $BACKUP_STAMP/$label"
}

v2_apply_backups() {
  local label src
  [ "$DO_BACKUP_LOCAL" -eq 1 ] || return 0
  [ -s "$WORK/backup-plan" ] || return 0
  mkdir -p "$BACKUP_STAMP"
  printf '%s\n' 'agent-kit-skill-backup-v1' > "$BACKUP_STAMP/manifest"
  while IFS=$'\t' read -r label src; do
    [ -n "$label" ] || continue
    mv "$src" "$BACKUP_STAMP/$label"
    printf '%s\t%s\n' "$label" "$src" >> "$BACKUP_STAMP/manifest"
    info "已移动技能目录：$src -> $BACKUP_STAMP/$label"
  done < "$WORK/backup-plan"
  mkdir -p "$HOME/.agent-kit/skill-backups"
  printf '%s\n' "$(basename "$BACKUP_STAMP")" > "$HOME/.agent-kit/skill-backups/LATEST"
}

v2_restore_skills() {
  local root stamp dir label src saved
  root=$HOME/.agent-kit/skill-backups
  if [ -n "${RESTORE_STAMP:-}" ]; then
    stamp=$RESTORE_STAMP
  elif [ -f "$root/LATEST" ]; then
    stamp=$(tr -d '[:space:]' < "$root/LATEST")
  else
    die "没有可恢复的技能备份"
  fi
  case $stamp in
    *[!A-Za-z0-9._-]*|"") die "备份编号不合法" ;;
  esac
  dir=$root/$stamp
  [ -f "$dir/manifest" ] || die "找不到备份：$dir"
  if [ "$DRY" -eq 1 ]; then
    info "预演，将从 $dir 恢复这些目录："
    cat "$dir/manifest"
    exit 0
  fi
  while IFS=$'\t' read -r label src; do
    [ "$label" = "agent-kit-skill-backup-v1" ] && continue
    [ -n "${label:-}" ] || continue
    [ -n "${src:-}" ] || die "备份清单缺路径：$label"
    case $src in
      "$HOME"/*|"$CODEX_HOME_DIR"/*|"$CLAUDE_DIR"/*) ;;
      *) die "拒绝恢复到家目录之外：$src" ;;
    esac
    [ "$(basename "$src")" = "skills" ] || die "拒绝恢复名字不是 skills 的路径：$src"
    saved=$dir/$label
    [ -e "$saved" ] || [ -L "$saved" ] || die "备份缺失：$saved"
    if [ -e "$src" ] || [ -L "$src" ]; then
      mv "$src" "$dir/displaced-$label"
      info "当前目录已挪开：$dir/displaced-$label"
    fi
    mkdir -p "$(dirname "$src")"
    mv "$saved" "$src"
    info "已恢复：$src"
  done < "$dir/manifest"
  info "技能目录已从 $stamp 恢复。这次安装的链接在对应的 displaced- 目录里。"
  exit 0
}

v2_hook_command() {
  local dialect=$1
  local script=$2
  printf 'AGENT_KIT_HOOK=stop-verify HOOK_DIALECT=%s bash "%s"\n' "$dialect" "$script"
}

v2_plan_user_hooks() {
  local claude_script codex_script claude_settings codex_hooks
  if [ "$DO_UNRIG" -eq 1 ]; then
    plan_line "可选：按固定提交获取 Unrig 到 $HOME/.agent-kit/unrig-src ，再执行 python3 -m pip install --user。默认不安装。"
  fi
  claude_script=$CLAUDE_DIR/hooks/stop-verify.sh
  codex_script=$CODEX_HOME_DIR/hooks/stop-verify.sh
  claude_settings=$CLAUDE_DIR/settings.json
  codex_hooks=$CODEX_HOME_DIR/hooks.json
  plan_line "用户级 Stop hook 脚本：$claude_script"
  plan_line "用户级 Stop hook 脚本：$codex_script"
  if [ -e "$claude_settings" ] || [ -L "$claude_settings" ]; then
    plan_line "已有 $claude_settings ，不改写。需要时把 Stop hook 合并进去，命令见安装结束时的说明。"
  else
    plan_line "新建 $claude_settings ，只写入 Stop hook"
  fi
  if [ -e "$codex_hooks" ] || [ -L "$codex_hooks" ]; then
    plan_line "已有 $codex_hooks ，不改写。需要时把 Stop hook 合并进去。"
  else
    plan_line "新建 $codex_hooks ，只写入 Stop hook"
  fi
}

v2_record_owned() {
  local path=$1
  local hash
  hash=$(hash_file "$path")
  printf '%s\t%s\n' "$path" "$hash" >> "$WORK/owned"
}

v2_install_script() {
  local dest=$1
  local parent
  parent=$(dirname "$dest")
  if [ -L "$dest" ]; then
    warn "Stop hook 脚本是符号链接，不改写：$dest"
    return 0
  fi
  if [ -e "$dest" ] && [ ! -f "$dest" ]; then
    warn "Stop hook 路径不是普通文件，跳过：$dest"
    return 0
  fi
  if [ -f "$dest" ] && cmp -s "$REPO_ROOT/templates/hooks/stop-verify.sh" "$dest"; then
    chmod +x "$dest"
    v2_record_owned "$dest"
    return 0
  fi
  if [ -e "$dest" ]; then
    warn "已有不同内容的 Stop hook 脚本，不覆盖：$dest"
    return 0
  fi
  ensure_dir "$parent"
  cp "$REPO_ROOT/templates/hooks/stop-verify.sh" "$dest"
  chmod +x "$dest"
  v2_record_owned "$dest"
  info "已安装 Stop hook 脚本：$dest"
}

v2_install_json() {
  local dialect=$1
  local path=$2
  local command=$3
  local rendered
  if [ -L "$path" ]; then
    warn "hook 配置是符号链接，不改写：$path"
    return 0
  fi
  if [ -e "$path" ] && [ ! -f "$path" ]; then
    warn "hook 配置不是普通文件，跳过：$path"
    return 0
  fi
  rendered=$("$SCRIPT_DIR/hook-config.py" "$dialect" "$command")
  if [ -f "$path" ]; then
    if [ "$rendered" = "$(cat "$path")" ]; then
      v2_record_owned "$path"
      return 0
    fi
    warn "已有 $path ，不合并、不覆盖。把下面这一份存成参考，再手工并入 Stop："
    printf '%s\n' "$rendered" >&2
    return 0
  fi
  ensure_dir "$(dirname "$path")"
  printf '%s' "$rendered" > "$path"
  v2_record_owned "$path"
  info "已写入 Stop hook：$path"
}

v2_apply_user_hooks() {
  local claude_script codex_script
  claude_script=$CLAUDE_DIR/hooks/stop-verify.sh
  codex_script=$CODEX_HOME_DIR/hooks/stop-verify.sh
  : > "$WORK/owned"
  v2_install_script "$claude_script"
  v2_install_script "$codex_script"
  v2_install_json claude "$CLAUDE_DIR/settings.json" "$(v2_hook_command claude "$claude_script")"
  v2_install_json codex "$CODEX_HOME_DIR/hooks.json" "$(v2_hook_command codex "$codex_script")"
}

v2_validate_vendored() {
  local name file got
  [ -f "$(v2_manifest)" ] || die "缺少 $(v2_manifest)"
  python3 - "$(v2_manifest)" <<'PY'
import json
import sys

json.load(open(sys.argv[1], encoding="utf-8"))
PY
  for name in $VENDORED_SKILL_NAMES; do
    file=$REPO_ROOT/vendor/skills/$name/SKILL.md
    [ -f "$file" ] || die "缺少 $file"
    got=$(read_frontmatter_name "$file") || die "无法读取 $file 的 frontmatter name"
    [ "$got" = "$name" ] || die "$file 的 name 是「$got」"
    grep -q '^disable-model-invocation: true$' "$file" || die "$file 应只能手动调用"
    grep -q 'allow_implicit_invocation: false' "$REPO_ROOT/vendor/skills/$name/agents/openai.yaml" || die "$name 应关闭 Codex 隐式调用"
  done
}
