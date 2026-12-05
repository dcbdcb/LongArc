/**
 * 建表语句（Schema）
 *
 * 从 LongArcRepository 拆出来的原因：
 * 第 6 步开始表结构会随版本变化，而"建表"与"迁移"必须放在一起看——
 * 迁移要做的是"让任何版本的旧库变成这一版的结构"，
 * 所以 DDL 归迁移层拥有，仓储层只负责 CRUD（单一职责）。
 *
 * 命名约定（与详细设计第 1 节一致）：
 * - 表名小写下划线复数：goals / daily_tasks / checkins / plan_adjustments
 * - 列名小写下划线，ArkTS 字段驼峰，转换在仓储的映射函数里显式做
 * - 每个可多端改写的表都有 updated_at（解冲突列）
 * - action 在 SQL 里另有语义，任务动作列叫 action_text
 */

export const DB_NAME: string = 'longarc.db';

/** 数据库结构版本号：每次改表结构就 +1，并在 Migrations 里加一段升级 */
export const DB_VERSION: number = 1;

export const TABLE_GOALS: string = 'goals';
export const TABLE_TASKS: string = 'daily_tasks';
export const TABLE_CHECKINS: string = 'checkins';
export const TABLE_ADJUSTMENTS: string = 'plan_adjustments';

/** 战线表（v1：新增 base_action / deadline / priority / weekly_frequency） */
export const SQL_CREATE_GOALS: string = 'CREATE TABLE IF NOT EXISTS goals (' +
  'goal_id TEXT PRIMARY KEY, ' +
  'name TEXT NOT NULL, ' +
  'type TEXT NOT NULL, ' +
  'status TEXT NOT NULL, ' +
  'weekly_budget_hours REAL NOT NULL, ' +
  'daily_min_minutes INTEGER NOT NULL, ' +
  'base_action TEXT NOT NULL DEFAULT \'\', ' +
  'deadline INTEGER NOT NULL DEFAULT 0, ' +
  'priority INTEGER NOT NULL DEFAULT 5, ' +
  'weekly_frequency INTEGER NOT NULL DEFAULT 7, ' +
  'streak INTEGER NOT NULL, ' +
  'last_completed_date TEXT NOT NULL, ' +
  'updated_at INTEGER NOT NULL)';

/** 每日任务表（v1：新增 base_target / estimated_minutes / source / adjustment_id / version） */
export const SQL_CREATE_TASKS: string = 'CREATE TABLE IF NOT EXISTS daily_tasks (' +
  'task_id TEXT PRIMARY KEY, ' +
  'goal_id TEXT NOT NULL, ' +
  'task_date TEXT NOT NULL, ' +
  'level TEXT NOT NULL, ' +
  'action_text TEXT NOT NULL, ' +
  'base_target INTEGER NOT NULL DEFAULT 0, ' +
  'target_value INTEGER NOT NULL, ' +
  'actual_value INTEGER NOT NULL, ' +
  'unit TEXT NOT NULL, ' +
  'estimated_minutes INTEGER NOT NULL DEFAULT 0, ' +
  'completed_at INTEGER NOT NULL, ' +
  'source TEXT NOT NULL DEFAULT \'AI\', ' +
  'adjustment_id TEXT NOT NULL DEFAULT \'\', ' +
  'version INTEGER NOT NULL DEFAULT 1, ' +
  'updated_at INTEGER NOT NULL)';

/** 按日期查任务是最频繁的查询（驾驶舱、信号统计、记录页） */
export const SQL_CREATE_TASK_DATE_INDEX: string =
  'CREATE INDEX IF NOT EXISTS idx_task_date ON daily_tasks(task_date)';

/** 闭环签到表（一天一份，唯一索引保证 upsert 语义） */
export const SQL_CREATE_CHECKINS: string = 'CREATE TABLE IF NOT EXISTS checkins (' +
  'checkin_id TEXT PRIMARY KEY, ' +
  'checkin_date TEXT NOT NULL, ' +
  'completed_goal_ids TEXT NOT NULL, ' +
  'blockers TEXT NOT NULL, ' +
  'energy INTEGER NOT NULL, ' +
  'mood INTEGER NOT NULL, ' +
  'note TEXT NOT NULL, ' +
  'ai_response_id TEXT NOT NULL, ' +
  'updated_at INTEGER NOT NULL)';

export const SQL_CREATE_CHECKIN_DATE_INDEX: string =
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_checkin_date ON checkins(checkin_date)';

/** 明日调整表（applied 用 0/1 存 boolean） */
export const SQL_CREATE_ADJUSTMENTS: string = 'CREATE TABLE IF NOT EXISTS plan_adjustments (' +
  'adjustment_id TEXT PRIMARY KEY, ' +
  'adjust_date TEXT NOT NULL, ' +
  'goal_id TEXT NOT NULL, ' +
  'reason TEXT NOT NULL, ' +
  'from_level TEXT NOT NULL, ' +
  'to_level TEXT NOT NULL, ' +
  'applied INTEGER NOT NULL, ' +
  'created_at INTEGER NOT NULL)';

/** 新装时要执行的全部 DDL，顺序无依赖 */
export const SQL_CREATE_ALL: string[] = [
  SQL_CREATE_GOALS,
  SQL_CREATE_TASKS,
  SQL_CREATE_TASK_DATE_INDEX,
  SQL_CREATE_CHECKINS,
  SQL_CREATE_CHECKIN_DATE_INDEX,
  SQL_CREATE_ADJUSTMENTS
];
