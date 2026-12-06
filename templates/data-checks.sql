-- 数据校验：把 DESIGN「数据口径与不变量」里的每一条不变量落成一条查询，联调和上线后都按分区跑。
-- 每条查询返回 check_name 和 bad_rows，bad_rows 为 0 才算通过。
-- 变量按 Hive 和 Spark SQL 的 ${var} 写法：
--   ${table} 被检查的表  ${dt} 分区  ${pk} 主键列  ${source_table} 上游表
--   ${amount} 金额或数值列  ${summary_table} 汇总表  ${dim_table} 维表  ${join_key} 关联键
-- 只保留这次不变量用得到的几条，删掉其余的。

-- 分区不为空
select 'partition_not_empty' as check_name,
       case when count(1) = 0 then 1 else 0 end as bad_rows
from ${table} where dt = '${dt}';

-- 主键不为空
select 'pk_not_null' as check_name, count(1) as bad_rows
from ${table} where dt = '${dt}' and ${pk} is null;

-- 主键唯一
select 'pk_unique' as check_name, count(1) as bad_rows
from (
  select ${pk} from ${table} where dt = '${dt}'
  group by ${pk} having count(1) > 1
) t;

-- 行数与上游对账：上游有、下游没有的主键
select 'rows_match_source' as check_name, count(1) as bad_rows
from ${source_table} s
left join (select ${pk} from ${table} where dt = '${dt}') t on s.${pk} = t.${pk}
where s.dt = '${dt}' and t.${pk} is null;

-- 取值范围：例如金额不为负
select 'amount_not_negative' as check_name, count(1) as bad_rows
from ${table} where dt = '${dt}' and ${amount} < 0;

-- 明细加总等于汇总，允许 0.01 的舍入误差
select 'sum_matches_summary' as check_name,
       case when abs(coalesce(d.total, 0) - coalesce(s.total, 0)) > 0.01 then 1 else 0 end as bad_rows
from (select sum(${amount}) as total from ${table} where dt = '${dt}') d
cross join (select sum(${amount}) as total from ${summary_table} where dt = '${dt}') s;

-- 关联维表后行数不膨胀：维表关联键重复会让明细翻倍
select 'join_no_fanout' as check_name, count(1) as bad_rows
from (
  select ${join_key} from ${dim_table}
  group by ${join_key} having count(1) > 1
) t;

-- 行数日环比在 0.5 到 2 倍之间，阈值按业务调整；分区格式不是 yyyy-MM-dd 时改写前一天的取法
select 'row_count_day_over_day' as check_name,
       case when y.cnt = 0 or t.cnt / y.cnt not between 0.5 and 2 then 1 else 0 end as bad_rows
from (select count(1) as cnt from ${table} where dt = '${dt}') t
cross join (select count(1) as cnt from ${table} where dt = date_sub('${dt}', 1)) y;
