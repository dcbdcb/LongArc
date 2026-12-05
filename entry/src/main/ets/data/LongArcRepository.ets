/**
 * 数据仓储层（Repository）
 *
 * 对应详细设计 2.1 的分层：页面 → VM → 服务/仓储 → RDB。
 * 这一层是「数据怎么存」的唯一负责人，上层不需要知道用的是数据库还是内存。
 *
 * 第 6 步的变化：
 * - 建表 DDL 移到 data/Schema.ets，版本迁移交给 data/Migrations.ets
 *   （仓储只做 CRUD，不负责"表结构长什么样"）
 * - 新增排程需要的字段读写：base_action / deadline / priority / weekly_frequency、
 *   任务的 base_target / estimated_minutes / source / adjustment_id / version
 * - **删掉 ensureTasksForDate()**：它以前用 createSeedTasks 造 4 条固定任务，
 *   是"新增战线不参与排程"的根源。现在任务由 ScheduleService 调排程引擎生成。
 * - 新增 loadLatestEnergy()：排程信号要读最近一次闭环的精力值
 *
 * 仍然保留的简化（写进 docs/08 差异说明）：
 * - securityLevel 仍是 S1（详细设计要求 S3），第 11 步统一改
 * - 未包事务（批量写在第 11 步统一加），当前每步单条 insert
 */

import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import {
  Goal, GoalType, GoalStatus, DailyTask, TaskLevel, TaskSource
} from '../model/Goal';
import { createSeedGoals } from '../model/SeedData';
import { Checkin, PlanAdjustment } from '../model/Checkin';
import {
  DB_NAME, TABLE_GOALS, TABLE_TASKS, TABLE_CHECKINS, TABLE_ADJUSTMENTS
} from './Schema';
import { Migrations } from './Migrations';

export class LongArcRepository {
  /** RdbStore 打开一次后复用，不要每次读写都 getRdbStore */
  private store: relationalStore.RdbStore | undefined = undefined;

  /**
   * 初始化：打开数据库 → 迁移到最新结构 → 首次装入种子数据
   *
   * @param context 应用上下文，由页面通过 getContext(this) 传入
   */
  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.store !== undefined) {
      return;
    }

    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1  // 入门阶段用 S1；详细设计要求 S3，见 docs/08
    };
    this.store = await relationalStore.getRdbStore(context, config);

    // 建表 + 加列 + 数据回填都在迁移里，仓储不重复写 DDL
    await Migrations.migrate(this.store);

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

  /** 读取全部战线 */
  async loadGoals(): Promise<Goal[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT goal_id, name, type, status, weekly_budget_hours, daily_min_minutes, ` +
      `base_action, deadline, priority, weekly_frequency, streak, last_completed_date, updated_at ` +
      `FROM ${TABLE_GOALS}`
    );
    const goals: Goal[] = [];
    try {
      while (resultSet.goToNextRow()) {
        goals.push({
          goalId: resultSet.getString(resultSet.getColumnIndex('goal_id')),
          name: resultSet.getString(resultSet.getColumnIndex('name')),
          type: this.toGoalType(resultSet.getString(resultSet.getColumnIndex('type'))),
          status: this.toGoalStatus(resultSet.getString(resultSet.getColumnIndex('status'))),
          weeklyBudgetHours: resultSet.getDouble(resultSet.getColumnIndex('weekly_budget_hours')),
          dailyMinMinutes: resultSet.getLong(resultSet.getColumnIndex('daily_min_minutes')),
          baseAction: resultSet.getString(resultSet.getColumnIndex('base_action')),
          deadline: resultSet.getLong(resultSet.getColumnIndex('deadline')),
          priority: resultSet.getLong(resultSet.getColumnIndex('priority')),
          weeklyFrequency: resultSet.getLong(resultSet.getColumnIndex('weekly_frequency')),
          streak: resultSet.getLong(resultSet.getColumnIndex('streak')),
          lastCompletedDate: resultSet.getString(resultSet.getColumnIndex('last_completed_date')),
          updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at'))
        });
      }
    } finally {
      resultSet.close();
    }
    return goals;
  }

  /** 读取某一天的任务 */
  async loadTasks(date: string): Promise<DailyTask[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT task_id, goal_id, task_date, level, action_text, base_target, target_value, ` +
      `actual_value, unit, estimated_minutes, completed_at, source, adjustment_id, version, updated_at ` +
      `FROM ${TABLE_TASKS} WHERE task_date = ?`,
      [date]
    );
    const tasks: DailyTask[] = [];
    try {
      while (resultSet.goToNextRow()) {
        tasks.push(this.toTask(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return tasks;
  }

  /**
   * 读取全部完成记录，按日期倒序（最近在前）。
   *
   * 给「查看记录」页用。两个设计点：
   * 1. WHERE completed_at > 0：只查真正完成过的任务。
   * 2. ORDER BY task_date DESC, completed_at DESC：先按日期倒序，
   *    同一天里按完成时间倒序，VM 遍历一次就能直接分组。
   */
  async loadCompletedTasks(): Promise<DailyTask[]> {
    const resultSet = await this.getStore().querySql(
      `SELECT task_id, goal_id, task_date, level, action_text, base_target, target_value, ` +
      `actual_value, unit, estimated_minutes, completed_at, source, adjustment_id, version, updated_at ` +
      `FROM ${TABLE_TASKS} WHERE completed_at > 0 ORDER BY task_date DESC, completed_at DESC`
    );
    const tasks: DailyTask[] = [];
    try {
      while (resultSet.goToNextRow()) {
        tasks.push(this.toTask(resultSet));
      }
    } finally {
      resultSet.close();
    }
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
    try {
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
    } finally {
      resultSet.close();
    }
    return checkin;
  }

  /**
   * 读最近一次闭环的精力值（排程信号用）。
   * 没有闭环记录时返回 3（中性值），让引擎走"标准档"，而不是把 0 当成"精力极差"。
   */
  async loadLatestEnergy(): Promise<number> {
    const resultSet = await this.getStore().querySql(
      `SELECT energy FROM ${TABLE_CHECKINS} ORDER BY checkin_date DESC LIMIT 1`
    );
    let energy: number = 3;
    try {
      if (resultSet.goToFirstRow()) {
        energy = resultSet.getLong(resultSet.getColumnIndex('energy'));
      }
    } finally {
      resultSet.close();
    }
    return energy;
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
    try {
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
    } finally {
      resultSet.close();
    }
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
      'base_action': goal.baseAction,
      'deadline': goal.deadline,
      'priority': goal.priority,
      'weekly_frequency': goal.weeklyFrequency,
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
      'base_target': task.baseTarget,
      'target_value': task.targetValue,
      'actual_value': task.actualValue,
      'unit': task.unit,
      'estimated_minutes': task.estimatedMinutes,
      'completed_at': task.completedAt,
      'source': task.source.toString(),
      'adjustment_id': task.adjustmentId,
      'version': task.version,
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
    try {
      if (resultSet.goToFirstRow()) {
        n = resultSet.getLong(resultSet.getColumnIndex('cnt'));
      }
    } finally {
      resultSet.close();
    }
    return n;
  }

  /** 结果集一行 → DailyTask（loadTasks / loadCompletedTasks 共用，避免两处漏改字段） */
  private toTask(resultSet: relationalStore.ResultSet): DailyTask {
    return {
      taskId: resultSet.getString(resultSet.getColumnIndex('task_id')),
      goalId: resultSet.getString(resultSet.getColumnIndex('goal_id')),
      date: resultSet.getString(resultSet.getColumnIndex('task_date')),
      level: this.toTaskLevel(resultSet.getString(resultSet.getColumnIndex('level'))),
      action: resultSet.getString(resultSet.getColumnIndex('action_text')),
      baseTarget: resultSet.getLong(resultSet.getColumnIndex('base_target')),
      targetValue: resultSet.getLong(resultSet.getColumnIndex('target_value')),
      actualValue: resultSet.getLong(resultSet.getColumnIndex('actual_value')),
      unit: resultSet.getString(resultSet.getColumnIndex('unit')),
      estimatedMinutes: resultSet.getLong(resultSet.getColumnIndex('estimated_minutes')),
      completedAt: resultSet.getLong(resultSet.getColumnIndex('completed_at')),
      source: this.toTaskSource(resultSet.getString(resultSet.getColumnIndex('source'))),
      adjustmentId: resultSet.getString(resultSet.getColumnIndex('adjustment_id')),
      version: resultSet.getLong(resultSet.getColumnIndex('version')),
      updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at'))
    };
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

  private toTaskSource(value: string): TaskSource {
    if (value === TaskSource.MANUAL) {
      return TaskSource.MANUAL;
    }
    return TaskSource.AI;
  }
}
