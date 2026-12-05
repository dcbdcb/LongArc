/**
 * 数据库迁移（详细设计 7.3 迁移策略）
 *
 * 为什么必须有它（第 5 步踩过的坑）：
 * 老用户手机里已经有 longarc.db，`CREATE TABLE IF NOT EXISTS` 对已存在的表**什么都不做**，
 * 于是新加的列在老库上永远不存在，运行时才报 "no such column"。
 * 上一次是靠"新表无条件建"绕过，但那是加表；这次要给已有的表**加列**，绕不过去。
 *
 * 做法：
 * 1. 用 RdbStore.version 记录结构版本，0 表示"从来没迁移过"
 * 2. 每次升级只写"从 vN 到 vN+1"的增量，升完把 version 写成新值
 * 3. 加列前先查 PRAGMA table_info，已存在就跳过 —— 这样新装（表已是最新结构）
 *    和老库（表缺列）走同一段代码，不需要两个分支
 * 4. 数据回填只对"还空着的行"生效（WHERE base_action = ''），重复执行也安全
 */

import { relationalStore } from '@kit.ArkData';
import { DB_VERSION, SQL_CREATE_ALL, TABLE_GOALS, TABLE_TASKS } from './Schema';
import { LAW_EXAM_DATE } from '../model/SeedData';
import { dateToTimestamp } from '../model/DateUtil';

export class Migrations {
  /** 把任意版本的库升到 DB_VERSION；已是新版则直接返回 */
  static async migrate(store: relationalStore.RdbStore): Promise<void> {
    const from: number = store.version;
    if (from >= DB_VERSION) {
      return;
    }
    if (from < 1) {
      await Migrations.toV1(store);
    }
    store.version = DB_VERSION;
  }

  /**
   * v0 → v1：补齐排程需要的字段
   *
   * v0 是第 1~5 步的结构（4 张表，goals 无排程字段，daily_tasks 无档位/来源字段）。
   */
  private static async toV1(store: relationalStore.RdbStore): Promise<void> {
    // 1) 新装：把最新的表结构建出来（已存在的表会被 IF NOT EXISTS 跳过）
    for (const sql of SQL_CREATE_ALL) {
      await store.executeSql(sql);
    }

    // 2) 老库：给已有表补列（新装时这些列已存在，会被跳过）
    await Migrations.addColumnIfMissing(store, TABLE_GOALS, 'base_action', 'TEXT NOT NULL DEFAULT \'\'');
    await Migrations.addColumnIfMissing(store, TABLE_GOALS, 'deadline', 'INTEGER NOT NULL DEFAULT 0');
    await Migrations.addColumnIfMissing(store, TABLE_GOALS, 'priority', 'INTEGER NOT NULL DEFAULT 5');
    await Migrations.addColumnIfMissing(store, TABLE_GOALS, 'weekly_frequency', 'INTEGER NOT NULL DEFAULT 7');

    await Migrations.addColumnIfMissing(store, TABLE_TASKS, 'base_target', 'INTEGER NOT NULL DEFAULT 0');
    await Migrations.addColumnIfMissing(store, TABLE_TASKS, 'estimated_minutes', 'INTEGER NOT NULL DEFAULT 0');
    await Migrations.addColumnIfMissing(store, TABLE_TASKS, 'source', 'TEXT NOT NULL DEFAULT \'AI\'');
    await Migrations.addColumnIfMissing(store, TABLE_TASKS, 'adjustment_id', 'TEXT NOT NULL DEFAULT \'\'');
    await Migrations.addColumnIfMissing(store, TABLE_TASKS, 'version', 'INTEGER NOT NULL DEFAULT 1');

    // 3) 数据回填：让老的四条线也能被排程引擎正确推导
    await Migrations.backfillSeedGoals(store);

    // 4) 老任务行：base_target / estimated_minutes 都还空着，用当前 target_value 兜底
    await store.executeSql('UPDATE daily_tasks SET base_target = target_value WHERE base_target = 0');
    await store.executeSql('UPDATE daily_tasks SET estimated_minutes = target_value WHERE estimated_minutes = 0');
  }

  /** 回填四条种子线的动作模板与优先级（只填空行，不覆盖用户改过的值） */
  private static async backfillSeedGoals(store: relationalStore.RdbStore): Promise<void> {
    await Migrations.updateGoal(store, 'goal-law', '刑法真题', dateToTimestamp(LAW_EXAM_DATE), 1, 7);
    await Migrations.updateGoal(store, 'goal-rehab', '胸椎伸展 + 肩胛后缩各 2 组', 0, 2, 7);
    await Migrations.updateGoal(store, 'goal-ai', '推进一个可运行的小增量', 0, 3, 5);
    await Migrations.updateGoal(store, 'goal-tcm', '诵读经典', 0, 4, 5);

    // 第 4、5 步新建的自定义战线没有动作模板：先用名字兜底，避免任务标题为空
    await store.executeSql('UPDATE goals SET base_action = name WHERE base_action = \'\'');
  }

  private static async updateGoal(
    store: relationalStore.RdbStore,
    goalId: string,
    baseAction: string,
    deadline: number,
    priority: number,
    weeklyFrequency: number
  ): Promise<void> {
    await store.executeSql(
      'UPDATE goals SET base_action = ?, deadline = ?, priority = ?, weekly_frequency = ? ' +
      'WHERE goal_id = ? AND base_action = \'\'',
      [baseAction, deadline, priority, weeklyFrequency, goalId]
    );
  }

  /** 表里没有这一列才加（新装时列已存在，直接跳过） */
  private static async addColumnIfMissing(
    store: relationalStore.RdbStore,
    table: string,
    column: string,
    definition: string
  ): Promise<void> {
    const exists: boolean = await Migrations.hasColumn(store, table, column);
    if (exists) {
      return;
    }
    await store.executeSql(`ALTER TABLE ${table} ADD COLUMN ${column} ${definition}`);
  }

  /**
   * 表里有没有这一列。
   *
   * 实现方式是读 sqlite_master 里的建表语句原文，看列名在不在里面。
   * 为什么不用 `PRAGMA table_info(table)`：
   * - PRAGMA 本质是命令而不是查询，某些 RDB 版本对 querySql 里执行 PRAGMA 支持不一致；
   * - sqlite_master 是普通的系统表，`SELECT sql FROM sqlite_master WHERE type='table' AND name=?`
   *   是标准 SELECT，所有版本都能跑。
   *
   * 注意：这里的关键字匹配依赖"列名不会互相包含"。当前 9 个列名都不互为子串，
   * 将来加列时如果出现这种情况（比如 `date` 和 `task_date`），要改成按列边界匹配。
   */
  private static async hasColumn(
    store: relationalStore.RdbStore,
    table: string,
    column: string
  ): Promise<boolean> {
    const resultSet = await store.querySql(
      'SELECT sql FROM sqlite_master WHERE type = ? AND name = ?',
      ['table', table]
    );
    let ddl: string = '';
    try {
      if (resultSet.goToFirstRow()) {
        ddl = resultSet.getString(resultSet.getColumnIndex('sql'));
      }
    } finally {
      resultSet.close();
    }
    if (ddl.length === 0) {
      return false;   // 表还不存在，交给 ALTER 报错或后续建表
    }
    return ddl.indexOf(column) >= 0;
  }
}
