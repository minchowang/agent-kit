-- 新旧两版输出对数：重构 SQL、DSL 或任务代码而不打算改结果时，用同一个分区分别跑旧版和新版，再跑下面四条。
-- 四条都为 0 才算行为不变；不为 0 时先查清是哪类差异，再决定是修代码还是在 DESIGN 里说明这是有意的变化。
-- 变量：${old_table} 旧版输出  ${new_table} 新版输出  ${dt} 分区  ${pk} 主键列
--   ${row_hash} 整行指纹，例如 md5(concat_ws('|', coalesce(cast(a as string), '\N'), coalesce(cast(b as string), '\N')))
--   列出要比较的全部列，每列先 coalesce，避免空值被 concat_ws 跳过后两行指纹相同。

-- 行数差
select 'row_count_diff' as check_name, abs(o.cnt - n.cnt) as diff
from (select count(1) as cnt from ${old_table} where dt = '${dt}') o
cross join (select count(1) as cnt from ${new_table} where dt = '${dt}') n;

-- 只在旧版里有的主键
select 'only_in_old' as check_name, count(1) as diff
from (select ${pk} from ${old_table} where dt = '${dt}') o
left join (select ${pk} from ${new_table} where dt = '${dt}') n on o.${pk} = n.${pk}
where n.${pk} is null;

-- 只在新版里有的主键
select 'only_in_new' as check_name, count(1) as diff
from (select ${pk} from ${new_table} where dt = '${dt}') n
left join (select ${pk} from ${old_table} where dt = '${dt}') o on o.${pk} = n.${pk}
where o.${pk} is null;

-- 主键相同但内容不同的行
select 'same_pk_different_row' as check_name, count(1) as diff
from (select ${pk}, ${row_hash} as h from ${old_table} where dt = '${dt}') o
join (select ${pk}, ${row_hash} as h from ${new_table} where dt = '${dt}') n on o.${pk} = n.${pk}
where o.h <> n.h;
