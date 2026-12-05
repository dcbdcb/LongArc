 /**
 * 数据仓储层（Repository）
 *
 * 对应详细设计 2.1 的分层：页面 → VM → 服务/仓储 → RDB。
 * 这一层是「数据怎么存」的唯一负责人，上层不需要知道用的是数据库还是内存。
 *
 * 为什么单独建一层：
 * - 页面和 VM 保持干净，只处理业务与展示，不散落 SQL
 * - 以后要换成分布式数据库、云同步，只改这一个文件
 * - 领域模型 Goal / DailyTask 保持零 @kit 依赖，可独立测试
 *
 * 本文件用到三个关键 API（都来自 @kit.ArkData）：
 * - relationalStore.getRdbStore：打开（或创建）数据库
 * - RdbStore.executeSql：执行建表等 DDL
 * - RdbStore.insert / querySql：写入与查询
 */

import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { Goal, GoalType, GoalStatus, DailyTask, TaskLevel } from '../model/Goal';
import { createSeedGoals, createSeedTasks } from '../model/SeedData';
import { Checkin, PlanAdjustment } from '../model/Checkin';

/** 数据库文件名，与设计文档 5.2 保持一致，落在应用沙箱里 */
const DB_NAME: string = 'longarc.db';

/** 表名集中定义，避免 SQL 里到处写字符串拼错 */
const TABLE_GOALS: string = 'goals';
const TABLE_TASKS: string = 'daily_tasks';
const TABLE_CHECKINS: string = 'checkins';
const TABLE_ADJUSTMENTS: string = 'plan_adjustments';

/**
 * 建表 SQL
 *
 * 设计要点：
 * - 列名用下划线命名（goal_id），ArkTS 字段用驼峰（goalId），两层命名习惯不同，
 *   下面用「映射函数」显式转换，不依赖自动映射。
 * - 主键用 TEXT，因为 goalId / taskId 是我们自己生成的业务 ID（如 goal-law），
 *   不是数据库自增数字——这样重装机后 ID 也稳定。
 * - action 改名为 action_text：ACTION 在 SQL 里是保留语义，避开它省得踩坑。
 * - updated_at 是分布式表解冲突列（详细设计 7.2），这一阶段先写入，暂不参与冲突处理。
 */
const SQL_CREATE_GOALS: string = 'CREATE TABLE IF NOT EXISTS goals (' +
  'goal_id TEXT PRIMARY KEY, ' +
  'name TEXT NOT NULL, ' +
  'type TEXT NOT NULL, ' +
  'status TEXT NOT NULL, ' +
  'weekly_budget_hours REAL NOT NULL, ' +
  'daily_min_minutes INTEGER NOT NULL, ' +
  'streak INTEGER NOT NULL, ' +
  'last_completed_date TEXT NOT NULL, ' +
  'updated_at INTEGER NOT NULL)';

const SQL_CREATE_TASKS: string = 'CREATE TABLE IF NOT EXISTS daily_tasks (' +
  'task_id TEXT PRIMARY KEY, ' +
  'goal_id TEXT NOT NULL, ' +
  'task_date TEXT NOT NULL, ' +
  'level TEXT NOT NULL, ' +
  'action_text TEXT NOT NULL, ' +
  'target_value INTEGER NOT NULL, ' +
  'actual_value INTEGER NOT NULL, ' +
  'unit TEXT NOT NULL, ' +
  'completed_at INTEGER NOT NULL, ' +
  'updated_at INTEGER NOT NULL)';

/**
 * 闭环签到表（详细设计 7.2 Checkin）
 * checkin_date 加唯一索引：一天只允许一份闭环，重复提交是覆盖（upsert）而不是新增。
 * 这与"晚间闭环一天一次"的产品语义一致，也让"今天是否已闭环"的查询变成一次索引命中。
 */
const SQL_CREATE_CHECKINS: string = 'CREATE TABLE IF NOT EXISTS checkins (' +
  'checkin_id TEXT PRIMARY KEY, ' +
  'checkin_date TEXT NOT NULL, ' +
  'completed_goal_ids TEXT NOT NULL, ' +
  'blockers TEXT NOT NULL, ' +
  'energy INTEGER NOT NULL, ' +
  'mood INTEGER NOT NULL, ' +
  'note TEXT NOT NULL, ' +
  'ai_response_id TEXT NOT NULL, ' +
  'updated_at INTEGER NOT NULL)';

const SQL_CREATE_CHECKIN_DATE_INDEX: string =
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_checkin_date ON checkins(checkin_date)';

/**
 * 明日调整表（详细设计 7.2 PlanAdjustment）
 * applied 用 INTEGER 存 boolean：0 未确认 / 1 已确认生效。
 * SQLite 系没有独立 BOOLEAN 类型，这是 RelationalStore 的通用做法。
 */
const SQL_CREATE_ADJUSTMENTS: string = 'CREATE TABLE IF NOT EXISTS plan_adjustments (' +
  'adjustment_id TEXT PRIMARY KEY, ' +
  'adjust_date TEXT NOT NULL, ' +
  'goal_id TEXT NOT NULL, ' +
  'reason TEXT NOT NULL, ' +
  'from_level TEXT NOT NULL, ' +
  'to_level TEXT NOT NULL, ' +
  'applied INTEGER NOT NULL, ' +
  'created_at INTEGER NOT NULL)';

export class LongArcRepository {
  /** RdbStore 打开一次后复用，不要每次读写都 getRdbStore */
  private store: relationalStore.RdbStore | undefined = undefined;

  /**
   * 初始化：打开数据库 → 建表 → 首次装入种子数据
   *
   * @param context 应用上下文，由页面通过 getContext(this) 传入
   */
  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.store !== undefined) {
      return;
    }

    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1  // 入门阶段用 S1；设计文档要求 S3，见学习文档说明
    };
    this.store = await relationalStore.getRdbStore(context, config);

    // IF NOT EXISTS 保证重复执行不报错，所以不需要用 version 判断首次启动。
    // ★ 关键：老用户手机里已有 longarc.db，init 仍会走到这里，
    //   所以新表必须无条件建，不能写在 seedGoalsIfEmpty 的"首次"分支里。
    await this.store.executeSql(SQL_CREATE_GOALS);
    await this.store.executeSql(SQL_CREATE_TASKS);
    await this.store.executeSql(SQL_CREATE_CHECKINS);
    await this.store.executeSql(SQL_CREATE_CHECKIN_DATE_INDEX);
    await this.store.executeSql(SQL_CREATE_ADJUSTMENTS);

    await this.seedGoalsIfEmpty();
  }

  /**
   * 首次启动时写入四条战线。
   *
   * 幂等性（idempotent）：先看表里有没有数据，有就跳过。
   * 这一步很关键——如果每次启动都无脑插入种子数据，
   * 用户努力攒的 streak 就会被重置成 0。
   */
  private async seedGoalsIfEmpty(): Promise<void> {
    const count: number = await this.count(TABLE_GOALS);
    if (count > 0) {
      return;
    }
    const goals: Goal[] = createSeedGoals();
    for (const goal of goals) {
      await this.saveGoal(goal);
    }
  }

  /**
   * 确保某一天的任务存在。
   *
   * 跨天场景：昨天用完 App，今天再打开时，表里没有今天的任务。
   * 这里按日期补齐（taskId 里带日期，所以不会覆盖昨天的记录）。
   * 昨天的完成记录仍然留在库里，下一步「查看记录」就能读出来。
   */
  async ensureTasksForDate(date: string): Promise<void> {
    const resultSet = await this.getStore().querySql(
      `SELECT COUNT(*) AS cnt FROM ${TABLE_TASKS} WHERE task_date = ?`,
      [date]
    );
    let count: number = 0;
    if (resultSet.goToFirstRow()) {
      count = resultSet.getLong(resultSet.getColumnIndex('cnt'));
    }
    resultSet.close();

    if (count > 0) {
      return;
    }
    const tasks: DailyTask[] = createSeedTasks(date);
    for (const task of tasks) {
      await this.saveTask(task);
    }
  }

  /** 读取全部战线 */
  async loadGoals(): Promise<Goal[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT goal_id, name, type, status, weekly_budget_hours, daily_min_minutes, ` +
      `streak, last_completed_date, updated_at FROM ${TABLE_GOALS}`
    );
    const goals: Goal[] = [];
    while (resultSet.goToNextRow()) {
      goals.push({
        goalId: resultSet.getString(resultSet.getColumnIndex('goal_id')),
        name: resultSet.getString(resultSet.getColumnIndex('name')),
        type: this.toGoalType(resultSet.getString(resultSet.getColumnIndex('type'))),
        status: this.toGoalStatus(resultSet.getString(resultSet.getColumnIndex('status'))),
        weeklyBudgetHours: resultSet.getDouble(resultSet.getColumnIndex('weekly_budget_hours')),
        dailyMinMinutes: resultSet.getLong(resultSet.getColumnIndex('daily_min_minutes')),
        streak: resultSet.getLong(resultSet.getColumnIndex('streak')),
        lastCompletedDate: resultSet.getString(resultSet.getColumnIndex('last_completed_date')),
        updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at'))
      });
    }
    resultSet.close();
    return goals;
  }

  /** 读取某一天的任务 */
  async loadTasks(date: string): Promise<DailyTask[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT task_id, goal_id, task_date, level, action_text, target_value, ` +
      `actual_value, unit, completed_at, updated_at FROM ${TABLE_TASKS} WHERE task_date = ?`,
      [date]
    );
    const tasks: DailyTask[] = [];
    while (resultSet.goToNextRow()) {
      tasks.push({
        taskId: resultSet.getString(resultSet.getColumnIndex('task_id')),
        goalId: resultSet.getString(resultSet.getColumnIndex('goal_id')),
        date: resultSet.getString(resultSet.getColumnIndex('task_date')),
        level: this.toTaskLevel(resultSet.getString(resultSet.getColumnIndex('level'))),
        action: resultSet.getString(resultSet.getColumnIndex('action_text')),
        targetValue: resultSet.getLong(resultSet.getColumnIndex('target_value')),
        actualValue: resultSet.getLong(resultSet.getColumnIndex('actual_value')),
        unit: resultSet.getString(resultSet.getColumnIndex('unit')),
        completedAt: resultSet.getLong(resultSet.getColumnIndex('completed_at')),
        updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at'))
      });
    }
    resultSet.close();
    return tasks;
  }

  /**
   * 读取全部完成记录，按日期倒序（最近在前）。
   *
   * 给「查看记录」页用。两个设计点：
   * 1. WHERE completed_at > 0：只查真正完成过的任务。
   *    每天都会由 ensureTasksForDate 补出四条未完成的任务，
   *    不区分全部列出来会把一堆空白记录也展示出来。
   * 2. ORDER BY task_date DESC, completed_at DESC：先按日期倒序，
   *    同一天里按完成时间倒序（最近完成的排前面），
   *    这样 VM 遍历一次就能直接分组，不用再排序。
   */
  async loadCompletedTasks(): Promise<DailyTask[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT task_id, goal_id, task_date, level, action_text, target_value, ` +
      `actual_value, unit, completed_at, updated_at FROM ${TABLE_TASKS} ` +
      `WHERE completed_at > 0 ORDER BY task_date DESC, completed_at DESC`
    );
    const tasks: DailyTask[] = [];
    while (resultSet.goToNextRow()) {
      tasks.push({
        taskId: resultSet.getString(resultSet.getColumnIndex('task_id')),
        goalId: resultSet.getString(resultSet.getColumnIndex('goal_id')),
        date: resultSet.getString(resultSet.getColumnIndex('task_date')),
        level: this.toTaskLevel(resultSet.getString(resultSet.getColumnIndex('level'))),
        action: resultSet.getString(resultSet.getColumnIndex('action_text')),
        targetValue: resultSet.getLong(resultSet.getColumnIndex('target_value')),
        actualValue: resultSet.getLong(resultSet.getColumnIndex('actual_value')),
        unit: resultSet.getString(resultSet.getColumnIndex('unit')),
        completedAt: resultSet.getLong(resultSet.getColumnIndex('completed_at')),
        updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at'))
      });
    }
    resultSet.close();
    return tasks;
  }

  /**
   * 读某一天的闭环记录。
   *
   * 返回 undefined 表示"今天还没闭环"——页面据此决定显示表单还是显示结果。
   * ArkTS 严格模式不能用非空断言，所以调用方必须显式判断。
   */
  async loadCheckinByDate(date: string): Promise<Checkin | undefined> {
    const resultSet = await this.getStore().querySql(
      `SELECT checkin_id, checkin_date, completed_goal_ids, blockers, energy, mood, ` +
      `note, ai_response_id, updated_at FROM ${TABLE_CHECKINS} WHERE checkin_date = ?`,
      [date]
    );
    let checkin: Checkin | undefined = undefined;
    if (resultSet.goToFirstRow()) {
      checkin = {
        checkinId: resultSet.getString(resultSet.getColumnIndex('checkin_id')),
        date: resultSet.getString(resultSet.getColumnIndex('checkin_date')),
        completedGoalIds: resultSet.getString(resultSet.getColumnIndex('completed_goal_ids')),
        blockers: resultSet.getString(resultSet.getColumnIndex('blockers')),
        energy: resultSet.getLong(resultSet.getColumnIndex('energy')),
        mood: resultSet.getLong(resultSet.getColumnIndex('mood')),
        note: resultSet.getString(resultSet.getColumnIndex('note')),
        aiResponseId: resultSet.getString(resultSet.getColumnIndex('ai_response_id')),
        updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at'))
      };
    }
    resultSet.close();
    return checkin;
  }

  /** 读某一天生效的明日调整（applied=1），按创建时间正序 */
  async loadAppliedAdjustments(date: string): Promise<PlanAdjustment[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT adjustment_id, adjust_date, goal_id, reason, from_level, to_level, ` +
      `applied, created_at FROM ${TABLE_ADJUSTMENTS} ` +
      `WHERE adjust_date = ? AND applied = 1 ORDER BY created_at ASC`,
      [date]
    );
    const items: PlanAdjustment[] = [];
    while (resultSet.goToNextRow()) {
      items.push({
        adjustmentId: resultSet.getString(resultSet.getColumnIndex('adjustment_id')),
        date: resultSet.getString(resultSet.getColumnIndex('adjust_date')),
        goalId: resultSet.getString(resultSet.getColumnIndex('goal_id')),
        reason: resultSet.getString(resultSet.getColumnIndex('reason')),
        fromLevel: resultSet.getString(resultSet.getColumnIndex('from_level')),
        toLevel: resultSet.getString(resultSet.getColumnIndex('to_level')),
        applied: resultSet.getLong(resultSet.getColumnIndex('applied')) === 1,
        createdAt: resultSet.getLong(resultSet.getColumnIndex('created_at'))
      });
    }
    resultSet.close();
    return items;
  }

  /**
   * 写入或更新一条战线。
   *
   * ON_CONFLICT_REPLACE：主键（goal_id）已存在时替换整行。
   * 这就是 upsert——插入语义写一次，新增和更新都覆盖。
   */
  async saveGoal(goal: Goal): Promise<void> {
    const values: relationalStore.ValuesBucket = {
      'goal_id': goal.goalId,
      'name': goal.name,
      'type': goal.type.toString(),
      'status': goal.status.toString(),
      'weekly_budget_hours': goal.weeklyBudgetHours,
      'daily_min_minutes': goal.dailyMinMinutes,
      'streak': goal.streak,
      'last_completed_date': goal.lastCompletedDate,
      'updated_at': goal.updatedAt
    };
    await this.getStore().insert(TABLE_GOALS, values,
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  /** 写入或更新一条每日任务 */
  async saveTask(task: DailyTask): Promise<void> {
    const values: relationalStore.ValuesBucket = {
      'task_id': task.taskId,
      'goal_id': task.goalId,
      'task_date': task.date,
      'level': task.level.toString(),
      'action_text': task.action,
      'target_value': task.targetValue,
      'actual_value': task.actualValue,
      'unit': task.unit,
      'completed_at': task.completedAt,
      'updated_at': task.updatedAt
    };
    await this.getStore().insert(TABLE_TASKS, values,
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  /** 写入或更新闭环记录（一天一份，靠唯一索引 + checkin_id 保证） */
  async saveCheckin(checkin: Checkin): Promise<void> {
    const values: relationalStore.ValuesBucket = {
      'checkin_id': checkin.checkinId,
      'checkin_date': checkin.date,
      'completed_goal_ids': checkin.completedGoalIds,
      'blockers': checkin.blockers,
      'energy': checkin.energy,
      'mood': checkin.mood,
      'note': checkin.note,
      'ai_response_id': checkin.aiResponseId,
      'updated_at': checkin.updatedAt
    };
    await this.getStore().insert(TABLE_CHECKINS, values,
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  /** 写入一条明日调整（applied 由调用方决定，提交建议时 false，确认后 true） */
  async saveAdjustment(adjustment: PlanAdjustment): Promise<void> {
    const values: relationalStore.ValuesBucket = {
      'adjustment_id': adjustment.adjustmentId,
      'adjust_date': adjustment.date,
      'goal_id': adjustment.goalId,
      'reason': adjustment.reason,
      'from_level': adjustment.fromLevel,
      'to_level': adjustment.toLevel,
      'applied': adjustment.applied ? 1 : 0,
      'created_at': adjustment.createdAt
    };
    await this.getStore().insert(TABLE_ADJUSTMENTS, values,
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  /**
   * 取已打开的 store。
   *
   * ArkTS 严格模式不支持非空断言 `store!`，所以用显式判断做类型收窄：
   * 若未初始化就抛错，后续返回值可安全当作 RdbStore 使用。
   */
  private getStore(): relationalStore.RdbStore {
    if (this.store === undefined) {
      throw new Error('数据库尚未初始化，请先调用 init()');
    }
    return this.store;
  }

  /** 通用计数，用于幂等判断 */
  private async count(table: string): Promise<number> {
    const resultSet = await this.getStore().querySql(`SELECT COUNT(*) AS cnt FROM ${table}`);
    let n: number = 0;
    if (resultSet.goToFirstRow()) {
      n = resultSet.getLong(resultSet.getColumnIndex('cnt'));
    }
    resultSet.close();
    return n;
  }

  // ── 字符串 → 枚举 ────────────────────────────────
  // 从数据库读出来的是 TEXT，需要转回枚举。
  // 用显式比较而不是强制 as，避免 ArkTS 的严格类型检查报错。

  private toGoalType(value: string): GoalType {
    if (value === GoalType.DEADLINE) {
      return GoalType.DEADLINE;
    }
    if (value === GoalType.DAILY_RIGID) {
      return GoalType.DAILY_RIGID;
    }
    if (value === GoalType.PROJECT) {
      return GoalType.PROJECT;
    }
    return GoalType.MEMORY;
  }

  private toGoalStatus(value: string): GoalStatus {
    if (value === GoalStatus.OBSERVATION) {
      return GoalStatus.OBSERVATION;
    }
    if (value === GoalStatus.PAUSED) {
      return GoalStatus.PAUSED;
    }
    if (value === GoalStatus.ARCHIVED) {
      return GoalStatus.ARCHIVED;
    }
    return GoalStatus.ACTIVE;
  }

  private toTaskLevel(value: string): TaskLevel {
    if (value === TaskLevel.STANDARD) {
      return TaskLevel.STANDARD;
    }
    if (value === TaskLevel.SPRINT) {
      return TaskLevel.SPRINT;
    }
    return TaskLevel.MINIMUM;
  }
}
